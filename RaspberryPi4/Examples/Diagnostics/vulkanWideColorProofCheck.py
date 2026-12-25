"""Judge the stored bytes of vulkanWideColorProof.pi4.

Every value is decoded and encoded here from the format's definition; no
number comes from the driver under test. Two properties of the V3D 4.2
texture unit are stated rather than hidden: it returns packed colors with
binary16 precision, and its filter weights have 256 steps between two texels
(tools/vulkan_replay_newer.py measures that), of which 1/32 is allowed here.
"""
from __future__ import annotations

import argparse
import math
import struct
from pathlib import Path

MAGIC = 0x31504656
GUARD, EXTRA = 64, 3
SENTINEL = struct.pack("<I", 0x2A59D7ED)
FEATURES, SOURCE, RAW, NEAREST, LINEAR, CLEAR, DRAW, FLOATS, PACKED, REFUSED, MIP, FILTERED = range(1, 13)
CLEAR_COLOR = (0.75, -0.25, 1.5, 0.5)
# name, texel bytes, components (coding, bits), filtered, blit destination
FORMATS = {
    38: ("R8G8B8A8_SNORM", 4, [("s", 8)] * 4, True, False),
    52: ("A8B8G8R8_SNORM_PACK32", 4, [("s", 8)] * 4, True, False),
    64: ("A2B10G10R10_UNORM_PACK32", 4, [("u", 10)] * 3 + [("u", 2)], True, True),
    76: ("R16_SFLOAT", 2, [("f", 16)], True, True),
    83: ("R16G16_SFLOAT", 4, [("f", 16)] * 2, True, True),
    97: ("R16G16B16A16_SFLOAT", 8, [("f", 16)] * 4, True, True),
    103: ("R32G32_SFLOAT", 8, [("f", 32)] * 2, False, True),
    109: ("R32G32B32A32_SFLOAT", 16, [("f", 32)] * 4, False, True),
}
PACKED_FORMATS = {
    9: ("R8_UNORM", 1, [("u", 8)], True, True),
    10: ("R8_SNORM", 1, [("s", 8)], True, False),
    16: ("R8G8_UNORM", 2, [("u", 8)] * 2, True, True),
    17: ("R8G8_SNORM", 2, [("s", 8)] * 2, True, False),
    3: ("B4G4R4A4_UNORM_PACK16", 2, [("u", 4)] * 4, True, True),
    4: ("R5G6B5_UNORM_PACK16", 2, [("u", 5), ("u", 6), ("u", 5)], True, True),
    8: ("A1R5G5B5_UNORM_PACK16", 2, [("u", 5)] * 3 + [("u", 1)], True, True),
    43: ("R8G8B8A8_SRGB", 4, [("g", 8)] * 3 + [("u", 8)], True, True),
    50: ("B8G8R8A8_SRGB", 4, [("g", 8)] * 3 + [("u", 8)], True, True),
    57: ("A8B8G8R8_SRGB_PACK32", 4, [("g", 8)] * 3 + [("u", 8)], True, True),
}
# The logical component behind each field, from bit zero up; RGBA elsewhere.
ORDER = {3: (3, 0, 1, 2), 4: (2, 1, 0), 8: (2, 1, 0, 3), 50: (2, 1, 0, 3)}
SOURCE_FORMATS = {109: 16, 37: 4}
# Formats with fields narrower or wider than a byte come back as binary16.
HALF_RETURN = (3, 4, 8, 64)
RGBA32F, RGBA8 = 109, 37
SAMPLED, BLIT_SRC, BLIT_DST, FILTER = 1, 0x400, 0x800, 0x1000
WEIGHT = 1 / 32
# An RGBA8 target takes binary16 from the shader: half a code and the
# rounding of a value just below one.
TARGET = 0.5 + 255 * 2.0 ** -12


def decode(fmt: int, texel: bytes) -> list[float]:
    word, shift, out = int.from_bytes(texel, "little"), 0, [0.0, 0.0, 0.0, 1.0]
    parts = FORMATS[fmt][2]
    for lane in ORDER.get(fmt, range(len(parts))):
        code, bits = parts[lane]
        raw = (word >> shift) & ((1 << bits) - 1)
        shift += bits
        if code in "ug":
            value = raw / ((1 << bits) - 1)
            if code == "g":
                value = value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4
        elif code == "s":
            signed = raw - (1 << bits) if raw >> (bits - 1) else raw
            value = max(signed / ((1 << (bits - 1)) - 1), -1.0)
        elif bits == 16:
            value = struct.unpack("<e", struct.pack("<H", raw))[0]
        else:
            value = struct.unpack("<f", struct.pack("<I", raw))[0]
        out[lane] = value
    return out


def half(value: float) -> int:
    try:
        return struct.unpack("<H", struct.pack("<e", value))[0]
    except OverflowError:
        return 0xFC00 if value < 0 else 0x7C00


