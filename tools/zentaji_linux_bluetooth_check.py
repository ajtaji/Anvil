"""Exercise BlueZ through the live runner and the shipping Anvil UART console."""
import argparse
from pathlib import Path
import shutil
import tempfile
import time

from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


def run(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as temporary, (keep/"serial.txt").open("w") as serial:
        work = Path(temporary)
        shutil.copyfile(package/"data-seed.img", work/"data.img")
        shutil.copyfile(package/"anvil.zex", work/"anvil.zex")
        with private_network(work, keep, "zentaji_bluez_fixture.py"):
            for profile in ("machine.txt", "machine-radios.txt"):
                shutil.copyfile(package/profile, work/"machine.txt")
                with boot(package, work, keep/(profile+".log"), "1024x768") as console:
                    def command(line):
                        deadline = time.monotonic() + 30
                        reply = console.command(line).decode("ascii")
                        while "operation pending." in reply:
                            assert time.monotonic() < deadline, reply
                            time.sleep(.15)
                            reply = console.command("bt result").decode("ascii")
                        print(line, reply, file=serial, flush=True)
                        return reply

                    if profile == "machine.txt":
                        assert "Bluetooth radio: Test radio" in command("bt status")
                        known = command("bt devices")
                        assert "Bonded keyboard [paired]" in known and "Inquiry speaker" not in known
                        assert "requires radios manage" in command("bt pair 02:00:00:00:00:01")
                        inquiry = command("bt scan")
                        assert "Inquiry speaker" in inquiry and "Duplicate A" not in inquiry
                        continue
                    assert "already paired" in command("bt pair 02:00:00:00:00:01")
                    assert "ambiguous" in command("bt pair 02:00:00:00:00:04")
                    assert "not found" in command("bt pair 02:00:00:00:00:FF")
                    assert "pairing confirmed" in command("bt pair 02:00:00:00:00:02")
                    assert "New mouse [paired]" in command("bt devices")
                    assert "did not confirm" in command("bt pair 02:00:00:00:00:03")
            assert (keep/"actions.txt").read_text().splitlines() == [
                "classic filter", "start", "stop", "pair New mouse", "pair Unconfirmed"]
    print("PASS guest Bluetooth inquiry, cached devices, management permissions and pairing readback.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    run(args.package.resolve(), args.keep.resolve())
