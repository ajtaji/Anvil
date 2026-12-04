
"""Read host Wi-Fi channel samples from a ROM-booted Anvil console."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


def windows_channels():
    raw = subprocess.check_output(["netsh", "wlan", "show", "interfaces"])
    return {int(n) for n in re.findall(rb"(?im)^\s*Channel\s*:\s*(\d+)\s*$", raw)}


def result(command, line):
    reply = command(line)
    deadline = time.monotonic() + 120
    while "operation pending." in reply:
        assert time.monotonic() < deadline, reply
        time.sleep(.15)
        reply = command("wifi result")
    return reply


def run(package, keep, legacy):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as log:
        work = Path(tmp)
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        config = (package/"machine.txt").read_text().splitlines()
        assert "radios host" in config
        seq = work/"channel-sequence"
        seq.write_text("5180")
        fixture = private_network(work, keep) if linux else nullcontext()
        with fixture:
            for case in ("live", "absent", "legacy"):
                lines = list(config)
                if case == "absent":
                    lines.remove("radios host")
                if case == "live":
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as listener:
                        listener.bind(("127.0.0.1", 0))
                        port = listener.getsockname()[1]
                    lines.append(f"forward udp {port} 5555 127.0.0.1")
                (work/"machine.txt").write_text("\n".join(lines)+"\n")
                with boot(legacy if case == "legacy" else package, work, keep/f"{case}.log", "1024x768") as con:
                    def command(line):
                        reply = con.command(line).decode("ascii").replace("\r","")
                        print(reply, file=log, flush=True)
                        return reply

                    if case != "live":
                        reply = command("wifi chan 1")
                        expected = "radios are unavailable" if case == "absent" else "does not support Wi-Fi channel sampling"
                        assert expected in reply, reply
                        continue

                    if linux:
                        assert "#1 channel 36 (5180 MHz)" in command("wifi chan 1")
                        # Start at the service's second sample and advance with every read.
                        seq.write_text("0 2412 5955 5935 2413 -1")
                        report = result(command,"wifi channel 6")
                        for item in ("#1 channel 1 (2412 MHz)", "#2 channel 1 (5955 MHz)",
                                     "#3 channel 2 (5935 MHz)", "#4 unmapped frequency 2413 MHz",
                                     "#5 active access point unavailable", "#6 access point frequency unavailable",
                                     "6/6 samples, channel changes 2, read failures 3."):
                            assert item in report, (item,report)
                        seq.write_text("5180")
                    else:
                        before = windows_channels()
                        report = result(command,"wifi chan 1")
                        after = windows_channels()
                        print("Windows channel reference", before, after, file=log)
                        observed = re.search(r"#1 channel (\d+)",report)
                        if before & after:
                            assert observed and int(observed[1]) in before | after, report
                        else:
                            assert observed or "read failures 1." in report or "No Windows Wi-Fi" in report, report

                    first = command("wifi channel")
                    if not linux and "No Windows Wi-Fi interface" in first:
                        continue
                    assert "operation pending." in first
                    assert "Request: 23 (Wi-Fi channel samples)" in command("wifi bus")
                    assert "CHANNEL-READY" in command("echo CHANNEL-READY").splitlines()
                    assert "100/100 samples" in result(command,"wifi result")
                    end = time.monotonic()+30
                    while "IPv4 10.0.2.15 " not in command("net"):
                        assert time.monotonic()<end
                        time.sleep(.2)
                    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as udp:
                        udp.connect(("127.0.0.1",port))
                        udp.settimeout(12)
                        udp.send(b"wifi chan 3\r")
                        data=bytearray()
                        while not data.endswith(b"pmf> "):
                            data.extend(udp.recv(65536))
                            assert len(data)<16384
                        assert b"3/3 samples" in data, data
                        print("UDP",data.decode("ascii"),file=log,flush=True)
                    # UDP console output is also mirrored onto UART0.
                    assert b"3/3 samples" in con.prompt()

                    if linux:
                        seq.write_text("2412 5180")
                    report = result(command,"wifi chan 2001")
                    assert "2000/2000 samples" in report, report[-200:]
                    if linux:
                        assert "2000/2000 samples, channel changes 1999, read failures 0." in report
                        assert "Additional transitions omitted:" in report
                        observations = (keep/"actions.txt").read_text().splitlines()
                        assert len(observations)==2110, len(observations)
                        times = [int(row.split()[1]) for row in observations[-2000:]]
                        assert 98 < (times[-1]-times[0])/1e9 < 106
                    assert "operation pending." in command("wifi chan 2000")
                    assert "Anvil" in command("r")
                    assert "Request: 0 (none)" in command("wifi bus")
                    assert "1/1 samples" in result(command,"wifi chan 1")
    print("PASS guest Wi-Fi channel sampling, aliases, UDP, reset and compatibility.")


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("package","keep","legacy"):
        parser.add_argument(name,type=Path)
    args=parser.parse_args()
    run(args.package.resolve(),args.keep.resolve(),args.legacy.resolve())
