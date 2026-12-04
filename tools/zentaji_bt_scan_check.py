"""Exercise Classic inquiry duration through a ROM-booted Anvil prompt."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import shutil
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


def run(package, keep, legacy):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temp, (keep / "serial.txt").open("w") as uart:
        work = Path(temp)
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        shutil.copyfile(package/"machine.txt", work/"machine.txt")
        service = private_network(work, keep, "zentaji_bluez_fixture.py") if linux else nullcontext()
        expected = []
        with service:
            cases = [(package, package, "current")]
            if legacy:
                cases.extend([(legacy, package, "old-runner"), (package, legacy, "old-guest")])
            for runner, image, case in cases:
                shutil.copyfile(image/"anvil.zex", work/"anvil.zex")
                print(case, file=uart, flush=True)
                with boot(runner, work, keep / f"{case}.log", "1024x768") as console:
                    def command(line):
                        reply = console.command(line).decode("ascii").replace("\r", "")
                        print(reply, file=uart, flush=True)
                        return reply

                    if case == "current":
                        assert "Timed Bluetooth inquiry supported: yes" in command("bt diag")
                        for bad in ("0", "49", "-1", "1x", "1 2", "99999999999999999999999"):
                            assert "scan length is 1 to 48" in command("bt scan " + bad)
                        assert "Request: 0 (none)" in command("bt diag")
                        assert "Use wifi show" in command("wifi scan 2")
                        scans = [("bt scan 1", 1), ("bt scan", 4)]
                        if linux:
                            scans.append(("bt scan 48", 48))
                    elif case == "old-runner":
                        assert "Timed Bluetooth inquiry supported: no" in command("bt diag")
                        assert "only its default" in command("bt scan 2")
                        assert "Request: 0 (none)" in command("bt diag")
                        scans = [("bt scan", 8 if linux else 2)]
                    else:
                        assert "Use bt status" in command("bt scan 1")
                        scans = [("bt scan", 4)]

                    for line, units in scans:
                        reply = command(line)
                        if linux and units >= 4:
                            assert "operation pending." in reply, reply
                            assert "State: pending" in command("bt diag")
                            assert "\nINQUIRY-ALIVE\n" in command("echo INQUIRY-ALIVE")
                        deadline = time.monotonic() + units * 1.28 + 25
                        while "operation pending." in reply:
                            assert time.monotonic() < deadline, line
                            time.sleep(.25)
                            reply = command("bt result")
                        if linux:
                            assert "Inquiry speaker" in reply, reply
                            expected.append(units)
                        else:
                            assert "Bluetooth Classic inquiry (includes remembered devices):" in reply, reply
                        assert "Request: 34 (Bluetooth scan)" in command("bt diag")
                    command("bt devices")
                    assert "Request: 35 (Bluetooth devices)" in command("bt diag")

        if linux:
            events = [line.split() for line in (keep/"discovery-times.txt").read_text().splitlines()]
            assert len(events) == 2 * len(expected), events
            for units, start, stop in zip(expected, events[::2], events[1::2]):
                assert (start[0], stop[0]) == ("start", "stop")
                seconds = (int(stop[1]) - int(start[1])) / 1e9
                print(f"{units} inquiry units: {seconds:.3f} s", flush=True)
                assert units * 1.28 - .05 <= seconds <= units * 1.28 + 2, (units, seconds)
    print("PASS Bluetooth scan duration and cached-device separation.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    parser.add_argument("--legacy", type=Path, help="Build 118 package to test mixed guest/runner versions")
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve(), args.legacy.resolve() if args.legacy else None)
