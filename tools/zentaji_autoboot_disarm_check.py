"""Verify address-form autoboot disarm in a ROM-booted Zentaji tester package."""
import argparse
from pathlib import Path
import shutil
import tempfile

from anvilfs_image import read_entries
from zentaji_screen_rotation_check import boot


def disk_settings(work):
    with (work / "data.img").open("rb") as disk:
        kind, offset, size = read_entries(disk)["SETTINGS.TXT"]
        assert kind == 1 and 0 < size < 65536
        disk.seek(offset)
        lines = disk.read(size).decode("utf-8").splitlines()
    values = {}
    for line in lines:
        if line.strip() and not line.lstrip().startswith(("#", ";")):
            key, value = line.split("=", 1)
            values[key.strip()] = value.strip()
    return values


def check(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep / "serial.txt").open("w") as log:
        work = Path(tmp)
        for src, dst in (("machine.txt", "machine.txt"), ("anvil.zex", "anvil.zex"), ("data-seed.img", "data.img")):
            shutil.copyfile(package / src, work / dst)

        def command(line):
            reply = console.command(line).decode("ascii").replace("\r", "")
            print(reply, file=log, flush=True)
            return reply

        with boot(package, work, keep / "armed.log", "1024x768") as console:
            for line in ("forge new", "forge add Procedure.q Main()", "forge add ProcedureReturn 42",
                         "forge add EndProcedure", "forge compile START.PMF"):
                reply = command(line)
                assert "!!" not in reply, reply
            assert "Forge wrote " in reply
            preserved = {"boot.delay": "1", "boot.maxfails": "5", "check.marker": "preserved"}
            for key, value in preserved.items():
                assert "!!" not in command(f"setenv {key} {value}")
            assert "!!" not in command("saveenv")
            for disarm in ("autoboot 0", "a $00", "autoboot 0X0000000000000000",
                           "boot clear", "autoboot clear", "a 0"):
                assert "target saved: START.PMF" in command("autoboot file START.PMF")
                assert "!!" not in command("setenv boot.fails 2")
                assert "!!" not in command("saveenv")
                original = disk_settings(work)
                assert original["boot.file"] == "START.PMF" and original["boot.fails"] == "2"
                assert preserved.items() <= original.items()
                if disarm == "autoboot 0":
                    for bad in ("0 trailing", "0junk", "0x", "$", "00000000000000000", "01"):
                        assert "Use autoboot file" in command(f"a {bad}")
                        assert disk_settings(work) == original, bad
                assert "The boot target is cleared." in command(disarm)
                expected = {key: value for key, value in original.items() if key != "boot.file"}
                assert disk_settings(work) == expected
            assert "There was no boot target set" in command("a 0")
            assert "target saved: START.PMF" in command("autoboot file START.PMF")

        with boot(package, work, keep / "autostart.log", "1024x768") as console:
            assert "The last payload returned with r1 = $000000000000002A" in command("last run")
            original = disk_settings(work)
            assert original.pop("boot.file") == "START.PMF"
            assert "The boot target is cleared." in command("a 0")
            assert disk_settings(work) == original

        with boot(package, work, keep / "cold.log", "1024x768") as console:
            assert "boot.file      (not set)" in command("a status")
            assert "No payload entry is recorded." in command("last run")
            assert disk_settings(work) == original
            # The file still exists and can be selected explicitly.
            assert "The payload returned, r1 = $000000000000002A" in command("boot START.PMF")
    print("PASS address-form disarm, invalid input, persisted guard settings and cold boot.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    check(args.package.resolve(), args.keep.resolve())
