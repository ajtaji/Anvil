"""Verify vkstat at a ROM-booted prompt using a returning resident Neon application."""
import argparse
from pathlib import Path
import re
import shutil
import socket
import tempfile
import time

from anvilfs_image import build_image
from zentaji_screen_rotation_check import boot


def match(reply, pattern):
    found = re.search(pattern, reply)
    assert found, (pattern, reply)
    return tuple(map(int, found.groups()))


def sample(reply):
    assert "Console fault: 0, last draw wait: 0, draw pending: 0" in reply, reply
    assert ", error: 0, lost: 0" in reply, reply
    presents, pending = match(reply, r"Completed presents: (\d+), pending: (\d+)")
    assert pending == 0, reply  # All samples here are taken after screen off.
    frames, span = match(reply, r"Completed console frames this interval: (\d+), elapsed guest ticks: (\d+)")
    assert span > 0, reply
    groups = {}
    for label in ("banner only", "partial update", "whole frame"):
        count, = match(reply, label + r": (\d+)")
        groups[label] = count
        if count:
            phases = match(reply, label + r": \d+ frames; per frame, microseconds: build (\d+), submit and GPU wait (\d+), copy to the display (\d+)")
            assert all(value > 0 for value in phases), (label, phases)
    assert frames == sum(groups.values()), (frames, groups)
    resident, failed, hz = match(reply, r"Resident Neon End timings: frames (\d+), failed (\d+), tick Hz (\d+)")
    assert hz > 0 and failed == 0
    hits, misses = match(reply, r"text layouts reused (\d+), shaped afresh (\d+)")
    return presents, groups, resident, hits + misses


def run(package, keep, resident, baseline):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as td, (keep/"serial.txt").open("w") as log:
        work = Path(td)
        shutil.copyfile(package/"anvil.zex",work/"anvil.zex")
        shutil.copyfile(package/"machine.txt",work/"machine.txt")
        if baseline:
            shutil.copyfile(package/"data-seed.img",work/"data.img")
        else:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as selector:
                selector.bind(("127.0.0.1",0))
                port = selector.getsockname()[1]
            with (work/"machine.txt").open("a") as config:
                config.write(f"\nforward udp {port} 5555 127.0.0.1\n")
            seed = work/"seed"
            seed.mkdir()
            shutil.copyfile(resident,seed/"RESIDENT.PMF")
            build_image(work/"data.img",4<<20,seed)

        with boot(package, work, keep/"boot.log", "1024x768") as console:
            def command(line):
                result = console.command(line).decode("ascii").replace("\r","")
                log.write(result+"\n")
                log.flush()
                return result

            if baseline:
                reply = command("vkstat")
                assert "Completed presents:" in reply and "elapsed guest ticks:" not in reply
                return
            assert "!! vkstat takes no arguments." in command("vkstat extra")
            assert "Screen off." in command("screen off")
            first = sample(command("vkstat"))
            assert first[0] == sum(first[1].values()) and first[2] == 0, first

            def blank_sample(previous):
                current = sample(command("vkstat"))
                assert current[0] == previous[0] and not any(current[1].values()), current
                assert current[2] == previous[2] and current[3] == 0, current
            blank_sample(first)

            assert "Screen on." in command("screen on")
            for n in range(3):
                marker = f"FRAME-ROW-{n}"
                assert marker in command("echo "+marker)
                time.sleep(.4)
            # Allow the clock and glint to repaint their header while the grid rests.
            time.sleep(4)
            assert "Screen off." in command("screen off")
            active = sample(command("vkstat"))
            assert all(active[1].values()), active
            assert active[0] - first[0] == sum(active[1].values()), (first,active)
            assert active[2] == 0 and active[3] > 0, active
            blank_sample(active)

            def resident_run(previous):
                assert "Screen on." in command("screen on")
                result = command("boot RESIDENT.PMF")
                assert "The payload returned, r1 = $0000000000000000" in result, result
                assert "Screen off." in command("screen off")
                report = command("vkstat")
                after = sample(report)
                assert after[2] == 1, after  # The payload aborts once, then ends exactly one frame.
                assert after[0] - previous[0] == sum(after[1].values()) + 1, (previous,after)
                for label in ("total ticks","worst ticks"):
                    phases = match(report,label+r": gpu (\d+), dma (\d+), clean (\d+), publish (\d+), other (\d+), end (\d+)")
                    assert sum(phases[:5]) == phases[5] and phases[0] > 0 and phases[3] > 0, phases
                assert "worst End frame 1, result 0" in report, report
                blank_sample(after)
                return after

            first_app = resident_run(active)
            after = resident_run(first_app)
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
                peer.settimeout(20)
                peer.sendto(b"vkstat\r", ("127.0.0.1",port))
                data = bytearray()
                while not data.endswith(b"pmf> "):
                    data.extend(peer.recv(65536))
                    assert len(data) <= 16384
            reply = data.decode("ascii").replace("\r","")
            log.write("UDP console\n"+reply+"\n")
            remote = sample(reply)
            assert remote == (after[0],dict.fromkeys(after[1],0),1,0), remote
            print("PASS full, partial, banner and idle intervals; two resident contexts each ended once and aborted once")
            print("Console-only interval:",active[1],"display presents:",active[0]-first[0])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package",type=Path)
    parser.add_argument("keep",type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--resident",type=Path,help="PMF built from neon_service_resident_app.pbi for this guest")
    mode.add_argument("--baseline",action="store_true")
    args = parser.parse_args()
    run(args.package.resolve(),args.keep.resolve(),args.resident,args.baseline)
