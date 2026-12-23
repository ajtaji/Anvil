"""Judge the stored colors of vulkanTexelBufferProof.pi4.

Each buffer texel is decoded here from its format's definition and compared
with the color the shader's fetch put into the target.
"""
from __future__ import annotations

import argparse
import math
import struct
from collections import Counter
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
FEATURES, TEXELS, FETCHED = 1, 2, 3
RGBA16F, RGBA8 = 97, 37
# name, bytes, coding, bits of each component, order of the components in the texel
FORMATS = {
    9: ("R8_UNORM", 1, "u", (8,), "R"), 10: ("R8_SNORM", 1, "s", (8,), "R"),
    16: ("R8G8_UNORM", 2, "u", (8, 8), "RG"), 17: ("R8G8_SNORM", 2, "s", (8, 8), "RG"),
    37: ("R8G8B8A8_UNORM", 4, "u", (8,) * 4, "RGBA"), 38: ("R8G8B8A8_SNORM", 4, "s", (8,) * 4, "RGBA"),
    44: ("B8G8R8A8_UNORM", 4, "u", (8,) * 4, "BGRA"), 51: ("A8B8G8R8_UNORM_PACK32", 4, "u", (8,) * 4, "RGBA"),
    52: ("A8B8G8R8_SNORM_PACK32", 4, "s", (8,) * 4, "RGBA"), 64: ("A2B10G10R10_UNORM_PACK32", 4, "u", (10, 10, 10, 2), "RGBA"),
    76: ("R16_SFLOAT", 2, "f", (16,), "R"), 83: ("R16G16_SFLOAT", 4, "f", (16, 16), "RG"),
    97: ("R16G16B16A16_SFLOAT", 8, "f", (16,) * 4, "RGBA"), 100: ("R32_SFLOAT", 4, "f", (32,), "R"),
    103: ("R32G32_SFLOAT", 8, "f", (32, 32), "RG"), 109: ("R32G32B32A32_SFLOAT", 16, "f", (32,) * 4, "RGBA"),
    122: ("B10G11R11_UFLOAT_PACK32", 4, "p", (11, 11, 10), "RGB"),
}


def small_float(raw: int, bits: int) -> float:
    mantissa = bits - 5
    e, m = raw >> mantissa, raw & ((1 << mantissa) - 1)
    if e == 31:
        return math.nan if m else math.inf
    return math.ldexp(m / (1 << mantissa) + (1 if e else 0), max(e, 1) - 15)


def decode(fmt: int, texel: bytes) -> list[float]:
    _, _, code, widths, order = FORMATS[fmt]
    word, shift, out = int.from_bytes(texel, "little"), 0, {"R": 0.0, "G": 0.0, "B": 0.0, "A": 1.0}
    for lane, bits in zip(order, widths):
        raw = (word >> shift) & ((1 << bits) - 1)
        shift += bits
        if code == "u":
            v = raw / ((1 << bits) - 1)
        elif code == "s":
            v = max((raw - (1 << bits) if raw >> (bits - 1) else raw) / ((1 << (bits - 1)) - 1), -1.0)
        elif code == "p":
            v = small_float(raw, bits)
        else:
            v = struct.unpack("<e" if bits == 16 else "<f", raw.to_bytes(bits // 8, "little"))[0]
        out[lane] = v
    return [out[lane] for lane in "RGBA"]


def half(v: float) -> float:
    try:
        return struct.unpack("<e", struct.pack("<e", v))[0]
    except OverflowError:
        return math.copysign(math.inf, v)


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 3, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, format {w[8]:#x}, stored {w[6]}"
    entries = [struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])]
    texels, failures, counts, lines = None, [], Counter(), []
    for tag, fmt, width, height, pitch, offset, size, value in entries:
        if tag == FEATURES:
            if not value & 8:
                failures.append(f"{FORMATS[fmt][0]} buffer features {value:#x}")
            counts["features"] += 1
        elif tag == TEXELS:
            texels = (fmt, width * height, data[offset:offset + size])
        elif tag == FETCHED:
            source, count, raw = texels
            name, size_, *_ = FORMATS[source]
            assert value == source and count == width * height
            wide = 8 if fmt == RGBA16F else 4
            for i in range(count):
                x, y = i % width, i // width
                want = decode(source, raw[i * size_:(i + 1) * size_])
                at = offset + GUARD + y * pitch + x * wide
                if fmt == RGBA16F:
                    got = struct.unpack_from("<4e", data, at)
                    good = all((math.isnan(g) and math.isnan(v)) or g == half(v) or abs(g - half(v)) <= abs(half(v)) * 2.0 ** -10 and FORMATS[source][2] in "us" for g, v in zip(got, want))
                else:
                    got = struct.unpack_from("<4B", data, at)
                    good = all(abs(g - min(max(v, 0), 1) * 255) <= 0.57 for g, v in zip(got, want))
                counts[name] += 1
                if not good:
                    failures.append(f"{name} texel {i}: {got} for {want}")
            lines.append(f"{name}: {count} texels")
    for line in failures[:12]:
        print("FAIL", line)
    print("COUNT", dict(Counter(f.split()[0] for f in failures))) if failures else None
    assert not failures, f"{len(failures)} of {sum(counts.values())} checks failed"
    assert len(lines) == 18, f"{len(lines)} of 18 draws reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan uniform texel buffers PASS")


if __name__ == "__main__":
    main()
