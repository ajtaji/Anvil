#!/usr/bin/env python3
"""Holds the picture of Anvil/Graphics/Engine/Tests/ui_mirror_gate.pbi against itself.

    python tools/ui_mirror_check.py mirror.png

The program draws every part once plain and then mirrored beside it, so the picture carries its own answer:
a mirrored part has to be the plain part, flipped. The cards and the mirror inside a mirror are shapes and
texts drawn twice by the same code and must agree pixel for pixel. A mirrored text goes through a picture
that holds its color and how much of it is there in eight bits each, so its edges may be a step off; more
than 2 of 255 fails.

The picture is the one the program keeps: fetch it with tools/pmfshot_wifi.py <board> mirror.png --kept.
"""
import struct
import sys
import zlib

CARD_W, CARD_H = 200, 120
PANEL = (110, 10, 80, 50)            # the small panel on the second row's card: left, top, width, height
TEXT_Y = 400


def load(path):
    d = open(path, 'rb').read()
    if d[:8] != b'\x89PNG\r\n\x1a\n':
        sys.exit('%s is not a PNG picture' % path)
    i, idat, w, h, bpp = 8, b'', 0, 0, 0
    while i < len(d):
        n, t = struct.unpack('>I4s', d[i:i + 8])
        c = d[i + 8:i + 8 + n]
        i += 12 + n
        if t == b'IHDR':
            w, h, depth, ct = struct.unpack('>IIBB', c[:10])
            if depth != 8 or ct not in (2, 6):
                sys.exit('only 8-bit RGB or RGBA pictures are read')
            bpp = 3 if ct == 2 else 4
        elif t == b'IDAT':
            idat += c
    raw, stride, rows, prev, at = zlib.decompress(idat), w * bpp, [], bytearray(w * bpp), 0
    for _ in range(h):
        f, line = raw[at], bytearray(raw[at + 1:at + 1 + stride])
        at += 1 + stride
        if f == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                line[x] = (line[x] + (((line[x - bpp] if x >= bpp else 0) + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a, b, c = (line[x - bpp] if x >= bpp else 0), prev[x], (prev[x - bpp] if x >= bpp else 0)
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        rows.append([tuple(line[x * bpp:x * bpp + 3]) for x in range(w)])
        prev = line
    return w, h, rows


def part(rows, x, y, w, h):
    return [row[x:x + w] for row in rows[y:y + h]]


def flipped(p, left_right, top_bottom):
    if left_right:
        p = [row[::-1] for row in p]
    if top_bottom:
        p = p[::-1]
    return p


def differ(a, b):
    """How many pixels differ, and by how much at most."""
    n = worst = 0
    for ra, rb in zip(a, b):
        for pa, pb in zip(ra, rb):
            if pa != pb:
                n += 1
                worst = max(worst, max(abs(pa[k] - pb[k]) for k in range(3)))
    return n, worst


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    w, h, rows = load(sys.argv[1])
    if w < 1000 or h < 480:
        sys.exit('the picture is %d x %d: too small to hold the test' % (w, h))
    failed = 0

    def say(what, n, worst, most, allowed=0):
        nonlocal failed
        ok = worst <= allowed
        failed += 0 if ok else 1
        print('%s  %-58s %d of %d pixels differ, by at most %d of 255' % ('ok  ' if ok else 'FAIL', what, n, most, worst))

    # the plain card must be there at all: a picture of nothing would agree with itself
    plain = part(rows, 40, 40, CARD_W, CARD_H)
    colors = len({p for row in plain for p in row})
    if colors < 50:
        print('FAIL  the plain card is not in the picture (%d colors where it should be)' % colors)
        failed += 1
    if differ(plain, flipped(plain, True, False))[0] < 1000 or differ(plain, flipped(plain, False, True))[0] < 1000:
        print('FAIL  the plain card is the same when it is turned round: it shows nothing')
        failed += 1

    names = {1: 'left to right', 2: 'top to bottom', 3: 'left to right and top to bottom'}
    for k in (1, 2, 3):
        got = part(rows, 40 + 240 * k, 40, CARD_W, CARD_H)
        n, worst = differ(got, flipped(plain, bool(k & 1), bool(k & 2)))
        say('the card mirrored ' + names[k], n, worst, CARD_W * CARD_H)

    # a mirror inside a mirror: the panel top to bottom first, then the whole card left to right
    want = [list(row) for row in part(rows, 40, 220, CARD_W, CARD_H)]
    px, py, pw, ph = PANEL
    turned = flipped([row[px:px + pw] for row in want[py:py + ph]], False, True)
    for r in range(ph):
        want[py + r][px:px + pw] = turned[r]
    n, worst = differ(part(rows, 280, 220, CARD_W, CARD_H), flipped(want, True, False))
    say('a mirror inside a mirror', n, worst, CARD_W * CARD_H)

    # the texts: the white bars say how high a line is and how wide the text
    white = (255, 255, 255)
    th = 0
    while TEXT_Y + th < h and rows[TEXT_Y + th][32] == white:
        th += 1
    tw = 0
    if th:
        while 40 + tw < w and rows[TEXT_Y + th + 6][40 + tw] == white:
            tw += 1
    if th < 8 or tw < 40:
        print('FAIL  the bars beside the plain text were not found (a line %d high, a text %d wide)' % (th, tw))
        failed += 1
    else:
        plain = part(rows, 40, TEXT_Y, tw, th)
        ink = sum(1 for row in plain for p in row if p != plain[0][0])
        if ink < 200:
            print('FAIL  the plain text is not in the picture (%d pixels of it)' % ink)
            failed += 1
        for k in (1, 2, 3):
            got = part(rows, 40 + 240 * k, TEXT_Y, tw, th)
            n, worst = differ(got, flipped(plain, bool(k & 1), bool(k & 2)))
            say('the text mirrored %s (%d x %d)' % (names[k], tw, th), n, worst, tw * th, allowed=2)

    print('ui_mirror_check: %s' % ('PASS' if failed == 0 else 'FAIL - %d of the checks' % failed))
    sys.exit(0 if failed == 0 else 1)


if __name__ == '__main__':
    main()
