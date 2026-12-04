"""Check last-run automation against the running guest across real machine resets."""
import argparse
import shutil
import struct
import tempfile
import zlib
from pathlib import Path

from board_run import deadman_armed_seconds, deadman_status_seconds, parse_last_run, parse_return_x0, parse_stage_address
from zentaji_screen_rotation_check import boot


# Native fixtures: LI r1,42 / JR r254, WFI loop, BRK 42 and
# LIQ r16,RTC_NVRAM / LD64 r1,[r16] / JR r254.
RETURN = bytes.fromhex("280100002a000000 9cfe000000000000")
SLEEP = bytes.fromhex("0500000000000000 9a000000ffffffff")
BREAK = bytes.fromhex("030000002a000000")
READ_NVRAM = bytes.fromhex("3410000000000000 000106000000ffff 5e01100000000000 9cfe000000000000")
FOREIGN = 0x123456789ABCDEF0


def upload(console, address, code):
    console.socket.sendall(f"receive {address:X} {len(code):X} {zlib.crc32(code):08X}\r".encode())
    preamble = bytearray()
    while b"rdy\r\n" not in preamble:
        packet = console.socket.recv(4096)
        if not packet:
            raise AssertionError(preamble)
        preamble.extend(packet)
        if preamble.endswith(b"pmf> "):
            raise AssertionError(preamble)
    console.socket.sendall(code)
    reply = console.prompt().decode("ascii")
    assert "ok" in reply.splitlines(), reply


def check(package, keep, tag):
    foreign = tag == "foreign"
    with tempfile.TemporaryDirectory() as td, (keep/f"{tag}-serial.txt").open("w") as log:
        work = Path(td)
        for src, dst in (("anvil.zex","anvil.zex"), ("machine.txt","machine.txt"), ("data-seed.img","data.img")):
            shutil.copyfile(package/src, work/dst)
        if tag != "retained":
            seed = bytearray(256)
            if foreign:
                struct.pack_into("<Q", seed, 0, FOREIGN)
            else:
                # Latest valid bank at sequence wrap; reset interrupted the
                # other bank between staging it and publishing its sequence.
                # The previous bank also contains unfinished terminal details.
                # Its visible ENTERED marker has not published those fields.
                struct.pack_into("<8Q", seed, 0, 0x5A525531FFFFFFFF, 0x301, 0x1000, 17, 99, 11, 0x1000, 42)
                struct.pack_into("<3Q", seed, 64, 0x5A52553100000000, 1, 0x2000)
            (work/"nvram.bin").write_bytes(seed)
            with (work/"machine.txt").open("a") as config:
                config.write("\nnvram nvram.bin\n")
        with boot(package, work, keep/f"{tag}.log", "1024x768") as console:
            def command(line):
                reply = console.command(line).decode("ascii")
                log.write(reply+"\n")
                log.flush()
                return reply

            def record(n, state, restarted, seconds, addr, result=0, cause=0, pc=0, info=0):
                reply = command("last run")
                observed = parse_last_run(reply)
                assert observed is not None, reply
                expected = dict(run=n, state=state, restarted=restarted, deadman=seconds,
                                addr=addr, x0=result, esr=cause, pc=pc, far=info)
                assert {k: observed[k] for k in expected} == expected, (expected, observed)
                if state in (0, 1):
                    assert observed["ms"] is None, observed
                else:
                    assert observed["ms"] is not None and observed["ms"] >= 0, observed
                assert ("local to the current boot" in reply) == foreign, reply
                return observed

            def reset(line):
                reply = command(line)
                assert "Zentaji boot ROM v1" in reply and "Anvil" in reply, reply
                return reply

            if tag == "interrupted":
                record(0xFFFFFFFF, 1, True, 3, 0x1000)
            else:
                record(0, 0, False, 0, 0)
            address = parse_stage_address(command("map"))
            assert address is not None
            if tag == "interrupted":
                upload(console, address, RETURN)
                assert "r1 = $000000000000002A" in command(f"go {address:X}")
                record(1, 2, False, 0, address, 42)
                reset("reset")
                record(1, 2, True, 0, address, 42)
                return
            if foreign:
                for _ in range(2):
                    upload(console, address, READ_NVRAM)
                    assert f"r1 = ${FOREIGN:016X}" in command(f"run {address:X}")
                    record(1, 2, False, 0, address, FOREIGN)
                    reset("reset")
                    record(0, 0, False, 0, 0)
                return

            upload(console, address, RETURN)
            arm = command("deadman 3")
            assert deadman_armed_seconds(arm, "deadman 3", 3) == 3
            assert deadman_armed_seconds(arm, "deadman 3", 2) is None
            assert deadman_status_seconds(command("deadman")) == 3
            assert parse_return_x0(command(f"go {address:X}")) == 42
            done = record(1, 2, False, 3, address, 42)
            assert "aligned" in command(f"go {address+1:X}")
            assert record(1, 2, False, 3, address, 42) == done
            reset("reset")
            assert record(1, 2, True, 3, address, 42)["ms"] == done["ms"]

            for n, code in ((2, SLEEP), (3, BREAK)):
                upload(console, address, code)
                assert "1 seconds" in command("deadman 1")
                reboot = reset(f"run {address:X}")
                watchdog = command("deadman")
                assert "watchdog caused the last machine reset" in watchdog
                assert deadman_status_seconds(watchdog) == 0
                if code == SLEEP:
                    record(n, 1, True, 1, address)
                else:
                    assert f"Anvil exception cause=000000000000000B pc={address:016X} info=000000000000002A" in reboot, reboot
                    record(n, 3, True, 1, address, cause=11, pc=address, info=42)

            upload(console, address, RETURN)
            assert "r1 = $000000000000002A" in command(f"g {address:X}")
            record(4, 2, False, 0, address, 42)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    args.keep.mkdir(parents=True, exist_ok=False)
    for tag in ("retained", "foreign", "interrupted"):
        check(args.package.resolve(), args.keep, tag)
    print("PASS return, refusal, reset, watchdog, exception and foreign NVRAM through last run.")
