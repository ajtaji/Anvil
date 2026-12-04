"""Launch listed PMFs by their full name through a ROM-booted Zentaji console."""
import argparse
from pathlib import Path
import shutil
import struct
import tempfile

from anvilfs_image import build_image, read_entries, SECTOR
from zentaji_screen_rotation_check import boot


def add_partition(disk, other):
    # AnvilFS extents are partition-relative. Relocate only the second MBR entry.
    with disk.open("r+b") as primary, other.open("rb") as secondary:
        start = primary.seek(0, 2) // SECTOR
        secondary.seek(446)
        entry = bytearray(secondary.read(16))
        old_start, sectors = struct.unpack_from("<II", entry, 8)
        secondary.seek(old_start * SECTOR)
        shutil.copyfileobj(secondary, primary)
        assert primary.tell() == (start + sectors) * SECTOR
        struct.pack_into("<I", entry, 8, start)
        primary.seek(462)
        primary.write(entry)


def check(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as td, (keep / "serial.txt").open("w") as log:
        work = Path(td)
        disk = work / "data.img"
        for src, dest in (("machine.txt", "machine.txt"), ("anvil.zex", "anvil.zex"), ("data-seed.img", "data.img")):
            shutil.copyfile(package / src, work / dest)

        def command(line):
            reply = console.command(line).decode("ascii").replace("\r", "")
            print(reply, file=log, flush=True)
            return reply

        def run(line, path, result):
            reply = command(line)
            assert f"\nRunning {path}\n" in reply, reply
            assert "returned, r1 = $" + f"{result:016X}" in reply, reply

        def refused(line, reason):
            reply = command(line)
            assert reason in reply and "\nRunning " not in reply and "returned, r1" not in reply, reply
            return reply

        with boot(package, work, keep / "stock.log", "1024x768") as console:
            command("programs")
            for name, value in (("Orbit", 17), ("Orbit Run", 42)):
                for source in ("forge new", "forge add Procedure.q Main()", f"forge add ProcedureReturn {value}",
                               "forge add EndProcedure", "forge compile TEMP.PMF"):
                    reply = command(source)
                assert "Forge wrote" in reply
                assert "Renamed TEMP.PMF" in command(f'rename TEMP.PMF "{name}.PMF"')
            # No intervening programs command to refresh a cached listing.
            run("oRbIt", "1:/Orbit.PMF", 17)
            run("Orbit Run", "1:/Orbit Run.PMF", 42)
            run('"Orbit Run"', "1:/Orbit Run.PMF", 42)
            refused("Orbit extra", "does not know")
            assert "Made the directory" in command("mkdir tools")
            assert "Renamed" in command('rename "Orbit Run.PMF" "tools/Orbit Run.PMF"')
            run("Orbit Run", "1:/tools/Orbit Run.PMF", 42)

        with disk.open("rb") as f:
            entries = read_entries(f)
            payloads = []
            for name in ("Orbit.PMF", "tools/Orbit Run.PMF"):
                kind, offset, length = entries[name]
                f.seek(offset)
                payloads.append(f.read(length))
                assert kind == 1 and payloads[-1][:8] == b"PMFBOOT\0"
        first, second = payloads
        assert first != second
        root = work / "first"
        folder = root / "deep name"
        folder.mkdir(parents=True)
        long_name = "x" * 63 + "Tail"
        (folder / f"{long_name}.pmf").write_bytes(second)
        (root / "Twin.PMF").write_bytes(first)
        (folder / "TWIN.pmf").write_bytes(second)
        # Two legal AnvilFS components produce a path longer than 255 bytes.
        wide_dir = "D" * 150
        wide_stem = "Name" * 28
        wide_path = f"1:/{wide_dir}/{wide_stem}.pmf"
        (root / wide_dir).mkdir()
        (root / wide_dir / f"{wide_stem}.pmf").write_bytes(second)
        (root / "echo.PMF").write_bytes(first)
        (root / "suffix.w.PMF").write_bytes(first)
        (root / "valid.PMF").write_bytes(second)
        (folder / "Valid.PMF").write_bytes(b"not a container")
        disk.unlink()
        build_image(disk, 4 << 20, root)
        with boot(package, work, keep / "single.log", "1024x768") as console:
            listing = command("programs")
            for path in ("1:/Twin.PMF", "1:/deep name/TWIN.pmf", f"1:/deep name/{long_name}.pmf"):
                assert path in listing, listing
            assert "1:/deep name/Valid.PMF" not in listing
            run(long_name, f"1:/deep name/{long_name}.pmf", 42)
            refused(long_name[:63], "does not know")
            assert wide_path in listing
            run(wide_stem, wide_path, 42)
            run("suffix.w", "1:/suffix.w.PMF", 17)
            run("VALID", "1:/valid.PMF", 42)
            reply = refused("tWiN", "Multiple programs match")
            for path in ("1:/Twin.PMF", "1:/deep name/TWIN.pmf"):
                assert f'boot "{path}"' in reply, reply
            assert "returned, r1 = $0000000000000011" in command('boot "1:/Twin.PMF"')
            assert "returned, r1 = $000000000000002A" in command('boot "1:/deep name/TWIN.pmf"')
            reply = command("echo BUILTIN")
            assert "\nBUILTIN\n" in reply and "\nRunning " not in reply
            assert "Removed" in command('rm "deep name/TWIN.pmf"')
            run("twin", "1:/Twin.PMF", 17)

        other = work / "second"
        library = other / "library"
        library.mkdir(parents=True)
        (other / "on second.PMF").write_bytes(second)
        (library / "nested.PMF").write_bytes(first)
        (other / "Twin.PMF").write_bytes(second)
        second_disk = work / "second.img"
        build_image(second_disk, 4 << 20, other)
        add_partition(disk, second_disk)
        with boot(package, work, keep / "dual.log", "1024x768") as console:
            listing = command("programs")
            assert listing.index("2:/on second.PMF") < listing.index("2:/library/nested.PMF") < listing.index("1:/Twin.PMF")
            assert "1:/deep name/" not in listing
            run("Nested", "2:/library/nested.PMF", 17)
            run("on second", "2:/on second.PMF", 42)
            refused("twin", "Multiple programs match")

        many = work / "many"
        many.mkdir()
        for i in range(35):
            (many / f"P{i:02}.PMF").write_bytes(first if i < 34 else second)
        # Cover more than one batch of immediate directories. A matching
        # name in the final batch must participate in duplicate detection.
        folders = [f"dir{i:02}-" + "x" * 95 for i in range(27)]
        for folder_name in folders:
            (many / folder_name).mkdir()
        (many / folders[0] / "shared.PMF").write_bytes(first)
        (many / folders[-1] / "SHARED.pmf").write_bytes(second)
        (many / folders[-1] / "late entry.PMF").write_bytes(second)
        disk.unlink()
        build_image(disk, 4 << 20, many)
        with boot(package, work, keep / "many.log", "1024x768") as console:
            listing = command("programs")
            assert "Program search incomplete" in listing and "1:/P34.PMF" not in listing
            run("P34", "1:/P34.PMF", 42)
            run("LATE ENTRY", f"1:/{folders[-1]}/late entry.PMF", 42)
            refused("shared", "Multiple programs match")
    print("PASS exact, current and ambiguous program names, single/dual partition search and bounded listing.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    check(args.package.resolve(), args.keep.resolve())
