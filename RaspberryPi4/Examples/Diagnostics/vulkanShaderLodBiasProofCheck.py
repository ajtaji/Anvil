"""Judge the stored colors of vulkanShaderLodBiasProof.pi4: which mip level was read."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD, W = 0x31504656, 64, 32
# shader bias, sampler bias, level of detail once clamped to the four levels
CASES = [(0, 0, 0), (1, 0, 1), (2, 0, 2), (3, 0, 3), (1, 1, 2), (2, -1, 1), (-1, 2, 1), (14, 0, 3), (-14, 0, 0), (0.5, 0, 0.5), (1.5, 0, 1.5)]


def level(k: int) -> list[float]:
    return [20 * (k + 1) / 127, (100 - 20 * k) / 127, (8 << k) / 127, 1.0]


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 4, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, case {w[8]}"
    lines, failures, drawn = [], [], 0
    for tag, _, width, height, pitch, offset, _, value in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        if tag == 1:
            limit = struct.unpack("<f", struct.pack("<I", value))[0]
            lines.append(f"maxSamplerLodBias {limit}")
            if limit < 2:
                failures.append("maxSamplerLodBias is below the 2.0 Vulkan requires")
        if tag != 2:
            continue
        shader, sampler, lod = CASES[value]
        low, part = int(lod), lod - int(lod)
        want = [a * (1 - part) + b * part for a, b in zip(level(low), level(min(low + 1, 3)))]
        # A whole level is exact to binary16; a blend of two has four bits of weight.
        slack = 2.0 ** -11 if part == 0 else 1 / 16
        bad = 0
        for y in range(height):
            for x in range(width):
                got = struct.unpack_from("<4e", data, offset + GUARD + y * pitch + 8 * x)
                bad += any(abs(g - v) > slack * (1 if part == 0 else abs(a - b)) + 2.0 ** -11 for g, v, a, b in zip(got, want, level(low), level(min(low + 1, 3))))
        drawn += 1
        lines.append(f"shader {shader:+g}, sampler {sampler:+g}: level {lod:g}, {width * height - bad} of {width * height} pixels")
        if bad:
            failures.append(f"case {value}: {bad} wrong pixels, the first is {struct.unpack_from('<4e', data, offset + GUARD)} for {want}")
    for line in failures:
        print("FAIL", line)
    assert not failures and drawn == len(CASES), f"{len(failures)} failures, {drawn} of {len(CASES)} draws"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan shader LOD bias PASS")


if __name__ == "__main__":
    main()
