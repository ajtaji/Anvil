"""Judge the stored depth images of vulkanDepthStencilClearsProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC = 0x31504656
D16, X8D24, D24S8 = 124, 125, 129
NAMES = {D16: "D16", X8D24: "X8_D24", D24S8: "D24_S8"}
FIRST, DRAW, STENCIL, BOTH = (3, 1, 19, 33), (5, 3, 25, 29), (17, 9, 18, 11), (25, 15, 16, 20)


def inside(rect: tuple[int, ...], x: int, y: int) -> bool:
    return rect[0] <= x < rect[0] + rect[2] and rect[1] <= y < rect[1] + rect[3]


def expected(x: int, y: int, sample: int, samples: int) -> tuple[float, int]:
    depth, stencil = 0.7, 0x5A
    if inside(FIRST, x, y):
        depth = 0.25
    # The sample mask of the pipelines with four samples lets the first one through.
    if inside(DRAW, x, y) and (samples == 1 or sample == 0):
        depth, stencil = 0.5, 0x77
    if inside(STENCIL, x, y):
        stencil = 0x33
    if inside(BOTH, x, y):
        depth, stencil = 0.7, 0xC1
    return depth, stencil


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 10, "wrong report markers"
    lines, faults, seen = [], [], set()
    for targets, fmt, width, height, pitch, offset, size, samples in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        scale = 2 if samples == 4 else 1
        assert (width, height, size) == (64 * scale, 48 * scale, pitch * 48 * scale), "wrong image size"
        seen.add((fmt, samples, targets))
        title, bad, texel = f"{NAMES[fmt]}, {samples} samples, {targets} color targets", [], 2 if fmt == D16 else 4
        codes: dict[float, set[int]] = {}
        for y in range(height):
            for x in range(width):
                word = int.from_bytes(data[offset + y * pitch + x * texel:][:texel], "little")
                depth, stencil = expected(x // scale, y // scale, x % scale + 2 * (y % scale), samples)
                top = 65535 if fmt == D16 else 0xFFFFFF
                got = word if fmt == D16 else word >> 8
                # A depth becomes one of the two codes next to it, and always the same one, whether
                # the load of the pass or a rectangle cleared it.
                exact = struct.unpack("<f", struct.pack("<f", depth))[0] * top
                good = -1 < got - exact < 1
                codes.setdefault(depth, set()).add(got)
                if fmt == D24S8:
                    good = good and word & 255 == stencil
                if not good:
                    bad.append((x, y, hex(word), depth, hex(stencil)))
        if bad:
            faults.append(f"{title}: {len(bad)} of {width * height} samples wrong, the first {bad[:3]}")
        if any(len(found) > 1 for found in codes.values()):
            faults.append(f"{title}: one depth has several codes, {codes}")
        lines.append(f"{title}: {width * height} samples, " + ", ".join(f"{d} is {min(c):#x}" for d, c in sorted(codes.items())))
    if w[1]:
        faults.append(f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, {w[8] >> 4} samples, {w[8] & 15} color targets")
    assert not faults, "\n".join(faults)
    assert seen == {(f, s, t) for f in NAMES for s in (1, 4) for t in (1, 4)}, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan depth and stencil clears PASS")


if __name__ == "__main__":
    main()
