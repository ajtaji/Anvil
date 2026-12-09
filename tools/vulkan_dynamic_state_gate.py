#!/usr/bin/env python3
"""Emitted regression for Vulkan's packed 32-bit dynamic-state enum array."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import tempfile

import vulkan_resource_check as harness
from pmf_compiler import resolve_compiler

ROOT = Path(__file__).resolve().parents[1]
PIPELINE = ROOT / "Anvil/Graphics/Vulkan/vk_pipeline.pbi"
CORE_TYPES = 'XIncludeFile "Anvil/Graphics/Vulkan/vk_core_1_0.pbi"'
MARKER = "; @PRODUCTION_DYNAMIC_STATE_VALIDATOR@"


def fixture(array_type: str, expect_success: bool) -> str:
    expected = "#VK_SUCCESS" if expect_success else "#ANVIL_VK_ERR_UNSUPPORTED"
    output_checks = (
        "  If mask <> $1FF : ProcedureReturn 2 : EndIf\n"
        if expect_success else ""
    )
    return f'''{CORE_TYPES}
#ANVIL_VK_ERR_ARGS = -20001
#ANVIL_VK_ERR_UNSUPPORTED = -20005

Procedure.i avkFault(code.i, text.i)
  ProcedureReturn code
EndProcedure

{MARKER}

Procedure.i Main()
  Dim dynStates.{array_type}[9]
  Define ds.VkPipelineDynamicStateCreateInfo
  Define mask.i, rc.i
  dynStates[0] = #VK_DYNAMIC_STATE_VIEWPORT
  dynStates[1] = #VK_DYNAMIC_STATE_SCISSOR
  dynStates[2] = #VK_DYNAMIC_STATE_LINE_WIDTH
  dynStates[3] = #VK_DYNAMIC_STATE_BLEND_CONSTANTS
  dynStates[4] = #VK_DYNAMIC_STATE_DEPTH_BIAS
  dynStates[5] = #VK_DYNAMIC_STATE_STENCIL_REFERENCE
  dynStates[6] = #VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK
  dynStates[7] = #VK_DYNAMIC_STATE_DEPTH_BOUNDS
  dynStates[8] = #VK_DYNAMIC_STATE_STENCIL_WRITE_MASK
  ds\\sType = #VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO
  ds\\dynamicStateCount = 9
  ds\\pDynamicStates = @dynStates[0]
  rc = avkPipeDynamicState(@ds, @mask)
  If rc <> {expected} : ProcedureReturn 1 : EndIf
{output_checks}  ProcedureReturn 0
EndProcedure
'''


def build_and_run(compiler: Path, work: Path, name: str, source: str,
                  expected: int) -> int:
    fixture_path = work / f"{name}.pi4"
    fixture_path.write_text(source, encoding="utf-8")
    image = harness.build(compiler, work, fixture_path)
    a64 = harness.load_interpreter(ROOT / "tools/a64/a64_interp.py")
    _, result, steps = harness.execute(a64, image)
    if result != expected:
        raise AssertionError(f"{name} returned {result}, expected {expected}; {steps} instructions")
    return steps


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--compiler", required=True, type=Path)
    args = ap.parse_args()
    args.compiler = Path(resolve_compiler(args.compiler))
    pipeline = PIPELINE.read_text(encoding="utf-8-sig")
    production = re.search(r"^Procedure\.i avkPipeDynamicState\(.*?^EndProcedure\b", pipeline, re.M | re.S)
    if production is None:
        raise ValueError("avkPipeDynamicState definition missing")
    checks = 0
    with tempfile.TemporaryDirectory(prefix="anvil-vk-dynamic-state-") as temp:
        work = Path(temp)
        vocabulary = Path("Anvil/Graphics/Vulkan/vk_core_1_0.pbi")
        (work / vocabulary.parent).mkdir(parents=True)
        shutil.copyfile(ROOT / vocabulary, work / vocabulary)
        intrinsics = Path("RaspberryPi4/Intrinsics")
        shutil.copytree(ROOT / intrinsics, work / intrinsics)
        for name, kind, success, expected in (
            ("packed_l", "l", True, 0),
            ("wide_i_mutant", "i", False, 0),
        ):
            source = fixture(kind, success).replace(MARKER, production.group())
            checks += build_and_run(args.compiler.resolve(), work, name, source, expected)
    print("vulkan_dynamic_state_gate: PASS - actual pipeline validator accepts packed .l enums and rejects the .i stride mutant")
    print(f"  emitted validator instructions across baseline and mutant: {checks:,}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
