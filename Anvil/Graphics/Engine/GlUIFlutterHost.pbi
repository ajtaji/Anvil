; SPDX-License-Identifier: MIT
; GlUIFlutterHost.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterHost.pbi - input, touch, pointer shape, focus and dragging
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; Provides:
;   NeonF_HostEvent, NeonF_HostFrame, NeonF_HostDrop, NeonF_RightClick,
;   NeonF_CursorSet, NeonF_BeginNav, NeonF_DragSource, NeonF_DropTarget,
;   NeonF_DragActive.
; A program that feeds Neon_ChromeBeginFrame itself goes on working; it sets
; NeonF_RightClicked and NeonF_Touch itself if it wants them.
; ============================================================================

Structure nfKeyEvent Align #PB_Structure_AlignC
  Code.i
  Char.i
  Ctrl.b
  Shift.b
EndStructure

; What came from the window since the last frame
Global NewList nfKeys.nfKeyEvent()
; Ctrl and Shift as they were when a key went down. Asked for later, when its event is taken out of the queue, they may be
; up again: a quick tap, a keyboard on the screen, a program that types for its user.
Structure nfKeyMods Align #PB_Structure_AlignC
  Code.i
  Ctrl.b
  Shift.b
EndStructure
Global NewList nfMods.nfKeyMods()
Global nfHostDown.b = #False, nfHostClick.b = #False, nfHostRight.b = #False
Global nfHostWheel.i = 0, nfHostFinger.b = #False
Global nfHostX.i = -1, nfHostY.i = -1
Global nfHostFrames.b = #False                  ; NeonF_HostFrame gives out the keys kept here
Global nfSysType.s = "", nfSysData.s = ""       ; dropped by the system, offered to this frame's targets
Global nfSysNextType.s = "", nfSysNextData.s = ""

; The pointer is a finger. On Windows NeonF_HostEvent finds out; elsewhere the program sets it.
Global NeonF_Touch.b = #False
#NEONF_TOUCH_IDLE   = 0
#NEONF_TOUCH_WAIT   = 1          ; down, and not yet known what for
#NEONF_TOUCH_SCROLL = 2
#NEONF_TOUCH_PASS   = 3          ; the widget under it has it
#NEONF_TOUCH_TAP    = 4          ; lifted without moving: pressed for one frame
#NEONF_TOUCH_HELD   = 5          ; a long press was made of it
Global NeonF_TouchState.i = #NEONF_TOUCH_IDLE
Global nfTouchX.f, nfTouchY.f, nfTouchLastY.f, nfTouchT.f, nfTouchFirst.b, nfGlideVel.f = 0.0

; The pointer's shape, a #PB_Cursor_ constant. NeonF_OverlayEnd sets it on the window's OpenGL gadget unless
; NeonF_CursorAuto is #False.
Global NeonF_CursorShape.i = #PB_Cursor_Default
Global NeonF_CursorAuto.b = #True
Global nfCursorWant.i = -1, nfCursorMade.i = -1

Structure nfDragState Align #PB_Structure_AlignC
  Armed.i
  Active.b
  ByKey.b
  ID.i
  X.f : Y.f
  Type.s
  Content.s
  Label.s
EndStructure
Global nfDnd.nfDragState

Procedure nfResetHost()
  ClearList(nfKeys()) : ClearList(nfMods())
  nfHostDown = #False : nfHostClick = #False : nfHostRight = #False : nfHostWheel = 0
  nfSysType = "" : nfSysData = "" : nfSysNextType = "" : nfSysNextData = ""
  NeonF_TouchState = #NEONF_TOUCH_IDLE : nfGlideVel = 0.0
  nfCursorWant = -1
  nfDnd\Armed = 0 : nfDnd\Active = #False : nfDnd\ByKey = #False
EndProcedure

; ----------------------------------------------------------------------------
; EVENTS AND FRAMES
; ----------------------------------------------------------------------------
Procedure nfModsNote(Code.i, Ctrl.i, Shift.i)
  If ListSize(nfMods()) > 64 : ClearList(nfMods()) : EndIf          ; nobody takes them
  LastElement(nfMods()) : AddElement(nfMods())
  nfMods()\Code = GL_KeyEventCode(Code) : nfMods()\Ctrl = Bool(Ctrl <> 0) : nfMods()\Shift = Bool(Shift <> 0)
