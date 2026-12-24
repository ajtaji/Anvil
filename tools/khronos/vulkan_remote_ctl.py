#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Talks to vulkanRemote.pi4 without Vulkan: is it there, over to the cable, or back to the monitor.

  python vulkan_remote_ctl.py ADDRESS hello | wire ADDRESS_ON_THE_CABLE | bye
"""
import ipaddress
import os
import socket
import struct
import sys

MAGIC, HELLO, BYE, WIRE = 0x524B5641, 3, 4, 5


def main():
    host, what = sys.argv[1], sys.argv[2]; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(0.5); session = struct.unpack('<I', os.urandom(4))[0]
    send = lambda kind, index=0: s.sendto(struct.pack('<8I', MAGIC, kind, session, 0, index, 0, 0, 0), (host, 55190))
    for _ in range(int(sys.argv[3]) if what == 'hello' and len(sys.argv) > 3 else 20):
        send(HELLO, 6)
        try: raw = s.recv(2048)
        except (TimeoutError, ConnectionError): continue
        if len(raw) >= 80 and struct.unpack_from('<3I', raw) == (MAGIC, HELLO, session): break
    else: print('no answer'); return 1
    resolver, room, size, heap, wired, _ = struct.unpack_from('<6Q', raw, 32); print('there, %s; heap at %#x' % ('on the cable' if wired else 'over the monitor', heap))
    if what == 'wire': send(WIRE, int(ipaddress.IPv4Address(sys.argv[3])))
    if what == 'bye':
        for _ in range(3): send(BYE)
    return 0


if __name__ == '__main__': sys.exit(main())
