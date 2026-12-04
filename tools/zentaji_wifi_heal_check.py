"""Verify that Anvil can observe Wi-Fi loss without allowing automatic association."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import shutil
import sys
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot
from zentaji_wifi_health_check import has_record, until
from zentaji_wifi_incident_check import disk_log


def exercise(console, work, keep, serial, managed):
    def command(line):
        reply = console.command(line).decode("ascii").replace("\r", "")
        print(reply, file=serial, flush=True)
        return reply

    def radio(line):
        reply = command(line)
        until_time = time.monotonic() + 15
        while "operation pending." in reply:
            assert time.monotonic() < until_time, reply
            time.sleep(.1)
            reply = command("wifi result")
        return reply

    assert "backstop) is ON." in command("wifi heal")
    assert "link checks: OFF." in command("wifi link OFF")
    assert "automatic re-association is OFF." in command("wifi heal Off")
    assert "backstop) is OFF." in command("wifi heal onward")
    assert "backstop) is ON." in command("wifi heal ON")
    assert "link checks: OFF." in command("wifi health")
    assert "automatic re-association is OFF." in command("wifi heal off")
    assert "Use wifi drop" in command("wifi drop extra")
    if not managed:
        assert "requires radios manage" in radio("wifi drop")
        assert "Read-only radio." in command("wifi heal")
        assert "Read-only radio." in command("wifi link on")
        assert "Wi-Fi adapter:" in radio("wifi status")
        assert "backstop) is OFF." in command("wifi heal")
        return

    assert "slot 1 is now" in command("wifi ssid 1 OpenFixture")
    assert "Wi-Fi joined profile: Saved Desk" in radio("wifi join Saved Desk")
    (work/"trace-health").touch()
    (work/"trace-samples").touch()
    actions = keep/"actions.txt"
    state = work/"device-state"

    def events():
        return actions.read_text().splitlines()

    def samples(value):
        return sum(row == f"sample {value}" for row in events())

    # Accepting a disconnect does not itself establish an observed loss.
    assert "Host Wi-Fi disconnect requested." in radio("wifi drop")
    assert "Wi-Fi link: connected." in radio("wifi status")
    assert events().count("release guest") == 1
    assert not has_record(work, b"Host Wi-Fi link disconnected.")
    (work/"delay-drop").touch()
    assert "Host Wi-Fi disconnect requested." in radio("wifi drop")
    until(lambda: "link dropped" in events(), 5)
    assert "No connected host Wi-Fi link to drop." in radio("wifi drop")
    assert events().count("release guest") == 2
    assert "10.0.2.15" in command("wifi addr")
    before_monitor = samples(30)
    reply = command("wifi health on")
    assert "link checks: ON." in reply and "Automatic recovery is OFF." in reply
    until(lambda: has_record(work, b"Host Wi-Fi link disconnected."), 8)
    # The third completed status read proves two disconnected samples passed with
    # healing disabled. No further command enters the guest during that interval.
    until(lambda: samples(30) >= before_monitor + 3, 55)
    assert events().count("named") == 1 and events().count("guest 3") == 0
    assert state.read_text() == "30"
    assert "joined guest slot 1" in radio("wifi rejoin")
    until(lambda: has_record(work, b"Host Wi-Fi association restored."), 8)
    assert "Automatic re-associations since boot: 0" in command("wifi link")
    assert "backstop) is OFF." in command("wifi heal")

    # Turn healing on while the OS has a stale disconnected response in flight.
    # The host recovers before publication. A fresh probe must prevent a rejoin.
    command("wifi link off")
    state.write_text("30")
    first = samples(30)
    command("wifi link on")
    until(lambda: samples(30) > first, 8)
    until(lambda: has_record(work, b"Host Wi-Fi link disconnected.", 2), 8)
    hold = work/"hold-status-reply"
    hold.touch()
    try:
        until(lambda: "held status 30" in events(), 30)
        state.write_text("100")
        assert "backstop) is ON." in command("wifi heal on")
    finally:
        hold.unlink()
    until(lambda: has_record(work, b"Host Wi-Fi association restored.", 2), 8)
    assert events().count("guest 3") == 1 and events().count("named") == 1
    assert "Automatic re-associations since boot: 0" in command("wifi health")

    # A new operator drop is detected and healed with the same guest slot.
    command("wifi link off")
    assert "Host Wi-Fi disconnect requested." in radio("wifi drop")
    until(lambda: events().count("link dropped") == 2, 5)
    command("wifi link on")
    until(lambda: events().count("guest 3") == 2, 40)
    until(lambda: has_record(work, b"Host Wi-Fi association restored.", 3), 8)
    assert "Automatic re-associations since boot: 1" in command("wifi link")
    assert state.read_text() == "100"
    report = disk_log(work)
    assert report.count(b"Host Wi-Fi link disconnected.") == 3
    assert report.count(b"Host Wi-Fi association restored.") == 3
    (keep/"WIFILOG.TXT").write_bytes(report)


def run(package, keep):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as serial:
        work = Path(tmp)
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        config = (package/"machine.txt").read_text().splitlines()
        mode = config.index("radios host")
        if linux:
            config[mode] = "radios manage"
        (work/"machine.txt").write_text("\n".join(config)+"\n")
        with private_network(work, keep) if linux else nullcontext():
            with boot(package, work, keep/"heal.log", "1024x768") as console:
                exercise(console, work, keep, serial, linux)
    print("PASS managed Wi-Fi drop, observed loss, manual recovery and automatic guest-slot recovery."
          if linux else "PASS read-only Wi-Fi drop refusal and independent recovery controls.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
