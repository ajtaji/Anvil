"""Drive the native Anvil console and measure its physical scanout after rotation."""
import argparse
from contextlib import closing, contextmanager
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from pmfshot import decode, png
from zentaji_screen_scale_check import prompt_extent, report


@contextmanager
def boot(package, work, log, geometry):
    sys.path.insert(0, str(package))
    from zen_console import Console
    runner = package / ("zenwin.exe" if sys.platform == "win32" else "zenwin")
    with log.open("wb") as stream:
        process = subprocess.Popen([runner, "machine.txt", "--fast", "--window-size", geometry,
                                    "--serial-listen", "0", "--quit"], cwd=work,
                                   stdout=stream, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 90
            while not (port := re.search(rb"SERIAL_LISTEN 127\.0\.0\.1 (\d+) UART0", log.read_bytes())):
                assert process.poll() is None and time.monotonic() < deadline, log
                time.sleep(.1)
            with closing(Console(int(port[1]), 120)) as console:
                assert b"Anvil" in console.prompt()
                console.host_pid = process.pid
                yield console
                console.socket.sendall(b"halt\r")
                # Keep draining UART during shutdown so a guest refusal or a
                # recovery diagnostic survives a host process timeout.
                console.socket.settimeout(1)
                deadline = time.monotonic() + 45
                with log.with_suffix(".shutdown.txt").open("wb") as shutdown:
                    while process.poll() is None and time.monotonic() < deadline:
                        try:
                            tail = console.socket.recv(4096)
                        except (TimeoutError, socket.timeout):
                            continue
                        if not tail:
                            break
                        shutdown.write(tail)
                        shutdown.flush()
                assert process.wait(timeout=max(1, deadline-time.monotonic())) == 0
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=15)


def dimensions(w, h, deg):
    return (h, w) if deg in (90, 270) else (w, h)


def logical_scanout(rows, w, h, deg):
    if deg == 0:
        return rows
    # Three independent colour planes keep this linear and dependency-free.
    planes = [tuple(row[c::3] for row in rows) for c in range(3)]
    def turn(plane):
        if deg == 180:
            return [row[::-1] for row in reversed(plane)]
        if deg == 90:
            return [bytes(col) for col in reversed(tuple(zip(*plane)))]
        return [bytes(reversed(col)) for col in zip(*plane)]
    lw, lh = dimensions(w, h, deg)
    result = [bytearray(3*lw) for _ in range(lh)]
    for c, plane in enumerate(planes):
        for row, channel in zip(result, turn(plane)):
            row[c::3] = channel
    return result


def run(package, keep, baseline):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as td, (keep/"serial.txt").open("w") as log:
        work = Path(td)
        for src, dst in (("data-seed.img","data.img"), ("anvil.zex","anvil.zex"), ("machine.txt","machine.txt")):
            shutil.copyfile(package/src, work/dst)
        for index, (w,h) in enumerate(((1024,768), (1280,900))):
            with boot(package, work, keep/f"boot-{index}.log", f"{w}x{h}") as console:
                def command(line):
                    reply = console.command(line).decode("ascii")
                    log.write(reply + "\n")
                    log.flush()
                    return reply

                if baseline:
                    assert "takes no further arguments" in command("screen rotate 90")
                    return

                def check_reply(line, deg):
                    lw, lh = dimensions(w, h, deg)
                    expected = f"Screen rotation {deg}  logical={lw}x{lh}  physical={w}x{h}"
                    reply = command(line)
                    assert expected in reply, reply

                check_reply("screen rotate", 270 if index else 0)
                for deg in ((0,90,180,270) if index == 0 else (270,0)):
                    check_reply(f"screen rotate {deg}", deg)
                    lw, lh = dimensions(w,h,deg)
                    scale, _, _, line, cols, count = report(command("screen scale"))
                    assert (scale,cols,count) == (1,(lw-16)//4,(lh-136)//line), (scale,cols,count)
                    assert "ROTATED" in command("echo ROTATED")
                    deadline = time.monotonic() + 25
                    while True:
                        pw, ph, rows = decode(console.command("p").decode("ascii"))
                        assert (pw,ph) == (w,h)
                        logical = logical_scanout(rows,w,h,deg)
                        frame = keep/f"boot-{index}-rotate-{deg}.png"
                        if logical[114][24*3:(lw-24)*3] == bytes((255,148,48))*(lw-48):
                            break
                        if time.monotonic() > deadline:
                            frame.write_bytes(png(w,h,rows))
                            raise AssertionError(f"missing {deg}-degree header in {frame}")
                        time.sleep(.2)
                    frame.write_bytes(png(w,h,rows))
                    assert prompt_extent(logical,1) == (46,15), frame
                    print(f"boot {index} rotation {deg} header and prompt verified, {lw}x{lh}",flush=True)
                if index == 0:
                    for bad in ("45", "90 extra", "abc"):
                        assert "!!" in command("screen rotate "+bad)
                    check_reply("screen rotate",270)
                    assert "Screen off." in command("screen off")
                    check_reply("screen rotate 180",180)
                    assert "Screen off:" in command("screen status")
                    check_reply("screen rotate 270",270)
                    assert "Screen on." in command("screen on")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    parser.add_argument("--baseline", action="store_true")
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve(), args.baseline)
