#!/usr/bin/env python3
"""Focused public tiled-rectangle copy gate on the AArch64 test backend."""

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
    source = gate.GATES / "vulkan_tiled_rect_copy_gate.pi4"
    image = gate.compile_one(compiler, source,
                                 "anvil_vk_tiled_rect_copy_gate.img",
                                 gate.LOAD, gate.STACK)
    _cpu, result, steps = gate.execute(a64, image)
    if result != 0:
        print(f"vulkan_tiled_rect_copy_check: FAIL - checkpoint {result} "
              f"after {steps:,} A64 instructions")
        return 1
    print(f"vulkan_tiled_rect_copy_check: PASS - partial tiled rectangle, "
          f"capability, alignment, alias, tile-range, whole-stream and TFU-independence "
          f"checks over {steps:,} A64 instructions")
    print(f"  compiler SHA-256 {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
