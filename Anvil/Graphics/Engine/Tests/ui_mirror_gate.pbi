; SPDX-License-Identifier: MIT
; THE UI KIT'S MIRROR, ON THE BOARD (2026-12-26).
;
; NeonF_MirrorBegin / NeonF_MirrorEnd show what was drawn in a rectangle the other way round, and
; NeonF_TextMirrored a text. On the PC the engine copies that part of the screen and draws the copy flipped. A
; program of Anvil's has no screen to copy from, so the kit's host draws that part of the frame's list once more,
; into a picture of its own, and Anvil draws the picture with its ends changed over
; (Anvil/Graphics/Engine/anvil_host_draw.pbi, THE MIRROR).
;
; This program draws eight frames and keeps a picture of the last:
;   first row    a card plain, then mirrored left to right, top to bottom, and both
;   second row   the card with a small panel on it plain (the panel in a mirror with neither flip, which only
;                cuts it off at its edge), then mirrored left to right with the panel in a mirror of its own, top
;                to bottom: a mirror inside a mirror
;   third row    a text plain, then NeonF_TextMirrored left to right, top to bottom, and both; the white bars
;                say how high a line is and how wide the text
; In the first four frames the mirrors are 180 wide and after that 200: the pictures are made another size once.
;
; Main returns 0 when nothing was refused. tools/ui_mirror_check.py then holds the kept picture against itself:
; every mirrored part has to be the plain part beside it, flipped.
;
;   PureMetalForge.exe --compile Anvil/Graphics/Engine/Tests/ui_mirror_gate.pbi -t pi4 --load-addr 0x00A00000
;       --stack-addr 0x05F00000 --entry-returns --wants-services -o ui_mirror_gate.img
;   python tools/pmfshot_wifi.py <board> mirror.png --kept
;   python tools/ui_mirror_check.py mirror.png
EnableExplicit
EnableFloatingPoint
XIncludeFile "Anvil/Graphics/Engine/anvil_ui.pbi"

#UMG_W = 200 : #UMG_H = 120
Prototype.i UmgKeep()

; A card that is the same nowhere when it is turned round: a color that runs from left to right, a disc at its
; top left, an arc at its bottom right and a text.
Procedure UmgCard(x.f, y.f)
  NeonF_RoundRectGrad(x, y, #UMG_W, #UMG_H, 14.0, 0.10, 0.20, 0.45, 1.0, 0.75, 0.25, 0.20, 1.0, #True)
  NeonF_RoundBorder(x, y, #UMG_W, #UMG_H, 14.0, 2.0, 0.90, 0.90, 0.30, 1.0)
  NeonF_Circle(x + 46.0, y + 38.0, 22.0, 0.20, 0.90, 0.60, 0.9)
  NeonF_Arc(x + 150.0, y + 78.0, 24.0, 6.0, 0.3, 2.2, 1.0, 1.0, 1.0, 1.0)
  Neon_Text(*Neon_FontUI, x + 20.0, y + 86.0, "Anvil 65", 1.0, 1.0, 1.0, 1.0)
EndProcedure

Procedure UmgPanel(x.f, y.f)
  NeonF_RoundRect(x, y, 80.0, 50.0, 8.0, 0.92, 0.92, 0.96, 1.0)
  Neon_Text(*Neon_FontSmall, x + 10.0, y + 14.0, "ab 7", 0.05, 0.05, 0.10, 1.0)
EndProcedure

Procedure.i Main(services.i)
  Protected n.i, k.i, x.f, wide.f, tw.i, th.i, keep.UmgKeep
  If NeonApp_Open(services) = #False : ProcedureReturn NeonApp_Error() : EndIf
  keep = PeekI(services + 16 + 37 * 8)
  For n = 1 To 8
    NeonApp_FrameBegin()
    wide = #UMG_W : If n <= 4 : wide = 180.0 : EndIf
    UmgCard(40.0, 40.0)
    For k = 1 To 3
      x = 40.0 + 240.0 * k
      NeonF_MirrorBegin(x, 40.0, wide, #UMG_H, Bool(k & 1), Bool(k & 2))
      UmgCard(x, 40.0)
      NeonF_MirrorEnd()
    Next
    ; the plain panel is cut off at its edge as the mirrored one is: a mirror with neither flip does that and nothing else
    UmgCard(40.0, 220.0)
    NeonF_MirrorBegin(150.0, 230.0, 80.0, 50.0, #False, #False)
    UmgPanel(150.0, 230.0)
    NeonF_MirrorEnd()
    NeonF_MirrorBegin(280.0, 220.0, wide, #UMG_H, #True, #False)
    UmgCard(280.0, 220.0)
    NeonF_MirrorBegin(390.0, 230.0, 80.0, 50.0, #False, #True)
    UmgPanel(390.0, 230.0)
    NeonF_MirrorEnd()
    NeonF_MirrorEnd()
    tw = Int(GetGLTextWidth(*Neon_FontBold, "Mirror 0123") + 0.5) : th = Int(*Neon_FontBold\LineHeight + 0.5)
    For k = 0 To 3
      x = 40.0 + 240.0 * k
      Neon_Box(x - 8.0, 400.0, 2.0, th, 1.0, 1.0, 1.0, 1.0)
      Neon_Box(x, 400.0 + th + 6.0, tw, 2.0, 1.0, 1.0, 1.0, 1.0)
      NeonF_TextMirrored(*Neon_FontBold, x, 400.0, "Mirror 0123", 0.95, 0.80, 0.30, 1.0, Bool(k & 1), Bool(k & 2))
    Next
    If NeonApp_FrameEnd() = #False : Break : EndIf
  Next
  NeonApp_Show()
  keep()
  NeonApp_Close()
  ProcedureReturn NeonApp_Error()
EndProcedure