EndProcedure

Procedure nfHostKey(Code.i, Char.i)
  If ListSize(nfKeys()) > 64 : ProcedureReturn : EndIf          ; nobody is drawing: do not pile up
  LastElement(nfKeys())
  If Char And ListSize(nfKeys()) > 0 And nfKeys()\Code And nfKeys()\Char = 0
    nfKeys()\Char = Char                                        ; the character of the key just before it
    ProcedureReturn
  EndIf
  AddElement(nfKeys())
  nfKeys()\Code = Code : nfKeys()\Char = Char
  If Code
    ForEach nfMods()
      If nfMods()\Code = GL_KeyEventCode(Code)
        nfKeys()\Ctrl = nfMods()\Ctrl : nfKeys()\Shift = nfMods()\Shift
        While PreviousElement(nfMods()) : DeleteElement(nfMods(), 1) : Wend       ; those before it came to nothing
        FirstElement(nfMods()) : DeleteElement(nfMods())
        ProcedureReturn
      EndIf
    Next
  EndIf
  nfKeys()\Ctrl = Bool(GL_KeyHeld(#GL_Key_Control) <> 0) : nfKeys()\Shift = Bool(GL_KeyHeld(#GL_Key_Shift) <> 0)
EndProcedure

; Windows marks the mouse messages it makes from a finger.

; Give it every event WindowEvent() or WaitWindowEvent() returns, before the program's own Select. #True: it was input
; for the kit.

; Files and text dragged onto the window from the system come to NeonF_DropTarget as the types "files" and "text".

; Does a press here belong to the widget at once: sliders, bars, dials, handles.
Procedure.b nfTouchDirect(ZoneID.i)
  Select (ZoneID >> 42) & $3FFFFF
    Case 26, 31, 32, 45, 48, 49, 54, 59 : ProcedureReturn #True
  EndSelect
  ProcedureReturn #False
EndProcedure

; A finger's place and state become the pointer's. A finger that moves scrolls the view under it, one that is lifted
; where it came down presses there, one that rests is a right click; the glide goes on after it.
Procedure nfTouchStep(X.f, Y.f, *Down.Integer, *Right.Integer, *AtStart.Integer, Dt.f)
  Protected isDown.b = Bool(*Down\i <> 0), dist.f
  *AtStart\i = 0
  Select NeonF_TouchState
    Case #NEONF_TOUCH_IDLE
      If isDown
        nfTouchX = X : nfTouchY = Y : nfTouchLastY = Y : nfTouchT = 0.0
        nfGlideOn = #False : nfGlideKey = "" : nfGlideVel = 0.0
        If nfTouchDirect(Neon_HoverIdAt(X, Y))
          NeonF_TouchState = #NEONF_TOUCH_PASS
        Else
          NeonF_TouchState = #NEONF_TOUCH_WAIT : *Down\i = 0
        EndIf
      EndIf
    Case #NEONF_TOUCH_WAIT
      nfTouchT + Dt
      dist = nfMax(Abs(X - nfTouchX), Abs(Y - nfTouchY))
      If Not isDown
        NeonF_TouchState = #NEONF_TOUCH_TAP : *Down\i = 1 : *AtStart\i = 1
      ElseIf dist > Neon_S(9.0)
        If Abs(Y - nfTouchY) >= Abs(X - nfTouchX) And nfScrollPrev <> ""
          NeonF_TouchState = #NEONF_TOUCH_SCROLL : *Down\i = 0
          nfGlideOn = #True : nfGlideKey = nfScrollPrev : nfGlideDY = Y - nfTouchY : nfTouchLastY = Y : nfGlideVel = 0.0
        Else
          NeonF_TouchState = #NEONF_TOUCH_PASS : *AtStart\i = 1      ; the press first, where it was made; then the way
        EndIf
      ElseIf nfTouchT > 0.5
        NeonF_TouchState = #NEONF_TOUCH_HELD : *Down\i = 0 : *Right\i = 1
      Else
        *Down\i = 0
      EndIf
    Case #NEONF_TOUCH_SCROLL
      *Down\i = 0
      If isDown
        nfGlideDY = Y - nfTouchLastY
        If Dt > 0.0001 : nfGlideVel = nfLerp(nfGlideVel, nfGlideDY / Dt, 1.0 - Exp(-Dt * 28.0)) : EndIf
        nfTouchLastY = Y
      Else
        NeonF_TouchState = #NEONF_TOUCH_IDLE
      EndIf
    Case #NEONF_TOUCH_PASS, #NEONF_TOUCH_HELD
      If NeonF_TouchState = #NEONF_TOUCH_HELD : *Down\i = 0 : EndIf
      If Not isDown : NeonF_TouchState = #NEONF_TOUCH_IDLE : EndIf
    Case #NEONF_TOUCH_TAP
      *Down\i = 0 : *AtStart\i = 1 : NeonF_TouchState = #NEONF_TOUCH_IDLE
  EndSelect

  If NeonF_TouchState <> #NEONF_TOUCH_SCROLL And nfGlideOn
    If Abs(nfGlideVel) > Neon_S(24.0)
      nfGlideDY = nfGlideVel * Dt : nfGlideVel * Exp(-Dt * 2.8)
    Else
      nfGlideOn = #False : nfGlideKey = "" : nfGlideVel = 0.0 : nfGlideDY = 0.0
    EndIf
  EndIf
EndProcedure

; Begins a frame with what came in since the last one, in place of Neon_ChromeBeginFrame. KeyNav: Tab moves the focus.
Procedure NeonF_HostFrame(Dt.f, KeyNav.b = #True)
  nfHostFrames = #True
  Protected x.i = WindowMouseX(Util_MainWindowID), y.i = WindowMouseY(Util_MainWindowID)
  Protected down.i = Bool(nfHostDown Or nfHostClick), right.i = nfHostRight, wheel.i = nfHostWheel
  Protected code.i, char.i, ctrl.b, shift.b, atStart.i, vx.f, vy.f
  If (x < 0 Or y < 0) And nfHostDown : x = nfHostX : y = nfHostY : EndIf      ; dragged out of the window: the last place
  nfHostX = x : nfHostY = y
  nfHostClick = #False : nfHostRight = #False : nfHostWheel = 0

  If FirstElement(nfKeys())                                                   ; one key a frame, none is lost
    code = nfKeys()\Code : char = nfKeys()\Char : ctrl = nfKeys()\Ctrl : shift = nfKeys()\Shift
    DeleteElement(nfKeys())
  ElseIf GL_KeyHeld(#GL_Key_Control)
    ctrl = #True
  EndIf

  MapPhysicalToVirtual(x, y, @vx, @vy) : If Neon_MirrorX : vx = Util_BaseWidth - vx : EndIf
  If NeonF_Touch Or nfHostFinger Or NeonF_TouchState <> #NEONF_TOUCH_IDLE Or nfGlideOn
    nfTouchStep(vx, vy, @down, @right, @atStart, Dt)
  EndIf
  If Not nfHostDown And NeonF_TouchState = #NEONF_TOUCH_IDLE And Not down : nfHostFinger = #False : EndIf

  Neon_ChromeBeginFrame(x, y, down, wheel, code, char, Dt)
  If atStart : Neon_MX = nfTouchX : Neon_MY = nfTouchY : EndIf
  Neon_KeyCtrl = ctrl : NeonF_KeyShift = shift : NeonF_RightClicked = Bool(right)
  If ListSize(nfKeys()) > 0 Or nfGlideOn Or NeonF_TouchState = #NEONF_TOUCH_WAIT Or NeonF_TouchState = #NEONF_TOUCH_TAP
    Neon_AnimationActive = #True
  EndIf
  nfSysType = nfSysNextType : nfSysData = nfSysNextData : nfSysNextType = "" : nfSysNextData = ""
  If KeyNav : NeonF_KeyboardNav(Dt) : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; RIGHT CLICK AND POINTER SHAPE
; ----------------------------------------------------------------------------
; The right button (or a long press) in this rectangle, once. Call it after the widgets that lie in it have been drawn:
; a text input takes it for its own menu.
Procedure.b NeonF_RightClick(X.f, Y.f, W.f, H.f)
  If Not NeonF_RightClicked Or Not nfCanHit(X, Y, W, H) : ProcedureReturn #False : EndIf
  NeonF_RightClicked = #False
  ProcedureReturn #True
EndProcedure

; The pointer's shape for this frame, for something the program draws itself: call it while the pointer is there.
Procedure NeonF_CursorSet(Shape.i)
  nfCursorWant = Shape
EndProcedure

Procedure.i nfCursorFind()
  Protected i.i, id.i, kind.i
  If nfCursorWant >= 0 : ProcedureReturn nfCursorWant : EndIf
  If nfDnd\Active And Not nfDnd\ByKey : ProcedureReturn #PB_Cursor_Arrows : EndIf
  If Neon_NavOn : ProcedureReturn #PB_Cursor_Default : EndIf
  If nfEditDragID And Neon_MouseDown : ProcedureReturn #PB_Cursor_IBeam : EndIf
  For i = Neon_HotCount - 1 To 0 Step -1
    If Neon_Hit(Neon_Hot(i)\x, Neon_Hot(i)\y, Neon_Hot(i)\w, Neon_Hot(i)\h) : id = Neon_Hot(i)\id : Break : EndIf
  Next
  kind = (id >> 42) & $3FFFFF
  If nfDragSplitID And Neon_MouseDown : kind = 54 : id = nfDragSplitVert : EndIf
  Select kind
    Case 0, 31, 32 : ProcedureReturn #PB_Cursor_Default
    Case 9, 46     : ProcedureReturn #PB_Cursor_IBeam
    Case 54        : If id & 1 : ProcedureReturn #PB_Cursor_UpDown : EndIf : ProcedureReturn #PB_Cursor_LeftRight
    Case 1, 20 To 30, 33 To 45, 47 To 67 : ProcedureReturn #PB_Cursor_Hand
  EndSelect
  ProcedureReturn #PB_Cursor_Default
EndProcedure

; ----------------------------------------------------------------------------
; THE FOCUS, ALSO TO WHAT IS SCROLLED OUT OF SIGHT
; ----------------------------------------------------------------------------
; Scrolls the view a hidden control is in until it shows. Returns how far the control moves down the window by it.
Procedure.f nfReveal(*H.nfHiddenZone)
  Protected off.f = *H\Off, top.f = *H\Y - *H\ViewY, edge.f = Neon_S(8.0), was.i
  Select *H\Kind
    Case 0, 2
      If top < edge : off + top - edge : ElseIf top + *H\H > *H\ViewH - edge : off + top + *H\H - *H\ViewH + edge : EndIf
      off = nfClamp(Round(off, #PB_Round_Nearest), 0.0, *H\MaxOff)
      If *H\Kind = 0
        Neon_Animation("nfsvt:" + *H\Key) = off : Neon_Animation("nfsv:" + *H\Key) = off
      Else
        nfReoScroll(*H\Key) = off
      EndIf
      ProcedureReturn *H\Off - off
    Case 1
      was = *H\Top\i : *H\Top\i = *H\NewTop
      Neon_Animation("nftop:" + *H\Key) = *H\NewTop
      ProcedureReturn (was - *H\NewTop) * *H\H
  EndSelect
  ProcedureReturn 0.0
EndProcedure

; The focus goes to Neon_HotPrev(Pick); Hid is its hidden zone, -1 when all of it shows.
Procedure nfNavPick(Pick.i, Hid.i)
  Protected shift.f, kind.i
  If Hid >= 0
    shift = nfReveal(@nfHiddenPrev(Hid))
    kind = (nfHiddenPrev(Hid)\ID >> 42) & $3FFFFF
    Neon_HotPrev(Pick)\id = nfHiddenPrev(Hid)\ID
    ; a button has no number of its own: it is known by its place, and that has just changed
    If kind >= 20 And kind <= 22 : Neon_HotPrev(Pick)\id = Neon_HotKey(kind, nfHiddenPrev(Hid)\X, nfHiddenPrev(Hid)\Y + shift) : EndIf
    Neon_HotPrev(Pick)\x = nfHiddenPrev(Hid)\X : Neon_HotPrev(Pick)\y = nfHiddenPrev(Hid)\Y + shift
    Neon_HotPrev(Pick)\w = nfHiddenPrev(Hid)\W : Neon_HotPrev(Pick)\h = nfHiddenPrev(Hid)\H
  EndIf
  Neon_NavID = Neon_HotPrev(Pick)\id
EndProcedure

; One step of the focus: Neon_ChromeBeginNav with the difference that #NEON_NAV_NEXT and #NEON_NAV_PREV also go to the
; controls a scroll view, a list, a table or a tree hides, and bring them into view. A pad's host calls it in place of
; Neon_ChromeBeginNav.
Procedure NeonF_BeginNav(Action.i, Dt.f, KeyChar.i = 0)
  If (Action <> #NEON_NAV_NEXT And Action <> #NEON_NAV_PREV) Or nfHiddenPrevCount = 0 Or Neon_MenuAnyOpenLastFrame
    Neon_ChromeBeginNav(Action, Dt, KeyChar)
    ProcedureReturn
  EndIf
  ; Both kinds in the order they were drawn: a hidden one as -1 - its number
  Protected i.i, j.i, n.i, cur.i = -1, pick.i, hid.i = -1
  Protected Dim order.i(Neon_HotPrevCount + nfHiddenPrevCount)
  For i = 0 To Neon_HotPrevCount
    While j < nfHiddenPrevCount And nfHiddenPrev(j)\Before <= i
      If Not nfHiddenPrev(j)\Partial : order(n) = -1 - j : n + 1 : EndIf
      j + 1
    Wend
    If i < Neon_HotPrevCount And Neon_NavTakes(i) : order(n) = i : n + 1 : EndIf
  Next
  If n = 0 : Neon_ChromeBeginNav(Action, Dt, KeyChar) : ProcedureReturn : EndIf
  For i = 0 To n - 1
    If order(i) >= 0 : If Neon_HotPrev(order(i))\id = Neon_NavID : cur = i : Break : EndIf
    ElseIf nfHiddenPrev(-1 - order(i))\ID = Neon_NavID : cur = i : Break : EndIf
  Next
  If cur < 0 And Neon_NavID <> 0 : Neon_ChromeBeginNav(Action, Dt, KeyChar) : ProcedureReturn : EndIf

  If Action = #NEON_NAV_NEXT
    cur + 1 : If cur >= n : cur = 0 : EndIf
  Else
    cur - 1 : If cur < 0 : cur = n - 1 : EndIf
  EndIf
  pick = order(cur)
  If pick >= 0
    For i = 0 To nfHiddenPrevCount - 1
      If nfHiddenPrev(i)\Partial And nfHiddenPrev(i)\ID = Neon_HotPrev(pick)\id : hid = i : Break : EndIf
    Next
  Else
    hid = -1 - pick
    If Neon_HotPrevCount >= #NEON_MAXHOT : Neon_ChromeBeginNav(Action, Dt, KeyChar) : ProcedureReturn : EndIf
    pick = Neon_HotPrevCount : Neon_HotPrevCount + 1
  EndIf
  nfNavPick(pick, hid) : Neon_ChromeBeginNav(#NEON_NAV_NONE, Dt, KeyChar)
EndProcedure

; What was asked for from outside: the focus goes there, and a press is made there with it. #True when that was this
; frame's doing.
Procedure.b nfAskGo(Dt.f)
  Protected i.i, pick.i = -1, hid.i = -1, zone.i = nfAskZone, act.i = #NEON_NAV_NONE, kind.i = (nfAskZone >> 42) & $3FFFFF
  If nfAsk <> #nfAskFocus And nfAsk <> #nfAskPress : ProcedureReturn #False : EndIf
  If nfAsk = #nfAskPress : act = #NEON_NAV_ACTIVATE : EndIf
  If kind = 45                                         ; two thumbs, one zone
    nfRangeThumb(Str((zone >> 21) & $1FFFFF)) = zone & 1 : zone = zone & ~$1FFFFF : act = #NEON_NAV_NONE
  EndIf
  For i = 0 To Neon_HotPrevCount - 1 : If Neon_HotPrev(i)\id = zone : pick = i : Break : EndIf : Next
  For i = 0 To nfHiddenPrevCount - 1 : If nfHiddenPrev(i)\ID = zone : hid = i : Break : EndIf : Next
  If pick < 0
    If hid < 0 Or Neon_HotPrevCount >= #NEON_MAXHOT : ProcedureReturn #False : EndIf
    pick = Neon_HotPrevCount : Neon_HotPrevCount + 1
  EndIf
  nfKbdOn = #True : nfKbdMX = Neon_MX : nfKbdMY = Neon_MY
  Select kind
    Case 9, 46  : nfNavWant = #True : Neon_FocusID = 0 : act = #NEON_NAV_NONE      ; a text input is pressed by giving it the keyboard
    Case 56, 57                                                                     ; a suggestion: the input keeps the keyboard
    Default     : Neon_FocusID = 0
  EndSelect
  nfAsk = #nfAskNone
  nfNavPick(pick, hid)
  Neon_ChromeBeginNav(act, Dt)
  Neon_AnimationActive = #True
  ProcedureReturn #True
EndProcedure

; ----------------------------------------------------------------------------
; DRAGGING FROM ONE PLACE TO ANOTHER
; ----------------------------------------------------------------------------
; Makes this rectangle something that can be dragged: Type says what it is, Content is what the target gets, Label what the
; pointer carries. With the keyboard or a pad a press picks it up, a press on a target puts it there, Escape gives up.
; #True while it is on its way.
Procedure.b NeonF_DragSource(ID.i, X.f, Y.f, W.f, H.f, Type.s, Content.s, Label.s = "")
  Protected over.b = nfCanHit(X, Y, W, H)
  If Not NeonF_OverlayBlocksMouse() And Not nfDnd\Active : nfZone(X, Y, W, H, Neon_HotKey(63, ID, 0)) : EndIf
  If Label <> "" : nfSay(#NEONF_ROLE_BUTTON, Label, X, Y, W, H, Neon_HotKey(63, ID, 0), nfSayIf(Bool(nfDnd\Active And nfDnd\ID = ID), #NEONF_IS_SELECTED)) : EndIf
  If over And Neon_MouseClicked And Not nfDnd\Active
    nfDnd\ID = ID : nfDnd\X = Neon_MX : nfDnd\Y = Neon_MY
    If Neon_NavOn
      nfDnd\Active = #True : nfDnd\ByKey = #True : nfDnd\Type = Type : nfDnd\Content = Content : nfDnd\Label = Label
      Neon_MouseClicked = #False                          ; this press is used up
    Else
      nfDnd\Armed = #True : nfDnd\ByKey = #False
    EndIf
  ElseIf nfDnd\Armed And nfDnd\ID = ID And Not nfDnd\Active And Neon_MouseDown
    If Abs(Neon_MX - nfDnd\X) > Neon_S(6.0) Or Abs(Neon_MY - nfDnd\Y) > Neon_S(6.0)
      nfDnd\Active = #True : nfDnd\Type = Type : nfDnd\Content = Content : nfDnd\Label = Label
    EndIf
  EndIf
  ProcedureReturn Bool(nfDnd\Active And nfDnd\ID = ID)
EndProcedure

; Something of this type is being dragged ("" = anything).
Procedure.b NeonF_DragActive(Type.s = "")
  ProcedureReturn Bool(nfDnd\Active And (Type = "" Or nfDnd\Type = Type))
EndProcedure

Procedure.b nfTypeFits(Types.s, Type.s)
  ProcedureReturn Bool(FindString("|" + Types + "|", "|" + Type + "|") > 0)
EndProcedure

; A place that takes what is dragged there: Types are the types it wants, "|" between them; "files" (one path a line) and
; "text" come from the system. #True on the frame it arrives, with it in *Content and its type in *Type.
Procedure.b NeonF_DropTarget(X.f, Y.f, W.f, H.f, Types.s, *Content.String, *Type.String = 0, Radius.f = -1.0)
  Protected over.b, got.b = #False
  If Not *Content : ProcedureReturn #False : EndIf
  If nfSysType <> "" And nfTypeFits(Types, nfSysType) And nfCanHit(X, Y, W, H)
    *Content\s = nfSysData : If *Type : *Type\s = nfSysType : EndIf
    nfSysType = "" : nfSysData = ""
    ProcedureReturn #True
  EndIf
  If Not nfDnd\Active Or Not nfTypeFits(Types, nfDnd\Type) : ProcedureReturn #False : EndIf
  If Not NeonF_OverlayBlocksMouse() : nfZone(X, Y, W, H, Neon_HotKey(64, X, Y)) : EndIf
  over = nfCanHit(X, Y, W, H)
  If Radius < 0.0 : Radius = Neon_S(NeonF_Theme\RadiusMedium) : EndIf
  If over
    NeonF_RoundRect(X, Y, W, H, Radius, NeonF_Theme\PrimaryR, NeonF_Theme\PrimaryG, NeonF_Theme\PrimaryB, 0.16)
  EndIf
  NeonF_RoundBorder(X, Y, W, H, Radius, Neon_S(nfLerp(1.2, 2.2, over)), NeonF_Theme\PrimaryR, NeonF_Theme\PrimaryG, NeonF_Theme\PrimaryB,
                    nfLerp(0.45, 1.0, over))
  If nfDnd\ByKey : got = Bool(over And Neon_MouseClicked) : Else : got = Bool(over And Not Neon_MouseDown) : EndIf
  If got
    *Content\s = nfDnd\Content : If *Type : *Type\s = nfDnd\Type : EndIf
    nfDnd\Active = #False : nfDnd\Armed = #False : Neon_MouseClicked = #False
  EndIf
  ProcedureReturn got
EndProcedure

; ----------------------------------------------------------------------------
; THE WINDOW'S OWN MESSAGES: a screen reader's question, and the input methods of Chinese, Japanese and Korean
; ----------------------------------------------------------------------------

; ----------------------------------------------------------------------------
; THE END OF A FRAME (called by NeonF_OverlayEnd)
; ----------------------------------------------------------------------------
Procedure nfHostFlush()
  Protected *T.NeonFTheme = @NeonF_Theme, *f.GLFont = *Neon_FontSmall
  If nfDnd\Active
    Neon_AnimationActive = #True
    If Neon_KeyCode = #PB_Shortcut_Escape
      nfDnd\Active = #False : nfDnd\Armed = #False : Neon_KeyCode = 0
    ElseIf Not nfDnd\ByKey And Not Neon_MouseDown
      nfDnd\Active = #False : nfDnd\Armed = #False          ; let go where nothing takes it
    ElseIf nfDnd\ByKey And Not Neon_NavOn
      nfDnd\Active = #False                                 ; the mouse took over
    Else
      If Not *f : *f = *Neon_FontUI : EndIf
      Protected w.f = Neon_S(28.0), h.f = Neon_S(30.0), x.f = Neon_MX + Neon_S(12.0), y.f = Neon_MY + Neon_S(10.0), lh.f
      If *f : lh = *f\LineHeight : h = nfMax(h, lh + Neon_S(10.0)) : EndIf
      If *f And nfDnd\Label <> "" : w = Neon_TextWidth(*f, nfDnd\Label) + Neon_S(24.0) : EndIf
      x = nfClamp(x, 0.0, nfMax(Util_BaseWidth - w, 0.0)) : y = nfClamp(y, 0.0, nfMax(Util_BaseHeight - h, 0.0))
      NeonF_Shadow(x, y, w, h, h * 0.5, 4.0)
      NeonF_RoundRect(x, y, w, h, h * 0.5, *T\PrimaryContR, *T\PrimaryContG, *T\PrimaryContB, 0.96)
      If nfDnd\Label <> "" : Neon_TextCentre(*f, x, w, y + (h - lh) * 0.5, nfDnd\Label, *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB) : EndIf
    EndIf
  ElseIf Not Neon_MouseDown
    nfDnd\Armed = #False
  EndIf
  nfSysType = "" : nfSysData = ""
  nfHostHook(#True) : nfImeFrame()

  NeonF_CursorShape = nfCursorFind() : nfCursorWant = -1
  nfCursorMade = NeonF_CursorShape
EndProcedure
