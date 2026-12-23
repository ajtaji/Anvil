"""Judge the stored results of vulkanStageInterfaceProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
W, H = 64, 48
FLAT, LINEAR = 14, 13
# per case: its name, the attribute and decoration behind each output Location,
# the Location and component behind each channel, does W vary
CASES = (
    ('smooth', {0: (1, 0)}, [(0, 0), (0, 1), (0, 2), (0, 3)], 1),
    ('no perspective', {0: (1, 13)}, [(0, 0), (0, 1), (0, 2), (0, 3)], 1),
    ('flat', {0: (2, 14)}, [(0, 0), (0, 1), (0, 2), (0, 3)], 1),
    ('second input read first', {1: (3, 0), 0: (1, 0)}, [(1, 0), (1, 1), (0, 0), (0, 1)], 1),
    ('inputs 3 and 1 of four outputs', {0: (1, 0), 1: (2, 0), 2: (3, 0), 3: (1, 0)}, [(1, 0), (1, 1), (3, 0), (1, 2)], 1),
    ('sixteen components, part 0', {0: (1, 0), 1: (3, 0), 2: (2, 0), 3: (1, 0)}, [(0, 0), (1, 0), (2, 0), (3, 3)], 1),
    ('sixteen components, part 1', {0: (1, 0), 1: (3, 0), 2: (2, 0), 3: (1, 0)}, [(0, 1), (1, 1), (2, 1), (3, 2)], 1),
    ('sixteen components, part 2', {0: (1, 0), 1: (3, 0), 2: (2, 0), 3: (1, 0)}, [(0, 2), (1, 2), (2, 2), (3, 1)], 1),
    ('sixteen components, part 3', {0: (1, 0), 1: (3, 0), 2: (2, 0), 3: (1, 0)}, [(0, 3), (1, 3), (2, 3), (3, 0)], 1),
    ('smooth, flat and linear together', {0: (1, 0), 1: (2, 14), 2: (3, 13)}, [(0, 0), (1, 0), (2, 1), (0, 1)], 1),
    ('three components at a constant W', {0: (1, 0), 1: (2, 0)}, [(0, 0), (0, 1), (0, 2), (1, 0)], 0),
)


def vertex(i: int) -> tuple[float, dict[int, tuple[float, ...]]]:
    right, low = (0b011010 >> i) & 1, (0b110100 >> i) & 1
    return 3.0 if right else 1.0, {
        1: (right, low, 1 - right, 1),
        2: ((20 + 30 * i) / 255, (200 - 25 * i) / 255, (10 + 40 * i) / 255, (250 - 20 * i) / 255),
        3: (low, right, right / 2, 0.25),
    }


def expected(case: int, x: int, y: int) -> list[float]:
    _, outputs, picks, varies = CASES[case]
    sx, sy = (x + 0.5) / W, (y + 0.5) / H
    if sx + sy < 1:
        corners, share = (0, 1, 2), (1 - sx - sy, sx, sy)
    else:
        corners, share = (3, 4, 5), (1 - sy, sx + sy - 1, 1 - sx)
    color = []
    for location, component in picks:
        attribute, how = outputs[location]
        points = [vertex(i) for i in corners]
        values = [p[1][attribute][component] for p in points]
        if how == FLAT:
            color.append(values[0])
            continue
        weight = [s / (p[0] if varies and how != LINEAR else 1) for s, p in zip(share, points)]
        color.append(sum(a * b for a, b in zip(weight, values)) / sum(weight))
    return color


def validate(data: bytes, slack: float = 1.0) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 9, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {CASES[w[8]][0]}"
    lines, seen = [], set()
    for tag, case, width, height, pitch, offset, size, _ in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        seen.add(case)
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge == SENTINEL * (len(edge) // 4), "the readback changed bytes outside the image"
        bad, worst = [], 0.0
        for y in range(height):
            for x in range(width):
                got = raw[GUARD + y * pitch + x * 4:][:4]
                off = max(abs(g - v * 255) for g, v in zip(got, expected(case, x, y)))
                worst = max(worst, off)
                if off > slack:
                    bad.append((x, y, got.hex()))
        assert not bad, f"{CASES[case][0]}: {len(bad)} wrong pixels, off by up to {worst:.1f}, the first {bad[:3]}"
        lines.append(f"{CASES[case][0]}: {width * height} pixels, none off by more than {worst:.2f} of 255")
    assert seen == set(range(len(CASES))), f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan stage interface PASS")


if __name__ == "__main__":
    main()
