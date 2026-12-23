"""Judge the stored bytes of vulkanNativeTargetProof.pi4.

The expected colors are computed here from the uploaded floats, the clear
colors and the blend equations; no number comes from the driver.
"""
from __future__ import annotations

import argparse
import struct
from collections import Counter
from pathlib import Path

MAGIC = 0x31504656
GUARD = 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
FEATURES, FLOATS, PLAIN, MASK, OVER, FACTORS = range(1, 7)
NAMES = {PLAIN: "draw and clear", MASK: "mask", OVER: "source over", FACTORS: "destination alpha and constants"}
CLEAR, SECOND, CONSTANT = (0.75, 0.25, 0.5, 0.75), (0.125, 0.875, 0.375, 1.0), (0.25, 0.5, 0.75, 1.0)
COLOR_ATTACHMENT, BLEND = 0x80, 0x100
# name, texel bytes, (position, bits) of each component, float
FORMATS = {
    9: ("R8_UNORM", 1, [(0, 8)], False),
    16: ("R8G8_UNORM", 2, [(0, 8), (8, 8)], False),
    4: ("R5G6B5_UNORM_PACK16", 2, [(11, 5), (5, 6), (0, 5)], False),
    64: ("A2B10G10R10_UNORM_PACK32", 4, [(0, 10), (10, 10), (20, 10), (30, 2)], False),
    76: ("R16_SFLOAT", 2, [(0, 16)], True),
    83: ("R16G16_SFLOAT", 4, [(0, 16), (16, 16)], True),
    97: ("R16G16B16A16_SFLOAT", 8, [(0, 16), (16, 16), (32, 16), (48, 16)], True),
}
# The shader hands the tile buffer binary16. One tile code is an eighth-bit
# color for the byte formats and binary16 for the rest; a blend may lose one
# more unit of it in each of its two products and in the sum.
HALF = 2.0 ** -11


def half(v: float) -> float:
    return struct.unpack("<e", struct.pack("<e", v))[0]


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 2, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, format {w[8]}, stored {w[6]}"
    entries = [struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])]
    source = next(e for e in entries if e[0] == FLOATS)
    failures, counts, worst = [], Counter(), {}

    def color(x: int, y: int):
        return struct.unpack_from("<4f", data, source[5] + y * source[4] + 16 * x)

    for tag, fmt, width, height, pitch, offset, size, value in entries:
        if tag == FLOATS:
            continue
        name, bytes_, parts, is_float = FORMATS[fmt]
        if tag == FEATURES:
            counts[fmt, tag] += 1
            if value & (COLOR_ATTACHMENT | BLEND) != COLOR_ATTACHMENT | BLEND:
                failures.append(f"{name} features {value:#x}")
            continue
        raw = data[offset:offset + size]
        used = bytearray(size)
        for y in range(height):
            for x in range(width):
                at = GUARD + y * pitch + x * bytes_
                used[at:at + bytes_] = b"\1" * bytes_
                word = int.from_bytes(raw[at:at + bytes_], "little")
                src, dst = [half(v) for v in color(x, y)], list(CLEAR)
                if not is_float:
                    src = [min(max(v, 0.0), 1.0) for v in src]
                if len(parts) < 4:
                    dst[3] = 1.0
                for c, (position, bits) in enumerate(parts):
                    # The clear color is stored in the image's own texel first.
                    stored = half(dst[c]) if is_float else round(dst[c] * ((1 << bits) - 1)) / ((1 << bits) - 1)
                    slack = 0.0
                    if tag == PLAIN and 5 <= x < 16 and 3 <= y < 10:
                        want = SECOND[c]
                    elif tag == PLAIN or (tag == MASK and c in (0, 2)):
                        want = src[c]
                    elif tag == MASK:
                        want = stored
                    else:
                        if tag == OVER:
                            # The alpha equation of the proof is source times one.
                            a, b = src[c] * src[3], stored * (1 - src[3])
                        else:
                            alpha = dst[3] if len(parts) < 4 or is_float else round(dst[3] * 3) / 3
                            a, b = src[c] * alpha, stored * CONSTANT[c]
                        if c == 3:
                            a, b = src[3], 0.0
                        want = a + b
                        unit = 1 / 255 if bits <= 8 and fmt != 64 else HALF * max(abs(a), abs(b), abs(want), 2.0 ** -14)
                        slack = 3 * unit
                    if is_float:
                        got = struct.unpack("<e", struct.pack("<H", (word >> position) & 0xFFFF))[0]
                        error = abs(got - half(want))
                    else:
                        top = (1 << bits) - 1
                        got = ((word >> position) & top) / top
                        error = abs(got - min(max(want, 0.0), 1.0))
                        # Half a code of the target, and half of the tile's byte for the narrower ones.
                        slack += 0.5 / top + (0.5 / 255 if bits < 8 and fmt != 64 else 0) + HALF / 2
                    counts[fmt, tag] += 1
                    key = (fmt, tag)
                    worst[key] = max(worst.get(key, 0.0), error - slack)
                    if error > slack + 1e-9:
                        failures.append(f"{name} {NAMES[tag]} ({x},{y}) component {c}: {got:.6f} for {want:.6f}, slack {slack:.6f}")
        for i, flag in enumerate(used):
            if not flag and raw[i] != SENTINEL[i & 3]:
                failures.append(f"{name} {NAMES[tag]}: byte {i} outside the texels changed")
                break
    summary = Counter(" ".join(f.split("(")[0].split()) for f in failures)
    for line in failures[:12]:
        print("FAIL", line)
    for text, count in summary.most_common(20):
        print("COUNT", count, text)
    for fmt, (name, *_) in FORMATS.items():
        missing = [t for t in (FEATURES, PLAIN, MASK, OVER, FACTORS) if not counts[fmt, t]]
        assert failures or not missing, f"{name}: no result for tags {missing}"
    assert not failures, f"{len(failures)} of {sum(counts.values())} checks failed"
    return [f"{name}: " + ", ".join(f"{NAMES[t]} {counts[fmt, t]}" for t in NAMES) for fmt, (name, *_) in FORMATS.items()]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan native color targets PASS")


if __name__ == "__main__":
    main()
