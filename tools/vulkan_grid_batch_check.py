#!/usr/bin/env python3
"""The chrome's grid of glyphs: placed in cells of any size, reserved as a whole, drawn in one piece per colour.

The production procedures run between stand-ins, RaspberryPi4/Tests/vulkan_grid_batch_gate.pi4, and once more with a
fault in each of two of them.
"""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, VULKAN, procedure_body

GATE = ROOT / "RaspberryPi4/Tests/vulkan_grid_batch_gate.pi4"
MARKER = ";@@GRID_BATCH_PROCS@@"
PROCEDURES = (
    "nvcBudgetCan", "nvcBudgetVertices", "NeonVkChromeGridBatchBegin", "NeonVkChromeGridBatchReserve", "nvcGridGlyphAppend",
    "NeonVkChromeGridGlyphAppend", "NeonVkChromeGridBatchFlush", "NeonVkChromeGridBatchEnd",
)
FAULTS = (
    ("a glyph's texture cut to its cell", "u1 = GraphicsF32RatioBits(nvcTTX[entry] + nvcTTW[entry], nvcAtlasW)", "u1 = GraphicsF32RatioBits(nvcTTX[entry] + glyphW, nvcAtlasW)"),
    ("the capacity asked for at creation ignored", "nvcVertices > (nvcMaxVertexQuads - neededQuads) * 6", "nvcVertices > (#NEON_VK_CHROME_MAX_VERTEX_QUADS - neededQuads) * 6"),
)


def main() -> int:
    gates = Gates(__doc__)
    chrome = (VULKAN / "neon_vk_chrome.pbi").read_text(encoding="utf-8-sig")
    gate = GATE.read_text(encoding="utf-8-sig")
    if gate.count(MARKER) != 1:
        raise AssertionError("the gate has no single place for the production procedures")
    program = gate.replace(MARKER, "\n\n".join(procedure_body(chrome, name) for name in PROCEDURES))
    with tempfile.TemporaryDirectory(prefix="anvil-vulkan-grid-batch-") as temp:
        gates.judge_text("chrome grid batch", "grid_batch", program, Path(temp), 20_000_000)
        for i, (label, old, new) in enumerate(FAULTS):
            if program.count(old) != 1:
                raise AssertionError(f"{label}: its place in the production code changed")
            gates.judge_text(f"chrome grid batch with {label}", f"grid_batch_{i + 1}", program.replace(old, new), Path(temp), 20_000_000, faulty=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
