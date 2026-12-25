#!/usr/bin/env python3
"""The chrome's cache of TrueType glyphs: found by size, slot and generation, laid out in rows, uploaded once.

The production procedures and the real font code run between stand-ins, RaspberryPi4/Tests/truetype_chrome_cache_gate.pi4,
with the font Anvil brings, and once more with a fault in each of two places.
"""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, VULKAN, procedure_body

GATE = ROOT / "RaspberryPi4/Tests/truetype_chrome_cache_gate.pi4"
MARKER = ";@@NVC_CACHE_PROCS@@"
PROCEDURES = (
    "nvcFail", "nvcTTCacheBucket", "nvcTTCacheFind", "nvcTTCacheVacant", "nvcTTDirtyRectMark", "nvcTTCacheClear", "nvcTTAddGlyph",
    "nvcTTUploadCommitted", "NeonVkChromeWarmTrueTypeTextControls", "NeonVkChromeWarmTrueTypeText", "NeonVkChromeTTCacheReset",
)
FAULTS = (
    ("a slot's generation left out of the key", (("((generation & 1023) * 29)", "0"), ("nvcTTGen[entry] = generation And", ""))),
    ("a new row of glyphs forgotten", (("  nvcTTNextY = y\n", ""),)),
)


def main() -> int:
    gates = Gates(__doc__)
    chrome = (VULKAN / "neon_vk_chrome.pbi").read_text(encoding="utf-8-sig")
    gate = GATE.read_text(encoding="utf-8-sig")
    if gate.count(MARKER) != 1:
        raise AssertionError("the gate has no single place for the production procedures")
    program = gate.replace(MARKER, "\n\n".join(procedure_body(chrome, name) for name in PROCEDURES))
    with tempfile.TemporaryDirectory(prefix="anvil-chrome-cache-") as temp:
        gates.judge_text("chrome glyph cache", "chrome_cache", program, Path(temp), 50_000_000)
        for i, (label, changes) in enumerate(FAULTS):
            faulty = program
            for old, new in changes:
                if faulty.count(old) != 1:
                    raise AssertionError(f"{label}: its place in the production code changed")
                faulty = faulty.replace(old, new)
            gates.judge_text(f"chrome glyph cache with {label}", f"chrome_cache_{i + 1}", faulty, Path(temp), 50_000_000, faulty=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
