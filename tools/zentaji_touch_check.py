"""Check touchscreen shell and resident input on a ROM-booted Zentaji."""
import argparse
from pathlib import Path
import re
import shutil
import tempfile
import time

from anvilfs_image import build_image
from zentaji_screen_rotation_check import boot


def run(package, client, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as transcript:
        work = Path(tmp)
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        seed = work/"seed"
        seed.mkdir()
        shutil.copyfile(client, seed/"TOUCH.PMF")
        build_image(work/"data.img", 4 << 20, seed)
        machine = (package/"machine.txt").read_text()
        events = [(0xffffffff, 0, 24, 31), (0, 0, 40, 30), (0xffffffff, 1, 26, 33),
                  (0, 3, 40, 30), (0xffffffff, 2, 26, 33)]
        stream = ["touchdev 1 2"]
        # A normal --quit run also drains scheduled machine input after HALT.
        # Bound this stream so a fast guest can complete its ordinary shutdown.
        for burst in range(1, 101):
            for index, (finger, phase, x, y) in enumerate(events):
                stream.append(f"touch {burst * 25000000 + index} {finger} {phase} {x} {y}")
        stream.extend(["touch 2500000005 7 0 8 9", "touch 2500000006 7 2 8 9",
                       "touch 2800000000 3 0 72 81", "touchdev 3000000000 0"])
        for fitted in (True, False):
            (work/"machine.txt").write_text(machine + "\n" + ("\n".join(stream) if fitted else "") + "\n")
            with boot(package, work, keep/f"boot-{int(fitted)}.log", "1024x768") as console:
                def command(line):
                    reply = console.command(line).decode("ascii").replace("\r","")
                    print(reply, file=transcript, flush=True)
                    return reply

                capacity = 2 if fitted else 0
                registers = command("mmio FFFF0000000A0200 3")
                assert "FFFF0000000A0200: 0000000031484354" in registers, registers
                assert f"FFFF0000000A0208: {capacity:016X}" in registers, registers
                bus = command("touch bus")
                assert "TCH1 at FFFF0000000A0200, input IRQ 14." in bus, bus
                count = re.search(rf"Contact capacity: {capacity}  Queued events: (\d+)", bus)
                assert count and int(count[1]) <= 128, bus
                assert ("No touchscreen is attached." in bus) == (not fitted), bus
                assert "without a selector" in command("touch bus display")
                assert "no panel power, reset or backlight controls" in command("touch panel power")
                assert "touch status, bus," in command("touch help")
                if not fitted:
                    assert "No touchscreen is attached." in command("touch")
                    assert "No touchscreen is attached." in command("touch points")
                    assert "invert-x=1" in command("touch axes")
                    continue
                assert "Simultaneous contacts: 2" in command("touch")
                assert "!!" in command("touch axes 0 1 0 extra")
                assert "invert-x=0" in command("touch axes")
                assert "!!" in command("touch points 0")
                rotation = command("screen rotate 90")
                geometry = re.search(r"physical=(\d+)x(\d+)", rotation)
                assert geometry, rotation
                w = int(geometry[1])
                points = command("touch points 1")
                for finger, phase, x, y in events:
                    name = ("down","move","up","cancel")[phase]
                    assert f"id={finger} {name} raw={x},{y} screen={y},{w-1-x}" in points, points
                assert "raw=26,33 screen=33," in command("touch trace")
                reply = command("boot TOUCH.PMF")
                assert "The payload returned, r1 = $0000000000000000" in reply, reply
                assert "invert-x=1" in command("touch axes 0 1 0")
                assert "raw=24,31 screen=31,24" in command("touch points 1")
                deadline = time.monotonic() + 45
                while "id=7 up raw=8,9" not in command("touch trace"):
                    assert time.monotonic() < deadline, "The scheduled touch stream did not finish."
                    time.sleep(.5)
                while "Contact capacity: 0" not in command("touch bus"):
                    assert time.monotonic() < deadline, "The guest did not observe the device detach."
                    time.sleep(.5)
                trace = command("touch trace")
                assert re.search(r"id=3 down raw=72,81.*?cancel-all", trace, re.S), trace
                command("touch bus")
                assert command("touch trace") == trace
    print("PASS touch bus, points, trace, rotated payload input, hot unplug and saved axes on restart.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("package","client","keep"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.client.resolve(), args.keep.resolve())
