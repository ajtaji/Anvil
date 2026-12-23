"""Judge the stored results of vulkanOrderedCommandsProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, S, SMALL = 0x31504656, 64, 32
MODES = ("step by step", "one command buffer", "two command buffers")
IMAGES = {1: "drawn image", 2: "its copy", 3: "its half-size copy"}
CLEAR = (64, 128, 191, 255)              # 0.25, 0.5, 0.75, 1 as RGBA8
RED, GREEN, BLUE, YELLOW = (255, 0, 0, 255), (0, 255, 0, 255), (0, 0, 255, 255), (255, 255, 0, 255)


def pictures() -> dict[int, list[tuple[int, ...]]]:
    """What the recorded commands mean, one after the other."""
    image = [CLEAR] * (S * S)
    for y in range(32):
        for x in range(16):
            image[(8 + y) * S + 8 + x] = (x * 9, y * 7, (y * 16 + x) & 255, 255)

    def rect(x0: int, y0: int, x1: int, y1: int, color: tuple[int, ...]) -> None:
        for y in range(y0, y1):
            image[y * S + x0:y * S + x1] = [color] * (x1 - x0)
    rect(4, 4, 28, 20, RED)
    rect(20, 12, 44, 36, GREEN)          # the draw after it, without instances, leaves nothing
    rect(40, 2, 62, 30, BLUE)
    copied = list(image)
    small = [image[(2 * y + 1) * S + 2 * x + 1] for y in range(SMALL) for x in range(SMALL)]
    rect(6, 34, 26, 60, YELLOW)
    return {1: image, 2: copied, 3: small}


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 9, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, result {w[3] - (w[3] >> 31 << 32)}, fault {w[4] - (w[4] >> 31 << 32)}, {MODES[w[8]]}"
    wanted, lines, seen = pictures(), [], set()
    for tag, mode, width, height, pitch, offset, size, _ in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        side = SMALL if tag == 3 else S
        assert (width, height, pitch, size) == (side, side, side * 4, side * side * 4), "wrong image size"
        bad = []
        for i, want in enumerate(wanted[tag]):
            got = tuple(data[offset + 4 * i:offset + 4 * i + 4])
            if got != want:
                bad.append(f"({i % side}, {i // side}) is {got}, not {want}")
        assert not bad, f"{MODES[mode]}, {IMAGES[tag]}: {len(bad)} of {side * side} texels are wrong: {'; '.join(bad[:3])}"
        lines.append(f"{MODES[mode]}, {IMAGES[tag]}: {side * side} texels exact")
        seen.add((tag, mode))
    assert seen == {(t, m) for t in IMAGES for m in range(3)}, f"only {sorted(seen)} reported"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan ordered commands PASS")


if __name__ == "__main__":
    main()
