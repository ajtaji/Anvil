"""Judge the stored results of vulkanFourOutputsProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
RECT = (5, 3, 37, 29)
COLOR, DEPTH = 1, 2
RGBA8, BGRA8 = 37, 44
INPUT = (0.8, 0.4, 0.2, 0.6)
OUTPUTS = (INPUT, (0.2, 1.0, 0.6, 0.4), (0.2, 0.4, 0.8, 0.6), (0.4, 0.2, 0.1, 0.3))
CLEARS = ((0.25, 0.5, 0.75, 1.0), (1.0, 0.0, 0.5, 1.0), (0.0, 1.0, 0.25, 0.5), (0.5, 0.5, 1.0, 1.0))
CONSTANTS = (0.25, 0.5, 0.75)
CASES = ("four outputs", "outputs 3 and 1 only", "blending with constants", "green and blue turned off",
         "four samples, resolved", "a pass with one target", "beside a flat depth range")


def drawn(case: int, target: int) -> tuple[float, ...]:
    source, clear = OUTPUTS[target], CLEARS[target]
    if case == 1 and target not in (1, 3):
        return clear
    if case == 2:
        return tuple(source[i] * CONSTANTS[i] + clear[i] * (1 - source[3]) for i in range(3)) + (source[3],)
    if case == 3:
        return (source[0], clear[1], clear[2], source[3])
    return source


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 7, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {CASES[w[8]]}"
    x0, y0, rw, rh = RECT
    lines, seen = [], set()
    for tag, name, width, height, pitch, offset, size, fmt in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        case, target = name >> 4, name & 15
        seen.add((tag, case, target))
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge == SENTINEL * (len(edge) // 4), "the readback changed bytes outside the image"
        bad, texel = [], pitch // width
        for y in range(height):
            for x in range(width):
                got = raw[GUARD + y * pitch + x * texel:][:texel]
                inside = x0 <= x < x0 + rw and y0 <= y < y0 + rh
                if tag == DEPTH:
                    good = int.from_bytes(got, "little") == (16384 if inside else 65535)
                else:
                    assert fmt == (BGRA8 if target & 1 else RGBA8), f"format {fmt}"
                    rgba = (got[2], got[1], got[0], got[3]) if fmt == BGRA8 else tuple(got)
                    want = drawn(case, target) if inside else CLEARS[target]
                    good = all(abs(g - v * 255) <= 1 for g, v in zip(rgba, want))
                if not good:
                    bad.append((x, y, got.hex()))
        what = "the depth" if tag == DEPTH else f"target {target}"
        assert not bad, f"{CASES[case]}, {what}: {len(bad)} wrong texels, the first {bad[:3]}"
        lines.append(f"{CASES[case]}: {what}, {width * height} texels")
    want = {(COLOR, c, t) for c in range(7) for t in range(1 if c == 5 else 4)} | {(DEPTH, 6, 0)}
    assert seen == want, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan four fragment outputs PASS")


if __name__ == "__main__":
    main()
