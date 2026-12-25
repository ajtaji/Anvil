#!/usr/bin/env python3
"""The resident chrome's rebind to another target: refused as a whole or done as a whole, at all four rotations.

The production procedures run between stand-ins, RaspberryPi4/Tests/neon_vk_chrome_rebind_gate.pi4. With --mutate the same
gate runs with a fault put into each of three of them.
"""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, VULKAN, procedure_body

GATE = ROOT / "RaspberryPi4/Tests/neon_vk_chrome_rebind_gate.pi4"
MUTATIONS = (
    ("a pitch too small for a row", "pitch < physicalW * 4", "pitch < physicalW * 3"),
    ("a wrong rotation", "tx = nvcLogicalH - y : ty = x", "tx = nvcLogicalH + y : ty = x"),
    ("the physical size as the logical one", "nvcWidth = logicalW : nvcHeight = logicalH", "nvcWidth = physicalW : nvcHeight = physicalH"),
)


def main() -> int:
    gates = Gates(__doc__, "--mutate")
    production = (VULKAN / "neon_vk_chrome.pbi").read_text(encoding="utf-8-sig")
    gate = GATE.read_text(encoding="utf-8-sig")
    for marker, name in (("@PRODUCTION_VERTEX@", "nvcVertex"), ("@PRODUCTION_SCISSOR@", "NeonVkChromeScissorSet"),
                         ("\n@PRODUCTION_REBIND@\n", "NeonVkChromeRebind")):
        if gate.count(marker) != 1:
            raise AssertionError(f"the gate has no single place for {name}")
        gate = gate.replace(marker, "\n" + procedure_body(production, name) + "\n")
    with tempfile.TemporaryDirectory(prefix="anvil-rebind-") as temp:
        gates.judge_text("chrome rebind", "chrome_rebind", gate, Path(temp))
        for i, (label, old, new) in enumerate(MUTATIONS if gates.options.mutate else ()):
            if gate.count(old) != 1:
                raise AssertionError(f"{label}: its place in the production code changed")
            gates.judge_text(f"chrome rebind with {label}", f"chrome_rebind_{i + 1}", gate.replace(old, new), Path(temp), faulty=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
