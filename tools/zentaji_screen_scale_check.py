"""Check console magnification through the UART and actual window scanout."""
import argparse
from contextlib import closing
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

from anvilfs_image import read_entries
from pmfshot import decode, png


def prompt_extent(rows, scale):
    # Only console prompts have this cyan tint below the header. Measure each
    # band separately so multiple lines, the thin cursor and white text do not
    # enlarge the bounds. The test drives the stock embedded TrueType face.
    bands = []
    columns = {}
    top = None
    for y in range(128, len(rows) + 1):
        xs = []
        if y < len(rows):
            row = rows[y]
            for x in range(min(8 + 72 * scale, len(row) // 3)):
                red, green, blue = row[3*x:3*x+3]
                if green >= 100 and green - red > 50 and blue >= green:
                    xs.append(x)
        if xs:
            if top is None:
                top = y
            for x in xs:
                columns[x] = columns.get(x, 0) + 1
        elif top is not None:
            glyph = [x for x, hits in columns.items() if hits >= 2*scale]
            if glyph:
                bands.append((max(glyph)-min(glyph)+1, y-top))
            columns.clear()
            top = None
    assert bands, "no cyan prompt pixels"
    return max(bands, key=lambda box: box[0] * box[1])


def report(reply):
    match = re.search(r"Screen scale (\d+)( \(auto\))?  TrueType pixels=(\d+)  line height=(\d+)  grid=(\d+)x(\d+)", reply)
    assert match, reply
    return (int(match[1]), bool(match[2]), *(int(v) for v in match.groups()[2:]))


def run(package, keep):
    sys.path.insert(0, str(package))
    from zen_console import Console
    keep.mkdir(parents=True, exist_ok=False)
    runner = package / ("zenwin.exe" if sys.platform == "win32" else "zenwin")
    measured = []
    with tempfile.TemporaryDirectory() as td, (keep/"serial.txt").open("w") as transcript:
        work = Path(td)
        for src, dst in (("data-seed.img","data.img"), ("anvil.zex","anvil.zex"), ("machine.txt","machine.txt")):
            shutil.copyfile(package/src, work/dst)
        for boot in range(3):
            log = keep/f"boot-{boot}.log"
            with log.open("wb") as stream:
                geometry = "1280x900" if boot == 1 else "1024x768"
                process = subprocess.Popen([runner, "machine.txt", "--fast", "--window-size", geometry, "--serial-listen", "0", "--quit"], cwd=work, stdout=stream, stderr=subprocess.STDOUT)
                try:
                    deadline = time.monotonic() + 90
                    while not (port := re.search(rb"SERIAL_LISTEN 127\.0\.0\.1 (\d+) UART0", log.read_bytes())):
                        assert process.poll() is None and time.monotonic() < deadline, log.read_text()[-500:]
                        time.sleep(.1)
                    with closing(Console(int(port[1]), 120)) as c:
                        assert b"Anvil" in c.prompt()
                        def command(line):
                            reply = c.command(line).decode("ascii")
                            transcript.write(reply+"\n")
                            transcript.flush()
                            return reply

                        current = report(command("screen scale"))
                        if boot == 0:
                            assert current[:3] == (1, True, 16), current
                            for scale in range(1, 9):
                                verb = ("screen scale", "screen font", "s size")[(scale-1) % 3]
                                value = report(command(f"{verb} {scale}"))
                                assert value[:4] == (scale, False, 16*scale, current[3]*scale), value
                                assert value[5] == (768-128-8)//value[3], value
                                assert "MAGNIFY" in command("echo MAGNIFY")
                                time.sleep(.5)
                                width, height, rows = decode(c.command("p").decode("ascii"))
                                assert (width, height) == (1024, 768)
                                assert rows[114][24*3:1000*3] == bytes((255,148,48))*976
                                (keep/f"scale-{scale}.png").write_bytes(png(width,height,rows))
                                box = prompt_extent(rows, scale)
                                measured.append(box)
                                print(f"scale {scale}: prompt {box}, grid {value[4:]}", flush=True)
                                reference = measured[0]
                                for extent, native in zip(box, reference):
                                    assert abs(extent-native*scale) <= 2*scale, (scale, box, reference)
                                assert box[0] == 46 * scale, box
                            for invalid in ("0", "9", "auto extra", "2 extra", "typo"):
                                assert "!!" in command("screen scale "+invalid)
                            assert report(command("screen scale"))[:2] == (8, False)
                            assert report(command("screen scale 3"))[:2] == (3, False)
                        elif boot == 1:
                            assert current[:3] == (3, False, 48), current
                            assert current[4:] == ((1280-16)//3//4, (900-128-8)//current[3]), current
                            assert "font size changed in memory" in command("font size 20")
                            assert report(command("s scale"))[:3] == (3, False, 60)
                            assert "Screen off." in command("screen off")
                            assert report(command("screen size 2"))[:3] == (2, False, 40)
                            assert "Screen off:" in command("screen status")
                            assert "Screen on." in command("screen on")
                            assert "font size changed in memory" in command("font size 16")
                            assert report(command("screen size computed"))[:3] == (1, True, 16)
                            assert report(command("screen font default"))[:2] == (1, True)
                        else:
                            assert current[:3] == (1, True, 16), current
                        c.socket.sendall(b"halt\r")
                        assert process.wait(timeout=45) == 0
                finally:
                    if process.poll() is None:
                        process.terminate()
                        process.wait(timeout=15)
            with (work/"data.img").open("rb") as disk:
                _, start, count = read_entries(disk)["SETTINGS.TXT"]
                disk.seek(start)
                settings = disk.read(count)
                found = re.search(rb"(?m)^screen\.scale\s*=\s*3\s*$", settings)
                if boot == 0:
                    assert found, settings
                else:
                    assert b"screen.scale" not in settings
    (keep/"result.json").write_text(json.dumps({"prompt_bounds":measured, "cold_boots":3})+"\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
