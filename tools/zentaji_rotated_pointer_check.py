from pathlib import Path
import argparse
import re
import shutil
import tempfile

from anvilfs_image import build_image
from zentaji_screen_rotation_check import boot


def run(package, pmf, keep):
    keep.mkdir(parents=True, exist_ok=False)
    # A noncentral sample distinguishes all four orientations. The NUI client
    # returns public width, height and event coordinates in four 16-bit words.
    with tempfile.TemporaryDirectory() as td, (keep/"serial.txt").open("w") as log:
        work = Path(td)
        seed = work/"seed"
        seed.mkdir()
        shutil.copyfile(pmf, seed/"POINTER.PMF")
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        build_image(work/"data.img", 2 << 20, seed)
        config = (package/"machine.txt").read_text()
        samples = (f"mouse ${tick:X} 311 197 0 1\n" for tick in range(1, 1_250_000_000, 5_000_000))
        (work/"machine.txt").write_text(config.rstrip()+"\n"+"".join(samples))
        expected = {0:(1024,768,311,197), 90:(768,1024,197,712),
                    180:(1024,768,712,570), 270:(768,1024,570,311)}
        with boot(package, work, keep/"boot.log", "1024x768") as console:
            for deg, wanted in expected.items():
                reply = console.command(f"screen rotate {deg}").decode("ascii")
                log.write(reply+"\n")
                assert f"Screen rotation {deg} " in reply, reply
                reply = console.command("boot POINTER.PMF").decode("ascii")
                log.write(reply+"\n")
                log.flush()
                word = re.search(r"r1 = \$([0-9A-F]{16})", reply)
                assert word, reply
                value = int(word[1], 16)
                fields = tuple((value >> shift) & 65535 for shift in (48,32,16,0))
                assert fields == wanted, (deg,fields,wanted,reply)
                print(f"rotation {deg}, native input returned {fields}",flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Read rotated pointer positions through Anvil's application ABI.")
    parser.add_argument("package",type=Path)
    parser.add_argument("pmf",type=Path)
    parser.add_argument("keep",type=Path)
    args = parser.parse_args()
    run(args.package.resolve(),args.pmf.resolve(),args.keep.resolve())
