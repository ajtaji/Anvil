"""Exercise the raw touch ABI, diagnostic and restored console on a packaged guest."""
import argparse
from pathlib import Path
import re
import shutil
import sys
import tempfile
import time

from anvilfs_image import build_image
from pmfshot import decode, png
from zentaji_screen_rotation_check import boot


def windows_markers(pid, output):
    import ctypes
    from ctypes import wintypes
    from PIL import ImageGrab

    user = ctypes.windll.user32
    windows = []
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    @callback_type
    def collect(hwnd, unused):
        owner = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and user.IsWindowVisible(hwnd):
            title = ctypes.create_unicode_buffer(128)
            user.GetWindowTextW(hwnd, title, len(title))
            if title.value.startswith("Zentaji"):
                windows.append(hwnd)
        return True

    user.EnumWindows(collect, 0)
    assert len(windows) == 1, windows
    deadline = time.monotonic() + 18
    anchor = None
    while time.monotonic() < deadline:
        shot = ImageGrab.grab(window=windows[0]).convert("RGB")
        # Find the left/top corner of the first outline. The second outline
        # and both independent crosshairs must have the right relative positions.
        pixels = shot.load()
        if anchor:
            x,y = anchor
            # Both released contacts leave a 32-pixel white outline. The
            # cyan contact has moved by (20,20) since the first capture.
            def endpoint(left,top):
                return all(pixels[left+dx,top+dy] == (255,255,255)
                           for dx,dy in ((8,0),(0,8),(31,16),(16,31)))
            if endpoint(x+46,y+46) and endpoint(x+316,y+126):
                shot.save(output.with_name("released.png"))
                return
            time.sleep(.1)
            continue
        for y in range(230, min(340, shot.height - 143)):
            for x in range(200, min(275, shot.width - 333)):
                if (pixels[x,y] == (0,255,255) and pixels[x+42,y+42] == (0,255,255)
                        and pixels[x-1,y] != (0,255,255) and pixels[x,y-1] != (0,255,255)
                        and pixels[x+290,y+100] == (255,128,0)
                        and pixels[x+332,y+142] == (255,128,0)):
                    shot.save(output)
                    anchor = (x,y)
                    break
            if anchor:
                break
        time.sleep(.1)
    shot.save(output.with_name("unexpected-frame.png"))
    raise AssertionError("The host window did not show the expected contact and release markers.")


def run(package, client, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as log:
        work = Path(tmp)
        seed = work/"seed"
        seed.mkdir()
        shutil.copyfile(client, seed/"RAW.PMF")
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        build_image(work/"data.img", 4 << 20, seed)
        machine = (package/"machine.txt").read_text()
        events = ["touchdev 1 2"]
        for i in range(1, 46):
            t = i * 100_000_000
            events.extend((f"touch {t} 4294967295 0 260 300", f"touch {t+1} 0 0 550 400",
                           f"touch {t+20_000_000} 4294967295 1 280 320"))
            if i % 2:
                events.append(f"touch {t+70_000_000} 0 4 0 0")
            else:
                events.extend((f"touch {t+70_000_000} 4294967295 2 280 320",
                               f"touch {t+70_000_001} 0 2 550 400"))
        for fitted in (True, False):
            (work/"machine.txt").write_text(machine + "\n" + ("\n".join(events) if fitted else "") + "\n")
            with boot(package, work, keep/f"boot-{int(fitted)}.log", "1024x768") as c:
                def command(line):
                    reply = c.command(line).decode("ascii").replace("\r","")
                    print(reply, file=log, flush=True)
                    return reply

                if not fitted:
                    assert "No touchscreen is attached." in command("touch test")
                    continue
                assert "takes no arguments" in command("touch test extra")
                result = re.search(r"r1 = \$([0-9A-Fa-f]+)", command("boot RAW.PMF"))
                assert result
                code = int(result[1],16)
                if code > 255:
                    raise AssertionError(command(f"readback {code:x} 100"))
                assert code == 0, code
                c.socket.sendall(b"touch test\r")
                ready = bytearray()
                deadline = time.monotonic() + 10
                while b"Any key exits." not in ready:
                    ready.extend(c._read(4096, deadline))
                    assert b"pmf> " not in ready, ready
                if sys.platform == "win32":
                    windows_markers(c.host_pid, keep/"active.png")
                    time.sleep(2.3)
                    c.socket.sendall(b"x")
                # The other host exercises the command's 30-second deadline.
                # Both require actual up records in the returned summary.
                reply = c.prompt().decode("ascii")
                print(reply,file=log,flush=True)
                counts = re.search(r"capacity 2, peak 2, down (\d+), move (\d+), up (\d+)",reply)
                assert counts and all(int(n)>0 for n in counts.groups()) and "!!" not in reply, reply
                assert "AFTER-TOUCH" in command("echo AFTER-TOUCH")
                deadline = time.monotonic()+12
                while True:
                    w,h,rows = decode(c.command("p").decode("ascii"))
                    if (w,h)==(1024,768) and rows[114][72:(w-24)*3] == bytes((255,148,48))*(w-48):
                        break
                    assert time.monotonic()<deadline, "Anvil header did not return"
                (keep/"restored.png").write_bytes(png(w,h,rows))
    print("PASS raw touch records and ownership, visual test counters, restored header and detached refusal.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("package","client","keep"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    run(args.package.resolve(),args.client.resolve(),args.keep.resolve())
