"""Judge the stored results of vulkanCommandPoolsProof.pi4."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

MAGIC, WORDS, ROUNDS, HELD, EMPTY = 0x31504656, 1024, 700, 300, 0xFFFFFFFF


def text(data: bytes, w: tuple[int, ...]) -> str:
    """What the driver said about the failure."""
    for i in range(w[6]):
        tag, *_, offset, size, _ = struct.unpack_from("<8I", data, 64 + 32 * i)
        if tag == 255:
            return data[offset:offset + size].decode("ascii", "replace")
    return "it said nothing"


def validate(data: bytes) -> list[str]:
    w = struct.unpack_from("<16I", data)
    assert w[0] == MAGIC and w[15] == MAGIC and w[2] == 21, "wrong report markers"
    assert w[1] == 0, f"the program stopped at step {w[1]}, pool {w[8]}, result {w[3] - (w[3] >> 31 << 32)}: {text(data, w)}"
    wanted = {1: [n * 3 + 1 if n < ROUNDS else EMPTY for n in range(WORDS)],
              2: [n * 5 + 2 if n < HELD and n % 2 == 0 else EMPTY for n in range(WORDS)]}
    names = {1: f"{ROUNDS} pools one after another", 2: f"{HELD} pools at the same time"}
    lines = []
    for tag, _, width, _, _, offset, size, _ in (struct.unpack_from("<8I", data, 64 + 32 * i) for i in range(w[6])):
        assert (width, size) == (WORDS, WORDS * 4), "wrong size"
        got = struct.unpack_from(f"<{WORDS}I", data, offset)
        bad = [f"word {n} is {g:#x}, not {want:#x}" for n, (g, want) in enumerate(zip(got, wanted.pop(tag))) if g != want]
        assert not bad, f"{names[tag]}: {len(bad)} words are wrong: {'; '.join(bad[:3])}"
        lines.append(f"{names[tag]}: every word is right")
    assert not wanted, f"no result for {', '.join(names[t] for t in wanted)}"
    return lines


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    for line in validate(ap.parse_args().report.read_bytes()):
        print(line)
    print("Pi 4 Vulkan command pools PASS")


if __name__ == "__main__":
    main()
