"""Verify guest Bluetooth transport ownership on ROM-booted Zentaji runners."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import shutil
import socket
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


def completed(command, line):
    reply = command(line)
    deadline = time.monotonic() + 25
    while "operation pending." in reply:
        assert time.monotonic() < deadline, reply
        time.sleep(.1)
        reply = command("bt result")
    return reply


def run(package, keep, legacy):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temp, (keep / "serial.txt").open("w") as log:
        work = Path(temp)
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        config = (package/"machine.txt").read_text().splitlines()
        assert "radios host" in config
        service = private_network(work, keep, "zentaji_bluez_fixture.py") if linux else nullcontext()
        with service:
            cases = ["live", "absent"] + (["legacy"] if legacy else [])
            for case in cases:
                lines = list(config)
                if case == "absent":
                    lines.remove("radios host")
                if case == "live":
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as selector:
                        selector.bind(("127.0.0.1", 0))
                        port = selector.getsockname()[1]
                    lines.append(f"forward udp {port} 5555 127.0.0.1")
                (work/"machine.txt").write_text("\n".join(lines) + "\n")
                print(case, file=log, flush=True)
                with boot(legacy if case == "legacy" else package, work, keep/f"{case}.log", "1024x768") as console:
                    def command(line):
                        reply = console.command(line).decode("ascii").replace("\r", "")
                        print(reply, file=log, flush=True)
                        return reply

                    if case != "live":
                        expected = ("Host radios are unavailable." if case == "absent"
                                    else "does not support Bluetooth transport control")
                        for op in ("bt up", "bt down"):
                            assert expected in command(op)
                        continue

                    assert "Guest Bluetooth transport: up" in command("bt diag")
                    assert "host manages Bluetooth firmware" in command("bt up 1000 20")
                    assert "without arguments" in command("bt down now")
                    assert "Request: 0 (none)" in command("bt diag")
                    assert "Guest Bluetooth transport is down." in command("bt down")
                    for op in ("bt", "bt status", "bt scan", "bt devices", "bt pair 02:00:00:00:00:01"):
                        assert "is down. Use bt up." in command(op)
                    assert "Request: 0 (none)" in command("bt diag")
                    # The read-only refusal produces a real Wi-Fi mailbox result.
                    refusal = "Radio control requires radios manage"
                    assert refusal in command("wifi join test")
                    assert "Guest Bluetooth transport is down." in command("bt down")
                    assert refusal in command("wifi result")
                    reply = completed(command, "bt up")
                    assert "Guest Bluetooth transport is up." in reply and "Bluetooth radio:" in reply, reply
                    assert "Guest Bluetooth transport: up" in command("bt diag")
                    assert "known devices" in completed(command, "bt devices").lower()

                    if linux:
                        assert "operation pending." in command("bt scan 4")
                        assert "request is finishing." in command("bt down")
                        assert "is down. Use bt up." in command("bt devices")
                        assert "Inquiry speaker" in completed(command, "bt result")
                        assert "Guest Bluetooth transport: down" in command("bt diag")

                        (work/"adapter-off").touch()
                        assert "requires a powered host adapter" in completed(command, "bt up")
                        assert "Guest Bluetooth transport: down" in command("bt diag")
                        (work/"adapter-off").unlink()

                        hold = work/"hold-snapshot"
                        hold.touch()
                        try:
                            assert "operation pending." in command("bt up")
                            assert (work/"snapshot-started").exists()
                            assert "request is finishing." in command("bt down")
                        finally:
                            hold.unlink()
                        assert "stayed down" in completed(command, "bt result")
                        assert (work/"snapshot-returned").exists()
                        assert "Guest Bluetooth transport: down" in command("bt diag")
                        assert (keep/"actions.txt").read_text().splitlines() == ["classic filter", "start", "stop"]

                    deadline = time.monotonic() + 30
                    while "IPv4 10.0.2.15 " not in command("net"):
                        assert time.monotonic() < deadline
                        time.sleep(.2)
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
                        peer.connect(("127.0.0.1", port))
                        peer.settimeout(15)

                        def remote(line):
                            peer.send(line.encode("ascii") + b"\r")
                            data = bytearray()
                            while not data.endswith(b"pmf> "):
                                data.extend(peer.recv(65536))
                                assert len(data) <= 16384
                            reply = data.decode("ascii").replace("\r", "")
                            print("UDP", reply, file=log, flush=True)
                            return reply

                        assert "Guest Bluetooth transport is down." in remote("bt down")
                        assert "Guest Bluetooth transport is up." in completed(remote, "bt up")
                        assert "Guest Bluetooth transport: up" in remote("bt diag")
    print("PASS Bluetooth open, close, admission, Wi-Fi independence and UDP control.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("package", type=Path)
    p.add_argument("keep", type=Path)
    p.add_argument("--legacy", type=Path)
    args = p.parse_args()
    run(args.package.resolve(), args.keep.resolve(), args.legacy.resolve() if args.legacy else None)
