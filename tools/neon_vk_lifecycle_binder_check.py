#!/usr/bin/env python3
"""The Vulkan side of Neon's lifecycle: what it is configured with, what it calls, and what it keeps when a call fails.

The gate is shared, Anvil/Graphics/Vulkan/Tests/neon_vk_lifecycle_binder_gate.pbi, with counting stand-ins for the chrome.
With --self-test it also runs with a fault put into each of five places of the binder.
"""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, VULKAN

GATE = VULKAN / "Tests/neon_vk_lifecycle_binder_gate.pbi"
ENTRY = ROOT / "RaspberryPi4/Tests/neon_vk_lifecycle_binder_gate.pi4"
BINDER = VULKAN / "neon_vk_lifecycle.pbi"
INCLUDE = 'XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_lifecycle.pbi"'
MUTATIONS = (
    ("a failed destruction forgotten", "If NeonVkChromeDestroyChecked() <> #NEON_OK\n    ProcedureReturn #NEON_ERR_BACKEND\n  EndIf", "NeonVkChromeDestroyChecked()"),
    ("red for alpha in the clear colour", "nvlClear[3] = GraphicsF32ByteBits(Neon_A(colour))", "nvlClear[3] = GraphicsF32ByteBits(Neon_R(colour))"),
    ("callbacks never installed", "r = NeonLifecycleInstall(@nvlInit, @nvlBegin, @nvlEnd, @nvlShutdown)", "r = #NEON_OK"),
    ("the vertex budget lost", "nvlMaxVertexQuads = vertexQuads", "nvlMaxVertexQuads = 0"),
    ("a failed creation reported as done", "    ProcedureReturn #NEON_ERR_BACKEND\n  EndIf\n  ProcedureReturn #NEON_OK\nEndProcedure\n\nProcedure.i nvlBegin",
     "  EndIf\n  ProcedureReturn #NEON_OK\nEndProcedure\n\nProcedure.i nvlBegin"),
)


def main() -> int:
    gates = Gates(__doc__, "--self-test")
    gate = GATE.read_text(encoding="utf-8-sig")
    entry = ENTRY.read_text(encoding="utf-8-sig")
    include = f'XIncludeFile "{GATE.relative_to(ROOT).as_posix()}"'
    if gate.count(INCLUDE) != 1 or entry.count(include) != 1:
        raise AssertionError("the gate does not include the binder, or the entry not the gate")
    binder = BINDER.read_text(encoding="utf-8-sig")

    def program(text: str) -> str:
        return entry.replace(include, gate.replace(INCLUDE, text))

    with tempfile.TemporaryDirectory(prefix="neon-vk-lifecycle-") as temp:
        gates.judge_text("Vulkan lifecycle binder", "lifecycle_binder", program(binder), Path(temp))
        for i, (label, old, new) in enumerate(MUTATIONS if gates.options.self_test else ()):
            if binder.count(old) != 1:
                raise AssertionError(f"{label}: its place in the binder changed")
            gates.judge_text(f"Vulkan lifecycle binder with {label}", f"lifecycle_binder_{i + 1}", program(binder.replace(old, new)), Path(temp), faulty=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
