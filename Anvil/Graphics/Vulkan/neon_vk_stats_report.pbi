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

Procedure AnvilVkResidentEndReport(hz.i)
  Print("Resident Neon End timings: frames ") : PrintDec(avsEndFrames)
  Print(", failed ") : PrintDec(avsEndFailed) : Print(", tick Hz ") : PrintDec(hz) : PrintNl()
  If avsEndFrames>0
    avsEndProfileLine(0,@avsEndTotal[0])
    Print("  worst End frame ") : PrintDec(avsEndWorstFrame)
    Print(", result ") : PrintDec(avsEndWorstRc) : PrintNl()
    avsEndProfileLine(1,@avsEndWorst[0])
  EndIf
  CompilerIf Defined(NEON_VK_SHAPES, #PB_Constant)
  NeonVkShapesReport()
  CompilerEndIf
EndProcedure
