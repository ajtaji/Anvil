#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Judge the report of tcpLoopProof.pi4: every run finished with every byte right, and the runs that measure are fast enough."""
import argparse
from pathlib import Path
import struct

RUNS = 214
WRONG = {1: 'the listener does not listen', 2: 'no connection', 20: 'the edge of a window moved back', 21: 'data beyond the edge the other end was told', 22: 'a frame of a wrong length', 30: 'a wrong byte came to the end that connects',
         31: 'a wrong byte came to the end that listens', 32: 'TcpSend took less than TcpSendSpace said', 40: 'a connection ended by itself', 41: 'ten minutes and not done', 42: 'the ends do not close', 50: 'no socket for a visit after sixteen', 51: 'a visit gets no connection', 52: 'a visit gets no answer', 99: 'no page tables'}
# What each measured run is, the bytes a second its wire carries, and the least of it that TCP has to use.
FIXED = [('the radio on a good day, out', 10e6, .85), ('and in', 10e6, .85), ('5 ms each way', 10e6, .7), ('a gigabit cable, 128 KB to send', 100e6, .5), ('1 of 1,000 lost', 10e6, .75), ('1 of 100 lost', 10e6, .25), ('the same, no selective ACKs', 10e6, .2),
         ('no scaled windows', 10e6, .85), ('3 of 100 overtaken', 10e6, .4), ('a queue of 13 frames', 10e6, .6), ('5 of 100 doubled', 10e6, .75), ('slow, far and bad, both ways', 2e6, .2), ('a reader that sleeps', 10e6, 0), ('1 of 10 lost, both ways', 10e6, 0)]


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('report', type=Path); data = ap.parse_args().report.read_bytes()
    head = struct.unpack_from('<16i', data); assert head[0] == 0x504C4354, 'the program did not finish'
    assert not head[1], 'run %d: %s (state %d; read %d and %d of %d and %d sent; error %d, window %d, mode %d, peer %d, on the way %d)' % (head[2], WRONG.get(head[1], head[1]), head[3], head[6], head[5], head[15], head[8], *head[10:15]) + '; the other end: state %d, unread %d, pieces %d, FIN %d, error %d, received %d, open %d, on the way %d of %d, mode %d, window %d, peer %d' % struct.unpack_from('<12i', data, 64)
    assert head[4] == RUNS, '%d runs of %d' % (head[4], RUNS); slow = []; total = lost = again = 0
    for n in range(RUNS):
        us, out, back, dropped, full, retrans, fast, frames, ahead, refused, probes, odd = struct.unpack_from('<12I', data, 256 + 48 * n); total += out + back; lost += dropped + full; again += retrans
        if n < len(FIXED):
            name, rate, least = FIXED[n]; speed = max(out, back) / us * 1e6
            print('%-32s %6.2f MB/s of %5.1f  %7.3f s  lost %4d + %4d  repaired %4d  found %3d  kept %4d  probes %d' % (name, speed / 1e6, rate / 1e6, us / 1e6, dropped, full, retrans, fast, ahead, probes))
            if speed < rate * least: slow.append(name)
    print('%d runs, %.1f MB, every byte right; %d frames lost, %d sent again' % (RUNS, total / 1e6, lost, again)); assert not slow, 'too slow: ' + ', '.join(slow); print('PASS')


if __name__ == '__main__': main()
