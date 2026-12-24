#!/usr/bin/env python3
"""Focused public command and AArch64 ABI gate for ordered attachment clears."""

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

    public_source = gate.GATES / "vulkan_clear_attachments_gate.pi4"
    image = gate.compile_one(compiler, public_source,
                                 "anvil_vk_clear_attachments_gate.img",
                                 gate.LOAD, gate.STACK)
    _cpu, result, steps = gate.execute(a64, image)
    failures = []
    if result != 0:
        failures.append(f"public clear fixture returned checkpoint {result}")

    abi_source = gate.GATES / "vulkan_clear_abi_gate.pi4"
    abi_image = gate.compile_one(compiler, abi_source,
                                     "anvil_vk_clear_abi_gate.img",
                                     gate.LOAD, gate.STACK)
    _abi_cpu, abi_result, abi_steps = gate.execute(a64, abi_image)
    if abi_result != 0:
        failures.append(f"AArch64 record size/offset ABI: got {abi_result}, expected 0")

    if failures:
        print("vulkan_clear_attachments_check: FAIL")
        for failure in failures:
            print("  " + failure)
        return 1
    print(f"vulkan_clear_attachments_check: PASS - 2 fixtures over "
          f"{steps + abi_steps:,} executed A64 instructions")
    print(f"  compiler SHA-256 {digest}")
    print("  public clear-only, capability-off, ordered clear/clear, malformed rectangle, and ABI")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
