#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""How fast a board's TCP carries data, each way and both at once, with every byte compared.

The board runs RaspberryPi4/Examples/Diagnostics/tcpSpeed.pi4. This end tells it by a datagram where it is, takes its
connection, and moves the data.

    python tools/tcp_speed.py ADDRESS [--mb 16] [--times 3]
"""
import argparse
import socket
import struct
import threading
import time

MAGIC, UDP, PIECE = 0x50535354, 55295, 65536
PATTERN = bytes(((k & 0xFFFF) * 7 + ((k & 0xFFFF) >> 8) * 13) & 255 for k in range(PIECE)) * 4


class Board:
    def __init__(self, host):
        s = socket.socket(); s.bind(('', 0)); s.listen(1); s.settimeout(1); u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); self.c = None
        for _ in range(60):                                         # the board may still be starting the program
            u.sendto(struct.pack('<2I', MAGIC, s.getsockname()[1]), (host, UDP))
            try: self.c, _at = s.accept(); break
            except socket.timeout: pass
        if not self.c: raise SystemExit('the board does not connect')
        self.c.settimeout(30); self.c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); s.close()

    def move(self, out, back):
        """out bytes to the board, back bytes from it; the seconds of each, and what the board says."""
        c = self.c; end = {}; c.sendall(struct.pack('<4I', MAGIC, 1, back, out)); begun = time.perf_counter(); bad = 0

        def send():
            at = 0
            while at < out: n = min(3 * PIECE, out - at); c.sendall(PATTERN[at % PIECE:at % PIECE + n]); at += n
        t = threading.Thread(target=send); t.start(); got = 0; first = None; buf = bytearray(PIECE)
        while got < back:
            n = c.recv_into(buf, min(PIECE, back - got)); assert n, 'the board closed the connection'
            first = first or time.perf_counter(); bad += buf[:n] != PATTERN[got % PIECE:got % PIECE + n]; got += n
        end = time.perf_counter(); t.join(); answer = b''
        while len(answer) < 24: piece = c.recv(24 - len(answer)); assert piece, 'the board closed the connection'; answer += piece
        magic, came, wrong, us, whole, calls = struct.unpack('<6I', answer); assert magic == MAGIC and came == out and not wrong and not bad, 'wrong bytes: %d pieces here, %d there, %d of %d came' % (bad, wrong, came, out)
        return us / 1e6, end - begun, whole / 1e6, calls

    def bye(self): self.c.sendall(struct.pack('<4I', MAGIC, 0, 0, 0)); self.c.close()


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); p.add_argument('host'); p.add_argument('--mb', type=float, default=16); p.add_argument('--times', type=int, default=3); a = p.parse_args()
    b = Board(a.host); n = int(a.mb * 1e6)
    for k in range(a.times):
        t, _, _, calls = b.move(n, 0); print('to the board      %6.2f MB/s   (%d calls of the service)' % (n / t / 1e6, calls))
        _, t, _, calls = b.move(0, n); print('from the board    %6.2f MB/s   (%d calls)' % (n / t / 1e6, calls))
        t, u, _, _ = b.move(n, n); print('both at once      %6.2f MB/s to it, %.2f from it' % (n / t / 1e6, n / u / 1e6))
    for n, m in ((1, 1), (1459, 0), (0, 1461), (65537, 262145), (300001, 7)): b.move(n, m)
    b.bye(); print('every byte right')


if __name__ == '__main__': main()
