; The shared model emits editor events, the shared view owns the key hit boxes,
; and the resident console owns the only Vulkan frame.
XIncludeFile "Anvil/Core/touch_keyboard.pbi"
XIncludeFile "Anvil/Graphics/touch_keyboard_view.pbi"
XIncludeFile "Anvil/Core/touch_keyboard_prompt.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_keyboard.pbi"

Global zkbMetrics.TouchKeyboardMetrics,zkbFitted.i,zkbPage.i,zkbDirty.i
Global Dim zkbLastKey.i[32]

Procedure ZkbCancel()
 Protected i.i
 If zkbFitted=0 : ProcedureReturn : EndIf
 TouchKeyboardCancelAll(#TK_CANCEL_VIEW)
 For i=1 To 32
  zkbLastKey[i-1]=0
  If InputCaptureOwner(i)=#AIO_KEYBOARD : InputCaptureEnd(i) : EndIf
 Next
 TouchKeyboardMarkAll() : zkbDirty=1 : ConOverlayDamage()
EndProcedure

Procedure ZkbDetach()
 If zkbFitted=0 : ProcedureReturn : EndIf
 ZkbCancel() : TouchKeyboardHide() : TouchKeyboardTick(HwMicros()/1000)
 TouchKeyboardViewSetVisible(0) : TouchKeyboardLayoutInvalidate()
 InputRegionClear(#AIO_KEYBOARD) : ConViewRelease() : ConGridMarkAll()
 ; An older frame may still be presenting. The grid keeps full damage
 ; until the next submitted draw, including the pixels below its last row.
 gConFullClear=1 : zkbFitted=0 : zkbDirty=0
EndProcedure

Procedure ZkbReconcile()
 Protected visible.i
 If TouchKeyboardLayoutOk()=0 : ProcedureReturn : EndIf
 visible=Bool(TouchKeyboardDesiredState()<>#TK_STATE_HIDDEN)
 If visible<>TouchKeyboardViewVisible()
  TouchKeyboardViewSetVisible(visible) : ConGridMarkAll()
 EndIf
 If visible
  ConSetViewRows(TouchKeyboardConsoleRows())
  InputRegionSet(#AIO_KEYBOARD,TouchKeyboardBandX(),TouchKeyboardBandY(),TouchKeyboardBandW(),TouchKeyboardBandH())
 Else
  ConViewRelease()
  InputRegionSet(#AIO_KEYBOARD,TouchKeyboardIdleX(),TouchKeyboardIdleY(),TouchKeyboardIdleW(),TouchKeyboardIdleH())
 EndIf
 zkbDirty=1 : TouchKeyboardMarkAll() : ConOverlayDamage()
EndProcedure

Procedure ZkbLayout(cap.i)
 ZkbCancel()
 zkbFitted=cap : zkbPage=TouchKeyboardPage()
 zkbMetrics\logicalW=nvcLogicalW : zkbMetrics\logicalH=nvcLogicalH
 zkbMetrics\bannerH=#ZNG_CONSOLE_TOP : zkbMetrics\cellH=zngLineHeight
 zkbMetrics\cellW=NeonVkChromeMeasureWidthControls(zngFont\face,"M",0,1)*zngScale
 If zkbMetrics\cellW<1 : zkbMetrics\cellW=1 : EndIf
 zkbMetrics\ppi=0 : zkbMetrics\displayScale=zngScale
 gConFullClear=1
 If TouchKeyboardLayout(@zkbMetrics)=0
  TouchKeyboardHide() : TouchKeyboardViewSetVisible(0) : InputRegionClear(#AIO_KEYBOARD)
  ConViewRelease() : ConGridMarkAll() : ProcedureReturn
 EndIf
 ZkbReconcile()
EndProcedure

Procedure ZkbPublish()
 If TouchKeyboardQueued()>0
  TouchKeyboardPublishEvents()
  If InputEventsQueued()>0 : ziPromptAdmitted=1 : EndIf
 EndIf
EndProcedure

Procedure ZkbTick()
 Protected cap.i=ZtCapacity()
 If cap=0 Or zngUp=0 Or zngBlanked<>0 Or zngSuspended<>0
  ZkbDetach() : ProcedureReturn
 EndIf
 TouchKeyboardSetGeneration(InputFocusGeneration())
 If cap<>zkbFitted Or zkbMetrics\logicalW<>nvcLogicalW Or zkbMetrics\logicalH<>nvcLogicalH Or zkbMetrics\cellH<>zngLineHeight Or zkbMetrics\displayScale<>zngScale
  ZkbLayout(cap)
 EndIf
 TouchKeyboardTick(HwMicros()/1000)
 ZkbPublish()
EndProcedure

Procedure ZkbContact(*sample.ZtSample)
 Protected id.i,owner.i,oldShift.i,oldCtrl.i,previous.i,hit.i
 Dim event.a[#AIT_EVSZ]
 If zkbFitted=0 Or TouchKeyboardLayoutOk()=0 : ProcedureReturn : EndIf
 If *sample\phase=4 : ZkbCancel() : ZkbPublish() : ProcedureReturn : EndIf
 id=*sample\slot+1
 If *sample\phase=#AIT_DOWN
  owner=InputRegionOwnerAt(*sample\x,*sample\y)
 Else
  owner=InputCaptureOwner(id)
 EndIf
 If owner<>#AIO_KEYBOARD : ProcedureReturn : EndIf
 InputTouchDispatch(*sample\x,*sample\y,id,*sample\phase,*sample\ticks,-1)
 If InputTouchPop(#AIO_KEYBOARD,@event[0])<>1 : ProcedureReturn : EndIf
 previous=zkbLastKey[id-1]-1 : hit=-1
 If *sample\phase=#AIT_DOWN Or *sample\phase=#AIT_MOVE : hit=TouchKeyboardHitKey(*sample\x,*sample\y) : EndIf
 zkbLastKey[id-1]=hit+1
 oldShift=TouchKeyboardShiftState() : oldCtrl=TouchKeyboardCtrlState()
 TouchKeyboardRouteOnSurface(@event[0],0)
 If TouchKeyboardPage()<>zkbPage
  ZkbLayout(zkbFitted)
 ElseIf TouchKeyboardViewVisible()<>Bool(TouchKeyboardDesiredState()<>#TK_STATE_HIDDEN)
  ZkbReconcile()
 ElseIf TouchKeyboardViewVisible()<>0
  ; Mark only keys whose appearance can have changed in this contact. A
  ; modifier changes the labels across the page.
  If oldShift<>TouchKeyboardShiftState() Or oldCtrl<>TouchKeyboardCtrlState() Or *sample\phase=#AIT_CANCEL
   TouchKeyboardMarkAll()
  ElseIf previous<>hit
   TouchKeyboardMarkKey(previous) : TouchKeyboardMarkKey(hit)
  Else
   ZkbPublish() : ProcedureReturn
  EndIf
  zkbDirty=1 : ConOverlayDamage()
 EndIf
 ZkbPublish()
EndProcedure

Procedure.i ZkbPrepare(full.i,rows.i)
 Protected n.i,i.i
 If zkbFitted=0 Or TouchKeyboardLayoutOk()=0 : ProcedureReturn 0 : EndIf
 If full=0 And zkbDirty=0
  If rows=0 Or TouchKeyboardViewVisible()<>0 : ProcedureReturn 0 : EndIf
  TouchKeyboardMarkButton()
 EndIf
 If full<>0 : n=TouchKeyboardPaint(#TKB_RENDER_GPU,#TKB_DAMAGE_ALL)
 Else : n=TouchKeyboardPaint(#TKB_RENDER_GPU,#TKB_DAMAGE_CHANGED) : EndIf
 If TouchKeyboardDrawOverflowed()<>0 : ProcedureReturn -1 : EndIf
 If nvpFontActivate(@zngFont)<>0 : ProcedureReturn -1 : EndIf
 For i=0 To n-1
  If TouchKeyboardDrawKind(i)=#TKB_DRAW_TEXT
   NeonFontSetup(#NEON_FONT_MONO,TouchKeyboardDrawScale(i),0)
   If NeonVkChromeWarmTrueTypeText(NeonVkChromeFontPixelHeight(#NEON_FONT_MONO),TouchKeyboardDrawText(i))<0 : ProcedureReturn -1 : EndIf
  EndIf
 Next
 NeonFontSetup(#NEON_FONT_MONO,1,0)
 ProcedureReturn n
EndProcedure

Procedure ZkbCommand()
 SkipSpace() : gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt : SkipSpace()
 If gLine[gPos]<>0 : PrintN("!! Use screen keyboard show, hide or state.") : ProcedureReturn : EndIf
 If zngBlanked<>0 Or zngUp=0 : PrintN("!! Turn the display on with screen on first.") : ProcedureReturn : EndIf
 If ZtCapacity()=0 : PrintN("No touchscreen is attached.") : ProcedureReturn : EndIf
 ZkbTick()
 If WordIs("show") Or WordIs("on") Or WordIs("up")
  If TouchKeyboardLayoutOk()=0 : PrintN(TouchKeyboardRefusal()) : ProcedureReturn : EndIf
  TouchKeyboardShow(#AIF_COMMAND_LINE,0) : ZkbReconcile()
 ElseIf WordIs("hide") Or WordIs("off") Or WordIs("down")
  ZkbCancel() : TouchKeyboardHide() : ZkbReconcile()
 ElseIf gWordLen<>0 And WordIs("status")=0 And WordIs("state")=0
  PrintN("!! Use screen keyboard show, hide or state.") : ProcedureReturn
 EndIf
 If TouchKeyboardViewVisible()<>0 : PrintN("Touch keyboard: up.") : Else : PrintN("Touch keyboard: down.") : EndIf
 If TouchKeyboardLayoutOk()<>0
  Print("Keys ") : PrintDec(TouchKeyboardKeys()) : Print("  rows ") : PrintDec(TouchKeyboardRows())
  Print("  band y=") : PrintDec(TouchKeyboardBandY()) : Print("  height=") : PrintDec(TouchKeyboardBandH())
  Print("  console rows=") : PrintDec(ConViewRows()) : PrintNl()
 ElseIf TouchKeyboardRefusal()<>0
  PrintN(TouchKeyboardRefusal())
 EndIf
EndProcedure
