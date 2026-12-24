#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""How fast a board's network carries datagrams, each way on its own.

The board runs RaspberryPi4/Examples/Diagnostics/netSpeed.pi4. This end sends at
several rates and asks what arrived, then lets the board send as fast as it can.

    python tools/net_speed.py ADDRESS [--count 3000] [--size 1248] [--bye]
"""
import argparse, socket, struct, time
MAGIC, HELLO, SEND, ASK, BYE, DATA, CLEAR = 0x4453564E, 1, 2, 3, 4, 5, 6
PORT, LANES = 55290, 4

class Board:
    def __init__(self, host):
        self.host = host; self.s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 << 20)
    def send(self, kind, a=0, b=0, lane=0, size=16):
        self.s.sendto(struct.pack('<4I', MAGIC, kind, a, b).ljust(size, b'\0'), (self.host, PORT + lane))
    def get(self, wait):
        self.s.settimeout(wait)
        try: d, at = self.s.recvfrom(2048)
        except (socket.timeout, ConnectionResetError): return None, None, 0
        if len(d) < 16 or struct.unpack_from('<I', d)[0] != MAGIC: return None, None, 0
        return struct.unpack_from('<I', d, 4)[0], d, at[1] - PORT
    def empty(self):
        while self.get(0.02)[0]: pass
    def hello(self):
        for lane in range(LANES):
            for _ in range(100 if lane == 0 else 20):              # the board may still be starting the program
                self.send(HELLO, lane, lane=lane); kind, d, _l = self.get(0.3)
                if kind == HELLO: break
            else: raise SystemExit('the board does not answer')
        self.empty()
    def trip(self, n=100):
        t = []
        for k in range(n):
            a = time.perf_counter(); self.send(HELLO, k + 100, lane=k % LANES)
            while True:
                kind, d, _l = self.get(0.3)
                if not kind: break
                if struct.unpack_from('<I', d, 8)[0] == k + 100: t.append((time.perf_counter() - a) * 1e3); break
        t.sort(); return t
    def ask(self):
        for _ in range(20):
            self.empty(); self.send(ASK); kind, d, _l = self.get(0.4)
            if kind == ASK: return struct.unpack_from('<16q', d, 16)
        raise SystemExit('the board gives no counts')

def main():
    p = argparse.ArgumentParser(); p.add_argument('host'); p.add_argument('--count', type=int, default=3000); p.add_argument('--size', type=int, default=1248)
    p.add_argument('--rates', default='1,2,3,4,6,8,12'); p.add_argument('--bye', action='store_true'); a = p.parse_args()
    b = Board(a.host); b.hello(); t = b.trip()
    if t: print(f'round trip: {t[0]:.2f} ms at best, {t[len(t)//2]:.2f} in the middle, {t[-1]:.2f} at worst; {100 - len(t)} of 100 lost')
    for each in (0, 1):
        print('to the board, ' + ('the service called before every datagram:' if each else 'every waiting datagram taken after one service call:'))
        for rate in [float(r) for r in a.rates.split(',')]:
            b.send(CLEAR, each); time.sleep(0.05); gap = a.size / (rate * 1e6); at = time.perf_counter()
            for k in range(a.count):
                while time.perf_counter() < at: pass
                b.send(DATA, k, a.count, k % LANES, a.size); at += gap
            time.sleep(0.4); c = b.ask(); span = max(c[3] - c[2], 1)
            print(f'  offered {rate:5.1f} MB/s: {c[1] / span:6.2f} MB/s arrived, {100 * (1 - c[0] / a.count):5.1f} % lost; a service call takes {c[5] / max(c[4], 1):6.1f} us, at most {c[6]}')
    b.send(CLEAR, 0); time.sleep(0.05); b.empty(); b.send(SEND, a.count, a.size); n = got = 0; first = last = 0
    while True:
        kind, d, _l = b.get(1.5)
        if not kind: break
        if kind == DATA: last = time.perf_counter(); first = first or last; n += 1; got += len(d)
    c = b.ask()
    print(f'from the board: {got / max(last - first, 1e-6) / 1e6:.2f} MB/s, {100 * (1 - n / a.count):.1f} % lost; {c[9] / max(c[8], 1):.0f} us and {c[10] / max(c[8], 1):.1f} service calls for each, a call takes {c[5] / max(c[4], 1):.1f} us')
    if a.bye: b.send(BYE)

main()
