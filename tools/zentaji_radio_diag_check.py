"""Check RAD1 guest diagnostics and preservation of idle, pending and ready states."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import re
import shutil
import socket
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


COMMANDS = ("wifi bus", "wifi transport", "bt diag")


def report(command, name, access, request, state):
    reply = command(name)
    expected = ("RAD1 shared Wi-Fi and Bluetooth transport", f"Radio control: {access}",
                "Guest profile join supported: yes", f"Request: {request}", f"State: {state}")
    for line in expected:
        assert line in reply.splitlines(), reply
    count = re.search(r"^Result bytes: (\d+)$", reply, re.MULTILINE)
    assert count, reply
    return int(count[1])


def run(package, keep, baseline=False):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temp, (keep / "serial.txt").open("w") as log:
        work = Path(temp)
        shutil.copyfile(package / "anvil.zex", work / "anvil.zex")
        shutil.copyfile(package / "data-seed.img", work / "data.img")
        stock = (package / "machine.txt").read_text().splitlines()
        assert "radios host" in stock
        fixture = (private_network(work, keep, "zentaji_bluez_fixture.py")
                   if sys.platform.startswith("linux") and not baseline else nullcontext())
        with fixture:
            for mode in ("host", "manage", "absent"):
                lines = ["radios " + mode if s == "radios host" else s for s in stock]
                if mode == "absent":
                    lines.remove("radios absent")
                if mode == "manage":
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as selector:
                        selector.bind(("127.0.0.1", 0))
                        port = selector.getsockname()[1]
                    lines.append(f"forward udp {port} 5555 127.0.0.1")
                (work / "machine.txt").write_text("\n".join(lines) + "\n")
                print(mode, file=log)
                with boot(package, work, keep / f"{mode}.log", "1024x768") as console:
                    def command(line):
                        reply = console.command(line).decode("ascii").replace("\r", "")
                        print(reply, file=log, flush=True)
                        return reply

                    if baseline:
                        for name in COMMANDS:
                            reply = command(name)
                            assert "Use " in reply and "RAD1" not in reply, reply
                        return
                    if mode == "absent":
                        for name in COMMANDS:
                            assert "RAD1 radio transport unavailable." in command(name)
                        continue
                    access = "read-only" if mode == "host" else "manage"
                    for name in COMMANDS:
                        assert report(command, name, access, "0 (none)", "idle") == 0
                        assert "take no arguments" in command(name + " extra")
                    assert "Use bt status" in command("bt bus")
                    assert "Use wifi show" in command("wifi diag")

                    if mode == "host":
                        # Read-only mode refuses a join before host association.
                        msg = "Radio control requires radios manage in the machine description."
                        assert msg in command("wifi join diagnostic")
                        for name in COMMANDS:
                            assert report(command, name, access, "20 (Wi-Fi host profile join)",
                                          "result ready") == len(msg) + 1
                        assert msg in command("wifi result")
                        assert "no result for this radio" in command("bt result")

                    if mode == "manage" and sys.platform.startswith("linux"):
                        # The private BlueZ service supports an asynchronous Classic inquiry.
                        assert "Bluetooth operation pending." in command("bt scan")
                        for name in COMMANDS:
                            assert report(command, name, access, "34 (Bluetooth scan)", "pending") == 0
                        deadline = time.monotonic() + 30
                        while True:
                            scan = command("bt result")
                            if "operation pending." not in scan:
                                break
                            assert time.monotonic() < deadline, scan
                            time.sleep(.2)
                        assert "Inquiry speaker" in scan, scan
                        count = report(command, "wifi transport", access, "34 (Bluetooth scan)", "result ready")
                        payload = scan.removeprefix("bt result\n").removesuffix("pmf> ")
                        assert count == len(payload.encode("ascii")), (count, payload)
                        assert scan == command("bt result")
                        assert (keep / "actions.txt").read_text().splitlines() == ["classic filter", "start", "stop"]
                    elif mode == "manage":
                        command("wifi status")
                        deadline = time.monotonic() + 20
                        while True:
                            result = command("wifi result")
                            if "operation pending." not in result:
                                break
                            assert time.monotonic() < deadline, result
                        payload = result.removeprefix("wifi result\n").removesuffix("pmf> ")
                        count = report(command, "bt diag", access, "17 (Wi-Fi status)", "result ready")
                        assert count > 0 and count == len(payload.encode("ascii")), (count, payload)
                        assert result == command("wifi result")
                    if mode == "manage":
                        deadline = time.monotonic() + 30
                        while "IPv4 10.0.2.15 " not in command("net"):
                            assert time.monotonic() < deadline, "No guest DHCP lease"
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

                            owner = "34 (Bluetooth scan)" if sys.platform.startswith("linux") else "17 (Wi-Fi status)"
                            for name in COMMANDS:
                                assert report(remote, name, access, owner, "result ready") == count
    print("PASS RAD1 diagnostics across read-only, managed and absent machines.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    parser.add_argument("--baseline", action="store_true")
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve(), args.baseline)
