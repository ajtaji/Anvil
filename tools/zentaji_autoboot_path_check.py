"""Verify the program selected by a persistent Anvil storage path across cold boots."""
import argparse
from pathlib import Path
import shutil
import tempfile

from zentaji_autoboot_disarm_check import disk_settings
from zentaji_screen_rotation_check import boot


def check(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    folder = "boot jobs"
    prefix = f"{folder}/{'p' * 16}.pmf"
    target = prefix + "a" * 61 + ".pmf"
    assert len(prefix) == 30 and len(target) == 95
    with tempfile.TemporaryDirectory() as td, (keep / "serial.txt").open("w") as log:
        work = Path(td)
        for src, dst in (("machine.txt", "machine.txt"), ("anvil.zex", "anvil.zex"), ("data-seed.img", "data.img")):
            shutil.copyfile(package / src, work / dst)

        def command(line, expected):
            response = console.command(line).decode("ascii").replace("\r", "")
            print(response, file=log, flush=True)
            assert expected in response, (line, response)

        with boot(package, work, keep / "setup.log", "1024x768") as console:
            command(f'mkdir "{folder}"', "Made the directory")
            for name, value in ((prefix, 17), (target, 42)):
                for line in ("forge new", "forge add Procedure.q Main()", f"forge add ProcedureReturn {value}",
                             "forge add EndProcedure", "forge compile TEMP.PMF"):
                    command(line, "Forge wrote" if line.startswith("forge compile") else "pmf>")
                command(f'rename TEMP.PMF "{name}"', f"Renamed TEMP.PMF to {name}.")
            for key, value in (("data.path", folder), ("boot.delay", "1"), ("boot.maxfails", "5")):
                command(f"setenv {key} {value}", "pmf>")
            command("saveenv", "pmf>")
            command(f'a file "{prefix}"', f"Autoboot target saved: {prefix}")
            before = disk_settings(work)
            assert before["boot.file"] == prefix
            command(f'boot "{prefix}"', "returned, r1 = $0000000000000011")
            # The setting resolved here must survive changes to data.path.
            logical = "data:/" + target.split("/", 1)[1]
            command(f'autoboot file "{logical}"', f"Autoboot target saved: {target}")
            saved = disk_settings(work)
            assert saved == {**before, "boot.file": target, "boot.fails": "0"}
            for operand, reason in ((f'"{target}x"', "settings limit"), (f'"{logical}x"', "settings limit"),
                                    (f'"{prefix}" extra', "one storage path"), (f'"{prefix}', "one storage path"),
                                    ('""', "one storage path"), ('"boot jobs/missing.pmf"', "could not be opened")):
                command(f"a file {operand}", reason)
                assert disk_settings(work) == saved, operand
            command("setenv data.path somewhere-else", "pmf>")
            command("saveenv", "pmf>")

        with boot(package, work, keep / "selected.log", "1024x768") as console:
            command("last run", "The last payload returned with r1 = $000000000000002A")
            command("a status", target)
            assert disk_settings(work)["boot.file"] == target
            command(f'rm "{target}"', f"Removed {target}.")

        with boot(package, work, keep / "missing.log", "1024x768") as console:
            command("last run", "No payload entry is recorded.")
            assert disk_settings(work)["boot.file"] == target
            command(f'boot "{prefix}"', "returned, r1 = $0000000000000011")
            command("autoboot clear", "The boot target is cleared.")
            assert "boot.file" not in disk_settings(work)
    print("PASS quoted and resolved paths, 95-byte cold boot, 96-byte refusal and absent-target prefix collision.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    check(args.package.resolve(), args.keep.resolve())
