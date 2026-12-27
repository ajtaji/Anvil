; SPDX-License-Identifier: MIT
; Both consoles use the guest tick frequency and the resident service counters.
Procedure avcStatLine(*label, n.i, sum0.i, sum1.i, sum2.i, hz.i)
  Print("  ")
  UartWriteStr(*label)
  PrintDec(n)
  If n > 0 And hz > 0
    Print(" frames; per frame, microseconds: build ")
    PrintDec(((sum0 / n) * 1000000) / hz)
    Print(", submit and GPU wait ")
    PrintDec(((sum1 / n) * 1000000) / hz)
    Print(", copy to the display ")
    PrintDec(((sum2 / n) * 1000000) / hz)
  EndIf
  PrintNl()
EndProcedure

Procedure avsEndProfileLine(worst.i,values.i)
  If worst=0 : Print("  total ticks: ") : Else : Print("  worst ticks: ") : EndIf
  Print("gpu ") : PrintDec(PeekI(values))
  Print(", dma ") : PrintDec(PeekI(values+8))
  Print(", clean ") : PrintDec(PeekI(values+16))
  Print(", publish ") : PrintDec(PeekI(values+24))
  Print(", other ") : PrintDec(PeekI(values+32))
  Print(", end ") : PrintDec(PeekI(values+40)) : PrintNl()
EndProcedure

; What a request's number means, for the ones a program makes frame after frame.
Procedure avsRequestName(op.i)
  If op = #NEON_SERVICE_OPEN : Print(" (opening the screen)") : EndIf
  If op = #NEON_SERVICE_BEGIN : Print(" (beginning a frame)") : EndIf
  If op = #NEON_SERVICE_END : Print(" (ending a frame)") : EndIf
  If op = #NEON_SERVICE_BOX Or op = #NEON_SERVICE_BOX_MAPPED : Print(" (a box)") : EndIf
  If op = #NEON_SERVICE_TEXT Or op = #NEON_SERVICE_TEXT_MAPPED : Print(" (a text)") : EndIf
  If op = #NEON_SERVICE_WIDTH : Print(" (the width of a text)") : EndIf
  If op = #NEON_SERVICE_PREPARE : Print(" (making a text's letters)") : EndIf
  If op = #NEON_SERVICE_POLYGON Or op = #NEON_SERVICE_POLYGON_MAPPED : Print(" (a polygon)") : EndIf
  If op = #NEON_SERVICE_SCISSOR_SET Or op = #NEON_SERVICE_SCISSOR_CLEAR : Print(" (a clip)") : EndIf
  If op = #NEON_SERVICE_SPRITE_DRAW Or op = #NEON_SERVICE_SPRITE_UPLOAD : Print(" (a sprite)") : EndIf
  If op = #NEON_SERVICE_SHAPES_DRAW : Print(" (a run of shapes)") : EndIf
  If op = #NEON_SERVICE_GLASS_BEGIN Or op = #NEON_SERVICE_GLASS_END : Print(" (what is behind a glass)") : EndIf
  If op = #NEON_SERVICE_GLASS_BLUR : Print(" (a glass's blur)") : EndIf
  If op = #NEON_SERVICE_GLASS_DRAW : Print(" (a glass)") : EndIf
  If op = #NEON_SERVICE_PICTURE_LOAD Or op = #NEON_SERVICE_PICTURE_DRAW : Print(" (a picture)") : EndIf
  If op = #NEON_SERVICE_SHOW : Print(" (showing the last frame)") : EndIf
EndProcedure

Procedure AnvilVkResidentEndReport(hz.i)
  Print("Resident Neon End timings: frames ") : PrintDec(avsEndFrames)
  Print(", failed ") : PrintDec(avsEndFailed) : Print(", tick Hz ") : PrintDec(hz) : PrintNl()
  If avsRefused > 0
    Print("  requests refused since the program opened the screen: ") : PrintDec(avsRefused)
    Print("; the first was request ") : PrintDec(avsRefusedOp) : avsRequestName(avsRefusedOp)
    Print(" on frame ") : PrintDec(avsRefusedFrame) : Print(", answered ") : PrintDec(avsRefusedRc) : PrintNl()
  EndIf
  If avsEndFrames>0
    avsEndProfileLine(0,@avsEndTotal[0])
    Print("  worst End frame ") : PrintDec(avsEndWorstFrame)
    Print(", result ") : PrintDec(avsEndWorstRc) : PrintNl()
    avsEndProfileLine(1,@avsEndWorst[0])
  EndIf
  CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
  Print("  glass, last frame: ") : PrintDec(nvgLast[0]) : Print(" panels, ") : PrintDec(nvgLast[1]) : Print(" captures of what is behind, ")
  PrintDec(nvgLast[2]) : Print(" passes, ") : PrintDec(avsGlassLast / (hz / 1000000 + Bool(hz < 1000000))) : PrintN(" microseconds of the core that draws")
  Print("  glass, all frames: ") : PrintDec(nvgAll[0]) : Print(" panels, ") : PrintDec(nvgAll[1]) : Print(" captures, ")
  PrintDec(nvgAll[2]) : Print(" passes; pictures kept now ") : PrintDec(nvgPictures) : PrintNl()
  CompilerEndIf
  CompilerIf Defined(NEON_VK_SHAPES, #PB_Constant)
  NeonVkShapesReport()
  CompilerEndIf
EndProcedure
