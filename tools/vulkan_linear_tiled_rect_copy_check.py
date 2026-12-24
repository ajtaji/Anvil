#!/usr/bin/env python3
"""Focused public linear-to-tiled rectangle gate on the AArch64 test backend."""

from __future__ import annotations

import argparse
import hashlib

import vulkan_gate_run as gate


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--compiler", required=True)
    args = parser.parse_args()
    compiler = gate.locate_compiler(args.compiler)
    digest = hashlib.sha256(compiler.read_bytes()).hexdigest().upper()
    a64 = gate.load_interpreter(gate.ROOT / "tools" / "a64" / "a64_interp.py")
    total = 0
    for stem in ("vulkan_linear_tiled_rect_copy_gate",):
        source = gate.GATES / (stem + ".pi4")
        image = gate.compile_one(compiler, source, "anvil_" + stem + ".img", gate.LOAD, gate.STACK)
        _cpu, result, steps = gate.execute(a64, image)
        if result != 0:
            print(f"vulkan_linear_tiled_rect_copy_check: FAIL - {stem} checkpoint {result} after {steps:,} A64 instructions")
            return 1
        total += steps
    print(f"vulkan_linear_tiled_rect_copy_check: PASS - public cap, arbitrary linear XY and DMA tile limit over {total:,} A64 instructions")
    print(f"  compiler SHA-256 {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
