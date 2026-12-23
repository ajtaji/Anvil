"""Judge the stored results of vulkanShaderSampleMaskProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, GUARD = 0x31504656, 64
SENTINEL = struct.pack("<I", 0x2A59D7ED)
COLOR, DEPTH, COUNT = 1, 2, 3
CLEAR, NEAR, FAR = (0, 1, 0.5, 1), (1, 0, 0, 1), (1, 1, 1, 1)
# samples, the mask the shader writes, the pipeline's mask, does the shader write a color, and the text
CASES = (
    (4, 0, 15, True, "four samples, mask 0"), (4, 1, 15, True, "four samples, mask 1"), (4, 6, 15, True, "four samples, mask 6"),
    (4, 15, 15, True, "four samples, mask 15"), (4, 16, 15, True, "four samples, mask 16: no such sample"),
    (4, 13, 15, True, "four samples, mask 13 from the block's second integer"), (4, 5, 15, True, "four samples, mask 5 from a constant"),
    (4, 6, 3, True, "four samples, mask 6 and the pipeline's 3"), (1, 0, 1, True, "one sample, mask 0"), (1, 1, 1, True, "one sample, mask 1"),
    (1, 2, 1, True, "one sample, mask 2: not its bit"), (1, -1, 1, True, "one sample, every bit"),
    (4, 7, 15, False, "four samples, mask 7 and no color"),
)


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 8, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {CASES[w[8]][4]}"
    lines, seen = [], set()
    for tag, name, width, height, pitch, offset, size, value in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        samples, mask, pipeline, colored, text = CASES[name]
        seen.add((tag, name))
        near = bin(mask & pipeline & (2 ** samples - 1)).count("1")        # samples the first draw keeps
        if tag == COUNT:
            assert value == near * width * height, f"{text}: {value} samples counted, {near * width * height} expected"
            lines.append(f"{text}: {value} samples counted")
            continue
        raw = data[offset:offset + size]
        edge = raw[:GUARD] + raw[GUARD + pitch * height:]
        assert edge == SENTINEL * (len(edge) // 4), "the readback changed bytes outside the image"
        texel, body = pitch // width, raw[GUARD:GUARD + pitch * height]
        if tag == COLOR:
            front = NEAR if colored else CLEAR
            want = [255 * (near * f + (samples - near) * b) / samples for f, b in zip(front, FAR)]
            bad = [(i % width, i // width, body[4 * i:4 * i + 4].hex()) for i in range(width * height) if any(abs(g - v) > 1 for g, v in zip(body[4 * i:], want))]
        else:
            want = 16384 if near else 32768
            bad = [(i % width, i // width, v) for i, v in enumerate(struct.unpack(f"<{width * height}H", body)) if abs(v - want) > 1]
        what = "colors" if tag == COLOR else "depths"
        assert not bad, f"{text}: {len(bad)} wrong {what}, the first {bad[:3]}"
        lines.append(f"{text}: {width * height} {what}")
    want = {(t, c) for c in range(len(CASES)) for t in ((COLOR, COUNT) if CASES[c][0] == 4 else (COLOR, COUNT, DEPTH))}
    assert seen == want, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan sample mask PASS")


if __name__ == "__main__":
    main()
