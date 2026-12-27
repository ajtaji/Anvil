; SPDX-License-Identifier: MIT
; THE UI KIT'S GLASS AND ITS PICTURES, ON THE BOARD.
;
; Glass blurs what is behind it (Anvil/Graphics/Engine/anvil_host_draw.pbi, glass; Anvil/Graphics/Vulkan/
; neon_vk_glass.pbi). This program draws eight frames of known things behind glass and keeps a picture of the last:
;   first row    black beside white behind a glass of strength 1.6, black above white behind another, black beside
;                white behind one of full quality, and behind one that is told not to blur
;   second row   the widest blur, a narrow one, and glass over glass on one color
;   third row    a card with glass on it, and the same in a mirror, left to right
;   fourth row   a picture in circles of radius 60, 28 and 12, a picture there is none of, and what the tint alone
;                has always looked like, beside a glass that is told not to blur
; In the first four frames the first glass is smaller: its pictures are made larger once while frames are on their way.
;
; Main returns 0 when nothing was refused and Anvil counted as many panels, captures and passes as this frame has;
; -30001, -30002, -30003, -30004 when the panels, the captures, the passes or the kept pictures are other than that.
; tools/ui_glass_check.py then measures the picture.
;
;   PureMetalForge.exe --compile Anvil/Graphics/Engine/Tests/ui_glass_gate.pbi -t pi4 --load-addr 0x00A00000
;       --stack-addr 0x05F00000 --entry-returns --wants-services -o ui_glass_gate.img
;   python tools/pmfshot_wifi.py <board> glass.png --kept
;   python tools/ui_glass_check.py glass.png
EnableExplicit
EnableFloatingPoint
XIncludeFile "Anvil/Graphics/Engine/anvil_ui.pbi"

#UGG_TINT_R = 0.2 : #UGG_TINT_G = 0.4 : #UGG_TINT_B = 0.8 : #UGG_TINT_A = 0.25
Prototype.i UggKeep()
Global Dim uggPixels.a[64 * 64 * 4]

