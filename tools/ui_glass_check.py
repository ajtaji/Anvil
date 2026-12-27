#!/usr/bin/env python3
"""Measures the picture of Anvil/Graphics/Engine/Tests/ui_glass_gate.pbi.

    python tools/ui_glass_check.py glass.png
    python tools/ui_glass_check.py --self-test      draws the picture as it should be, and wrong ones, and checks itself

A sharp edge between black and white behind a glass has to come out as a smooth ramp. How wide a blur is says the
ramp: its slope is the curve the blur was made with. The PC's glass has the standard deviation 3.6219 pixels times its
strength, and the ramp has to have that too, its middle where the edge is, both halves alike, and the tint over it.
Beside the glass every pixel is what it was. Glass that is told not to blur is the picture the kit has always drawn.
The pictures in circles are compared with a disc whose edge is as soft as the kit's: smoothstep over a pixel.

The picture is the one the program keeps: fetch it with tools/pmfshot_wifi.py <board> glass.png --kept.
"""
import math
import sys

from ui_mirror_check import differ, flipped, load, part

TINT, HOW_MUCH = (0.2, 0.4, 0.8), 0.25
GRAY = 128
PICTURE = ((255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 255))
failed = 0


def say(ok, text):
    global failed
    failed += not ok
    print(('ok    ' if ok else 'FAIL  ') + text)


def tinted(v, times=1):
    out = [v / 255.0] * 3
    for _ in range(times):
        out = [a * (1 - HOW_MUCH) + t * HOW_MUCH for a, t in zip(out, TINT)]
    return tuple(round(255 * a) for a in out)


def near(p, q, most=2):
    return max(abs(a - b) for a, b in zip(p, q)) <= most


def ramp(rows, x, y, w, h, down, strength, name, reach, allowed):
    """The glass at x, y, w, h over an edge in its middle: every line across it is a ramp from tinted black to tinted white."""
    middle = (h if down else w) // 2
    lines = range(24, (w if down else h) - 24, 8)
    worst_mean = worst_wide = worst_even = 0.0
    smooth = True
    for at in lines:
        line = [rows[y + k][x + at] if down else rows[y + at][x + k] for k in range(h if down else w)]
        value = [sum(p) / 3.0 for p in line]
        low, high = sum(tinted(0)) / 3.0, sum(tinted(255)) / 3.0
        value = [(v - low) / (high - low) for v in value]
        a, b = max(1, middle - reach), min(len(value), middle + reach + 1)
        slope = [(k, value[k] - value[k - 1]) for k in range(a, b)]
        smooth = smooth and min(d for _, d in slope) > -0.006
        whole = sum(d for _, d in slope)
        if whole < 0.5:
            return say(False, '%s: there is no ramp (it rises by %.2f)' % (name, whole))
        mean = sum(k * d for k, d in slope) / whole
        wide = math.sqrt(max(0.0, sum((k - mean) ** 2 * d for k, d in slope) / whole))
        worst_mean = max(worst_mean, abs(mean - middle))
        worst_wide = max(worst_wide, abs(wide / (3.6219 * strength) - 1.0))
        worst_even = max(worst_even, max(abs(value[middle + k] + value[middle - 1 - k] - 1.0) for k in range(min(reach, len(value) - middle - 1))))
    say(worst_wide <= allowed, '%s: as wide as it should be (%.2f pixels), at most %.1f%% off' % (name, 3.6219 * strength, 100 * worst_wide))
    say(worst_mean <= 0.4, '%s: its middle is where the edge is, at most %.2f pixels off' % (name, worst_mean))
    say(worst_even <= 0.03, '%s: both halves are alike, at most %.1f of 255 apart' % (name, 255 * worst_even))
    say(smooth, '%s: it rises all the way' % name)


