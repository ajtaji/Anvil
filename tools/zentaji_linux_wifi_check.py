"""Drive Anvil's Linux Wi-Fi commands on an isolated D-Bus service."""
import argparse
from contextlib import contextmanager
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

from zentaji_screen_rotation_check import boot


@contextmanager
def private_network(work, keep, fixture_name="zentaji_nm_fixture.py"):
    bus = subprocess.Popen(["dbus-daemon","--session","--nofork","--nopidfile","--print-address=1",
                            "--address=unix:path="+str(work/"test-bus")], stdout=subprocess.PIPE,text=True)
    try:
        addr=bus.stdout.readline().strip()
        assert addr.startswith("unix:path="+str(work/"test-bus")+",")
        fixture=Path(__file__).with_name(fixture_name)
        with (keep/"service.log").open("w") as errors:
            service=subprocess.Popen([sys.executable,"-I","-u",fixture,addr,keep/"actions.txt"],
                                     cwd=work,stdout=subprocess.PIPE,stderr=errors,text=True)
            try:
                assert service.stdout.readline().strip()=="READY", keep/"service.log"
                previous=os.environ.get("DBUS_SYSTEM_BUS_ADDRESS")
                os.environ["DBUS_SYSTEM_BUS_ADDRESS"]=addr
                try:
                    yield bus
                finally:
                    if previous is None:
                        del os.environ["DBUS_SYSTEM_BUS_ADDRESS"]
                    else:
                        os.environ["DBUS_SYSTEM_BUS_ADDRESS"]=previous
            finally:
                service.terminate()
                service.wait(timeout=10)
    finally:
        bus.terminate()
        bus.wait(timeout=10)


def run(package,keep):
    keep.mkdir(parents=True,exist_ok=False)
    with tempfile.TemporaryDirectory() as td, (keep/"serial.txt").open("w") as log:
        work=Path(td)
        for original,dest in (("data-seed.img","data.img"),("anvil.zex","anvil.zex")):
            shutil.copyfile(package/original,work/dest)
        with private_network(work,keep) as bus:
            for managed in (False,True):
                profile="machine-radios.txt" if managed else "machine.txt"
                shutil.copyfile(package/profile,work/"machine.txt")
                with boot(package,work,keep/(profile+".log"),"1024x768") as console:
                    def command(line):
                        reply=console.command(line).decode("ascii")
                        deadline=time.monotonic()+30
                        while "operation pending." in reply:
                            assert time.monotonic()<deadline, reply
                            time.sleep(.2)
                            reply=console.command("wifi result").decode("ascii")
                        if not line.startswith("wifi phrase ") and not line.startswith("wifi password "):
                            log.write(reply+"\n")
                            log.flush()
                        return reply

                    assert "Wi-Fi adapter: wlan-test" in command("wifi status")
                    assert "Desk'One  signal=73%" in command("wifi scan")
                    profiles=command("wifi profiles")
                    assert "Saved Desk" in profiles and "wired-hidden" not in profiles
                    if not managed:
                        assert "requires radios manage" in command("wifi join Saved Desk")
                        assert "slot 1 is now" in command("wifi ssid 1 First")
                        assert "characters long" in command("wifi phrase 1 synthetic'\\\\ phrase")
                        assert "requires radios manage" in command("wifi join")
                        assert "!!" not in command("settings save")
                        continue
                    assert "was not found" in command("wifi join missing-host-profile")
                    assert "Wi-Fi joined profile: Saved Desk" in command("wifi join Saved Desk")
                    assert "Current SSID: Desk'One" in command("wifi status")
                    assert "slot 2 is now" in command("wifi ssid 2 Desk'One")
                    assert "characters long" in command("wifi phrase 2 synthetic'\\\\ phrase")
                    assert "Wi-Fi joined guest slot 2: Desk'One" in command("wifi rejoin")
                    assert "forgotten" in command("wifi forget 1")
                    assert "forgotten" in command("wifi forget 2")
                    assert "network name is now" in command("wifi network OpenFixture")
                    assert "Wi-Fi joined guest slot 5: OpenFixture" in command("wifi reconnect")
                    assert "Current SSID: OpenFixture" in command("wifi status")
                    assert "slot 1 is now" in command("wifi ssid 1 Mismatch")
                    assert "characters long" in command("wifi phrase 1 synthetic'\\\\ phrase")
                    # Remove the legacy fallback so a wrong SSID cannot hide behind its success.
                    assert "older single pair has been forgotten" in command("wifi forget 5")
                    bad=command("wifi connect")
                    assert "did not match" in bad and "Wi-Fi joined" not in bad,bad
                    assert "slot 1 is now" in command("wifi ssid 1 Desk?")
                    assert "No compatible visible network" in command("wifi join")
                    assert "Linux BlueZ is unavailable" in command("bt status")
                    (keep/"hold-scan").touch()
                    assert b"operation pending." in console.command("wifi scan")
                    deadline=time.monotonic()+5
                    while "scan waiting" not in (keep/"actions.txt").read_text().splitlines():
                        assert time.monotonic()<deadline, "Guest scan did not reach the service."
                        time.sleep(.05)
                    bus.terminate()
                    bus.wait(timeout=5)
                    assert "failed" in command("wifi result")
                    assert "Linux system D-Bus is unavailable" in command("wifi status")
                    assert "RADIO-AFTER-DISCONNECT" in command("echo RADIO-AFTER-DISCONNECT").splitlines()
            actions=(keep/"actions.txt").read_text().splitlines()
            assert [s for s in actions if s!="scan finished"]==["named","guest 1","guest 2","guest 3","guest 5","release guest","scan waiting"],actions
            assert actions.count("scan finished")==6,actions
            assert "synthetic" not in (keep/"serial.txt").read_text()
    print("PASS Linux Wi-Fi discovery, profile and slot association, mismatch refusal and guest survival after D-Bus disconnect.")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package",type=Path)
    parser.add_argument("keep",type=Path)
    args=parser.parse_args()
    run(args.package.resolve(),args.keep.resolve())