def encode(fmt: int, color) -> bytes:
    word, shift = 0, 0
    parts = FORMATS[fmt][2]
    for lane in ORDER.get(fmt, range(len(parts))):
        (code, bits), value = parts[lane], color[lane]
        if code == "g":
            value = min(max(value, 0.0), 1.0)
            value = value * 12.92 if value <= 0.0031308 else 1.055 * value ** (1 / 2.4) - 0.055
        if code in "ug":
            raw = math.floor(min(max(value, 0.0), 1.0) * ((1 << bits) - 1) + 0.5)
        elif code == "s":
            top = (1 << (bits - 1)) - 1
            raw = math.floor(abs(min(max(value, -1.0), 1.0)) * top + 0.5)
            raw = (-raw if value < 0 else raw) & ((1 << bits) - 1)
        elif bits == 16:
            raw = half(value)
        else:
            raw = struct.unpack("<I", struct.pack("<f", value))[0]
        word |= raw << shift
        shift += bits
    return word.to_bytes(FORMATS[fmt][1], "little")


def beside(fmt: int, got: bytes, color) -> bool:
    """Is every code one of the two next to the exact value? Vulkan asks for no more of a drawn color."""
    word, shift = int.from_bytes(got, "little"), 0
    parts = FORMATS[fmt][2]
    for lane in ORDER.get(fmt, range(len(parts))):
        (code, bits), value = parts[lane], min(max(color[lane], -1.0 if parts[lane][0] == "s" else 0.0), 1.0)
        raw, shift = (word >> shift) & ((1 << bits) - 1), shift + bits
        if code == "g":
            value = value * 12.92 if value <= 0.0031308 else 1.055 * value ** (1 / 2.4) - 0.055
        if code == "s":
            raw, bits = raw - (1 << bits) if raw >> (bits - 1) else raw, bits - 1
        # A hundredth for the half floats or bytes a color goes through on its way.
        if code not in "ugs" or abs(raw - value * ((1 << bits) - 1)) > 1.07:
            return False
    return True


def sampled(fmt: int, texel: bytes) -> list[float]:
    """The value the texture unit returns for one texel."""
    value = decode(fmt, texel)
    if fmt in HALF_RETURN:
        if fmt != 64:
            # Fields of six bits and fewer are widened to a byte by repeating
            # their upper bits, then read as a byte.
            for lane, (_, bits) in enumerate(FORMATS[fmt][2]):
                raw = round(value[lane] * ((1 << bits) - 1))
                wide = 0
                for shift in range(8 - bits, -bits, -bits):
                    wide |= raw << shift if shift >= 0 else raw >> -shift
                value[lane] = wide / 255
        value = [struct.unpack("<e", struct.pack("<e", v))[0] for v in value]
    return value


class Result:
    def __init__(self, data: bytes, entry: tuple[int, ...]):
        self.tag, self.format, self.w, self.h, self.pitch, offset, size, self.value = entry
        self.raw = data[offset:offset + size]
        self.bytes = SOURCE_FORMATS.get(self.format) or FORMATS[self.format][1]
        self.guard = 0 if self.tag in (SOURCE, FLOATS) else GUARD

    def texel(self, x: int, y: int) -> bytes:
        at = self.guard + y * self.pitch + x * self.bytes
        return self.raw[at:at + self.bytes]

    def check_guards(self) -> int:
        """Everything of a readback outside its texels still holds the sentinel."""
        used = bytearray(len(self.raw))
        for y in range(self.h):
            at = self.guard + y * self.pitch
            used[at:at + self.w * self.bytes] = b"\1" * (self.w * self.bytes)
        for i, flag in enumerate(used):
            assert flag or self.raw[i] == SENTINEL[i & 3], f"tag {self.tag} format {self.format}: byte {i} outside the texels changed"
        return len(used) - sum(used)


