"""Check native connector discovery, power selection and keyboard aliases over a ROM boot."""
import argparse
from pathlib import Path
import re
import shutil
import socket
import tempfile
import time

from zentaji_keyboard_check import capture_when, console_restored, keyboard_visible
from zentaji_screen_rotation_check import boot


def run(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    modes = [(960, 720, 59940), (1152, 864, 75025), (1280, 800, 60000)]
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as log:
        work = Path(tmp)
        for original, dest in (("anvil.zex", "anvil.zex"), ("data-seed.img", "data.img")):
            shutil.copyfile(package/original, work/dest)
        lines = (package/"machine.txt").read_text().splitlines()
        start = lines.index("display 1024 768 60000")
        lines[start:start+1] = [f"display {w} {h} {r}" for w,h,r in modes]
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as selector:
            selector.bind(("127.0.0.1", 0))
            port = selector.getsockname()[1]
        lines += ["touchdev 1 2", f"forward udp {port} 5555 127.0.0.1"]
        (work/"machine.txt").write_text("\n".join(lines)+"\n")

        with boot(package, work, keep/"display.log", "1024x768") as console:
            def command(line):
                reply = console.command(line).decode("ascii").replace("\r", "")
                print(reply, file=log, flush=True)
                return reply

            def verify_modes(reply, power):
                assert "no physical EDID" in reply and "Advertised ROM modes: 3" in reply, reply
                rows = re.findall(r"  mode=(\d+) pixels=(\d+)x(\d+) refresh_mHz=(\d+) format_mask=(\d+)", reply)
                assert [tuple(map(int, row)) for row in rows] == [(i,*mode,7) for i,mode in enumerate(modes)], rows
                assert re.search(r"Current output:\nmode=\d+ pixels=1024x768 refresh_mHz=\d+ format=\d+ stride=\d+ enabled="+str(power),reply), reply

            # The first UART prompt can precede the first GPU presentation.
            deadline = time.monotonic()+20
            while "enabled=1" not in command("display power"):
                if time.monotonic() >= deadline:
                    raise AssertionError("first console frame never enabled scanout")
                time.sleep(.1)
            verify_modes(command("screen edid"), 1)
            assert "Touch keyboard: up." in command("screen KEYS up")
            capture_when(console, keep/"keyboard.png", keyboard_visible)
            assert "Touch keyboard: up." in command("screen kb status")
            assert "Touch keyboard: down." in command("screen kb down")
            capture_when(console, keep/"console.png", console_restored)
            assert "Screen off." in command("screen $00")
            for invalid in ("screen edid 1", "screen edid 0 trailing", "screen edid unknown"):
                assert "Use screen edid [0]" in command(invalid)
            for invalid in ("screen on hdmi", "screen on dsi", "screen on 1", "screen on host extra", "screen 21x"):
                assert "!!" in command(invalid)
            for renderer in ("v3d", "cpu", "dma", "text"):
                assert "unavailable on Zentaji" in command("screen "+renderer)
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                udp.connect(("127.0.0.1", port))
                udp.settimeout(15)
                udp.send(b"screen edid 0\r")
                data = bytearray()
                while not data.endswith(b"pmf> "):
                    data.extend(udp.recv(65535))
                    assert len(data)<65536
                reply = data.decode("ascii").replace("\r", "")
                print("UDP", reply, file=log, flush=True)
                verify_modes(reply, 0)
                verify_modes(console.prompt().decode("ascii").replace("\r", ""), 0)
            assert "enabled=0" in command("display power")
            for selector in ("window", "host", "0"):
                assert "Screen on." in command("screen on "+selector)
                assert "enabled=1" in command("display power")
                assert "Screen off." in command("screen 00")
            assert "Screen on." in command("screen 17")
            assert "Screen off." in command("s 0x0")
            assert "Screen on." in command("s $11")
            verify_modes(command("screen edid 0"), 1)
            capture_when(console, keep/"restored.png", console_restored)
    print("PASS display mode discovery over UART and UDP, blanked query, power selection and visible keyboard aliases.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
