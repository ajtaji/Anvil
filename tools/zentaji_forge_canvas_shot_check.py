"""Read back the actual final Forge canvas after a guest-built program returns."""
import argparse
from contextlib import closing
from pathlib import Path
import re
import shutil
import socket
import struct
import tempfile

from anvil_readback import parse_readback
from board_run import NetConsole, parse_last_run, parse_return_x0, parse_shot_header
from pmfshot import png
from pmfshot_wifi import grab_kept_reliable
from zentaji_screen_rotation_check import boot


def verify_canvas(rows):
    # A 320x180 canvas fits the lower half of the area beneath the 128px
    # header and 8px margin. The 1024x768 scanout yields 561x316 at (231,452).
    green, blue = bytes((0,255,0)), bytes((0,0,255))
    width, height, left, top = 561, 316, 231, 452
    x0, x1 = 96*width//320, 224*width//320
    y0, y1 = 48*height//180, 132*height//180
    stripe = green*x0 + blue*(x1-x0) + green*(width-x1)
    for y in range(height):
        expected = stripe if y0 <= y < y1 else green*width
        actual = rows[top+y][left*3:(left+width)*3]
        assert actual == expected, f"Wrong canvas pixels in row {y}"


def run(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as log:
        work = Path(tmp)
        for src,dst in (("machine.txt","machine.txt"),("anvil.zex","anvil.zex"),("data-seed.img","data.img")):
            shutil.copyfile(package/src, work/dst)
        with socket.socket(type=socket.SOCK_DGRAM) as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        with (work/"machine.txt").open("a") as config:
            config.write(f"\nforward udp {port} 5555 127.0.0.1\n")
        with boot(package, work, keep/"machine.log", "1024x768") as uart:
            def command(line):
                reply = uart.command(line).decode("ascii")
                log.write(reply+"\n")
                log.flush()
                return reply

            def compile_program(name, body):
                command("forge new")
                for line in ("Procedure.i Main()", *body, "EndProcedure"):
                    assert "!!" not in command("forge add "+line)
                assert "Forge wrote" in command("forge compile "+name)
                reply = command("load "+name)
                match = re.search(r"Loaded (\d+) bytes into memory, filling ([0-9A-F]+)", reply)
                assert match, reply
                size, address = int(match[1]), int(match[2],16)
                data = parse_readback(command(f"readback {address:X} {size:X}"), address, size)
                base, _, length = struct.unpack_from("<3Q", data, 16)
                stack, = struct.unpack_from("<Q", data, 104)
                assert stack == ((base+length+15)&-16)+16384
                (keep/name).write_bytes(data)
                return address

            paint = ("Color(255,0,0)", "Fill(0,0,320,180)", "Present()",
                     "Color(0,255,0)", "Fill(0,0,320,180)", "Color(0,0,255)",
                     "Fill(96,48,128,84)", "Present()", "ProcedureReturn 42")
            address = compile_program("PAINT.PMF", paint)
            entry = f"boot mem {address:X}"
            assert "15 seconds" in command("deadman 15")
            assert parse_return_x0(command(entry+" shot")) == 42
            record = parse_last_run(command("last run"))
            assert record["state"] == 2 and record["deadman"] == 15
            assert record["x0"] == 42 and not record["restarted"]
            header = parse_shot_header(command("shot status"))
            assert header is not None and header["seq"] == 1
            with closing(NetConsole("127.0.0.1",port)) as console:
                assert console.at_prompt(10)
                first, rows = grab_kept_reliable("127.0.0.1", 90, console=console, min_seq=0, expected_x0=42)
                assert (first["w"],first["h"],first["who"],first["src"],first["tier"]) == (1024,768,1,3,3)
                verify_canvas(rows)
                (keep/"canvas.png").write_bytes(png(first["w"],first["h"],rows))

                # An unarmed present and an armed draw without Present must
                # leave the committed sequence, return value and pixels intact.
                command("load PAINT.PMF")
                assert parse_return_x0(command(entry)) == 42
                assert parse_shot_header(command("shot status")) == header
                deferred = ("Color(255,0,255)", "Fill(0,0,320,180)", "ProcedureReturn 7")
                assert compile_program("DEFER.PMF", deferred) == address
                assert parse_return_x0(command(entry+" shot")) == 7
                assert parse_shot_header(command("shot status")) == header
                assert console.at_prompt(10)
                saved, again = grab_kept_reliable("127.0.0.1",90,console=console,expected_x0=42)
                assert saved == first and again == rows
    print("PASS Forge canvas on the standard payload stack, final pixels and retained capture.")


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("package", type=Path)
    args.add_argument("keep", type=Path)
    options = args.parse_args()
    run(options.package.resolve(), options.keep.resolve())