def close(got: float, want: float, slack: float) -> bool:
    if math.isinf(want) or math.isnan(want):
        return got == want
    return abs(got - want) <= slack


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, format {w[8]:#x}, stored {w[6]}"
    results = [Result(data, struct.unpack_from("<8I", data, 64 + 32 * i)) for i in range(w[6])]
    report, sources, failures = [], {}, []
    floats = next(r for r in results if r.tag == FLOATS)
    counts: dict[tuple[int, int], int] = {}

    def expect(ok: bool, r: Result, fmt: int, text: str) -> None:
        counts[(fmt, r.tag)] = counts.get((fmt, r.tag), 0) + 1
        if not ok:
            failures.append(f"{FORMATS[fmt][0]} tag {r.tag} {text}")

    for r in results:
        if r.tag == FEATURES:
            _, _, _, filtered, target = FORMATS[r.format]
            want = SAMPLED | BLIT_SRC | (FILTER if filtered else 0) | (BLIT_DST if target else 0)
            expect(r.value & (SAMPLED | BLIT_SRC | BLIT_DST | FILTER) == want, r, r.format, f"features {r.value:#x}")
            continue
        if r.tag == REFUSED:
            expect(r.value == (-11 & 0xFFFFFFFF), r, r.format, f"linear blit gave {r.value:#x}")
            continue
        if r.tag in (SOURCE, FLOATS):
            sources[(r.format, r.value)] = r
            continue
        r.check_guards()
        fmt = r.value if r.tag in (NEAREST, LINEAR, DRAW, FILTERED, MIP) else r.format
        name, _, parts, _, _ = FORMATS[fmt]
        source = sources.get((fmt, 1 if r.tag == MIP else 0))
        for y in range(r.h):
            for x in range(r.w):
                got = r.texel(x, y)
                if r.tag == CLEAR:
                    want = encode(fmt, CLEAR_COLOR)
                    expect(got == want, r, fmt, f"level {r.value} ({x},{y}) {got.hex()} for {want.hex()}")
                elif r.tag == RAW:
                    want = source.texel(x, y)
                    expect(got == want, r, fmt, f"({x},{y}) {got.hex()} for {want.hex()}")
                elif r.tag in (NEAREST, MIP):
                    want = sampled(fmt, source.texel(x, y))
                    have = struct.unpack("<4f", got)
                    # Floats come back exactly; byte codes to binary32 rounding.
                    exact = parts[0][0] == "f" or fmt in HALF_RETURN
                    # sRGB is decoded by a table of the texture unit, good to 1/2048.
                    slack = 0.0 if exact else 2.0 ** -11 if parts[0][0] == "g" else 2e-7
                    ok = all(close(a, b, slack) for a, b in zip(have, want))
                    expect(ok, r, fmt, f"({x},{y}) {have} for {want}")
                elif r.tag == LINEAR:
                    # Destination pixel centers sit a quarter of a texel from a source center.
                    fx, fy = 2 + (x + 0.5) / 2 - 0.5, 3 + (y + 0.5) / 2 - 0.5
                    x0, y0 = math.floor(fx), math.floor(fy)
                    ax, ay = fx - x0, fy - y0
                    corners = [(decode(fmt, source.texel(x0 + i, y0 + j)), (ax if i else 1 - ax) * (ay if j else 1 - ay)) for j in (0, 1) for i in (0, 1)]
                    have = struct.unpack("<4f", got)
                    for c in range(4):
                        want = sum(v[c] * k for v, k in corners)
                        near = [v[c] for v, _ in corners]
                        slack = 2 * WEIGHT * (max(near) - min(near)) + 2.0 ** -10 * max(map(abs, near)) + 1e-6
                        expect(close(have[c], want, slack), r, fmt, f"({x},{y}) component {c}: {have[c]} for {want}")
                elif r.tag == DRAW:
                    want = sampled(fmt, source.texel(x, y))
                    for c in range(4):
                        value = min(max(want[c], 0.0), 1.0) * 255
                        expect(abs(got[c] - value) <= TARGET + (255 / 2048 if parts[0][0] == "g" else 0), r, fmt, f"({x},{y}) component {c}: {got[c]} for {value:.3f}")
                elif r.tag == FILTERED:
                    # Every pixel lands on a texel center, so the neighbours can
                    # only enter through the error of the weights.
                    want = sampled(fmt, source.texel(x, y))
                    around = [sampled(fmt, source.texel(i, j)) for j in range(max(y - 1, 0), min(y + 2, r.h)) for i in range(max(x - 1, 0), min(x + 2, r.w))]
                    for c in range(4):
                        near = [v[c] for v in around]
                        if any(map(math.isinf, near)):
                            continue
                        slack = 2 * WEIGHT * (max(near) - min(near)) + 1e-6
                        low, high = (min(max(want[c] + s, 0.0), 1.0) * 255 for s in (-slack, slack))
                        expect(low - TARGET <= got[c] <= high + TARGET, r, fmt, f"({x},{y}) component {c}: {got[c]} for {low:.2f}..{high:.2f}")
                elif r.tag == PACKED:
                    if 3 <= x < 35 and 1 <= y < 19:
                        color, drawn = struct.unpack("<4f", floats.texel(1 + (34 - x), 2 + (18 - y))), True
                    else:
                        color, drawn = CLEAR_COLOR, False
                    want = encode(fmt, color)
                    expect(got == want or drawn and beside(fmt, got, color), r, fmt, f"({x},{y}) {got.hex()} for {want.hex()}")
    names = {FEATURES: "features", RAW: "raw", NEAREST: "nearest", LINEAR: "linear", CLEAR: "clear", DRAW: "draw", PACKED: "blit into", REFUSED: "linear refused", MIP: "mip", FILTERED: "filtered draw"}
    for fmt, (name, _, _, filtered, target) in FORMATS.items():
        tags = [FEATURES, RAW, NEAREST, CLEAR, DRAW, MIP] + ([LINEAR, FILTERED] if filtered else [REFUSED]) + ([PACKED] if target else [])
        missing = [names[t] for t in tags if not counts.get((fmt, t))]
        if missing:
            failures.append(f"{name}: no result for {', '.join(missing)}")
        report.append(f"{name}: " + ", ".join(f"{names[t]} {counts.get((fmt, t), 0)}" for t in tags))
    for line in failures[:40]:
        print("FAIL", line)
    assert not failures, f"{len(failures)} of {sum(counts.values())} checks failed"
    return report


def main(verdict: str = "Pi 4 Vulkan wide color formats PASS") -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print(verdict)


if __name__ == "__main__":
    main()