Procedure UggGlass(x.f, y.f, w.f, h.f, radius.f, strength.f)
  nfDrawGlassQuad(x, y, w, h, radius, strength, #UGG_TINT_R, #UGG_TINT_G, #UGG_TINT_B, #UGG_TINT_A)
EndProcedure
; Black on the left and white on the right, or black above and white below.
Procedure UggEdge(x.f, y.f, w.f, h.f, down.b = #False)
  Neon_Box(x, y, w, h, 0.0, 0.0, 0.0, 1.0)
  If down : Neon_Box(x, y + h * 0.5, w, h * 0.5, 1.0, 1.0, 1.0, 1.0) : Else : Neon_Box(x + w * 0.5, y, w * 0.5, h, 1.0, 1.0, 1.0, 1.0) : EndIf
EndProcedure
; A card that is another one when it is turned round, with glass on its left part.
Procedure UggCard(x.f, y.f)
  NeonF_RoundRectGrad(x, y, 200.0, 120.0, 14.0, 0.10, 0.20, 0.45, 1.0, 0.75, 0.25, 0.20, 1.0, #True)
  NeonF_Circle(x + 60.0, y + 50.0, 30.0, 0.20, 0.90, 0.60, 1.0)
  Neon_Text(*Neon_FontUI, x + 60.0, y + 80.0, "behind", 1.0, 1.0, 1.0, 1.0)
  UggGlass(x + 20.0, y + 20.0, 120.0, 80.0, 12.0, 1.6)
  Neon_Text(*Neon_FontSmall, x + 40.0, y + 30.0, "ab 7", 1.0, 1.0, 1.0, 1.0)
EndProcedure

; Red, green, blue and white, a quarter each: from the top left on, as it is read.
Procedure UggPicture()
  Protected x.i, y.i, at.i
  For y = 0 To 63
    For x = 0 To 63
      uggPixels[at] = 255 * Bool((x < 32 And y < 32) Or (x >= 32 And y >= 32))
      uggPixels[at + 1] = 255 * Bool(x >= 32)
      uggPixels[at + 2] = 255 * Bool(y >= 32)
      uggPixels[at + 3] = 255 : at + 4
    Next
  Next
EndProcedure

Procedure.i Main(services.i)
  Protected n.i, id.l, keep.UggKeep, info.NeonServiceGlassInfo, wide.f, wrong.i
  If NeonApp_Open(services) = #False : ProcedureReturn NeonApp_Error() : EndIf
  keep = PeekI(services + 16 + 37 * 8)
  UggPicture() : id = NeonApp_Picture(@uggPixels[0], 64, 64)
  For n = 1 To 8
    NeonApp_FrameBegin()
    NeonApp_GlassQuality = #NEONAPP_GLASS_FAST
    UggEdge(40.0, 40.0, 240.0, 120.0)
    wide = 200.0 : If n <= 4 : wide = 60.0 : EndIf
    UggGlass(60.0, 60.0, wide, 80.0, 16.0, 1.6)
    UggEdge(340.0, 40.0, 240.0, 120.0, #True)
    UggGlass(360.0, 60.0, 200.0, 80.0, 16.0, 1.6)
    NeonApp_GlassQuality = #NEONAPP_GLASS_FULL
    UggEdge(640.0, 40.0, 240.0, 120.0)
    UggGlass(660.0, 60.0, 200.0, 80.0, 16.0, 1.6)
    NeonApp_GlassQuality = #NEONAPP_GLASS_FAST
    ; the second row
    UggEdge(40.0, 200.0, 360.0, 120.0)
    UggGlass(60.0, 220.0, 320.0, 80.0, 16.0, 4.0)
    UggEdge(440.0, 200.0, 160.0, 120.0)
    UggGlass(460.0, 220.0, 120.0, 80.0, 16.0, 0.3)
    Neon_Box(640.0, 200.0, 320.0, 120.0, 0.5, 0.5, 0.5, 1.0)
    UggGlass(660.0, 212.0, 200.0, 70.0, 10.0, 1.6)
    UggGlass(740.0, 240.0, 200.0, 70.0, 10.0, 1.6)
    ; the third row
    UggCard(40.0, 360.0)
    NeonF_MirrorBegin(280.0, 360.0, 200.0, 120.0, #True, #False)
    UggCard(280.0, 360.0)
    NeonF_MirrorEnd()
    ; the fourth row
    Neon_Box(40.0, 520.0, 520.0, 160.0, 0.5, 0.5, 0.5, 1.0)
    nfDrawTexturedCircle(120.0, 600.0, 60.0, id)
    nfDrawTexturedCircle(240.0, 600.0, 28.0, id)
    nfDrawTexturedCircle(310.0, 600.0, 12.0, id)
    nfDrawTexturedCircle(400.0, 600.0, 28.0, 99999)
    UggEdge(640.0, 520.0, 240.0, 120.0)
    NeonApp_GlassQuality = #NEONAPP_GLASS_TINT
    UggGlass(660.0, 540.0, 200.0, 80.0, 16.0, 1.6)
    UggEdge(940.0, 520.0, 240.0, 120.0)
    nfDrawQuad(959.0, 539.0, 202.0, 82.0, 1060.0, 580.0, 0, 100.0, 40.0, 16.0, 16.0, 16.0, 16.0, #UGG_TINT_R, #UGG_TINT_G, #UGG_TINT_B, #UGG_TINT_A, #UGG_TINT_R, #UGG_TINT_G, #UGG_TINT_B, #UGG_TINT_A, 0.0, 0.0, 0.0, 0.0)
    If NeonApp_FrameEnd() = #False : Break : EndIf
  Next
  NeonApp_Show()
  ; Nine pieces of glass; one of them is seen through another and one again in the mirror. The first two share what is
  ; behind them, and so do the card's and the mirrored card's. Two passes each, two that are halved once more, seven captures.
  If NeonApp_GlassInfo(@info)
    If info\panels <> 11 : wrong = -30001 : EndIf
    If info\captures <> 7 And wrong = 0 : wrong = -30002 : EndIf
    If info\passes <> 27 And wrong = 0 : wrong = -30003 : EndIf
    If info\pictures <> 1 And wrong = 0 : wrong = -30004 : EndIf
  EndIf
  keep()
  NeonApp_Close()
  If NeonApp_Error() = 0 : ProcedureReturn wrong : EndIf
  ProcedureReturn NeonApp_Error()
EndProcedure
