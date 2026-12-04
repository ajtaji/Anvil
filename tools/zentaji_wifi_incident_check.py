
"""Check the Anvil flight recorder through the Zentaji console and independent disk reads."""
import argparse
from contextlib import nullcontext
from pathlib import Path
import shutil
import socket
import sys
import tempfile
import time

from anvilfs_image import build_image, read_entries
from zentaji_linux_wifi_check import private_network
from zentaji_screen_rotation_check import boot


def disk_log(work):
    with (work/"data.img").open("rb") as disk:
        info = read_entries(disk).get("WIFILOG.TXT")
        if info is None:
            return b""
        kind, offset, length = info
        assert kind == 1 and length <= 49152
        disk.seek(offset)
        return disk.read(length)


def run(package, keep, legacy):
    linux = sys.platform.startswith("linux")
    keep.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as tmp, (keep/"serial.txt").open("w") as log:
        work = Path(tmp)
        shutil.copyfile(package/"anvil.zex",work/"anvil.zex")
        shutil.copyfile(package/"data-seed.img",work/"data.img")
        config = (package/"machine.txt").read_text().splitlines()
        assert "radios host" in config
        fixture = private_network(work,keep) if linux else nullcontext()
        with fixture:
            for case in ("denied","managed","absent","legacy","readonly","bounded"):
                readonly = case == "readonly"
                if case == "bounded":
                    src = work/"seed"
                    src.mkdir()
                    original = b"old-record\r\n"*4800 + b"retained-old-tail\r\n"
                    (src/"WIFILOG.TXT").write_bytes(original)
                    build_image(work/"bounded.img",64 << 20,src)
                    shutil.copyfile(work/"bounded.img",work/"data.img")
                lines = list(config)
                if case in ("managed","readonly","bounded"):
                    lines[lines.index("radios host")] = "radios manage"
                elif case == "absent":
                    lines.remove("radios host")
                if readonly:
                    lines[lines.index("disk 0 0 data.img")] = "disk 0 1 data.img"
                if case == "absent":
                    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as selector:
                        selector.bind(("127.0.0.1",0))
                        port=selector.getsockname()[1]
                    lines.append(f"forward udp {port} 5555 127.0.0.1")
                (work/"machine.txt").write_text("\n".join(lines)+"\n")
                print(case,file=log,flush=True)
                with boot(legacy if case=="legacy" else package,work,keep/f"{case}.log","1024x768") as con:
                    def command(line):
                        reply=con.command(line).decode("ascii").replace("\r","")
                        print(reply,file=log,flush=True)
                        return reply

                    def finished(line):
                        reply=command(line)
                        until=time.monotonic()+35
                        while "operation pending." in reply:
                            assert time.monotonic()<until
                            time.sleep(.12)
                            reply=command("wifi result")
                        return reply

                    def history(alias, entries, saved):
                        reply=command("wifi "+alias)
                        assert reply.count("===== Wi-Fi incident ")==entries,reply[-500:]
                        assert f"{saved} incidents, {saved} saved." in reply,reply[-500:]
                        return reply

                    if case=="denied":
                        assert "no WIFILOG.TXT" in command("wifi log")
                        assert "Radio control requires radios manage" in finished("wifi join history-no-such-profile")
                        assert "no WIFILOG.TXT" in command("wifi incidents")
                    elif case=="managed":
                        profile = "history-no-such-profile"
                        if linux:
                            hold=work/"hold-profile-list"
                            hold.touch()
                            try:
                                assert "operation pending." in command("wifi join "+profile)
                            finally:
                                hold.unlink()
                            # The prompt must write the outcome without a wifi result or history command.
                            end=time.monotonic()+12
                            while True:
                                try:
                                    written=disk_log(work)
                                except ValueError:
                                    written=b""  # The host reader may see an in-progress filesystem journal.
                                if b"Host Wi-Fi association request failed." in written:
                                    break
                                assert time.monotonic()<end,"idle prompt did not save the incident"
                                time.sleep(.1)
                        else:
                            assert "Wi-Fi request failed" in finished("wifi join "+profile)
                        first=history("incidents",1,1)
                        assert "Host Wi-Fi association request failed." in first and "host Wi-Fi request" in first
                        assert profile not in first
                        host_reason = "Saved Wi-Fi profile was not found" if linux else "Wi-Fi request failed"
                        assert host_reason in first
                        assert host_reason in finished("wifi result")
                        assert history("log",1,1).splitlines()[1:]==first.splitlines()[1:]
                        if linux:
                            assert "Wi-Fi joined profile" in finished("wifi join Saved Desk")
                            assert "succeeded after a failed join" in history("log",2,2)
                            state=work/"device-state"
                            state.write_text("50")
                            assert "state: 50" in finished("wifi status")
                            history("log",2,2)
                            state.write_text("30")
                            assert "state: 30" in finished("wifi status")
                            assert "Host Wi-Fi link disconnected." in history("incidents",3,3)
                            finished("wifi status")
                            history("incidents",3,3)
                            state.unlink()
                            assert "Wi-Fi link: connected" in finished("wifi status")
                            assert "Host Wi-Fi association restored." in history("log",4,4)
                            assert "slot 1 is now" in command("wifi ssid 1 Mismatch")
                            phrase="synthetic'\\\\ phrase"
                            assert "characters long" in command("wifi phrase 1 "+phrase)
                            assert "did not match" in finished("wifi rejoin")
                            report=history("incidents",5,5)
                            assert phrase not in report and "Mismatch" not in report
                        expected=5 if linux else 1
                        assert "Anvil" in command("r")
                        history("log",expected,0)
                    elif case in ("absent","legacy"):
                        history("incidents",expected,0)
                        if case=="absent":
                            deadline=time.monotonic()+30
                            while "IPv4 10.0.2.15 " not in command("net"):
                                assert time.monotonic()<deadline
                                time.sleep(.2)
                            with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as udp:
                                udp.connect(("127.0.0.1",port))
                                udp.settimeout(15)
                                udp.send(b"wifi log\r")
                                received=bytearray()
                                while not received.endswith(b"pmf> "):
                                    received.extend(udp.recv(65536))
                                    assert len(received)<65536
                            assert received.count(b"===== Wi-Fi incident ")==expected
                            assert b"Recorded this boot: 0 incidents, 0 saved." in received
                            assert con.prompt().count(b"===== Wi-Fi incident ")==expected
                            print("UDP",received.decode("ascii"),file=log,flush=True)
                    elif case=="readonly":
                        finished("wifi join history-no-such-profile")
                        reply=command("wifi incidents")
                        assert "Last incident save error:" in reply and "1 incidents, 0 saved." in reply,reply[-300:]
                    else:
                        finished("wifi join history-no-such-profile")
                if case=="denied":
                    assert disk_log(work)==b""
                elif case=="managed":
                    stored=disk_log(work)
                    assert stored.count(b"===== Wi-Fi incident ")==expected
                    if linux:
                        assert phrase.encode() not in stored and b"Mismatch" not in stored
                    (keep/"WIFILOG.TXT").write_bytes(stored)
                elif case in ("absent","legacy","readonly"):
                    assert disk_log(work)==stored
                else:
                    data=disk_log(work)
                    assert len(data)==49152 and data.count(b"===== Wi-Fi incident ")==1
                    prefix,tail=data.split(b"===== Wi-Fi incident ")
                    assert original.endswith(prefix) and prefix.endswith(b"retained-old-tail\r\n")
                    assert b"Host Wi-Fi association request failed." in tail
    print("PASS Wi-Fi incidents, persisted disk contents, bounded history, read-only storage, reset and compatibility.")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    for arg in ("package","keep","legacy"):
        parser.add_argument(arg,type=Path)
    opts=parser.parse_args()
    run(opts.package.resolve(),opts.keep.resolve(),opts.legacy.resolve())
