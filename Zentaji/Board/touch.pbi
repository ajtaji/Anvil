; SPDX-License-Identifier: MIT
; The prompt and payload take turns owning one TCH1 FIFO. Retain only prompt
; samples for diagnostics. A focus change requires a new down on each contact.
XIncludeFile "Anvil/Core/touch_geometry.pbi"
Structure ZtSample
 id.i : phase.i : rawX.i : rawY.i : x.i : y.i : ticks.q : slot.i
EndStructure
Global ztSupported.i,ztFlip.i,ztWritten.i,ztLive.i
Global Dim ztTrace.ZtSample[32]
Global Dim ztIds.q[32]
Global Dim ztRaw.AnvilTouchEvent[128]
Global ztRawHead.i,ztRawCount.i

Procedure.i ZtCapacity()
 If ztSupported=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn PeekQ(#ZEN_INPUT+$208)
EndProcedure

Procedure ZtClear()
 Protected i.i
 For i=0 To 31 : ztIds[i]=0 : Next
EndProcedure

Procedure ZtFence()
 Protected i.i
 If ztSupported=0 : ProcedureReturn : EndIf
 ZkbCancel()
 ZtClear()
 ztRawHead=0 : ztRawCount=0
 For i=1 To 128
  If PeekQ(#ZEN_INPUT+$210)=0 : Break : EndIf
  PokeQ(#ZEN_INPUT+$230,1)
 Next
 PokeQ(#ZEN_INPUT+$18,16)
EndProcedure

Procedure ZtSay(*e.ZtSample)
 Print("id=") : PrintDec(*e\id) : Print(" ")
 Select *e\phase
  Case 0 : Print("down")
  Case 1 : Print("move")
  Case 2 : Print("up")
  Case 3 : Print("cancel")
  Case 4 : Print("cancel-all")
 EndSelect
 If *e\phase<4
  Print(" raw=") : PrintDec(*e\rawX) : Print(",") : PrintDec(*e\rawY)
  Print(" screen=") : PrintDec(*e\x) : Print(",") : PrintDec(*e\y)
 EndIf
 Print(" ticks=") : PrintDec(*e\ticks) : PrintNl()
EndProcedure

Procedure ZtRawPush(id.i,phase.i,x.i,y.i,ticks.q)
 Protected *record.AnvilTouchEvent=@ztRaw[(ztRawHead+ztRawCount)%128]
 *record\x=x : *record\y=y : *record\id=id : *record\state=phase
 *record\ticks=ticks : *record\pressure=-1 : *record\reserved=0
 ztRawCount=ztRawCount+1
EndProcedure

Procedure ZtPump(live.i,raw.i=0)
 Protected n.i,i.i,slot.i,free.i,w.i,h.i,lw.i,lh.i,buttons.i,rc.i
 Protected meta.q,pair.q,event.ZtSample,*e.ZtSample
 If ztSupported=0 Or PeekQ(#ZEN_INPUT+$210)=0 : ProcedureReturn : EndIf
 w=PeekQ(#ZEN_DISPLAY+$50) : h=PeekQ(#ZEN_DISPLAY+$58)
 lw=ScrLogicalW(ziDisplayRotation,w,h) : lh=ScrLogicalH(ziDisplayRotation,w,h)
 For n=1 To #ZEN_INPUT_BURST
  ; A hardware cancel-all expands to at most 32 individual ABI records.
  If raw<>0 And ztRawCount>96 : Break : EndIf
  If PeekQ(#ZEN_INPUT+$210)=0 : Break : EndIf
  meta=PeekQ(#ZEN_INPUT+$218) : pair=PeekQ(#ZEN_INPUT+$220)
  event\id=meta&$FFFFFFFF : event\phase=meta>>32 : event\ticks=PeekQ(#ZEN_INPUT+$228)
  PokeQ(#ZEN_INPUT+$230,1)
  event\rawX=PeekL(@pair) : event\rawY=PeekL(@pair+4)
  event\x=ScrTouchX(ziDisplayRotation,ztFlip,event\rawX,event\rawY,w,h,lw,lh)
  event\y=ScrTouchY(ziDisplayRotation,ztFlip,event\rawX,event\rawY,w,h,lw,lh)
  If event\phase=4
   If raw<>0
    For i=0 To 31
     If ztIds[i]<>0 : ZtRawPush(ztIds[i]-1,#HW_TOUCH_CANCEL,-1,-1,event\ticks) : EndIf
    Next
   EndIf
   ZtClear()
   If ziOwned<>0 And (ziCaps & #NUI_TOUCH)<>0
    InputUiFlush(#AIC_TOUCH_LOST) : Break
   EndIf
  Else
   slot=-1 : free=-1
   For i=0 To 31
    If ztIds[i]=event\id+1 : slot=i : Break : EndIf
    If free<0 And ztIds[i]=0 : free=i : EndIf
   Next
   If event\phase=#HW_TOUCH_DOWN And slot<0 And free>=0
    slot=free : ztIds[slot]=event\id+1
   EndIf
   If slot<0 : Continue : EndIf
   event\slot=slot
   If raw<>0 : ZtRawPush(event\id,event\phase,event\x,event\y,event\ticks) : EndIf
   buttons=Bool(event\phase<#HW_TOUCH_UP)
   If buttons=0 : ztIds[slot]=0 : EndIf
   If ziOwned<>0 And (ziCaps & #NUI_TOUCH)<>0
    If event\phase=#HW_TOUCH_CANCEL : event\x=-1 : event\y=-1 : EndIf
    rc=InputUiDevicePush(#NUI_POINTER,#NUI_SOURCE_TOUCH,slot+1,ziMods,event\x,event\y,buttons,event\phase,event\ticks)
    If rc<>0 : Break : EndIf
   EndIf
  EndIf
  If ziOwned=0 And raw=0
   If ztLive=0 : ZkbContact(@event) : EndIf
   *e=@ztTrace[ztWritten%32]
   For i=0 To SizeOf(ZtSample)-8 Step 8 : PokeQ(*e+i,PeekQ(@event+i)) : Next
   ztWritten=ztWritten+1
   If live<>0 : ZtSay(@event) : EndIf
  EndIf
 Next
 PokeQ(#ZEN_INPUT+$18,16)
EndProcedure

Procedure.i HwTouchMaxPoints() : ProcedureReturn ZtCapacity() : EndProcedure
Procedure.i HwTouchReady() : ProcedureReturn Bool(ZtCapacity()>0) : EndProcedure
Procedure.i HwTouchUp() : ProcedureReturn HwTouchReady() : EndProcedure
Procedure HwTouchFlush() : ZtFence() : EndProcedure
Procedure.i HwTouchQueued() : ProcedureReturn ztRawCount : EndProcedure
Procedure.i HwTouchTick()
 ZtPump(0,1)
 ProcedureReturn ztRawCount
EndProcedure
Procedure.i HwTouchPoll(*dest.AnvilTouchEvent)
 Protected i.i,*src.AnvilTouchEvent
 If *dest=0 : ProcedureReturn -1 : EndIf
 If ztRawCount=0 : ProcedureReturn 0 : EndIf
 *src=@ztRaw[ztRawHead]
 For i=0 To SizeOf(AnvilTouchEvent)-8 Step 8 : PokeQ(*dest+i,PeekQ(*src+i)) : Next
 ztRawHead=(ztRawHead+1)%128 : ztRawCount=ztRawCount-1
 ProcedureReturn 1
EndProcedure

Procedure ZtAxes()
 Protected bits.i,i.i,value.i
 If gLine[gPos]<>0
  For i=0 To 2
   value=ParseDec()
   If gParseOk=0 Or value<0 Or value>1 : PrintN("!! Use touch axes <swap> <invert-x> <invert-y>, each 0 or 1.") : ProcedureReturn : EndIf
   bits=bits | (value<<i)
  Next
  SkipSpace()
  If gLine[gPos]<>0 : PrintN("!! touch axes takes exactly three flags.") : ProcedureReturn : EndIf
  PmfPutDec(bits,@gNumBuf[0])
  If SettingsSet("touch.axes",@gNumBuf[0])=0 : SettingsSayWhyNot() : ProcedureReturn : EndIf
  ztFlip=bits : ZtFence()
  If SettingsSave()=0 : SettingsSayWhyNot() : EndIf
 EndIf
 Print("Touch axes: swap=") : PrintDec(ztFlip&1) : Print(" invert-x=") : PrintDec((ztFlip>>1)&1)
 Print(" invert-y=") : PrintDec((ztFlip>>2)&1) : Print(" rotation=") : PrintDec(ziDisplayRotation) : PrintNl()
EndProcedure

Procedure ZtCommand()
 Protected i.i,start.i,seconds.i=15,deadline.q,capacity.i,queued.i
 SkipSpace() : gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt : SkipSpace()
 If WordIs("bus")
  If gLine[gPos]<>0 : PrintN("!! Zentaji has one touch input path. Use touch bus without a selector.") : ProcedureReturn : EndIf
  If ztSupported=0 : PrintN("Touch bus: TCH1 input unavailable.") : ProcedureReturn : EndIf
  capacity=ZtCapacity() : queued=PeekQ(#ZEN_INPUT+$210)
  Print("Touch bus: TCH1 at ") : PutHexN(#ZEN_INPUT+$200,16) : PrintN(", input IRQ 14.")
  If capacity=0 : PrintN("No touchscreen is attached.") : EndIf
  Print("Contact capacity: ") : PrintDec(capacity) : Print("  Queued events: ") : PrintDec(queued) : PrintNl()
  ProcedureReturn
 EndIf
 If WordIs("panel")
  PrintN("!! The host owns the touch panel. Zentaji exposes no panel power, reset or backlight controls.")
  ProcedureReturn
 EndIf
 If WordIs("axes") : ZtAxes() : ProcedureReturn : EndIf
 If WordIs("test")
  If gLine[gPos]<>0 : PrintN("!! touch test takes no arguments.") : ProcedureReturn : EndIf
  If ZtCapacity()=0 : PrintN("No touchscreen is attached.") : ProcedureReturn : EndIf
  ZtVisualTest()
  ProcedureReturn
 EndIf
 If WordIs("points")
  If gLine[gPos]<>0
   seconds=ParseDec() : SkipSpace()
   If gParseOk=0 Or seconds<1 Or seconds>60 Or gLine[gPos]<>0 : PrintN("!! Use touch points [1..60 seconds].") : ProcedureReturn : EndIf
  EndIf
  If ZtCapacity()=0 : PrintN("No touchscreen is attached.") : ProcedureReturn : EndIf
  PrintN("Reporting touch changes. Press a key to stop.")
  ztLive=1 : deadline=HwMicros()+seconds*1000000
  While HwMicros()<deadline And ZtCapacity()>0
   If OutBreak()<>0 : Break : EndIf
   ZtPump(1)
   If PeekQ(#ZEN_INPUT+$210)=0 And HwPromptIdleReady()<>0 : HwPromptIdleWait() : EndIf
  Wend
  ztLive=0
  ProcedureReturn
 EndIf
 If gLine[gPos]<>0 : PrintN("!! Unexpected touch command arguments.") : ProcedureReturn : EndIf
 If WordIs("trace")
  ZtPump(0) : start=ztWritten-32 : If start<0 : start=0 : EndIf
  Print("Retained touch events: ") : PrintDec(ztWritten-start) : PrintNl()
  For i=start To ztWritten-1 : ZtSay(@ztTrace[i%32]) : Next
 ElseIf gWordLen=0 Or WordIs("status")
  If ZtCapacity()=0 : PrintN("No touchscreen is attached.") : ProcedureReturn : EndIf
  Print("Zentaji touchscreen. Simultaneous contacts: ") : PrintDec(ZtCapacity()) : PrintNl()
  ZtAxes()
 Else
  PrintN("Use touch status, bus, points [seconds], trace, test, or axes [swap invert-x invert-y].")
 EndIf
EndProcedure
