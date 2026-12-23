"""Judge the stored results of vulkanEmptyFragmentProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
RECT = (5, 3, 37, 29)
COLOR, DEPTH, COUNT = 1, 2, 3
CLEAR = bytes((64, 128, 191, 255))       # 0.25, 0.5, 0.75, 1 as RGBA8
KINDS = ("color target", "depth target", "no attachment")
PASSED = ("", " (vec2 passed)")


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 5, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {KINDS[w[8]]}{PASSED[w[9]]}"
    x0, y0, rw, rh = RECT
    lines, seen = [], set()
    for tag, fmt, width, height, pitch, offset, size, value in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        if tag == COUNT:
            name = KINDS[fmt & 3] + PASSED[fmt >> 2]
            assert value == rw * rh, f"{name}: {value} samples counted, {rw * rh} drawn"
            lines.append(f"{name}: {value} samples counted")
            seen.add((tag, fmt))
            continue
        name = KINDS[tag - 1] + PASSED[value]
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge == SENTINEL * (len(edge) // 4), "the readback changed bytes outside the image"
        bad, texel = [], pitch // width
        for y in range(height):
            for x in range(width):
                got = raw[GUARD + y * pitch + x * texel:][:texel]
                inside = x0 <= x < x0 + rw and y0 <= y < y0 + rh
                if tag == COLOR:
                    good = got == CLEAR
                else:
                    depth = int.from_bytes(got, "little")
                    good = abs(depth - 0.25 * 65535) <= 1 if inside else depth == 65535
                if not good:
                    bad.append((x, y, got.hex()))
        assert not bad, f"{name}: {len(bad)} wrong texels, the first {bad[:3]}"
        lines.append(f"{name}: {width * height} texels, " + ("all still the clear color" if tag == COLOR else f"0.25 in the {rw} by {rh} rectangle and 1.0 outside"))
        seen.add((tag, value))
    assert seen == {(COLOR, 0), (DEPTH, 0), (COLOR, 1), (DEPTH, 1)} | {(COUNT, k + 4 * p) for k in range(3) for p in range(2)}, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan empty fragment shader PASS")


if __name__ == "__main__":
    main()
