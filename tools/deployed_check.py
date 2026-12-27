#!/usr/bin/env python3
"""deployed_check.py - no way into a deployed board may be added without this failing.

    python tools/deployed_check.py        exit 0 PASS, 1 FAIL. Reads the source; no compiler, no board.

A deployed board (Anvil/Core/deployed.pbi) runs its program and lets nobody in. Two things are held:

1. EVERY DOOR ASKS. Each procedure in DOORS consults AnvilDeployed(), and does so before the line that
   would let something in.

2. NOBODY MAKES A NEW DOOR UNSEEN. PRIMITIVES are the calls by which anything can listen on the network or
   take in a byte of the console. Each source file that makes one is in the table with how often it does. A
   new file, or one call more, fails here: look at it, close it when AnvilDeployed(), and then
   change the number. The number is the record that somebody has looked.

What it cannot see: a driver that reads a device's registers under a name of its own. It covers what is
built into the board that can be deployed, the Raspberry Pi 4, and fails when another board says it can.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PI4 = "RaspberryPi4/Board/"

# (file, procedure, what must come after the question)
DOORS = [
    ("Anvil/Core/netconsole.pbi", "NetConsoleStart", "NetUdpBind("),
    ("Anvil/Core/netconsole.pbi", "NetConsoleRearm", "NetUdpBind("),
    ("Anvil/Core/netconsole.pbi", "NetConsolePump", "NetUdpListen(k, #NETCON_PORT, 1)"),
    ("Anvil/Core/netconsole.pbi", "NetConsoleTakeUdp", "netcon_InPush("),
    ("Anvil/Core/netconsole.pbi", "NetConsolePollUdp", "HwLinkRecv("),
    ("Anvil/Core/netconsole.pbi", "NetConsoleOn", "ProcedureReturn gConOn"),
    ("Anvil/Core/dhcpd.pbi", "DhcpdStart", "NetUdpListen("),
    ("Anvil/Network/tcp.pbi", "TcpListen", "tcp_state = #TCP_LISTEN"),
    ("Anvil/Network/tcp.pbi", "tcp_InputCore", "TcpSendRstFor("),
    ("RaspberryPi4/Lib/uart.pi4", "UartReadReady", "#FR_RXFE"),
    ("RaspberryPi4/Lib/uart.pi4", "UartRead", "#UART_DR_OFF"),
    ("RaspberryPi4/Lib/uart.pi4", "UartReadWait", "#UART_DR_OFF"),
    ("Anvil/Core/rxbreak.pbi", "OutBreakByte", "UartReadReady("),
    ("Anvil/Core/command_loop.pbi", "AnvilCommandStep", "ReadLine("),
    (PI4 + "console_core.pi4", "monRound", "NetConsoleGetc("),
    (PI4 + "board.pi4", "Main", "BootWait("),
    (PI4 + "board.pi4", "Main", "AnvilCommandLoop("),
]

# call -> {file: how often}. The procedure's own definition is not a call.
PRIMITIVES = {
    r"NetUdpListen\(": {
        "Anvil/Core/dhcpd.pbi": 2, "Anvil/Core/net_ipv4_cmd.pbi": 1, "Anvil/Core/netconsole.pbi": 10,
        "Anvil/Core/ntp_service.pbi": 5, "Anvil/Core/payload_net.pbi": 2},
    r"NetUdpBind\(": {
        "Anvil/Core/net_ipv4_cmd.pbi": 1, "Anvil/Core/net_tftp_cmd.pbi": 1, "Anvil/Core/netconsole.pbi": 4},
    r"NetUdpClaim\(": {"Anvil/Core/udp_service.pbi": 1, "Anvil/Network/net.pbi": 1},
    r"TcpListen(?:Queued)?\(": {
        "Anvil/Core/net_tcp_cmd.pbi": 1, "Anvil/Core/netrecv.pbi": 1, "Anvil/Network/tcp.pbi": 1,
        "Anvil/Services/Http/transport_tcp.pbi": 1},
    r"NetServiceSet(?:Udp|Udp6|Datagram)Hook\(": {
        "Anvil/Core/payload_net.pbi": 1, "Anvil/Core/udp_service.pbi": 1},
    r"NetConsoleGetc\(": {PI4 + "board.pi4": 2, PI4 + "console_core.pi4": 2},
    r"UartRead(?:Wait)?\(": {
        "Anvil/Core/auto.pbi": 1, "Anvil/Core/parse.pbi": 1, "Anvil/Core/rxbreak.pbi": 2, PI4 + "power.pi4": 1},
    r"Uart10Read\(": {},
    r"Peek\w\(#UART(?:10)?_BASE \+ #UART_DR_OFF\)": {"RaspberryPi4/Lib/uart.pi4": 3},
    r"KeyboardChar\(": {PI4 + "board.pi4": 1, PI4 + "touch_visual_test.pi4": 1},
    r"(?<!\w)ReadLine\(": {"Anvil/Core/command_loop.pbi": 1, "Anvil/Core/memcmd.pbi": 1},
    r"InputEventsPop\(": {"Anvil/Core/input_ui.pbi": 1, "Anvil/Core/parse.pbi": 1, "Anvil/Core/rxbreak.pbi": 1},
}
CAN = {PI4 + "board.pi4"}              # who may say #ANVIL_DEPLOY = 1


def code(line):
    """The line without its comment and without what is inside strings."""
    out, quoted = "", False
    for c in line:
        if c == '"':
            quoted = not quoted
        elif c == ";" and not quoted:
            break
        elif not quoted:
            out += c
    return out


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", errors="replace") as f:
        return [code(l) for l in f.read().replace("\r\n", "\n").split("\n")]


def main():
    fails = []
    for path, name, inside in DOORS:
        lines, body, on = read(path), [], False
        for l in lines:
            if re.match(r"\s*Procedure(?:\.\w)?\s+%s\(" % re.escape(name), l):
                on, body = True, []
            elif on and re.match(r"\s*EndProcedure\b", l):
                break
            elif on:
                body.append(l)
        text = "\n".join(body)
        asks, door = text.find("AnvilDeployed("), text.find(inside)
        if not on or door < 0:
            fails.append("%s: %s no longer has '%s'. The door has moved: find it, and change DOORS." % (path, name, inside))
        elif asks < 0 or asks > door:
            fails.append("%s: %s lets something in ('%s') without asking AnvilDeployed() first." % (path, name, inside))

    files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "Anvil", "RaspberryPi4/Board", "RaspberryPi4/Lib",
                            "RaspberryPi4/Monitor", "RaspberryPi3/Board", "RockPi4C", "ArduinoQ/Board", "Zentaji/Board"],
                           cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
    files = sorted({f for f in files if re.search(r"\.(pbi|pi3|pi4|unoq|zentaji|rockpi4c)$", f)
                    and "/Tests/" not in f and os.path.exists(os.path.join(ROOT, f))})
    calls = 0
    seen = {p: {} for p in PRIMITIVES}
    for f in files:
        for l in read(f):
            m = re.match(r"\s*#ANVIL_DEPLOY\s*=\s*(\d+)", l)
            if m and m.group(1) != "0" and f not in CAN:
                fails.append("%s says it can be deployed. Its doors are not in this check: add them first." % f)
            if not f.startswith(("Anvil/", "RaspberryPi4/")) or re.match(r"\s*(Procedure|Declare)", l) and "ProcedureReturn" not in l:
                continue
            for p in PRIMITIVES:
                n = len(re.findall(p, l))
                if n:
                    seen[p][f] = seen[p].get(f, 0) + n
                    calls += n
    for p, want in PRIMITIVES.items():
        for f in sorted(set(want) | set(seen[p])):
            if want.get(f, 0) != seen[p].get(f, 0):
                fails.append("%s: %d calls of %s where %d are known. Does it let anybody into a deployed board? "
                             "See Anvil/Core/deployed.pbi, then change PRIMITIVES."
                             % (f, seen[p].get(f, 0), p.replace("\\", ""), want.get(f, 0)))
    for f in fails:
        print("FAIL " + f)
    print("deployed_check: %d doors, %d calls in %d files: %s" % (len(DOORS), calls, len(files), "FAIL" if fails else "PASS"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
