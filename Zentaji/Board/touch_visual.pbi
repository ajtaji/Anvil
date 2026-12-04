; Render contact changes on the resident Vulkan surface. The console grid
; remains its own owner and is repainted in full once the diagnostic exits.
Global ztvDrawError.i
Procedure TouchVisualRect(x.i,y.i,w.i,h.i,colour.i)
 If ztvDrawError=0 : ztvDrawError=NeonVkChromeBox(x,y,w,h,colour | $FF000000) : EndIf
EndProcedure
XIncludeFile "Anvil/Core/touch_markers.pbi"

Procedure.i ZtvNumber(*p,*label,value.i)
 Protected dest.i=AnvilBuildCopy(*p,*label)
 ProcedureReturn AnvilBuildDec(dest,value,1)
EndProcedure

Procedure ZtVisualTest()
 Protected cap.i=ZtCapacity(),start.i,first.i=1,downs.i,moves.i,ups.i,peak.i,live.i
 Protected i.i,s.i,p.i,x.i,y.i,failure.i,wanted.q,deadline.q,*e.ZtSample
 Dim active.a[32] : Dim lastX.i[32] : Dim lastY.i[32]
 Dim status.a[224] : Dim label.a[12]
 If zngUp=0 Or zngFault<>0 Or zngBlanked<>0 Or zngSuspended<>0 Or zngDrainFrame()<>1
  PrintN("!! Touch test needs an active console display.") : ProcedureReturn
 EndIf
 For i=0 To 31 : active[i]=0 : Next
 ZtFence() : ztLive=1 : ConNoRenderer() : zngSuspended=4
 PrintN("Touch test running. Drag contacts on the display. Any key exits.")
 deadline=HwMicros()+30000000
 While HwMicros()<deadline And ZtCapacity()=cap
  If OutBreakByte()>=0 : Break : EndIf
  wanted=PeekQ(#ZEN_GFX_DISPLAY+$B0)
  If wanted<>0 And (wanted&$FFFFFFFF<>znsWidth Or (wanted>>32)&$FFFFFFFF<>znsHeight) : Break : EndIf
  start=ztWritten : ZtPump(0)
  If start=ztWritten And first=0
   If HwPromptIdleReady()<>0 : HwPromptIdleWait() : EndIf
   Continue
  EndIf
  ; Prewarm the fixed alphabet once, outside a frame. Every dynamic label is
  ; composed of these same characters, including the decimal contact slot.
  If first<>0
   If NeonVkPortFontWarm(@zngFont,"Touch test  Capacity Live Peak Down Move Up 0123456789Drag contacts. Any key exits.")<>0 : failure=1 : Break : EndIf
   If NeonVkChromeBegin(@zngClear[0])<>0 : failure=1 : Break : EndIf
  Else
   If NeonVkChromeBeginLoad()<>0 : failure=1 : Break : EndIf
  EndIf
  ztvDrawError=0
  For i=start To ztWritten-1
   *e=@ztTrace[i%32] : s=*e\slot : x=*e\x : y=*e\y
   Select *e\phase
    Case 0,1
     If *e\phase=0
      downs=downs+1
      If active[s]=0 : active[s]=1 : live=live+1 : EndIf
      If live>peak : peak=live : EndIf
     Else
      moves=moves+1 : TouchVisualRect(x-3,y-3,7,7,TouchVisualColour(s))
     EndIf
     TouchVisualCross(s,x,y) : lastX[s]=x : lastY[s]=y
     PmfPutDec(s,@label[0])
     If NeonVkChromeText(zngFont\face,x+28,y-36,@label[0],$FFFFFFFF)<>0 : ztvDrawError=1 : EndIf
    Case 2,3
     If active[s]<>0
      TouchVisualEndpoint(lastX[s],lastY[s]) : active[s]=0 : live=live-1
     EndIf
     If *e\phase=2 : ups=ups+1 : EndIf
    Case 4
     For s=0 To 31
      If active[s]<>0 : TouchVisualEndpoint(lastX[s],lastY[s]) : active[s]=0 : EndIf
     Next
     live=0
   EndSelect
  Next
  p=ZtvNumber(@status[0],"Touch test  Capacity ",cap)
  p=ZtvNumber(p,"  Live ",live) : p=ZtvNumber(p,"  Peak ",peak)
  p=ZtvNumber(p,"  Down ",downs) : p=ZtvNumber(p,"  Move ",moves) : p=ZtvNumber(p,"  Up ",ups)
  PokeA(p,0)
  TouchVisualRect(0,0,nvcLogicalW,zngLineHeight*2+8,$101020)
  If NeonVkChromeText(zngFont\face,4,2,@status[0],$FFFFFFFF)<>0 : ztvDrawError=1 : EndIf
  If NeonVkChromeText(zngFont\face,4,zngLineHeight+3,"Drag contacts. Any key exits.",$FFFFFFFF)<>0 : ztvDrawError=1 : EndIf
  If ztvDrawError<>0 : NeonVkChromeAbort() : failure=1 : Break : EndIf
  If NeonVkChromeEnd()<>0 Or ZentajiNeonSurfacePresent()<>1 : failure=1 : Break : EndIf
  first=0
 Wend
 zngSuspended=0 : ztLive=0 : ZtFence()
 zngPresented=0 : ConSetRenderer(@zngPaint) : ConGridMarkAll()
 If failure<>0 : PrintN("!! Touch test could not present the diagnostic frame.") : EndIf
 Print("Touch test ended: capacity ") : PrintDec(cap) : Print(", peak ") : PrintDec(peak)
 Print(", down ") : PrintDec(downs) : Print(", move ") : PrintDec(moves)
 Print(", up ") : PrintDec(ups) : PrintN(".")
EndProcedure
