"""The Neon Vulkan canvas port: between stand-ins, with the driver's own sprite geometry, and with the real Neon
frontend (see neon_gate_run.py)."""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, TESTS

NEON_HOOK_GATE = ROOT / "RaspberryPi4/Tests/neon_draw_backend_hook_gate.pi4"


def main() -> int:
    gates = Gates(__doc__)
    with tempfile.TemporaryDirectory(prefix="neon-vk-port-") as temp:
        work = Path(temp)
        hook = NEON_HOOK_GATE.read_text(encoding="utf-8-sig")
        entry = "Procedure.i Main()"
        if hook.count(entry) != 1:
            raise AssertionError("Neon hook gate entry changed")
        image_stubs = """
Procedure.i AnvilTrueTypeSlotSelected() : ProcedureReturn -1 : EndProcedure
Procedure.i NeonVkChromeMeasureWidthFixed(font.i, *s) : ProcedureReturn -1 : EndProcedure
Procedure.i NeonVkChromeTextMappedControls(font.i, xQ16.i, yQ16.i, *s, colour.i, spaceW.i, spaceH.i, targetW.i, targetH.i, cameraXQ16.i, cameraYQ16.i, zoomQ16.i, ignoreCamera.i, advanceQ16.i, snapToPixel.i, controlMode.i) : ProcedureReturn -1 : EndProcedure
Procedure.i NeonVkChromeImageSpriteReplaceId(id.i, *pixels, width.i, height.i) : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeImageSpriteReplaceBGRAId(id.i, *pixels, width.i, height.i) : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeImageSpriteGenerationId(id.i) : ProcedureReturn 1 : EndProcedure
Procedure.i NeonVkChromeImageSpriteClearId(id.i) : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeImageSpriteDrawTransformId(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i) : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeSpriteBatchBegin() : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeSpriteBatchAdd(id.i, x.i, y.i, sourceX.i, sourceY.i, sourceW.i, sourceH.i, drawW.i, drawH.i, colour.i, angleQ16.i, cameraX.i, cameraY.i, zoomQ16.i, ignoreCamera.i) : ProcedureReturn 0 : EndProcedure
Procedure.i NeonVkChromeSpriteBatchEnd() : ProcedureReturn 0 : EndProcedure
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_port.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_sprite_port.pbi"
"""
        hook_source = work / "neon_vk_port_real_neon_gate.pi4"
        hook_source.write_text("EnableFloatingPoint\n" + hook.replace(entry, image_stubs + entry), encoding="utf-8")
        gates.judge("Neon Vulkan canvas port", TESTS / "neon_vk_port_gate.pi4", work)
        gates.judge("Neon Vulkan production sprite geometry", TESTS / "neon_vk_port_geometry_gate.pi4", work)
        gates.judge("Neon Vulkan real Neon include", hook_source, work)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
