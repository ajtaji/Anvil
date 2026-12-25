#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Judge the digests of sha256Proof.pi4 and sha256PortableProof.pi4 against Python's hashlib."""
import argparse
import hashlib
from pathlib import Path
import struct

EARLY, CASES, LONG = 40, 400, 8388608


def digests(count):
    seed = 20261225

    def rand(below):
        nonlocal seed; seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF; return (seed >> 8) % below
    for n in range(count):
        size = rand(2001); size = n if n < 130 else size; text = bytes(rand(256) for _ in range(size)); left = size
        while left > 0: left -= min(rand(200), left)               # the pieces, so that the numbers stay in step
        yield hashlib.sha256(text).digest(); yield hashlib.sha256(text).digest()


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('report', type=Path); data = ap.parse_args().report.read_bytes()
    magic, error, fast, count, _, _, _, _, *times = struct.unpack_from('<12I', data); assert magic == 0x35324853 and not error, 'the program did not finish'
    want = [*digests(EARLY), *digests(CASES), hashlib.sha256(b'a' * 1000000).digest()]; assert count == len(want), '%d digests, not %d' % (count, len(want))
    bad = [n for n, d in enumerate(want) if data[256 + 32 * n:288 + 32 * n] != d]; assert not bad, '%d of %d digests are wrong, the first is number %d' % (len(bad), count, bad[0])
    print('%s: %d digests are right; %.1f MB/s, %.1f from an odd address, %.1f in pieces of 1,460 bytes; %.2f us for an empty message' % (
        'in assembly' if fast else 'for any processor', count, LONG / times[0], LONG / times[1], 1460 * 1000 / times[2], times[3] / 10000)); print('PASS')


if __name__ == '__main__': main()
