"""Judge the stored results of vulkanFlatDepthProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
COLOR, DEPTH, REFUSED = 1, 2, 3
W, H = 64, 48
CLEAR = (64, 128, 191, 255)              # 0.25, 0.5, 0.75, 1 as RGBA8
A, B, C, D = (255, 0, 0, 255), (0, 255, 0, 255), (0, 0, 255, 255), (255, 255, 255, 255)
# per case: is depth tested, then its draws: color, minDepth, maxDepth, rows
CASES = (
    ("static range at 0.25", True, ((A, 0.25, 0.25, H),)),
    ("static range at 0", True, ((A, 0.0, 0.0, H),)),
    ("static range at 1", True, ((A, 1.0, 1.0, H),)),
    ("static range at 0.5, w = 2", True, ((A, 0.5, 0.5, H),)),
    ("dynamic ranges 0.6, 0.7, 0 to 1 and 0.3", True, ((A, 0.6, 0.6, H), (B, 0.7, 0.7, H), (C, 0.0, 1.0, H), (D, 0.3, 0.3, H // 2))),
    ("four samples, dynamic ranges 0.25, 0.26 and 0.2", True, ((A, 0.25, 0.25, H), (B, 0.26, 0.26, H), (C, 0.2, 0.2, H // 2))),
    ("static range at 0.25 without a depth test", False, ((A, 0.25, 0.25, H),)),
)
REFUSALS = ("a range that is narrow but not flat", "a flat range with depth bias")
FEATURE_NOT_PRESENT = -8


def expected(case: int, x: int, y: int) -> tuple[tuple[int, ...], int, int]:
    """The color, the D16 depth and by how much that depth may differ."""
    color, depth, slack = CLEAR, 65535, 0
    z = -0.5 + 2 * (x + 0.5) / W          # z/w at the pixel's center; the planes fall between pixels
    for draw, low, high, rows in CASES[case][2]:
        if not 0 <= z <= 1 or y >= rows:
            continue
        new = round((low + z * (high - low)) * 65535)
        if CASES[case][1]:
            if new > depth:
                continue
            depth, slack = new, int(low != high)
        color = draw
    return color, depth, slack


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 6, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {CASES[w[8]][0]}"
    lines, seen = [], set()
    for tag, name, width, height, pitch, offset, size, value in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        seen.add((tag, name))
        if tag == REFUSED:
            assert value - (value >> 31 << 32) == FEATURE_NOT_PRESENT, f"{REFUSALS[name]}: result {value - (value >> 31 << 32)}"
            lines.append(f"{REFUSALS[name]}: refused")
            continue
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge == SENTINEL * (len(edge) // 4), "the readback changed bytes outside the image"
        bad, texel = [], pitch // width
        for y in range(height):
            for x in range(width):
                got = raw[GUARD + y * pitch + x * texel:][:texel]
                color, depth, slack = expected(name, x, y)
                good = tuple(got) == color if tag == COLOR else abs(int.from_bytes(got, "little") - depth) <= slack
                if not good:
                    bad.append((x, y, got.hex()))
        what = "colors" if tag == COLOR else "depths"
        assert not bad, f"{CASES[name][0]}: {len(bad)} wrong {what}, the first {bad[:3]}"
        lines.append(f"{CASES[name][0]}: {width * height} {what}")
    want = {(COLOR, c) for c in range(7)} | {(DEPTH, c) for c in range(7) if c != 5} | {(REFUSED, 0), (REFUSED, 1)}
    assert seen == want, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan flat depth range PASS")


if __name__ == "__main__":
    main()
