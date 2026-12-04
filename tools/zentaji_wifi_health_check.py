"""Exercise idle RAD1 association monitoring through a booted Anvil guest."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import shutil
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot
from zentaji_wifi_incident_check import disk_log


def until(predicate, timeout):
    end = time.monotonic() + timeout
    while not predicate():
        if time.monotonic() >= end:
            raise AssertionError(f"timed out after {timeout}s waiting for {predicate}")
        time.sleep(.05)


def has_record(work, message, count=1):
    try:
        return disk_log(work).count(message) >= count
    except ValueError:
        # A host-side read can overlap a guest filesystem transaction.
        return False


def run(package, keep):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as serial:
        work = Path(tmp)
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        machine = (package/"machine.txt").read_text().splitlines()
        radio = machine.index("radios host")
        with private_network(work, keep) if linux else nullcontext():
            if linux:
                machine[radio] = "radios manage"
            (work/"machine.txt").write_text("\n".join(machine)+"\n")
            with boot(package, work, keep/"health.log", "1024x768") as console:
                def command(line):
                    reply = console.command(line).decode("ascii").replace("\r", "")
                    print(reply, file=serial, flush=True)
                    return reply

                assert "link checks: ON." in command("wifi health")
                assert "link checks: OFF." in command("wifi link OFF")
                assert "link checks: OFF." in command("wifi health")
                if not linux:
                    assert "Read-only radio." in command("wifi link on")
                    assert "Wi-Fi adapter:" in command("wifi status")
                    assert "Automatic re-associations since boot: 0" in command("wifi health")
                else:
                    assert "Wi-Fi joined profile: Saved Desk" in command("wifi join Saved Desk")
                    (work/"trace-health").touch()
                    (work/"device-state").write_text("30")
                    actions = keep/"actions.txt"

                    def events():
                        return actions.read_text().splitlines()

                    # With the checker disabled, one complete cadence must be quiet.
                    time.sleep(21)
                    assert events().count("named") == 1 and not any(e.startswith("request ") for e in events())
                    hold = work/"hold-health"
                    hold.touch()
                    assert "link checks: ON." in command("wifi link on")
                    until(lambda: any(e.startswith("request ") for e in events()), 10)
                    # Submit a real foreground operation while the health worker owns the radio.
                    reply = command("wifi profiles")
                    hold.unlink()
                    if "operation pending." in reply:
                        until(lambda: "Saved Desk" in command("wifi result"), 5)
                    else:
                        assert "Saved Desk" in reply
                    until(lambda: has_record(work, b"Host Wi-Fi link disconnected."), 5)
                    # No guest command while waiting for the second probe and automatic join.
                    until(lambda: events().count("named") == 2, 55)
                    until(lambda: has_record(work, b"Host Wi-Fi association restored."), 10)
                    # Request order: first probe, queued profiles, second probe, rejoin.
                    samples = [int(e.split()[1]) for e in events() if e.startswith("request ")]
                    assert len(samples) >= 4 and samples[2] - samples[0] >= 19_000_000_000, samples
                    report = disk_log(work)
                    assert report.count(b"===== Wi-Fi incident ") == 2
                    assert "Automatic re-associations since boot: 1" in command("wifi health")
                    retained = command("wifi result")
                    assert "Saved Desk" in retained and "joined profile" not in retained
                    # A successful guest-slot join replaces the earlier named preference.
                    command("wifi link off")
                    assert "slot 1 is now" in command("wifi ssid 1 OpenFixture")
                    selected = command("wifi rejoin")
                    if "operation pending." in selected:
                        until(lambda: "joined guest slot 1" in command("wifi result"), 10)
                    else:
                        assert "joined guest slot 1" in selected
                    (work/"device-state").write_text("30")
                    command("wifi health on")
                    until(lambda: events().count("guest 3") == 2, 55)
                    until(lambda: has_record(work, b"Host Wi-Fi association restored.", 2), 10)
                    assert events().count("named") == 2
                    assert "Automatic re-associations since boot: 2" in command("wifi link")
                    # Deliver a manual success immediately behind a stale disconnected
                    # observation. Even if both replies are ready, disk history must
                    # put the loss before the recovery. It is not an automatic rejoin.
                    command("wifi link off")
                    (work/"device-state").write_text("30")
                    previous = len(events())
                    hold.touch()
                    command("wifi link on")
                    until(lambda: len(events()) > previous, 5)
                    response = command("wifi join Saved Desk")
                    hold.unlink()
                    if "operation pending." in response:
                        until(lambda: "Wi-Fi joined profile: Saved Desk" in command("wifi result"), 6)
                    else:
                        assert "Wi-Fi joined profile: Saved Desk" in response
                    until(lambda: has_record(work, b"Host Wi-Fi association restored.", 3), 8)
                    report = disk_log(work)
                    assert report.rfind(b"Host Wi-Fi association restored.") > report.rfind(b"Host Wi-Fi link disconnected.")
                    assert events().count("named") == 3 and events().count("guest 3") == 2
                    assert "Automatic re-associations since boot: 2" in command("wifi health")
                    (keep/"WIFILOG.TXT").write_bytes(disk_log(work))
            if not linux:
                # A machine with no RAD1 still boots and reports the absent capability.
                machine.remove("radios host")
                (work/"machine.txt").write_text("\n".join(machine)+"\n")
                with boot(package, work, keep/"absent.log", "1024x768") as console:
                    reply = console.command("wifi health on").decode("ascii")
                    assert "Host radios are unavailable." in reply
                    print(reply, file=serial)
    print("PASS Wi-Fi health controls, idle recovery and foreground mailbox" if linux
          else "PASS Wi-Fi health controls and read-only Windows WLAN status")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
