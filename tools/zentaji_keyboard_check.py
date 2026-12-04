"""Boot the packaged monitor and use touch keys to finish a UART command."""
import argparse
from pathlib import Path
import re
import shutil
import tempfile
import time

from pmfshot import decode, png
from zentaji_screen_rotation_check import boot, logical_scanout


KEY_FACE = re.compile(b"(?:" + bytes.fromhex("16203c") + b"){12,}")
LABEL_INK = bytes.fromhex("e2e8f0")


def capture_when(console, destination, matches):
    deadline = time.monotonic() + 15
    while True:
        width, height, rows = decode(console.command("p").decode("ascii"))
        assert (width, height) == (1024, 768)
        if matches(rows):
            destination.write_bytes(png(width, height, rows))
            return
        if time.monotonic() >= deadline:
            destination.with_suffix(".unexpected.png").write_bytes(png(width, height, rows))
            raise AssertionError(f"Timed out waiting for {destination.name}")


def keyboard_visible(rows):
    faces = KEY_FACE.findall(rows[550])
    ink_pixels = sum(row.count(LABEL_INK) for row in rows[520:570])
    return len(faces) >= 8 and ink_pixels > 10


def console_restored(rows):
    header_rule = bytes((255, 148, 48)) * (1024 - 48)
    return not KEY_FACE.search(rows[550]) and rows[114][24*3:-24*3] == header_rule


def run(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    machine = (package / "machine.txt").read_text()
    with tempfile.TemporaryDirectory() as temp, (keep / "serial.txt").open("w") as log:
        work = Path(temp)
        shutil.copyfile(package / "anvil.zex", work / "anvil.zex")
        shutil.copyfile(package / "data-seed.img", work / "data.img")

        def configure(events):
            (work / "machine.txt").write_text("\n".join([machine, *events, ""]))

        def command(console, line):
            reply = console.command(line).decode("ascii").replace("\r", "")
            print(reply, file=log, flush=True)
            return reply

        events = ["touchdev 1 2"]
        # Physical points inside Shift, Q, Q and Enter in the default layout.
        for index, (x, y) in enumerate(((50, 673), (50, 545), (50, 545), (930, 736))):
            stamp = 3_000_000_000 + index * 20_000_000
            events.append(f"touch {stamp} 17 0 {x} {y}")
            events.append(f"touch {stamp + 5_000_000} 17 2 {x} {y}")
        configure(events)
        with boot(package, work, keep / "boot.log", "1024x768") as console:
            assert "Touch keyboard: down." in command(console, "screen keyboard state")
            assert "Use screen keyboard" in command(console, "screen keyboard show extra")
            shown = command(console, "screen keyboard show")
            assert "Touch keyboard: up." in shown
            assert "Keys 53  rows 6" in shown and "console rows=15" in shown, shown
            capture_when(console, keep / "keyboard.png", keyboard_visible)

            console.socket.sendall(b"echo ")
            reply = console.prompt().decode("ascii").replace("\r", "")
            print(reply, file=log, flush=True)
            assert "\nQq\n" in reply, reply
            hidden = command(console, "screen keyboard hide")
            assert "Touch keyboard: down." in hidden and "console rows=35" in hidden, hidden
            assert "Touch keyboard: down." in command(console, "screen keyboard")
            capture_when(console, keep / "hidden.png", console_restored)

            rotated = command(console, "screen rotate 90")
            assert "logical=768x1024" in rotated, rotated
            shown = command(console, "screen keyboard show")
            band = re.search(r"band y=(\d+)  height=(\d+)", shown)
            assert "Touch keyboard: up." in shown and band, shown
            top, height = map(int, band.groups())
            assert top > 128 and top + height == 1024, (top, height)

            def rotated_keys(physical):
                rows = logical_scanout(physical, 1024, 768, 90)
                letter_rows = rows[top + height//3:top + height//2]
                return (any(len(KEY_FACE.findall(row)) >= 8 for row in letter_rows)
                        and any(row.count(LABEL_INK) > 10 for row in letter_rows))

            capture_when(console, keep / "rotated.png", rotated_keys)
            assert "Touch keyboard: down." in command(console, "screen keyboard hide")
            assert "logical=1024x768" in command(console, "screen rotate 0")

        # Open via the small button, close via the chevron, then unplug.
        configure([
            "touchdev 1 2",
            "touch 1200000000 9 0 995 740", "touch 1210000000 9 2 995 740",
            "touch 1800000000 9 0 930 425", "touch 1810000000 9 2 930 425",
            "touchdev 2300000000 0",
        ])
        with boot(package, work, keep / "hotplug.log", "1024x768") as console:
            for expected in ("Touch keyboard: up.", "Touch keyboard: down.", "No touchscreen is attached."):
                deadline = time.monotonic() + 18
                while True:
                    reply = console.command("screen keyboard state").decode("ascii")
                    if expected in reply:
                        print(reply, file=log, flush=True)
                        break
                    assert time.monotonic() < deadline, (expected, reply)
                    time.sleep(.25)
            assert "No touchscreen is attached." in command(console, "screen keyboard show")
            # The removed button touched the final scanline, below the text grid.
            capture_when(console, keep / "detached.png",
                         lambda rows: rows[-1][970*3:] == bytes((6, 9, 14)) * (1024 - 970))
    print("PASS keyboard scanout, soft Shift/Q/Enter, viewport restoration, touch open/hide and hot unplug.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
