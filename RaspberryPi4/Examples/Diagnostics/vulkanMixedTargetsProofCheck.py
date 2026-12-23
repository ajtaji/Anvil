"""Judge the stored results of vulkanMixedTargetsProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
BLEND, MASK, LOAD, CLEARS, INT_A, INT_B, CORNER, FOUR, COMMANDS = (1 << i for i in range(9))
NAMES = {9: 'R8', 16: 'RG8', 37: 'RGBA8', 44: 'BGRA8', 43: 'SRGB', 50: 'BSRGB', 3: 'B4', 4: 'R565', 8: 'A1', 64: 'A2', 76: 'R16F', 83: 'RG16F', 97: 'RGBA16F', 98: 'R32U', 99: 'R32I', 100: 'R32F', 103: 'RG32F', 109: 'RGBA32F', 41: 'RGBA8U', 42: 'RGBA8I'}
CASES = (
    ('red-only formats', 64, 48, ('R8', 'RG8', 'A2', 'RGBA16F'), 0),
    ('every order of colors', 64, 48, ('RGBA8', 'BGRA8', 'R565', 'SRGB'), 0),
    ('packed and sRGB', 64, 48, ('B4', 'A1', 'R16F', 'BSRGB'), 0),
    ('blend constants, every order', 64, 48, ('RGBA8', 'RG16F', 'BGRA8', 'A1'), 1),
    ('blend constants, sRGB and packed', 64, 48, ('BSRGB', 'R565', 'A2', 'R8'), 1),
    ('red and alpha only', 64, 48, ('RGBA8', 'RG16F', 'BGRA8', 'A1'), 2),
    ('integers beside colors', 64, 48, ('BGRA8', 'R32U', 'RGBA8I', 'RGBA16F'), 16),
    ('integers first', 64, 48, ('R32I', 'RGBA8U', 'R8', 'RGBA8'), 32),
    ('a second pass that loads', 64, 48, ('RG8', 'BGRA8', 'A2', 'B4'), 4),
    ('a second pass that loads, integers', 64, 48, ('RGBA16F', 'R32U', 'RGBA8I', 'SRGB'), 20),
    ('clears between draws', 64, 48, ('BGRA8', 'A2', 'RGBA8', 'R8'), 8),
    ('clears between draws, odd size, integers', 67, 45, ('RGBA8', 'R32U', 'RGBA8I', 'RG16F'), 24),
    ('odd size, one target', 35, 51, ('BGRA8',), 8),
    ('odd size, one 16-bit float target', 35, 51, ('RGBA16F',), 12),
    ('more tiles than the display has', 800, 600, ('RGBA16F', 'SRGB', 'A2', 'RGBA8'), 65),
    ('larger than the display, one target', 1601, 1203, ('RGBA8',), 72),
    ('four samples, red-only formats', 64, 48, ('R8', 'RG8', 'A2', 'RGBA16F'), 128),
    ('four samples, every order', 67, 45, ('RGBA8', 'BGRA8', 'R565', 'SRGB'), 136),
    ('four samples, packed and sRGB', 64, 48, ('B4', 'A1', 'R16F', 'BSRGB'), 132),
    ('four samples, integers', 67, 45, ('BGRA8', 'R32U', 'RGBA8I', 'RG16F'), 152),
    ('four samples, one sRGB target', 35, 51, ('SRGB',), 128),
    ('four samples, one float target', 64, 48, ('RGBA16F',), 132),
    ('four samples, one integer target', 64, 48, ('R32I',), 168),
    ('four samples, more tiles than the display has', 400, 300, ('RGBA16F', 'SRGB', 'A2', 'RGBA8'), 192),
    ('four samples, copied and resolved by commands', 64, 48, ('R8', 'RGBA8', 'A2', 'RGBA16F'), 384),
    ('four samples, packed, by commands', 67, 45, ('B4', 'A1', 'R565', 'SRGB'), 384),
    ('four samples, integers, by commands', 67, 45, ('BGRA8', 'R32U', 'RGBA8I', 'RG16F'), 400),
)
# format: the bits and the first bit of red, green, blue and alpha
UNORM = {
    "R8": ((8, 0),), "RG8": ((8, 0), (8, 8)), "RGBA8": ((8, 0), (8, 8), (8, 16), (8, 24)), "BGRA8": ((8, 16), (8, 8), (8, 0), (8, 24)),
    "SRGB": ((8, 0), (8, 8), (8, 16), (8, 24)), "BSRGB": ((8, 16), (8, 8), (8, 0), (8, 24)), "B4": ((4, 4), (4, 8), (4, 12), (4, 0)),
    "R565": ((5, 11), (6, 5), (5, 0)), "A1": ((5, 10), (5, 5), (5, 0), (1, 15)), "A2": ((10, 0), (10, 10), (10, 20), (2, 30)),
}
HALVES = {"R16F": 1, "RG16F": 2, "RGBA16F": 4}
FLOATS = {"R32F": 1, "RG32F": 2, "RGBA32F": 4}
INTEGERS = {"R32U": (1, 4, False), "R32I": (1, 4, True), "RGBA8U": (4, 1, False), "RGBA8I": (4, 1, True)}
INPUT = (0.8, 0.4, 0.2, 0.6)
HALF = tuple(v / 2 for v in INPUT)
COLORS = (INPUT, (0.2, 1.0, 0.6, 0.4), (0.2, 0.4, 0.8, 0.6), HALF)
UNSIGNED, SIGNED = (200, 130, 7, 255), (-100, 100, -1, 5)
WIDE_UNSIGNED, WIDE_SIGNED = (3000000000, 1, 2, 3), (-2000000001, 1, 2, 3)
OUTPUTS = {0: COLORS, INT_A: (INPUT, WIDE_UNSIGNED, SIGNED, HALF), INT_B: (WIDE_SIGNED, UNSIGNED, INPUT, HALF)}
CONSTANTS = (0.25, 0.5, 0.75)
CLEAR = (
    ((0.25, 0.5, 0.75, 1), (1, 0, 0.5, 1), (0, 1, 0.25, 0.5), (0.5, 0.5, 1, 1)),
    ((0.5, 0.6, 0, 1), (0.1, 0.25, 0.9, 0.25), (1, 0.3, 0.35, 0), (0.7, 1, 0.75, 1)),
    ((0.4, 1, 0.15, 0), (0.75, 0.5, 0, 1), (0.8, 0.8, 1, 1), (0.25, 0.05, 0.5, 0.75)),
)
CLEAR_INTEGERS = (
    ((17, 250, 3, 99), (4000000001, 5, 6, 7), (-128, 127, -2, 64), (1, 2, 3, 4)),
    ((255, 0, 128, 1), (77, 8, 9, 10), (-7, 9, -11, 13), (5, 6, 7, 8)),
    ((-2000000000, 1, 1, 1), (200, 100, 50, 25), (100, -100, 0, -1), (9, 8, 7, 6)),
)
FIRST_CLEAR, DRAW, LAST_CLEAR, SECOND = (3, 1, 19, 33), (5, 3, 25, 29), (17, 9, 18, 11), (21, 20, 13, 17)


def inside(rect: tuple[int, ...], x: int, y: int) -> bool:
    return rect[0] <= x < rect[0] + rect[2] and rect[1] <= y < rect[1] + rect[3]


def srgb(v: float) -> float:
    return 12.92 * v if v <= 0.0031308 else 1.055 * v ** (1 / 2.4) - 0.055


def linear(v: float) -> float:
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def f32(v: float) -> float:
    return struct.unpack("<f", struct.pack("<f", v))[0]


def codes(fmt: str, color: tuple[float, ...]) -> list[int]:
    """The nearest code of each stored component."""
    out = []
    for i, (bits, _) in enumerate(UNORM[fmt]):
        v = min(max(f32(color[i]), 0.0), 1.0)
        if "SRGB" in fmt and i < 3:
            v = srgb(v)
        out.append(int(v * ((1 << bits) - 1) + 0.5))
    return out


def matches(fmt: str, raw: bytes, want: tuple[float, ...], drawn: bool) -> bool:
    """A cleared texel holds the nearest code. A drawn one may be a step off."""
    if fmt in INTEGERS:
        count, size, sign = INTEGERS[fmt]
        return raw == b"".join((v & ((1 << 8 * size) - 1)).to_bytes(size, "little") for v in want[:count])
    if fmt in FLOATS:
        exact = struct.pack(f"<{FLOATS[fmt]}f", *want[: FLOATS[fmt]])
        return raw == exact or drawn and all(abs(g - v) <= 1e-5 for g, v in zip(struct.unpack(f"<{FLOATS[fmt]}f", raw), want))
    if fmt in HALVES:
        got = struct.unpack(f"<{HALVES[fmt]}e", raw)
        if not drawn:
            return raw == struct.pack(f"<{HALVES[fmt]}e", *(f32(v) for v in want[: HALVES[fmt]]))
        return all(abs(g - v) <= 0.002 for g, v in zip(got, want))
    word = int.from_bytes(raw, "little")
    got = [(word >> at) & ((1 << bits) - 1) for bits, at in UNORM[fmt]]
    step = 1 if drawn else 0
    # Ten bits come from the half floats of the shader and the blender.
    slack = [step * (2 if bits == 10 else 1) for bits, _ in UNORM[fmt]]
    return all(abs(g - v) <= s for g, v, s in zip(got, codes(fmt, want), slack))


def stored(fmt: str, color: tuple[float, ...]) -> tuple[float, ...]:
    """What blending reads back of a clear color."""
    if fmt in FLOATS:
        return tuple(color)
    if fmt in HALVES:
        return tuple(color[: HALVES[fmt]]) + (0.0, 0.0, 0.0, 1.0)[HALVES[fmt]:]
    got = [c / ((1 << bits) - 1) for c, (bits, _) in zip(codes(fmt, color), UNORM[fmt])]
    if "SRGB" in fmt:
        got[:3] = [linear(v) for v in got[:3]]
    return tuple(got) + (0.0, 0.0, 0.0, 1.0)[len(got):]


def average(fmt: str, first: tuple[float, ...], rest: tuple[float, ...]) -> tuple[float, ...]:
    """A resolve averages the samples; integers keep the first one."""
    return first if fmt in INTEGERS else tuple((a + 3 * b) / 4 for a, b in zip(stored(fmt, first), stored(fmt, rest)))


def samples(row: tuple, target: int, x: int, y: int) -> tuple[tuple[float, ...], tuple[float, ...], bool]:
    """After the passes: the first sample, the other three, and whether anything was drawn."""
    formats, flags = row[3:]
    fmt = formats[target]
    source = OUTPUTS[flags & (INT_A | INT_B)][target]
    clears = CLEAR_INTEGERS if fmt in INTEGERS else CLEAR
    first = rest = clears[0][target]
    drawn = False
    if flags & CLEARS and inside(FIRST_CLEAR, x, y):
        first = rest = clears[1][target]

    def draw(value: tuple[float, ...]) -> tuple[float, ...]:
        if flags & BLEND:
            below = stored(fmt, value)
            return tuple(source[i] * CONSTANTS[i] + below[i] * (1 - source[3]) for i in range(3)) + (source[3],)
        if flags & MASK:
            return (source[0], value[1], value[2], source[3])
        return source

    # The sample mask of the pipelines with four samples lets the first one through.
    if inside(DRAW, x, y):
        first, drawn = draw(first), True
        if not flags & FOUR:
            rest = first
    if flags & CLEARS and inside(LAST_CLEAR, x, y):
        first = rest = clears[2][target]
        drawn = False
    if flags & LOAD and inside(SECOND, x, y):
        first, drawn = draw(first), True
        if not flags & FOUR:
            rest = first
    return first, rest, drawn


def expected(row: tuple, target: int, x: int, y: int) -> tuple[tuple[float, ...], bool]:
    formats, flags = row[3:]
    fmt = formats[target]
    clears = CLEAR_INTEGERS if fmt in INTEGERS else CLEAR
    if not flags & FOUR:
        first, _, drawn = samples(row, target, x, y)
        return first, drawn
    if flags & COMMANDS:
        if not inside((5, 6, 40, 37), x, y):
            return clears[2][target], False
        x, y = x - 5 + 3, y - 6 + 2
        if not inside((6, 7, 30, 25), x, y):
            return clears[1][target], False
        x, y = x - 6 + 8, y - 7 + 4
    first, rest, drawn = samples(row, target, x, y)
    return (average(fmt, first, rest), True) if drawn else (first, False)


def validate(data: bytes, cases: tuple = CASES) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 9, "wrong report markers"
    assert w[9:11] == (4, 4), f"the device reports {w[9]} color attachments and {w[10]} fragment outputs"
    assert w[11] & 0x180 == 0x80, f"R32G32B32A32_SFLOAT reports the features {w[11]:#x}"
    lines, seen, faults = [], set(), []
    for tag, name, width, height, pitch, offset, size, fmt in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        case, target = name >> 4, name & 15
        title, cw, ch, formats, flags = cases[case]
        assert tag == 1 and NAMES[fmt] == formats[target], f"{title}: format {fmt} of target {target}"
        assert (width, height) == ((67, 45) if flags & CORNER else (cw, ch)), f"{title}: {width} by {height}"
        seen.add((case, target))
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge[:GUARD] == SENTINEL * (GUARD // 4) and edge[-(len(edge) - GUARD & ~3):][-GUARD:] == SENTINEL * (GUARD // 4), f"{title}: bytes outside the image changed"
        bad, texel = [], pitch // width
        for y in range(height):
            for x in range(width):
                got = raw[GUARD + y * pitch + x * texel:][:texel]
                want, drawn = expected(cases[case], target, x, y)
                if not matches(formats[target], got, want, drawn):
                    bad.append((x, y, got.hex(), tuple(round(v, 4) for v in want)))
        if bad:
            faults.append(f"{title}, target {target} ({formats[target]}): {len(bad)} of {width * height} texels wrong, the first {bad[:2]}")
        lines.append(f"{title}: target {target}, {formats[target]}, {width * height} texels")
    if w[1]:
        faults.append(f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {cases[w[8]][0]}")
    assert not faults, "\n".join(faults)
    want = {(c, t) for c, row in enumerate(cases) for t in range(len(row[3]))}
    assert seen == want, f"missing {sorted(want - seen)}"
    return lines


def main(cases: tuple = CASES, what: str = "color targets of mixed formats") -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes(), cases):
        print(line)
    print(f"Pi 4 Vulkan {what} PASS")


if __name__ == "__main__":
    main()