def around(rows, x, y, w, h, gx, gy, gw, gh, down, name):
    """Everything of the scene but the glass is black or white as it was drawn, and so is the corner the glass leaves free."""
    wrong = 0
    for j in range(y, y + h):
        for i in range(x, x + w):
            if gx - 1 <= i < gx + gw + 1 and gy - 1 <= j < gy + gh + 1:
                continue
            want = 255 if (j >= y + h // 2 if down else i >= x + w // 2) else 0
            wrong += rows[j][i] != (want,) * 3
    for i, j in ((gx + 1, gy + 1), (gx + 1, gy + gh - 2)):
        wrong += rows[j][i] != ((255 if down and j >= y + h // 2 else 0),) * 3
    say(wrong == 0, '%s: nothing beside the glass has changed (%d pixels have)' % (name, wrong))


def circle(rows, cx, cy, radius, name):
    """The picture in a disc: its quarters the right way up, a round soft edge, nothing outside."""
    wrong, edge, worst = 0, 0, 0.0
    for j in range(cy - radius - 4, cy + radius + 4):
        for i in range(cx - radius - 4, cx + radius + 4):
            px, py = i + 0.5 - cx, j + 0.5 - cy
            d = math.hypot(px, py) - radius
            if abs(px) < radius * 0.09 + 1 or abs(py) < radius * 0.09 + 1:
                continue                                     # where two quarters run into each other
            own = PICTURE[(px > 0) + 2 * (py > 0)]
            aa = max((abs(px) + abs(py)) / max(math.hypot(px, py), 0.01), 0.5)
            t = min(max((d + aa) / (2 * aa), 0.0), 1.0)
            cover = 1.0 - t * t * (3 - 2 * t)
            want = tuple(GRAY + (c - GRAY) * cover for c in own)
            off = max(abs(a - b) for a, b in zip(rows[j][i], want))
            if 0.02 < cover < 0.98:
                edge += 1
                worst = max(worst, off)
            else:
                wrong += off > 4
    say(wrong == 0, '%s: the picture inside, the right way up, and nothing outside (%d pixels are wrong)' % (name, wrong))
    say(edge > radius * 3 and worst <= 40, '%s: a round, soft edge (%d pixels of it, at most %d of 255 off)' % (name, edge, worst))


def check(w, h, rows):
    global failed
    failed = 0
    if w < 1200 or h < 700:
        sys.exit('the picture is %d x %d: too small to hold the test' % (w, h))
    ramp(rows, 60, 60, 200, 80, False, 1.6, 'black beside white', 30, 0.06)
    around(rows, 40, 40, 240, 120, 60, 60, 200, 80, False, 'black beside white')
    ramp(rows, 360, 60, 200, 80, True, 1.6, 'black above white', 30, 0.06)
    around(rows, 340, 40, 240, 120, 360, 60, 200, 80, True, 'black above white')
    ramp(rows, 660, 60, 200, 80, False, 1.6, 'full quality', 30, 0.06)
    ramp(rows, 60, 220, 320, 80, False, 4.0, 'the widest blur', 70, 0.06)
    ramp(rows, 460, 220, 120, 80, False, 0.3, 'a narrow blur', 8, 0.20)
    for name, x, y in (('black', 70, 100), ('white', 250, 100)):
        got, want = rows[y][x], tinted(0 if name == 'black' else 255)
        say(near(got, want), 'the tint over %s: %s, and %s was expected' % (name, got, want))
    for name, x, y, times in (('one glass', 680, 230, 1), ('the other glass', 920, 290, 1), ('one over the other', 800, 261, 2)):
        got, want = rows[y][x], tinted(GRAY, times)
        say(near(got, want), 'glass over glass, %s: %s, and %s was expected' % (name, got, want))
    plain = part(rows, 40, 360, 200, 120)
    say(len({p for row in plain for p in row}) > 200, 'the card with glass is there')
    n, worst = differ(part(rows, 280, 360, 200, 120), flipped(plain, True, False))
    say(worst <= 2, 'the card in the mirror is the card turned round: %d of 24000 pixels differ, by at most %d of 255' % (n, worst))
    for cx, radius in ((120, 60), (240, 28), (310, 12)):
        circle(rows, cx, 600, radius, 'a picture of radius %d' % radius)
    disc = {rows[j][i] for j in range(588, 612) for i in range(388, 412)}
    say(len(disc) == 1 and disc != {(GRAY,) * 3}, 'a picture there is none of is a plain disc')
    n, worst = differ(part(rows, 640, 520, 240, 120), part(rows, 940, 520, 240, 120))
    say(n == 0, 'glass that is told not to blur is what it always was: %d pixels differ' % n)
    print('ui_glass_check: %s' % ('PASS' if failed == 0 else 'FAIL - %d of the checks' % failed))
    return failed


def drawn(blur=1.0, shift=0.0, upside_down=False, hard=False):
    """The gate's picture, from the formulas; the arguments make it wrong."""
    rows = [[(18, 20, 28)] * 1280 for _ in range(800)]
    inside = lambda d, aa=1.0: (lambda t: 1 - t * t * (3 - 2 * t))(min(max((d + aa) / (2 * aa), 0.0), 1.0))

    def box(x, y, w, h, color):
        for j in range(y, y + h):
            rows[j][x:x + w] = [color] * w

    def edge(x, y, w, h, down=False):
        box(x, y, w, h, (0, 0, 0))
        box(*((x, y + h // 2, w, h // 2) if down else (x + w // 2, y, w // 2, h)), (255,) * 3)

    def glass(x, y, w, h, radius, behind):
        for j in range(y - 1, y + h + 1):
            for i in range(x - 1, x + w + 1):
                qx, qy = abs(i + 0.5 - x - w / 2) - w / 2 + radius, abs(j + 0.5 - y - h / 2) - h / 2 + radius
                cover = inside(min(max(qx, qy), 0.0) + math.hypot(max(qx, 0.0), max(qy, 0.0)) - radius)
                if cover > 0:
                    b = behind(i + 0.5, j + 0.5)
                    rows[j][i] = tuple(round(o + (v * (1 - HOW_MUCH) + 255 * t * HOW_MUCH - o) * cover) for o, v, t in zip(rows[j][i], b, TINT))

    bell = lambda d, s: (255 * 0.5 * (1 + math.erf((d + shift) / (s * 3.6219 * blur * math.sqrt(2)))),) * 3
    edge(40, 40, 240, 120); glass(60, 60, 200, 80, 16, lambda i, j: bell(i - 160, 1.6))
    edge(340, 40, 240, 120, True); glass(360, 60, 200, 80, 16, lambda i, j: bell(j - 100, 1.6))
    edge(640, 40, 240, 120); glass(660, 60, 200, 80, 16, lambda i, j: bell(i - 760, 1.6))
    edge(40, 200, 360, 120); glass(60, 220, 320, 80, 16, lambda i, j: bell(i - 220, 4.0))
    edge(440, 200, 160, 120); glass(460, 220, 120, 80, 16, lambda i, j: bell(i - 520, 0.3))
    box(640, 200, 320, 120, (GRAY,) * 3)
    glass(660, 212, 200, 70, 10, lambda i, j: (GRAY,) * 3)
    glass(740, 240, 200, 70, 10, lambda i, j: tuple(rows[int(j)][int(i)]))
    for j in range(360, 480):
        for i in range(200):
            rows[j][40 + i] = rows[j][479 - i] = ((i * 7) % 256, (j * 3) % 256, (i * j) % 256)
    box(40, 520, 520, 160, (GRAY,) * 3)
    for cx, radius in ((120, 60), (240, 28), (310, 12), (400, 28)):
        for j in range(600 - radius - 2, 600 + radius + 2):
            for i in range(cx - radius - 2, cx + radius + 2):
                px, py = i + 0.5 - cx, j + 0.5 - 600
                aa = 0.01 if hard else (abs(px) + abs(py)) / math.hypot(px, py)
                cover = inside(math.hypot(px, py) - radius, aa)
                own = PICTURE[(px > 0) + 2 * ((py > 0) != upside_down)] if cx != 400 else (40, 70, 110)
                rows[j][i] = tuple(round(GRAY + (c - GRAY) * cover) for c in own)
    for x in (640, 940):
        edge(x, 520, 240, 120); glass(x + 20, 540, 200, 80, 16, lambda i, j: (255 if i > x + 120 else 0,) * 3)
    return 1280, 800, rows


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    if sys.argv[1] != '--self-test':
        sys.exit(1 if check(*load(sys.argv[1])) else 0)
    bad = check(*drawn())
    for name, wrong in (('a blur a fifth too narrow', dict(blur=0.8)), ('a blur a pixel to one side', dict(shift=1.0)),
                        ('pictures upside down', dict(upside_down=True)), ('discs with a hard edge', dict(hard=True))):
        print('--- %s:' % name)
        bad += check(*drawn(**wrong)) == 0
    print('ui_glass_check --self-test: %s' % ('PASS' if not bad else 'FAIL'))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
