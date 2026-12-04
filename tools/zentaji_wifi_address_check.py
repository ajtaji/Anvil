"""Read guest Wi-Fi address aliases through the ROM-booted Anvil prompt."""
import argparse
from pathlib import Path
import shutil
import socket
import tempfile
import time

from zentaji_screen_rotation_check import boot


MAC = "Zentaji Ethernet MAC 52:54:00:12:34:56"
DISCONNECTED = "Zentaji Ethernet is disconnected."
CLOSED = "Zentaji Ethernet is attached. Use dhcp to open it"
RADIO_ABSENT = "Host radios are unavailable."


def check_net_report(reply, server):
    assert f"TFTP server  {server}" in reply, reply
    assert "DNS server   " in reply and "network console" in reply.lower(), reply


def nic_enabled(command):
    address = "FFFF0000000F0010"
    reply = command(f"mmio {address}")
    values = [line.split(": ")[1] for line in reply.splitlines() if line.startswith(address + ": ")]
    assert len(values) == 1 and int(values[0], 16) in (0, 1), reply
    return int(values[0], 16)


def check(package, keep):
    keep.mkdir(parents=True, exist_ok=False)
    config = (package / "machine.txt").read_text().splitlines()
    assert "net" in config and "radios host" in config
    with (keep / "serial.txt").open("w") as log:
        for case in ("attached", "detached", "udp"):
            with tempfile.TemporaryDirectory() as temp:
                work = Path(temp)
                shutil.copyfile(package / "anvil.zex", work / "anvil.zex")
                shutil.copyfile(package / "data-seed.img", work / "data.img")
                # Exercise the stock radio configuration over the network
                # console and verify independence from the radio over UART.
                lines = list(config)
                if case == "udp":
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as selector:
                        selector.bind(("127.0.0.1", 0))
                        port = selector.getsockname()[1]
                    lines.append(f"forward udp {port} 5555 127.0.0.1")
                else:
                    lines.remove("radios host")
                if case == "detached":
                    lines.remove("net")
                (work / "machine.txt").write_text("\n".join(lines) + "\n")
                print(case, file=log)
                with boot(package, work, keep / f"{case}.log", "1024x768") as console:
                    def command(line):
                        result = console.command(line).decode("ascii").replace("\r", "")
                        print(result, file=log, flush=True)
                        return result

                    if case != "detached":
                        deadline = time.monotonic() + 45
                        lease = "IPv4 10.0.2.15  netmask 255.255.255.0  gateway 10.0.2.2"
                        while lease not in command("net"):
                            assert time.monotonic() < deadline, "No automatic guest DHCP lease"
                            time.sleep(.25)
                        command("net server 10.0.2.2")
                        assert "!!" not in command("settings save")
                        for line in ("net", "net show"):
                            report = command(line)
                            check_net_report(report, "10.0.2.2")
                            assert MAC in report and lease in report and "Device drops " in report, report
                        if case == "udp":
                            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
                                peer.connect(("127.0.0.1", port))
                                peer.settimeout(15)
                                for line in ("wifi ip", "wifi addr", "wifi result", "net", "net show"):
                                    peer.send(line.encode("ascii") + b"\r")
                                    data = bytearray()
                                    while not data.endswith(b"pmf> "):
                                        data.extend(peer.recv(65536))
                                        assert len(data) <= 16384
                                    reply = data.decode("ascii").replace("\r", "")
                                    print(reply, file=log, flush=True)
                                    if line == "wifi result":
                                        assert "no result for this radio" in reply, reply
                                    else:
                                        assert MAC in reply and lease in reply, reply
                                        if line in ("net", "net show"):
                                            check_net_report(reply, "10.0.2.2")
                            continue
                        for line in ("wifi ip", "wifi addr", "wifi status"):
                            reply = command(line)
                            assert MAC in reply and lease in reply, reply
                            assert (RADIO_ABSENT in reply) == (line == "wifi status"), reply
                        for line in ("wifi ip extra", "wifi addr 1"):
                            reply = command(line)
                            assert "without arguments" in reply and MAC not in reply, reply
                        assert "Use bt status" in command("bt addr")
                        command("net down")
                        assert nic_enabled(command) == 0
                        for line in ("net show", "net"):
                            report = command(line)
                            check_net_report(report, "10.0.2.2")
                            assert CLOSED in report and "NOTHING IS CARRYING TRAFFIC" in report, report
                            assert nic_enabled(command) == 0
                        assert "Its address is 10.0.2.15" in command("net up")
                        assert nic_enabled(command) == 1
                        command("net down")
                        for line in ("wifi addr", "wifi ip"):
                            reply = command(line)
                            assert CLOSED in reply and "IPv4 " not in reply, reply
                        # Write a different address into this isolated guest.
                        # A hardcoded reply or a cached lease cannot pass.
                        command("net netmask 255.255.255.0")
                        command("net gateway 10.0.2.2")
                        command("net address 10.0.2.37")
                        for line in ("net", "wifi ip", "wifi addr"):
                            reply = command(line)
                            assert MAC in reply and "IPv4 10.0.2.37 " in reply, reply
                            assert "IPv4 10.0.2.15 " not in reply, reply
                    else:
                        for line in ("net", "net show"):
                            report = command(line)
                            check_net_report(report, "not set")
                            assert DISCONNECTED in report and "NOTHING IS CARRYING TRAFFIC" in report, report
                            assert "could not be opened" not in report, report
                        for line in ("wifi addr", "wifi ip", "wifi status"):
                            reply = command(line)
                            assert DISCONNECTED in reply and MAC not in reply, reply
                            assert "IPv4 " not in reply, reply
                            assert (RADIO_ABSENT in reply) == (line == "wifi status"), reply
                    assert "\nADDRESS-DONE\n" in command("echo ADDRESS-DONE")
    print("PASS guest address aliases with DHCP, static IPv4, closed and disconnected Ethernet.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("keep", type=Path)
    args = parser.parse_args()
    check(args.package.resolve(), args.keep.resolve())
