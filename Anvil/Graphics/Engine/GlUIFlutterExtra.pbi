; SPDX-License-Identifier: MIT
; GlUIFlutterExtra.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterExtra.pbi - Advanced Inputs, Pickers, Data & Layout for GlUIFlutter
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; Provides:
;   NeonF_RangeSlider, NeonF_TextArea, NeonF_SpinBox, NeonF_DatePicker,
;   NeonF_TimePicker, NeonF_ColorPicker, NeonF_ExpansionBegin/End/Height,
;   NeonF_TableBegin/Row/End, NeonF_Avatar, NeonF_Carousel,
;   NeonF_LayoutRow/Column/Wrap/Next/Space/End.
; ============================================================================

; --- Private state ---
Structure nfLayoutFrame Align #PB_Structure_AlignC
  Mode.i       ; 0=Row, 1=Column, 2=Wrap, 3=Flex, 4=Grid
  X.f : Y.f : W.f : H.f
  CurX.f : CurY.f
  RowMaxH.f
  GapX.f : GapY.f
  Vertical.b   ; Flex
  RemMain.f    ; Flex: what NeonF_LayoutExpanded shares out
  Cols.i : Index.i : RowH.f    ; Grid
  AutoKey.s                    ; NeonF_AutoBegin: whose sizes are being added up
  AccN.i : AccMain.f : AccCross.f : AccWeight.f
  Cross.i : Weight.f
EndStructure

Global nfDragRangeID.i = 0, nfDragRangeThumb.i = 0
Global nfDragColorID.i = 0, nfDragColorPart.i = 0 ; 1=SV, 2=Hue, 3=Alpha
Global nfDragTimeID.i = 0
Global NewMap nfTimeMode.i()       ; 0=Hour, 1=Minute
Global NewMap nfCpHue.f()
Global NewMap nfExpH.f()
Global NewMap nfSpinEdit.String()  ; the text of a spin box while it is being typed in
; The calendar's and the clock's words, which a program may put in its own language
Global NeonF_WordMonths.s = "January|February|March|April|May|June|July|August|September|October|November|December"
Global NeonF_WordWeekdays.s = "Su|Mo|Tu|We|Th|Fr|Sa", NeonF_WordAmPm.s = "AM|PM"
Global NewMap nfRangeThumb.i()     ; the thumb a key or pad moves: 0=low, 1=high
Global NewMap nfTableCount.i()

Global nfExpInside.b = #False
Global nfExpClipped.b = #False

Global nfTblInside.b = #False
Global nfTblID.i = 0
Global nfTblX.f, nfTblY.f, nfTblW.f, nfTblH.f, nfTblRowH.f, nfTblHeadH.f
Global Dim nfTblColX.f(16)         ; where each column starts, and the end of the last
Global nfTblCols.i = 0, nfTblRow.i = 0, nfTblTop.f = 0.0, nfTblFirst.i = 0, nfTblWant.i = 0
Global nfTblLazy.i = -1, nfTblGiven.i = -1
Global NewMap nfTblOwnTop.i()          ; where a table without *ScrollTop is scrolled to
Global *nfTblTopPtr.Integer = 0

Global Dim nfLayoutStack.nfLayoutFrame(15)
Global nfLayoutDepth.i = 0
Global nfLayoutOver.i = 0          ; containers pushed past the 16th

Procedure nfResetExtra()
  nfDragRangeID = 0 : nfDragRangeThumb = 0
  nfDragColorID = 0 : nfDragColorPart = 0
  nfDragTimeID = 0
  ClearMap(nfTimeMode())
  ClearMap(nfCpHue())
  ClearMap(nfExpH())
  ClearMap(nfSpinEdit())
  ClearMap(nfRangeThumb())
  ClearMap(nfTableCount()) : ClearMap(nfTblOwnTop()) : nfTblLazy = -1
  nfExpInside = #False : nfExpClipped = #False
  nfTblInside = #False : *nfTblTopPtr = 0
  nfLayoutDepth = 0 : nfLayoutOver = 0
EndProcedure

; NeonF_OverlayEnd: a container begun and never ended goes with its frame.
Procedure nfFrameEndExtra()
  nfLayoutDepth = 0 : nfLayoutOver = 0
EndProcedure

; --- HSV / Calendar helpers ---
Procedure nfRgbToHsv(r.f, g.f, b.f, *h.Float, *s.Float, *v.Float)
  r = nfClamp(r, 0.0, 1.0) : g = nfClamp(g, 0.0, 1.0) : b = nfClamp(b, 0.0, 1.0)
  Protected mx.f = nfMax(r, nfMax(g, b))
  Protected mn.f = nfMin(r, nfMin(g, b))
  Protected d.f = mx - mn
  *v\f = mx
  If mx <= 0.0001 : *s\f = 0.0 : Else : *s\f = d / mx : EndIf
  If d <= 0.0001
    *h\f = 0.0
  Else
    If mx = r
      *h\f = (g - b) / d
      If g < b : *h\f + 6.0 : EndIf
    ElseIf mx = g
      *h\f = (b - r) / d + 2.0
    Else
      *h\f = (r - g) / d + 4.0
    EndIf
    *h\f / 6.0
  EndIf
EndProcedure

Procedure nfHsvToRgb(h.f, s.f, v.f, *r.Float, *g.Float, *b.Float)
  h = h - Int(h) : If h < 0.0 : h + 1.0 : EndIf
  s = nfClamp(s, 0.0, 1.0) : v = nfClamp(v, 0.0, 1.0)
  Protected i.i = Int(h * 6.0)
  Protected f.f = h * 6.0 - i
  Protected p.f = v * (1.0 - s)
  Protected q.f = v * (1.0 - f * s)
  Protected t.f = v * (1.0 - (1.0 - f) * s)
  Select i % 6
    Case 0 : *r\f = v : *g\f = t : *b\f = p
    Case 1 : *r\f = q : *g\f = v : *b\f = p
    Case 2 : *r\f = p : *g\f = v : *b\f = t
    Case 3 : *r\f = p : *g\f = q : *b\f = v
    Case 4 : *r\f = t : *g\f = p : *b\f = v
    Default : *r\f = v : *g\f = p : *b\f = q
  EndSelect
EndProcedure

Procedure.i nfDaysInMonth(Y.i, M.i)
  Select M
    Case 1, 3, 5, 7, 8, 10, 12 : ProcedureReturn 31
    Case 4, 6, 9, 11 : ProcedureReturn 30
    Case 2
      If (Y % 4 = 0 And Y % 100 <> 0) Or (Y % 400 = 0) : ProcedureReturn 29 : EndIf
      ProcedureReturn 28
  EndSelect
  ProcedureReturn 30
EndProcedure

Procedure.i nfDayOfWeek(Y.i, M.i, D.i)
  Protected t.i
  Select M
    Case 1 : t = 0 : Case 2 : t = 3 : Case 3 : t = 2 : Case 4 : t = 5
    Case 5 : t = 0 : Case 6 : t = 3 : Case 7 : t = 5 : Case 8 : t = 1
    Case 9 : t = 4 : Case 10 : t = 6 : Case 11 : t = 2 : Case 12 : t = 4
  EndSelect
  If M < 3 : Y - 1 : EndIf
  ProcedureReturn (Y + Y / 4 - Y / 100 + Y / 400 + t + D) % 7
EndProcedure

Procedure.s nfHexByte(v.i)
  If v < 0 : v = 0 : ElseIf v > 255 : v = 255 : EndIf
  ProcedureReturn RSet(Hex(v), 2, "0")
EndProcedure

; ----------------------------------------------------------------------------
; RANGE SLIDER (Two-thumb Material 3 slider)
; ----------------------------------------------------------------------------
Procedure.b NeonF_RangeSlider(ID.i, X.f, Y.f, W.f, H.f, *Low.Float, *High.Float, MinVal.f = 0.0, MaxVal.f = 1.0, Label.s = "", ShowValues.b = #True, Enabled.b = #True)
  If Not *Low Or Not *High Or MaxVal <= MinVal : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Protected labelH.f = 0.0 : If Label <> "" Or ShowValues : labelH = lh + Neon_S(6.0) : EndIf

  Protected trackY.f = Y + labelH + (H - labelH) * 0.5
  Protected thumbR.f = Neon_S(9.0)
  Protected padX.f = thumbR
  Protected spanW.f = nfMax(W - padX * 2.0, 1.0)

  *Low\f  = nfClamp(*Low\f, MinVal, MaxVal)
  *High\f = nfClamp(*High\f, *Low\f, MaxVal)
  Protected nLo.f = (*Low\f - MinVal) / (MaxVal - MinVal)
  Protected nHi.f = (*High\f - MinVal) / (MaxVal - MinVal)
  Protected xLo.f = X + padX + spanW * nLo
  Protected xHi.f = X + padX + spanW * nHi

  Protected over.b = Bool(Enabled And nfCanHit(X, Y + labelH, W, nfMax(H - labelH, Neon_S(24.0))))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y + labelH, W, nfMax(H - labelH, Neon_S(24.0)), Neon_HotKey(45, ID, 0))
  EndIf

  Protected changed.b = #False
  Protected asked.f
  If Enabled And nfAskedNum(Neon_HotKey(45, ID, 0), @asked) : *Low\f = nfClamp(asked, MinVal, *High\f) : changed = #True : EndIf
  If Enabled And nfAskedNum(Neon_HotKey(45, ID, 1), @asked) : *High\f = nfClamp(asked, *Low\f, MaxVal) : changed = #True : EndIf
  If Enabled
    If over And Neon_NavOn
      ; pressed by a key or a pad it changes thumb, Left and Right move that one
      Protected navThumb.i = nfRangeThumb(Str(ID)), navStep.f = (MaxVal - MinVal) * 0.05
      If Neon_MouseClicked : navThumb = 1 - navThumb : nfRangeThumb(Str(ID)) = navThumb : EndIf
      If Neon_KeyCode = #PB_Shortcut_Left Or Neon_KeyCode = #PB_Shortcut_Right
        If Neon_KeyCode = #PB_Shortcut_Left : navStep = -navStep : EndIf
        If navThumb = 0 : *Low\f = nfClamp(*Low\f + navStep, MinVal, *High\f) : Else : *High\f = nfClamp(*High\f + navStep, *Low\f, MaxVal) : EndIf
        Neon_KeyCode = 0 : changed = #True
      EndIf
    ElseIf over And Neon_MouseClicked
      nfDragRangeID = ID
      If Abs(Neon_MX - xLo) <= Abs(Neon_MX - xHi) : nfDragRangeThumb = 0 : Else : nfDragRangeThumb = 1 : EndIf
    EndIf
    If Not Neon_MouseDown And nfDragRangeID = ID : nfDragRangeID = 0 : EndIf
    If nfDragRangeID = ID And Neon_MouseDown
      Protected want.f = nfClamp((Neon_MX - (X + padX)) / spanW, 0.0, 1.0)
      Protected v.f = MinVal + want * (MaxVal - MinVal)
      If nfDragRangeThumb = 0
        If v > *High\f : v = *High\f : EndIf
        If Abs(v - *Low\f) > 0.0001 : *Low\f = v : changed = #True : EndIf
      Else
        If v < *Low\f : v = *Low\f : EndIf
        If Abs(v - *High\f) > 0.0001 : *High\f = v : changed = #True : EndIf
      EndIf
    EndIf
  ElseIf nfDragRangeID = ID
    nfDragRangeID = 0
  EndIf

  nLo = (*Low\f - MinVal) / (MaxVal - MinVal)
  nHi = (*High\f - MinVal) / (MaxVal - MinVal)
  xLo = X + padX + spanW * nLo
  xHi = X + padX + spanW * nHi
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  xLo = X + padX + spanW * (*Low\f - MinVal) / (MaxVal - MinVal) : xHi = X + padX + spanW * (*High\f - MinVal) / (MaxVal - MinVal)
  nfSay(#NEONF_ROLE_SLIDER, Trim(Label + " " + StringField(NeonF_WordFromTo, 1, "|")), xLo - thumbR, Y, thumbR * 2.0, H, Neon_HotKey(45, ID, 0), nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED))
  nfSayRange(*Low\f, MinVal, *High\f, (MaxVal - MinVal) * 0.05)
  nfSay(#NEONF_ROLE_SLIDER, Trim(Label + " " + StringField(NeonF_WordFromTo, 2, "|")), xHi - thumbR, Y, thumbR * 2.0, H, Neon_HotKey(45, ID, 1), nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED))
  nfSayRange(*High\f, *Low\f, MaxVal, (MaxVal - MinVal) * 0.05)
  If Neon_NavID = Neon_HotKey(45, ID, 0) And nfRangeThumb(Str(ID)) = 1 : nfAccNavAs = Neon_HotKey(45, ID, 1) : EndIf
  If Label <> "" : Neon_Text(*f, X, Y, Label, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha) : EndIf
  If ShowValues
    Protected rTxt.s
    If MaxVal - MinVal >= 10.0 : rTxt = StrF(*Low\f, 0) + " - " + StrF(*High\f, 0)
    Else : rTxt = StrF(*Low\f, 2) + " - " + StrF(*High\f, 2) : EndIf
    Neon_TextRight(*f, X + W, Y, rTxt, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  EndIf

  Protected trackH.f = Neon_S(6.0)
  NeonF_RoundRect(X + padX, trackY - trackH * 0.5, spanW, trackH, trackH * 0.5,
                  *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, alpha)
  If xHi - xLo > 0.5
    NeonF_RoundRect(xLo, trackY - trackH * 0.5, xHi - xLo, trackH, trackH * 0.5,
                    *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  EndIf

  ; Two circular thumbs
  Protected ti.i, tx.f, activeT.b
  For ti = 0 To 1
    If ti = 0 : tx = xLo : Else : tx = xHi : EndIf
    activeT = Bool(nfDragRangeID = ID And nfDragRangeThumb = ti)
    If Enabled And (activeT Or (over And Abs(Neon_MX - tx) < Neon_S(18.0)))
      NeonF_Circle(tx, trackY, Neon_S(18.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.18)
    EndIf
    If Enabled : NeonF_Shadow(tx - thumbR, trackY - thumbR, thumbR * 2.0, thumbR * 2.0, thumbR, 1.3) : EndIf
    NeonF_Circle(tx, trackY, thumbR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
    NeonF_Circle(tx, trackY, thumbR * 0.42, *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB, alpha)
  Next
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; MULTI-LINE TEXT AREA (Curved scrollable multi-line text input)
; ----------------------------------------------------------------------------
Procedure.b NeonF_TextArea(ID.i, X.f, Y.f, W.f, H.f, *Text.String, Label.s = "", Placeholder.s = "", *ScrollLine.Integer = 0, Enabled.b = #True, Wrap.b = #True)
  If Not *Text : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(17.0) : If *f : lh = *f\LineHeight + Neon_S(3.0) : EndIf
  Protected slh.f = Neon_S(12.0) : If *fs : slh = *fs\LineHeight : EndIf

  Protected key.s = Str(ID)
  Protected *S.nfEditState = nfEditFor(ID, *Text, 0)
  Protected padX.f = Neon_S(12.0), padY.f = Neon_S(10.0)
  Protected room.f = nfMax(W - padX - Neon_S(18.0), Neon_S(8.0))
  Protected visLines.i = nfMax(Int((H - padY * 2.0) / lh), 1)
  Protected zone.i = Neon_HotKey(46, ID, 0)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, W - Neon_S(12.0), H))
  Protected changed.b = #False, focused.b, line.i, pos.i, toLine.i, goal.f, keep.b, soft.b, maxTop.i, cx.f, lo.i, hi.i
  If Enabled And Not NeonF_OverlayBlocksMouse() : nfZone(X, Y, W - Neon_S(12.0), H, zone) : EndIf

  If *ScrollLine : *S\Top = *ScrollLine\i : EndIf
  Protected scrollKey.s = "area" + key
  If Enabled And Neon_Wheel <> 0 And nfScrollMine(scrollKey) And nfCanHit(X, Y, W, H)
    *S\Top - Neon_Wheel * 2 : Neon_Wheel = 0
  EndIf
  *S\Top + nfGlideRows(scrollKey, lh)

  Protected anchor.i
  If nfAskedText(zone) And Enabled
    *S\Anchor = 0 : *S\Caret = Len(*Text\s)
    nfEditReplace(*S, *Text, ReplaceString(nfAskText, #CR$, ""), 0, #False) : changed = #True
  EndIf
  If Enabled And nfAskedCaret(zone, Len(*Text\s), @pos, @anchor) : *S\Anchor = anchor : nfEditMove(*S, pos, #True) : EndIf
  If Enabled And Neon_FocusID = ID And nfImeTake(*S, *Text, #True) : changed = #True : EndIf      ; finished as the pointer went elsewhere
  nfEdShown = #False
  focused = nfEditFocus(ID, *S, *Text, over, Neon_Hit(X, Y, W, H), zone, Enabled)
  nfAreaWrap(*S, *Text, *f, room, Wrap)
  maxTop = *S\LineCount - visLines : If maxTop < 0 : maxTop = 0 : EndIf
  If *S\Top > maxTop : *S\Top = maxTop : EndIf
  If *S\Top < 0 : *S\Top = 0 : EndIf

  nbKeepBegin(X + padX, room)
  If nfEdPlace
    line = *S\Top + Int(Round((Neon_MY - (Y + padY)) / lh, #PB_Round_Down))
    If nfEdExtend And (line < *S\Top Or line >= *S\Top + visLines)
      soft = nfEditDragDue()
      If line < *S\Top : line = *S\Top - soft : Else : line = *S\Top + visLines - 1 + soft : EndIf
    EndIf
    If line >= *S\LineCount : line = *S\LineCount - 1 : EndIf
    If line < 0 : line = 0 : EndIf
    pos = nfAreaHit(*S, *f, line, Neon_MX - (X + padX) + *S\ScrollX)
    nfEditMove(*S, pos, nfEdExtend) : *S\AtLineEnd = nfAreaAtEnd
    If nfEdClicks = 2
      nfWordAt(*Text\s, pos, @lo, @hi) : *S\Anchor = lo : *S\Caret = hi : nfEditDragID = 0
    ElseIf nfEdClicks >= 3
      *S\Anchor = *S\LineStart(line) : *S\Caret = *S\Anchor + *S\LineLen(line) : nfEditDragID = 0 : nfClickN = 0
    EndIf
  EndIf

  nbKeepEnd()

  If focused
    If nfCompText <> "" And *S\Caret <> *S\Anchor : nfEditReplace(*S, *Text, "", 0, #False) : changed = #True : EndIf
    If nfEditKeys(*S, *Text, #True, #False) : changed = #True : EndIf
    If nfImeTake(*S, *Text, #True) : changed = #True : EndIf
    If Neon_KeyCode = #PB_Shortcut_Return
      nfEditReplace(*S, *Text, #LF$, 0, #False) : changed = #True : Neon_KeyCode = 0
    EndIf
    If changed : nfAreaWrap(*S, *Text, *f, room, Wrap) : EndIf
    line = nfAreaLine(*S)
    Select Neon_KeyCode
      Case #PB_Shortcut_Up, #PB_Shortcut_Down, #PB_Shortcut_PageUp, #PB_Shortcut_PageDown
        keep = nfShift()
        goal = *S\GoalX : If goal < 0.0 : goal = nfAreaCaretX(*S, *f, line) : EndIf
        Select Neon_KeyCode
          Case #PB_Shortcut_Up    : toLine = line - 1
          Case #PB_Shortcut_Down  : toLine = line + 1
          Case #PB_Shortcut_PageUp : toLine = line - visLines
          Default                 : toLine = line + visLines
        EndSelect
        nfAreaAtEnd = #False
        If toLine < 0 : pos = 0 : ElseIf toLine >= *S\LineCount : pos = Len(*Text\s) : Else : pos = nfAreaHit(*S, *f, toLine, goal) : EndIf
        nfEditMove(*S, pos, keep) : *S\AtLineEnd = nfAreaAtEnd : *S\GoalX = goal
        Neon_KeyCode = 0
      Case #PB_Shortcut_Home
        If Neon_KeyCtrl : pos = 0 : Else : pos = *S\LineStart(line) : EndIf
        nfEditMove(*S, pos, nfShift()) : Neon_KeyCode = 0
      Case #PB_Shortcut_End
        nfAreaAtEnd = #False
        If Neon_KeyCtrl : pos = Len(*Text\s) : Else : pos = nfAreaHit(*S, *f, line, 1.0e9) : EndIf
        nfEditMove(*S, pos, nfShift()) : *S\AtLineEnd = nfAreaAtEnd : Neon_KeyCode = 0
      Case #PB_Shortcut_Escape
        Neon_FocusID = 0 : focused = #False : Neon_KeyCode = 0
    EndSelect
  EndIf
  If nfEdShown : Neon_CaretMs = ElapsedMilliseconds() : EndIf
  If focused : Neon_CaretDrawn = #True : EndIf

  nfSayInput(Label, Placeholder, X, Y, W - Neon_S(12.0), H, zone, *Text\s, Enabled, NeonF_OverlayBlocksMouse(), #False, #True)
  If nfAccOn And Not NeonF_OverlayBlocksMouse() : nfSayCaret(ID, *S\Caret, *S\Anchor) : EndIf

  ; What an input method is putting together stands in the text until it is finished
  Protected shownNow.String, *Now.String = *Text, caretWas.i = *S\Caret, anchorWas.i = *S\Anchor, compAt.i = -1, compLen.i = 0
  If focused And nfCompText <> ""
    compAt = *S\Caret : compLen = Len(nfCompText)
    shownNow\s = Left(*Text\s, compAt) + nfCompText + Mid(*Text\s, compAt + 1) : *Now = @shownNow
    nfAreaWrap(*S, *Now, *f, room, Wrap)
    *S\Caret = compAt + nfCompCaret : *S\Anchor = *S\Caret : *S\Moved = #True
  EndIf

  ; The view goes to the caret when the caret has moved, and stays where it was scrolled to otherwise
  line = nfAreaLine(*S)
  cx = nfAreaCaretX(*S, *f, line)
  maxTop = *S\LineCount - visLines : If maxTop < 0 : maxTop = 0 : EndIf
  If *S\Moved
    If line < *S\Top : *S\Top = line : EndIf
    If line >= *S\Top + visLines : *S\Top = line - visLines + 1 : EndIf
    If cx - *S\ScrollX > room : *S\ScrollX = cx - room : EndIf
    If cx < *S\ScrollX : *S\ScrollX = cx : EndIf
    *S\Moved = #False
  EndIf
  If Wrap : *S\ScrollX = 0.0 : EndIf
  If *S\Top > maxTop : *S\Top = maxTop : EndIf
  If *S\Top < 0 : *S\Top = 0 : EndIf

  ; Draw curved container
  Protected focAnim.f = Neon_Animate("nftaf:" + key, Bool(focused), 18.0, Bool(focused))
  Protected rad.f = Neon_S(*T\RadiusMedium)
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)
  If focAnim > 0.01
    NeonF_RoundBorder(X - Neon_S(1.5), Y - Neon_S(1.5), W + Neon_S(3.0), H + Neon_S(3.0),
                      rad + Neon_S(1.5), Neon_S(3.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, focAnim * 0.20)
  EndIf
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(nfLerp(1.2, 2.0, focAnim)),
                    nfLerp(*T\OutlineR, *T\PrimaryR, focAnim),
                    nfLerp(*T\OutlineG, *T\PrimaryG, focAnim),
                    nfLerp(*T\OutlineB, *T\PrimaryB, focAnim), alpha)

  If Label <> ""
    Protected lw.f = 0.0 : If *fs : lw = Neon_TextWidth(*fs, Label) : EndIf
    NeonF_RoundRect(X + padX - Neon_S(4.0), Y - slh * 0.55, lw + Neon_S(8.0), slh + Neon_S(2.0), Neon_S(3.0),
                    *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    Neon_Text(*fs, X + padX, Y - slh * 0.5, Label,
              nfLerp(*T\OnSurfaceVarR, *T\PrimaryR, focAnim),
              nfLerp(*T\OnSurfaceVarG, *T\PrimaryG, focAnim),
              nfLerp(*T\OnSurfaceVarB, *T\PrimaryB, focAnim), alpha)
  EndIf

  nfScissorPush(X + Neon_S(4.0), Y + Neon_S(4.0), W - Neon_S(18.0), H - Neon_S(8.0))
  If *Now\s = "" And Placeholder <> ""
    Neon_Text(*f, X + padX, Y + padY, Placeholder, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, 0.65 * alpha)
  EndIf
  Protected li.i, row.s, ly.f, tx.f = X + padX - *S\ScrollX, a.i, b.i, x1.f, x2.f
  nfEditRange(*S, @lo, @hi)
  nbKeepBegin(X + padX, room)
  *S\DrawFont = *f : *S\DrawX = nbX(tx, 0.0) : *S\DrawY = Y + padY : *S\DrawH = lh : *S\DrawLeft = nbX(X + padX, 0.0) : *S\DrawRoom = room : *S\DrawLines = visLines
  For li = *S\Top To *S\Top + visLines
    If li >= *S\LineCount : Break : EndIf
    row = nfAreaText(*S, li)
    ly = Y + padY + (li - *S\Top) * lh
    a = lo - *S\LineStart(li) : b = hi - *S\LineStart(li) : x1 = nfAreaOff(*S, *f, li)
    If focused And *f And hi > lo And a <= *S\LineLen(li) And b > 0
      nfRowSel(*f, row, a, b, tx + x1, ly, lh - Neon_S(2.0), 0.28)
      If b > *S\LineLen(li) And Not *S\LineSoft(li)                      ; the line break is selected too
        x2 = Neon_TextWidth(*f, row) : If nfBaseOf(row) : x2 = -Neon_S(5.0) : EndIf
        NeonF_RoundRect(tx + x1 + x2, ly, Neon_S(5.0), lh - Neon_S(2.0), 0.0, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.28)
      EndIf
    EndIf
    nfRowDraw(*f, row, tx + x1, ly, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
    If compAt >= 0 : nfRowMark(*f, row, compAt - *S\LineStart(li), compAt + compLen - *S\LineStart(li), tx + x1, ly + lh - Neon_S(4.0)) : EndIf
  Next
  If focused : nfImeAt(tx + cx, Y + padY + (line - *S\Top) * lh, lh) : EndIf
  If focused And Neon_CaretOn() And line >= *S\Top And line < *S\Top + visLines
    NeonF_RoundRect(tx + cx, Y + padY + (line - *S\Top) * lh, Neon_S(1.8), lh - Neon_S(3.0),
                    Neon_S(0.9), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  EndIf
  nbKeepEnd()
  nfScissorPop()
  If compAt >= 0 : *S\Caret = caretWas : *S\Anchor = anchorWas : EndIf

  Protected topLine.i = *S\Top
  NeonF_ScrollBarV(ID + 700000, X + W - Neon_S(12.0), Y + Neon_S(6.0), Neon_S(10.0), H - Neon_S(12.0),
                   *S\LineCount, visLines, @topLine)
  *S\Top = topLine
  If *ScrollLine : *ScrollLine\i = topLine : EndIf
  nfScrollSeen(scrollKey, X, Y, W, H, Bool(*S\LineCount > visLines))
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; NUMERIC SPINBOX (Curved - [ value ] + stepper)
; ----------------------------------------------------------------------------
; Is this a number as a person types one: a sign, digits, one point.
Procedure.b nfSpinIsNumber(Text.s)
  Protected i.i, c.i, digits.i = 0, points.i = 0
  For i = 1 To Len(Text)
    c = Asc(Mid(Text, i, 1))
    If c >= '0' And c <= '9' : digits + 1
    ElseIf c = '.' : points + 1
    ElseIf (c = '-' Or c = '+') And i = 1
    Else : ProcedureReturn #False : EndIf
  Next
  ProcedureReturn Bool(digits > 0 And points <= 1)
EndProcedure

Procedure.b NeonF_SpinBox(ID.i, X.f, Y.f, W.f, H.f, *Value.Float, MinVal.f = 0.0, MaxVal.f = 100.0, StepVal.f = 1.0, Decimals.i = 0, Label.s = "", Enabled.b = #True)
  Protected wanted.s = Label
  If Not *Value : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(12.0) : If *fs : slh = *fs\LineHeight : EndIf

  Protected rad.f = H * 0.5
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf
  Protected changed.b = #False
  Protected asked.f
  If Enabled And nfAskedNum(Neon_HotKey(9, ID, 0), @asked)
    *Value\f = nfClamp(Round(asked * Pow(10.0, Decimals), #PB_Round_Nearest) / Pow(10.0, Decimals), MinVal, MaxVal) : changed = #True
    If FindMapElement(nfSpinEdit(), Str(ID)) : nfSpinEdit()\s = StrF(*Value\f, Decimals) : EndIf
  EndIf

  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.2), *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.85 * alpha)

  Protected btnS.f = H - Neon_S(6.0)

  ; The number is a text input: it opens with all of it selected, Return or leaving it takes it, Escape does not
  Protected key.s = Str(ID), editing.b = Bool(FindMapElement(nfSpinEdit(), key) <> 0)
  Protected shown.String, *E.String = @shown, nv.f, typed.s
  shown\s = StrF(*Value\f, Decimals)
  If editing : *E = @nfSpinEdit() : EndIf
  Protected fx.f = X + btnS + Neon_S(6.0), room.f = nfMax(W - btnS * 2.0 - Neon_S(12.0), 1.0)
  Protected zone.i = Neon_HotKey(9, ID, 0), tx.f = fx
  If *f : tx = fx + nfMax((room - Neon_TextWidth(*f, *E\s)) * 0.5, 0.0) : EndIf
  If Enabled And Not NeonF_OverlayBlocksMouse() : nfZone(fx, Y, room, H, zone) : EndIf
  If Enabled And Neon_FocusID = ID And Neon_KeyChar >= 32 And Not Neon_KeyCtrl
    If Neon_KeyChar = ',' : Neon_KeyChar = '.' : EndIf
    If FindString("0123456789.-+", Chr(Neon_KeyChar)) = 0 : Neon_KeyChar = 0 : EndIf
  EndIf
  Protected *S.nfEditState = nfEditFor(ID, *E, 0)
  Protected overNum.b = Bool(Enabled And nfCanHit(fx, Y, room, H)), inNum.b = Neon_Hit(fx, Y, room, H)
  nbKeepBegin(fx, room)
  Protected done.b = nfEditLine(ID, *S, *E, 0, *f, tx, room, "", overNum, inNum, zone, Enabled, #False)
  nbKeepEnd()
  If nfEdFocused And Not editing
    AddMapElement(nfSpinEdit(), key) : nfSpinEdit()\s = *E\s
    *S\Anchor = 0 : *S\Caret = Len(*E\s) : nfEditDragID = 0
    nfEdLo = 0 : nfEdHi = Len(nfEdText) : nfEdCaretX = nfEdTextW
  ElseIf editing And (done Or Not nfEdFocused)
    typed = Trim(*E\s)
    If Not nfEdEscaped And nfSpinIsNumber(typed)
      nv = nfClamp(Round(ValD(typed) * Pow(10.0, Decimals), #PB_Round_Nearest) / Pow(10.0, Decimals), MinVal, MaxVal)
      If Abs(nv - *Value\f) > 0.000001 : *Value\f = nv : changed = #True : EndIf
    EndIf
    If Neon_FocusID = ID : Neon_FocusID = 0 : EndIf
    nfEdFocused = #False
    DeleteMapElement(nfSpinEdit(), key)
  EndIf
  editing = nfEdFocused

  If Label = "" : Label = nfAccNextName : EndIf
  nfSay(#NEONF_ROLE_SPINNER, Label, X, Y, W, H, zone, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED)) : nfSayRange(*Value\f, MinVal, MaxVal, StepVal)
  nfAccNextName = Trim(Label + " " + NeonF_WordDecrease)
  If NeonF_IconButton(X + Neon_S(3.0), Y + Neon_S(3.0), btnS, #NEONF_ICON_MINUS, #False, #NEONF_BTN_TONAL, Bool(Enabled And *Value\f > MinVal))
    *Value\f = nfClamp(*Value\f - StepVal, MinVal, MaxVal) : changed = #True
  EndIf
  nfAccNextName = Trim(Label + " " + NeonF_WordIncrease)
  If NeonF_IconButton(X + W - btnS - Neon_S(3.0), Y + Neon_S(3.0), btnS, #NEONF_ICON_PLUS, #False, #NEONF_BTN_TONAL, Bool(Enabled And *Value\f < MaxVal))
    *Value\f = nfClamp(*Value\f + StepVal, MinVal, MaxVal) : changed = #True
  EndIf

  If Enabled And Neon_Wheel <> 0 And nfCanHit(X, Y, W, H)
    nv = nfClamp(*Value\f + Neon_Wheel * StepVal, MinVal, MaxVal)
    If Abs(nv - *Value\f) > 0.0001 : *Value\f = nv : changed = #True : EndIf
    Neon_Wheel = 0
    If editing And FindMapElement(nfSpinEdit(), key) : nfSpinEdit()\s = StrF(*Value\f, Decimals) : EndIf
  EndIf

  Label = wanted
  If Label <> ""
    Neon_Text(*fs, X + Neon_S(6.0), Y - slh - Neon_S(4.0), Label, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
  EndIf
  If editing
    nfScissorPush(fx - Neon_S(2.0), Y, room + Neon_S(4.0), H)
    nbKeepBegin(fx, room) : nfEditLineDraw(*S, *f, fx + nfMax((room - nfEdTextW) * 0.5, 0.0), Y + (H - lh) * 0.5, lh, alpha, "", 1.0) : nbKeepEnd()
    nfScissorPop()
  Else
    Neon_TextCentre(*f, X + btnS, W - btnS * 2.0, Y + (H - lh) * 0.5, StrF(*Value\f, Decimals),
                    *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
  EndIf
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; MATERIAL 3 DATE PICKER (Gregorian calendar grid)
; ----------------------------------------------------------------------------
Procedure.b NeonF_DatePicker(ID.i, X.f, Y.f, W.f, H.f, *Year.Integer, *Month.Integer, *Day.Integer)
  If Not *Year Or Not *Month Or Not *Day : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If *Year\i < 1900 : *Year\i = 2026 : EndIf
  If *Month\i < 1 : *Month\i = 1 : ElseIf *Month\i > 12 : *Month\i = 12 : EndIf
  Protected dimM.i = nfDaysInMonth(*Year\i, *Month\i)
  If *Day\i < 1 : *Day\i = 1 : ElseIf *Day\i > dimM : *Day\i = dimM : EndIf

  Protected changed.b = #False
  Protected rad.f = Neon_S(*T\RadiusLarge)
  NeonF_Shadow(X, Y, W, H, rad, 2.0)
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)

  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected blh.f = Neon_S(18.0) : If *fb : blh = *fb\LineHeight : EndIf
  Protected slh.f = Neon_S(14.0) : If *fs : slh = *fs\LineHeight : EndIf

  ; Header: <  Month Year  >
  Protected pad.f = Neon_S(14.0), btnS.f = Neon_S(30.0)
  If NeonF_IconButton(X + pad, Y + Neon_S(10.0), btnS, #NEONF_ICON_CHEVRON_LEFT, #False, #NEONF_BTN_TEXT)
    *Month\i - 1 : If *Month\i < 1 : *Month\i = 12 : *Year\i - 1 : EndIf
    dimM = nfDaysInMonth(*Year\i, *Month\i) : If *Day\i > dimM : *Day\i = dimM : EndIf
    changed = #True
  EndIf
  If NeonF_IconButton(X + W - pad - btnS, Y + Neon_S(10.0), btnS, #NEONF_ICON_CHEVRON_RIGHT, #False, #NEONF_BTN_TEXT)
    *Month\i + 1 : If *Month\i > 12 : *Month\i = 1 : *Year\i + 1 : EndIf
    dimM = nfDaysInMonth(*Year\i, *Month\i) : If *Day\i > dimM : *Day\i = dimM : EndIf
    changed = #True
  EndIf

  Protected mName.s = StringField(NeonF_WordMonths, *Month\i, "|")
  Neon_TextCentre(*fb, X + pad + btnS, W - (pad + btnS) * 2.0, Y + Neon_S(10.0) + (btnS - blh) * 0.5,
                  mName + " " + Str(*Year\i), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)

  ; Weekday headers
  Protected gridX.f = X + pad, gridW.f = W - pad * 2.0, colW.f = gridW / 7.0
  Protected headY.f = Y + Neon_S(48.0)
  Protected wd.i
  nfAccHush = #True
  For wd = 0 To 6
    Neon_TextCentre(*fs, gridX + wd * colW, colW, headY, StringField(NeonF_WordWeekdays, wd + 1, "|"),
                    *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Next
  nfAccHush = #False

  nfSayBegin(#NEONF_ROLE_LIST, mName + " " + Str(*Year\i), gridX, headY, gridW, Y + H - headY)
  ; Day cells (6 rows)
  Protected startDow.i = nfDayOfWeek(*Year\i, *Month\i, 1)
  Protected gridY.f = headY + slh + Neon_S(8.0)
  Protected cellH.f = nfMax((Y + H - pad - gridY) / 6.0, Neon_S(24.0))
  Protected circR.f = nfMin(colW, cellH) * 0.44
  Protected d.i, slot.i, col.i, row.i, cx.f, cy.f, over.b, isSel.b

  For d = 1 To dimM
    slot = startDow + d - 1
    col = slot % 7 : row = slot / 7
    cx = gridX + col * colW + colW * 0.5
    cy = gridY + row * cellH + cellH * 0.5
    isSel = Bool(*Day\i = d)
    over = nfCanHit(gridX + col * colW, gridY + row * cellH, colW, cellH)
    If Not NeonF_OverlayBlocksMouse()
      nfZone(gridX + col * colW, gridY + row * cellH, colW, cellH, Neon_HotKey(47, ID, d))
    EndIf
    If over And Neon_MouseClicked And Not isSel
      *Day\i = d : isSel = #True : changed = #True
    EndIf

    nfSay(#NEONF_ROLE_LISTITEM, Str(d) + " " + mName + " " + Str(*Year\i), gridX + col * colW, gridY + row * cellH, colW, cellH, Neon_HotKey(47, ID, d), nfSayIf(isSel, #NEONF_IS_SELECTED))
    If isSel
      NeonF_Circle(cx, cy, circR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
      Neon_TextCentre(*fs, cx - circR, circR * 2.0, cy - slh * 0.5, Str(d), *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB)
    Else
      If over : NeonF_Circle(cx, cy, circR, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.12) : EndIf
      Neon_TextCentre(*fs, cx - circR, circR * 2.0, cy - slh * 0.5, Str(d), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    EndIf
  Next
  nfSayEnd()
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; MATERIAL 3 TIME PICKER (Digital pill + interactive circular clock dial)
; ----------------------------------------------------------------------------
Procedure.b NeonF_TimePicker(ID.i, X.f, Y.f, W.f, H.f, *Hour.Integer, *Minute.Integer, Use24H.b = #False)
  If Not *Hour Or Not *Minute : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If *Hour\i < 0 : *Hour\i = 0 : ElseIf *Hour\i > 23 : *Hour\i = 23 : EndIf
  If *Minute\i < 0 : *Minute\i = 0 : ElseIf *Minute\i > 59 : *Minute\i = 59 : EndIf

  Protected key.s = Str(ID)
  Protected mode.i = nfTimeMode(key) ; 0=hour, 1=minute
  Protected changed.b = #False
  Protected rad.f = Neon_S(*T\RadiusLarge)
  NeonF_Shadow(X, Y, W, H, rad, 2.0)
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)

  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected blh.f = Neon_S(18.0) : If *fb : blh = *fb\LineHeight : EndIf
  Protected slh.f = Neon_S(14.0) : If *fs : slh = *fs\LineHeight : EndIf

  Protected asked.f
  If nfAskedNum(Neon_HotKey(61, ID, 0), @asked) : *Hour\i = nfClamp(asked, 0.0, 23.0) : changed = #True : EndIf
  If nfAskedNum(Neon_HotKey(61, ID, 1), @asked) : *Minute\i = nfClamp(asked, 0.0, 59.0) : changed = #True : EndIf
  nfAccHush = #True                    ; its two numbers say it all
  nbKeepBegin(X, W)                    ; hours before minutes, and the dial clockwise, in every language
  ; Digital pills at top
  Protected isPM.b = Bool(*Hour\i >= 12)
  Protected dispH.i = *Hour\i
  If Not Use24H
    dispH = *Hour\i % 12 : If dispH = 0 : dispH = 12 : EndIf
  EndIf

  Protected pillW.f = Neon_S(64.0), pillH.f = Neon_S(44.0)
  Protected topY.f = Y + Neon_S(14.0)
  Protected startX.f = X + (W - (pillW * 2.0 + Neon_S(18.0) + Bool(Not Use24H) * Neon_S(58.0))) * 0.5

  ; Hour pill
  Protected zones.b = Bool(Not NeonF_OverlayBlocksMouse())
  If zones
    nfZone(startX, topY, pillW, pillH, Neon_HotKey(61, ID, 0))
    nfZone(startX + pillW + Neon_S(18.0), topY, pillW, pillH, Neon_HotKey(61, ID, 1))
  EndIf
  nfSay(#NEONF_ROLE_SPINNER, StringField(NeonF_WordTime, 1, "|"), startX, topY, pillW, pillH, Neon_HotKey(61, ID, 0), nfSayIf(Bool(mode = 0), #NEONF_IS_SELECTED)) : nfSayRange(*Hour\i, 0.0, 23.0, 1.0)
  nfSay(#NEONF_ROLE_SPINNER, StringField(NeonF_WordTime, 2, "|"), startX + pillW + Neon_S(18.0), topY, pillW, pillH, Neon_HotKey(61, ID, 1), nfSayIf(Bool(mode = 1), #NEONF_IS_SELECTED)) : nfSayRange(*Minute\i, 0.0, 59.0, 1.0)
  If nfCanHit(startX, topY, pillW, pillH) And Neon_MouseClicked : mode = 0 : nfTimeMode(key) = 0 : EndIf
  If mode = 0
    NeonF_RoundRect(startX, topY, pillW, pillH, Neon_S(10.0), *T\PrimaryContR, *T\PrimaryContG, *T\PrimaryContB, 1.0)
    Neon_TextCentre(*fb, startX, pillW, topY + (pillH - blh) * 0.5, RSet(Str(dispH), 2, "0"), *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB)
  Else
    NeonF_RoundRect(startX, topY, pillW, pillH, Neon_S(10.0), *T\SurfaceHighR, *T\SurfaceHighG, *T\SurfaceHighB, 1.0)
    Neon_TextCentre(*fb, startX, pillW, topY + (pillH - blh) * 0.5, RSet(Str(dispH), 2, "0"), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf

  Neon_TextCentre(*fb, startX + pillW, Neon_S(18.0), topY + (pillH - blh) * 0.5, ":", *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)

  ; Minute pill
  Protected minX.f = startX + pillW + Neon_S(18.0)
  If nfCanHit(minX, topY, pillW, pillH) And Neon_MouseClicked : mode = 1 : nfTimeMode(key) = 1 : EndIf
  If mode = 1
    NeonF_RoundRect(minX, topY, pillW, pillH, Neon_S(10.0), *T\PrimaryContR, *T\PrimaryContG, *T\PrimaryContB, 1.0)
    Neon_TextCentre(*fb, minX, pillW, topY + (pillH - blh) * 0.5, RSet(Str(*Minute\i), 2, "0"), *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB)
  Else
    NeonF_RoundRect(minX, topY, pillW, pillH, Neon_S(10.0), *T\SurfaceHighR, *T\SurfaceHighG, *T\SurfaceHighB, 1.0)
    Neon_TextCentre(*fb, minX, pillW, topY + (pillH - blh) * 0.5, RSet(Str(*Minute\i), 2, "0"), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf

  ; AM / PM toggle when 12h
  If Not Use24H
    Protected apX.f = minX + pillW + Neon_S(10.0), apW.f = Neon_S(44.0), halfH.f = pillH * 0.5
    If zones
      nfZone(apX, topY, apW, halfH, Neon_HotKey(61, ID, 2))
      nfZone(apX, topY + halfH, apW, halfH, Neon_HotKey(61, ID, 3))
    EndIf
    If nfCanHit(apX, topY, apW, halfH) And Neon_MouseClicked And isPM : *Hour\i - 12 : isPM = #False : changed = #True : EndIf
    If nfCanHit(apX, topY + halfH, apW, halfH) And Neon_MouseClicked And Not isPM : *Hour\i + 12 : isPM = #True : changed = #True : EndIf
    nfSay(#NEONF_ROLE_RADIO, StringField(NeonF_WordAmPm, 1, "|"), apX, topY, apW, halfH, Neon_HotKey(61, ID, 2), nfSayIf(Bool(Not isPM), #NEONF_IS_SELECTED))
    nfSay(#NEONF_ROLE_RADIO, StringField(NeonF_WordAmPm, 2, "|"), apX, topY + halfH, apW, halfH, Neon_HotKey(61, ID, 3), nfSayIf(isPM, #NEONF_IS_SELECTED))
    NeonF_RoundRect4(apX, topY, apW, halfH, Neon_S(8.0), Neon_S(8.0), 0.0, 0.0,
                     nfLerp(*T\SurfaceHighR, *T\TertiaryR, Bool(Not isPM)),
                     nfLerp(*T\SurfaceHighG, *T\TertiaryG, Bool(Not isPM)),
                     nfLerp(*T\SurfaceHighB, *T\TertiaryB, Bool(Not isPM)), 1.0)
    NeonF_RoundRect4(apX, topY + halfH, apW, halfH, 0.0, 0.0, Neon_S(8.0), Neon_S(8.0),
                     nfLerp(*T\SurfaceHighR, *T\TertiaryR, Bool(isPM)),
                     nfLerp(*T\SurfaceHighG, *T\TertiaryG, Bool(isPM)),
                     nfLerp(*T\SurfaceHighB, *T\TertiaryB, Bool(isPM)), 1.0)
    Neon_TextCentre(*fs, apX, apW, topY + (halfH - slh) * 0.5, StringField(NeonF_WordAmPm, 1, "|"),
                    nfLerp(*T\OnSurfaceR, *T\OnTertiaryR, Bool(Not isPM)),
                    nfLerp(*T\OnSurfaceG, *T\OnTertiaryG, Bool(Not isPM)),
                    nfLerp(*T\OnSurfaceB, *T\OnTertiaryB, Bool(Not isPM)))
    Neon_TextCentre(*fs, apX, apW, topY + halfH + (halfH - slh) * 0.5, StringField(NeonF_WordAmPm, 2, "|"),
                    nfLerp(*T\OnSurfaceR, *T\OnTertiaryR, Bool(isPM)),
                    nfLerp(*T\OnSurfaceG, *T\OnTertiaryG, Bool(isPM)),
                    nfLerp(*T\OnSurfaceB, *T\OnTertiaryB, Bool(isPM)))
  EndIf

  ; Circular clock dial
  Protected dialTop.f = topY + pillH + Neon_S(14.0)
  Protected dialR.f = nfMin((W - Neon_S(32.0)) * 0.5, (Y + H - Neon_S(14.0) - dialTop) * 0.5)
  If dialR < Neon_S(36.0) : nbKeepEnd() : nfAccHush = #False : ProcedureReturn changed : EndIf
  Protected dcx.f = X + W * 0.5, dcy.f = dialTop + dialR

  NeonF_Circle(dcx, dcy, dialR, *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 1.0)

  ; Pointer interaction on dial
  Protected dx.f = Neon_MX - dcx, dy.f = Neon_MY - dcy
  Protected dist.f = Sqr(dx * dx + dy * dy)
  If Not NeonF_OverlayBlocksMouse()
    nfZone(dcx - dialR, dcy - dialR, dialR * 2.0, dialR * 2.0, Neon_HotKey(48, ID, 0))
  EndIf
  If dist <= dialR And Neon_MouseClicked And nfInClip() And Not NeonF_OverlayBlocksMouse()
    nfDragTimeID = ID
  EndIf
  If Not Neon_MouseDown And nfDragTimeID = ID : nfDragTimeID = 0 : EndIf
  If Neon_NavOn And zones And dist <= dialR And (Neon_KeyCode = #PB_Shortcut_Left Or Neon_KeyCode = #PB_Shortcut_Right)
    Protected turn.i = 1 : If Neon_KeyCode = #PB_Shortcut_Left : turn = -1 : EndIf
    If mode = 0 : *Hour\i = (*Hour\i + turn + 24) % 24 : isPM = Bool(*Hour\i >= 12) : Else : *Minute\i = (*Minute\i + turn + 60) % 60 : EndIf
    Neon_KeyCode = 0 : changed = #True
  EndIf

  If nfDragTimeID = ID And Neon_MouseDown And dist > Neon_S(6.0)
    Protected ang.f = ATan2(dx, dy) + #PI * 0.5  ; 0 at 12 o'clock, clockwise
    If ang < 0.0 : ang + 2.0 * #PI : EndIf
    If mode = 0
      Protected step12.i = Int(Round((ang / (2.0 * #PI)) * 12.0, #PB_Round_Nearest)) % 12
      Protected newH.i = step12
      If Use24H
        If dist < dialR * 0.62 : newH = (step12 + 12) % 24 : EndIf
      Else
        If isPM : newH = step12 + 12 : EndIf
      EndIf
      If newH <> *Hour\i : *Hour\i = newH : changed = #True : EndIf
    Else
      Protected newM.i = Int(Round((ang / (2.0 * #PI)) * 60.0, #PB_Round_Nearest)) % 60
      If newM <> *Minute\i : *Minute\i = newM : changed = #True : EndIf
    EndIf
  EndIf

  ; Clock hand + active circle
  Protected numR.f = dialR * 0.78
  Protected selAng.f
  If mode = 0
    Protected h12.i = *Hour\i % 12
    selAng = (h12 / 12.0) * 2.0 * #PI - #PI * 0.5
  Else
    selAng = (*Minute\i / 60.0) * 2.0 * #PI - #PI * 0.5
  EndIf
  Protected tipX.f = dcx + Cos(selAng) * numR, tipY.f = dcy + Sin(selAng) * numR
  NeonF_Segment(dcx, dcy, tipX, tipY, Neon_S(2.2), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  NeonF_Circle(dcx, dcy, Neon_S(4.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  NeonF_Circle(tipX, tipY, Neon_S(15.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)

  ; 12 clock dial labels
  Protected k.i, la.f, lx.f, ly.f, lStr.s, isCur.b
  For k = 0 To 11
    la = (k / 12.0) * 2.0 * #PI - #PI * 0.5
    lx = dcx + Cos(la) * numR : ly = dcy + Sin(la) * numR
    If mode = 0
      Protected hv.i = k : If Not Use24H And hv = 0 : hv = 12 : EndIf
      lStr = Str(hv)
      isCur = Bool((*Hour\i % 12) = k)
    Else
      lStr = RSet(Str(k * 5), 2, "0")
      isCur = Bool(Abs(*Minute\i - k * 5) <= 2)
    EndIf
    If isCur
      Neon_TextCentre(*fs, lx - Neon_S(14.0), Neon_S(28.0), ly - slh * 0.5, lStr, *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB)
    Else
      Neon_TextCentre(*fs, lx - Neon_S(14.0), Neon_S(28.0), ly - slh * 0.5, lStr, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    EndIf
  Next
  nbKeepEnd() : nfAccHush = #False
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; COLOR PICKER (GPU HSV SV-square + Hue bar + optional Alpha bar + Hex)
; ----------------------------------------------------------------------------
Procedure.b NeonF_ColorPicker(ID.i, X.f, Y.f, W.f, H.f, *R.Float, *G.Float, *B.Float, *A.Float = 0)
  If Not *R Or Not *G Or Not *B : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected key.s = Str(ID)
  Protected hVal.f, sVal.f, vVal.f
  nfRgbToHsv(*R\f, *G\f, *B\f, @hVal, @sVal, @vVal)
  If sVal <= 0.001 Or vVal <= 0.001
    If FindMapElement(nfCpHue(), key) : hVal = nfCpHue() : EndIf
  Else
    nfCpHue(key) = hVal
  EndIf

  Protected rad.f = Neon_S(*T\RadiusLarge)
  NeonF_Shadow(X, Y, W, H, rad, 2.0)
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)

  Protected pad.f = Neon_S(14.0), barH.f = Neon_S(18.0), footH.f = Neon_S(34.0)
  Protected extraAlpha.f = 0.0 : If *A : extraAlpha = barH + Neon_S(10.0) : EndIf
  Protected svX.f = X + pad, svY.f = Y + pad, svW.f = W - pad * 2.0
  Protected svH.f = nfMax(H - pad * 2.0 - barH - Neon_S(12.0) - extraAlpha - footH - Neon_S(10.0), Neon_S(48.0))
  Protected hueY.f = svY + svH + Neon_S(12.0)
  Protected alpY.f = hueY + barH + Neon_S(10.0)
  Protected footY.f = hueY + barH + extraAlpha + Neon_S(12.0)

  Protected changed.b = #False
  If Not NeonF_OverlayBlocksMouse()
    nfZone(svX, svY, svW, svH, Neon_HotKey(49, ID, 1))
    nfZone(svX, hueY, svW, barH, Neon_HotKey(49, ID, 2))
    If *A : nfZone(svX, alpY, svW, barH, Neon_HotKey(49, ID, 3)) : EndIf
  EndIf

  Protected asked.f
  If nfAskedNum(Neon_HotKey(49, ID, 2), @asked)
    hVal = nfClamp(asked / 360.0, 0.0, 0.9999) : nfCpHue(key) = hVal : nfHsvToRgb(hVal, sVal, vVal, *R, *G, *B) : changed = #True
  EndIf
  If *A And nfAskedNum(Neon_HotKey(49, ID, 3), @asked) : *A\f = nfClamp(asked / 100.0, 0.0, 1.0) : changed = #True : EndIf
  If Neon_NavOn And Not NeonF_OverlayBlocksMouse()
    ; by key or pad: Left / Right along the part with the focus, Up / Down for the square's brightness
    Protected navX.f = 0.0, navY.f = 0.0
    Select Neon_KeyCode
      Case #PB_Shortcut_Left  : navX = -0.02
      Case #PB_Shortcut_Right : navX = 0.02
      Case #PB_Shortcut_Up    : navY = 0.02
      Case #PB_Shortcut_Down  : navY = -0.02
    EndSelect
    If nfHit(svX, svY, svW, svH)
      If Neon_Wheel <> 0 : navY + Neon_Wheel * 0.02 : Neon_Wheel = 0 : EndIf
      If navX <> 0.0 Or navY <> 0.0
        sVal = nfClamp(sVal + navX, 0.0, 1.0) : vVal = nfClamp(vVal + navY, 0.0, 1.0)
        nfHsvToRgb(hVal, sVal, vVal, *R, *G, *B) : changed = #True : Neon_KeyCode = 0
      EndIf
    ElseIf nfHit(svX, hueY, svW, barH) And navX <> 0.0
      hVal = nfClamp(hVal + navX, 0.0, 0.9999) : nfCpHue(key) = hVal
      nfHsvToRgb(hVal, sVal, vVal, *R, *G, *B) : changed = #True : Neon_KeyCode = 0
    ElseIf *A And nfHit(svX, alpY, svW, barH) And navX <> 0.0
      *A\f = nfClamp(*A\f + navX, 0.0, 1.0) : changed = #True : Neon_KeyCode = 0
    EndIf
  ElseIf Neon_MouseClicked And Not NeonF_OverlayBlocksMouse()
    If nfHit(svX, svY, svW, svH) : nfDragColorID = ID : nfDragColorPart = 1
    ElseIf nfHit(svX, hueY, svW, barH) : nfDragColorID = ID : nfDragColorPart = 2
    ElseIf *A And nfHit(svX, alpY, svW, barH) : nfDragColorID = ID : nfDragColorPart = 3
    EndIf
  EndIf
  If Not Neon_MouseDown And nfDragColorID = ID : nfDragColorID = 0 : nfDragColorPart = 0 : EndIf

  If nfDragColorID = ID And Neon_MouseDown
    If nfDragColorPart = 1
      sVal = nfClamp((Neon_MX - svX) / svW, 0.0, 1.0)
      vVal = nfClamp(1.0 - (Neon_MY - svY) / svH, 0.0, 1.0)
      nfHsvToRgb(hVal, sVal, vVal, *R, *G, *B) : changed = #True
    ElseIf nfDragColorPart = 2
      hVal = nfClamp((Neon_MX - svX) / svW, 0.0, 0.9999)
      nfCpHue(key) = hVal
      nfHsvToRgb(hVal, sVal, vVal, *R, *G, *B) : changed = #True
    ElseIf nfDragColorPart = 3 And *A
      *A\f = nfClamp((Neon_MX - svX) / svW, 0.0, 1.0) : changed = #True
    EndIf
  EndIf

  nfSay(#NEONF_ROLE_SLIDER, StringField(NeonF_WordColourParts, 1, "|"), svX, svY, svW, svH, Neon_HotKey(49, ID, 1), #NEONF_IS_READONLY, Str(Int(sVal * 100.0 + 0.5)) + "%, " + Str(Int(vVal * 100.0 + 0.5)) + "%")
  nfSay(#NEONF_ROLE_SLIDER, StringField(NeonF_WordColourParts, 2, "|"), svX, hueY, svW, barH, Neon_HotKey(49, ID, 2)) : nfSayRange(Int(hVal * 360.0 + 0.5), 0.0, 360.0, 7.0)
  If *A : nfSay(#NEONF_ROLE_SLIDER, StringField(NeonF_WordColourParts, 3, "|"), svX, alpY, svW, barH, Neon_HotKey(49, ID, 3)) : nfSayRange(Int(*A\f * 100.0 + 0.5), 0.0, 100.0, 2.0) : EndIf

  ; 1. Smooth GPU SV square
  nfDrawHsvQuad(svX, svY, svW, svH, Neon_S(10.0), hVal, 0.0)
  NeonF_RoundBorder(svX, svY, svW, svH, Neon_S(10.0), Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)
  Protected svCX.f = svX + sVal * svW, svCY.f = svY + (1.0 - vVal) * svH
  NeonF_Circle(svCX, svCY, Neon_S(8.0), *R\f, *G\f, *B\f, 1.0)
  NeonF_Ring(svCX, svCY, Neon_S(8.0), Neon_S(2.2), 1.0, 1.0, 1.0, 0.95)

  ; 2. Smooth GPU Hue bar
  nfDrawHsvQuad(svX, hueY, svW, barH, barH * 0.5, 0.0, 1.0)
  Protected hueCX.f = svX + hVal * svW
  NeonF_Circle(hueCX, hueY + barH * 0.5, barH * 0.56, 1.0, 1.0, 1.0, 1.0)
  NeonF_Ring(hueCX, hueY + barH * 0.5, barH * 0.56, Neon_S(1.5), 0.1, 0.1, 0.1, 0.6)

  ; 3. Optional Alpha bar
  If *A
    *A\f = nfClamp(*A\f, 0.0, 1.0)
    nfDrawHsvQuad(svX, alpY, svW, barH, barH * 0.5, 0.0, 2.0, *R\f, *G\f, *B\f)
    Protected alpCX.f = svX + *A\f * svW
    NeonF_Circle(alpCX, alpY + barH * 0.5, barH * 0.56, 1.0, 1.0, 1.0, 1.0)
    NeonF_Ring(alpCX, alpY + barH * 0.5, barH * 0.56, Neon_S(1.5), 0.1, 0.1, 0.1, 0.6)
  EndIf

  ; 4. Swatch & Hex readout
  Protected swA.f = 1.0 : If *A : swA = *A\f : EndIf
  NeonF_RoundRect(svX, footY, Neon_S(44.0), footH, Neon_S(10.0), *R\f, *G\f, *B\f, swA)
  NeonF_RoundBorder(svX, footY, Neon_S(44.0), footH, Neon_S(10.0), Neon_S(1.0), *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.6)
  Protected hexTxt.s = "#" + nfHexByte(Round(*R\f * 255.0, #PB_Round_Nearest)) +
                             nfHexByte(Round(*G\f * 255.0, #PB_Round_Nearest)) +
                             nfHexByte(Round(*B\f * 255.0, #PB_Round_Nearest))
  If *A : hexTxt + nfHexByte(Round(*A\f * 255.0, #PB_Round_Nearest)) : EndIf
  Protected *fm.GLFont = *Neon_FontMono : If Not *fm : *fm = *Neon_FontUI : EndIf
  Protected mlh.f = Neon_S(15.0) : If *fm : mlh = *fm\LineHeight : EndIf
  Neon_Text(*fm, svX + Neon_S(56.0), footY + (footH - mlh) * 0.5, hexTxt, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; EXPANSION TILE / ACCORDION (Smooth animated height + rounded clip)
; ----------------------------------------------------------------------------
Procedure.f NeonF_ExpansionHeight(ID.i)
  Protected key.s = Str(ID)
  If FindMapElement(nfExpH(), key) : ProcedureReturn nfExpH() : EndIf
  ProcedureReturn Neon_S(48.0)
EndProcedure

Procedure.b NeonF_ExpansionBegin(ID.i, X.f, Y.f, W.f, Title.s, *Expanded.Integer, Subtitle.s = "", ContentH.f = -1.0)
  If Not *Expanded : ProcedureReturn #False : EndIf
  If ContentH < 0.0 : ContentH = Neon_S(120.0) : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected headH.f = Neon_S(48.0) : If Subtitle <> "" : headH = Neon_S(56.0) : EndIf
  Protected target.f = Bool(*Expanded\i <> 0)
  Protected anim.f = Neon_Animate("nfexp:" + Str(ID), target, 18.0, target)
  Protected curBodyH.f = ContentH * anim
  Protected totalH.f = headH + curBodyH
  nfExpH(Str(ID)) = totalH

  Protected rad.f = Neon_S(*T\RadiusMedium)
  NeonF_RoundRect(X, Y, W, totalH, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X, Y, W, totalH, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.55)

  Protected over.b = nfCanHit(X, Y, W, headH)
  If Not NeonF_OverlayBlocksMouse() : nfZone(X, Y, W, headH, Neon_HotKey(50, ID, 0)) : EndIf
  Protected hv.f = Neon_Animate("nfexph:" + Str(ID), Bool(over), 18.0, 0.0)
  If hv > 0.005
    NeonF_RoundRect(X, Y, W, headH, rad, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.07)
  EndIf
  If over And Neon_MouseClicked
    If *Expanded\i : *Expanded\i = 0 : Else : *Expanded\i = 1 : EndIf
  EndIf

  nfSay(#NEONF_ROLE_BUTTON, nfSayJoin(Title, Subtitle), X, Y, W, headH, Neon_HotKey(50, ID, 0), #NEONF_IS_EXPANDABLE | nfSayIf(*Expanded\i, #NEONF_IS_EXPANDED))
  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(13.0) : If *fs : slh = *fs\LineHeight : EndIf
  Protected padX.f = Neon_S(16.0), availW.f = W - padX - Neon_S(40.0)

  If Subtitle <> ""
    Protected ty.f = Y + (headH - (lh + slh + Neon_S(2.0))) * 0.5
    Neon_Text(*f, X + padX, ty, Neon_FitText(*f, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    Neon_Text(*fs, X + padX, ty + lh + Neon_S(2.0), Neon_FitText(*fs, Subtitle, availW), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Else
    Neon_Text(*f, X + padX, Y + (headH - lh) * 0.5, Neon_FitText(*f, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf

  Protected ico.i = #NEONF_ICON_CHEVRON_DOWN : If *Expanded\i : ico = #NEONF_ICON_CHEVRON_UP : EndIf
  NeonF_Icon(ico, X + W - Neon_S(22.0), Y + headH * 0.5, Neon_S(13.0), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)

  If curBodyH > Neon_S(2.0)
    NeonF_Divider(X + padX, Y + headH, W - padX * 2.0)
    NeonF_ClipRoundBegin(X, Y + headH, W, curBodyH, rad)
    nfExpInside = #True : nfExpClipped = #True
    ProcedureReturn #True
  EndIf
  nfExpInside = #False : nfExpClipped = #False
  ProcedureReturn #False
EndProcedure

Procedure NeonF_ExpansionEnd()
  If nfExpClipped : NeonF_ClipRoundEnd() : nfExpClipped = #False : EndIf
  nfExpInside = #False
EndProcedure

; ----------------------------------------------------------------------------
; MATERIAL DATA TABLE (Curved container, sortable headers, scroll rows)
; ----------------------------------------------------------------------------
Procedure.b NeonF_TableBegin(ID.i, X.f, Y.f, W.f, H.f, Columns.s, *SortCol.Integer = 0, *SortAsc.Integer = 0, *ScrollTop.Integer = 0, RowH.f = -1.0, Widths.s = "")
  If RowH < 0.0 : RowH = Neon_S(36.0) : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Columns, "|") + 1
  If count < 1 : ProcedureReturn #False : EndIf

  nfTblID = ID : nfTblX = X : nfTblY = Y : nfTblW = W : nfTblH = H
  nfTblRowH = nfMax(RowH, Neon_S(26.0))
  nfTblHeadH = Neon_S(40.0)
  nfTblCols = count : nfTblRow = 0
  If Not *ScrollTop
    If Not FindMapElement(nfTblOwnTop(), Str(ID)) : AddMapElement(nfTblOwnTop(), Str(ID)) : EndIf
    *ScrollTop = @nfTblOwnTop()
  EndIf
  *nfTblTopPtr = *ScrollTop
  nfTblInside = #True

  Protected bodyY.f = Y + nfTblHeadH
  Protected bodyH.f = nfMax(H - nfTblHeadH - Neon_S(4.0), 1.0)
  Protected vis.i = nfMax(Int(bodyH / nfTblRowH), 1)
  Protected total.i = nfTableCount(Str(ID))
  Protected maxTop.i = total - vis : If maxTop < 0 : maxTop = 0 : EndIf
  Protected curTop.i = 0 : If *ScrollTop : curTop = *ScrollTop\i : EndIf

  Protected scrollKey.s = "table" + Str(ID)
  If Neon_Wheel <> 0 And nfScrollMine(scrollKey) And nfCanHit(X, bodyY, W, bodyH)
    curTop - Neon_Wheel * 3 : Neon_Wheel = 0
  EndIf
  curTop + nfGlideRows(scrollKey, nfTblRowH)
  nfTblLazy = -1 : nfTblGiven = -1 : nfTblWant = curTop
  If curTop > maxTop : curTop = maxTop : EndIf
  If curTop < 0 : curTop = 0 : EndIf
  If *ScrollTop : *ScrollTop\i = curTop : EndIf
  nfTblFirst = curTop : nfTblTop = nfSmoothTop(scrollKey, curTop)

  Protected rad.f = Neon_S(*T\RadiusMedium)
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundRect4(X, Y, W, nfTblHeadH, rad, rad, 0.0, 0.0, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.6)
  NeonF_Divider(X, bodyY, W)

  Protected sortChanged.b = #False
  Protected innerW.f = W - Neon_S(14.0), colW.f
  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected blh.f = Neon_S(16.0) : If *fb : blh = *fb\LineHeight : EndIf
  Protected ci.i, cx.f, title.s, overH.b, share.f, sum.f = 0.0

  ; Column edges: equal, or as the relative Widths say (a missing or senseless one counts 1)
  If count > ArraySize(nfTblColX()) : ReDim nfTblColX(count) : EndIf
  For ci = 0 To count - 1
    share = ValF(StringField(Widths, ci + 1, "|")) : If share <= 0.0 : share = 1.0 : EndIf
    nfTblColX(ci) = sum : sum + share
  Next
  nfTblColX(count) = sum
  For ci = 0 To count : nfTblColX(ci) = X + innerW * nfTblColX(ci) / sum : Next

  nfSayBegin(#NEONF_ROLE_TABLE, "", X, Y, W, H)
  For ci = 0 To count - 1
    cx = nfTblColX(ci) : colW = nfTblColX(ci + 1) - cx
    title = StringField(Columns, ci + 1, "|")
    overH = Bool(*SortCol And nfCanHit(cx, Y, colW, nfTblHeadH))
    If *SortCol And Not NeonF_OverlayBlocksMouse()
      nfZone(cx, Y, colW, nfTblHeadH, Neon_HotKey(51, ID, ci))
    EndIf
    If overH And Neon_MouseClicked
      If *SortCol\i = ci And *SortAsc
        If *SortAsc\i : *SortAsc\i = 0 : Else : *SortAsc\i = 1 : EndIf
      Else
        *SortCol\i = ci : If *SortAsc : *SortAsc\i = 1 : EndIf
      EndIf
      sortChanged = #True
    EndIf
    Protected isSorted.b = Bool(*SortCol And *SortCol\i = ci)
    If nfAccOn
      nfSay(#NEONF_ROLE_HEADER, title, cx, Y, colW, nfTblHeadH, Neon_HotKey(51, ID, ci) * Bool(*SortCol <> 0))
      If isSorted And *SortAsc : nfSayMore(StringField(NeonF_WordSorted, 1 + Bool(*SortAsc\i <> 0), "|")) : EndIf
    EndIf
    Protected tr.f = *T\OnSurfaceVarR, tg.f = *T\OnSurfaceVarG, tb.f = *T\OnSurfaceVarB
    If isSorted : tr = *T\PrimaryR : tg = *T\PrimaryG : tb = *T\PrimaryB : EndIf
    Neon_Text(*fb, cx + Neon_S(12.0), Y + (nfTblHeadH - blh) * 0.5,
              Neon_FitText(*fb, title, colW - Neon_S(30.0)), tr, tg, tb)
    If isSorted
      Protected sIco.i = #NEONF_ICON_CHEVRON_UP
      If *SortAsc And *SortAsc\i = 0 : sIco = #NEONF_ICON_CHEVRON_DOWN : EndIf
      NeonF_Icon(sIco, cx + colW - Neon_S(14.0), Y + nfTblHeadH * 0.5, Neon_S(10.0), tr, tg, tb)
    EndIf
  Next

  nfScissorPush(X + Neon_S(2.0), bodyY, innerW - Neon_S(2.0), bodyH)
  ProcedureReturn sortChanged
EndProcedure

Procedure.b NeonF_TableRow(Cells.s, Selected.b = #False)
  If Not nfTblInside : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected idx.i = nfTblRow
  nfTblRow + 1

  Protected bodyY.f = nfTblY + nfTblHeadH
  Protected bodyH.f = nfTblH - nfTblHeadH - Neon_S(4.0)
  Protected ry.f = bodyY + (idx - nfTblTop) * nfTblRowH
  Protected vis.i = nfMax(Int(bodyH / nfTblRowH), 1)
  If nfAccOn And idx >= nfTblFirst - 1 And idx <= nfTblFirst + vis
    nfSay(#NEONF_ROLE_ROW, ReplaceString(Cells, "|", ", "), nfTblX, ry, nfTblW - Neon_S(14.0), nfTblRowH, Neon_HotKey(52, nfTblID, idx), nfSayIf(Selected, #NEONF_IS_SELECTED))
    If nfTblLazy >= 0 : nfSayPlace(idx + 1, nfTblLazy) : Else : nfSayPlace(idx + 1, nfTableCount(Str(nfTblID))) : EndIf
  EndIf
  If nfTblLazy < 0 And (idx = nfTblFirst - 1 Or idx = nfTblFirst + vis)
    nfHideRow(nfTblX, ry, nfTblW - Neon_S(14.0), nfTblRowH, Neon_HotKey(52, nfTblID, idx), "table" + Str(nfTblID),
              *nfTblTopPtr, nfTblFirst + Bool(idx > nfTblFirst) * 2 - 1)
  EndIf
  If ry + nfTblRowH <= bodyY Or ry >= bodyY + bodyH : ProcedureReturn #False : EndIf

  Protected innerW.f = nfTblW - Neon_S(14.0)
  Protected over.b = Bool(nfCanHit(nfTblX, ry, innerW, nfTblRowH) And Neon_MY >= bodyY And Neon_MY < bodyY + bodyH)
  If idx >= nfTblFirst And idx < nfTblFirst + vis And Not NeonF_OverlayBlocksMouse()
    nfZone(nfTblX, ry, innerW, nfTblRowH, Neon_HotKey(52, nfTblID, idx))
  EndIf

  If Selected
    NeonF_RoundRect(nfTblX + Neon_S(4.0), ry + Neon_S(1.0), innerW - Neon_S(6.0), nfTblRowH - Neon_S(2.0),
                    Neon_S(*T\RadiusSmall), *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)
  ElseIf over
    NeonF_RoundRect(nfTblX + Neon_S(4.0), ry + Neon_S(1.0), innerW - Neon_S(6.0), nfTblRowH - Neon_S(2.0),
                    Neon_S(*T\RadiusSmall), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.08)
  ElseIf idx & 1
    NeonF_RoundRect(nfTblX + Neon_S(4.0), ry, innerW - Neon_S(6.0), nfTblRowH, 0.0,
                    *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.025)
  EndIf

  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Protected colW.f
  Protected tr.f = *T\OnSurfaceR, tg.f = *T\OnSurfaceG, tb.f = *T\OnSurfaceB
  If Selected : tr = *T\OnSecondaryContR : tg = *T\OnSecondaryContG : tb = *T\OnSecondaryContB : EndIf

  Protected ci.i, cellTxt.s
  For ci = 0 To nfTblCols - 1
    cellTxt = StringField(Cells, ci + 1, "|")
    colW = nfTblColX(ci + 1) - nfTblColX(ci)
    Neon_Text(*f, nfTblColX(ci) + Neon_S(12.0), ry + (nfTblRowH - lh) * 0.5,
              Neon_FitText(*f, cellTxt, colW - Neon_S(18.0)), tr, tg, tb)
  Next
  ProcedureReturn Bool(over And Neon_MouseClicked)
EndProcedure

Procedure NeonF_TableEnd()
  If Not nfTblInside : ProcedureReturn : EndIf
  nfScissorPop()
  nfSayEnd()
  If nfTblLazy >= 0 : nfTblRow = nfTblLazy : nfTblLazy = -1 : EndIf
  nfTableCount(Str(nfTblID)) = nfTblRow
  Protected bodyY.f = nfTblY + nfTblHeadH
  Protected bodyH.f = nfMax(nfTblH - nfTblHeadH - Neon_S(4.0), 1.0)
  Protected vis.i = nfMax(Int(bodyH / nfTblRowH), 1)
  NeonF_ScrollBarV(nfTblID + 750000, nfTblX + nfTblW - Neon_S(12.0), bodyY + Neon_S(2.0),
                   Neon_S(10.0), bodyH - Neon_S(4.0), nfTblRow, vis, *nfTblTopPtr)
  nfScrollSeen("table" + Str(nfTblID), nfTblX, bodyY, nfTblW, bodyH, Bool(nfTblRow > vis))
  nfTblInside = #False
EndProcedure

; A table too long to walk through, as NeonF_ListRows and NeonF_ListNext:
;   NeonF_TableBegin(...) : NeonF_TableRows(Count)
;   While NeonF_TableNext(@Row) : NeonF_TableRow(Cells(Row)) : Wend
;   NeonF_TableEnd()
Procedure NeonF_TableRows(Count.i)
  If Not nfTblInside Or Not *nfTblTopPtr : ProcedureReturn : EndIf
  Protected vis.i = nfMax(Int((nfTblH - nfTblHeadH - Neon_S(4.0)) / nfTblRowH), 1), maxTop.i = Count - vis
  If Count < 0 : Count = 0 : EndIf
  If maxTop < 0 : maxTop = 0 : EndIf
  nfTblLazy = Count : nfTblGiven = -1
  *nfTblTopPtr\i = nfTblWant
  If *nfTblTopPtr\i > maxTop : *nfTblTopPtr\i = maxTop : EndIf
  If *nfTblTopPtr\i < 0 : *nfTblTopPtr\i = 0 : EndIf
  If nfTableCount(Str(nfTblID)) = 0 : Neon_Animation("nftop:table" + Str(nfTblID)) = *nfTblTopPtr\i : EndIf
  nfTblFirst = *nfTblTopPtr\i : nfTblTop = nfSmoothTop("table" + Str(nfTblID), nfTblFirst)
EndProcedure

Procedure.b NeonF_TableNext(*Row.Integer)
  If Not nfTblInside Or nfTblLazy < 0 Or Not *Row : ProcedureReturn #False : EndIf
  Protected bodyY.f = nfTblY + nfTblHeadH, bodyH.f = nfTblH - nfTblHeadH - Neon_S(4.0)
  Protected vis.i = nfMax(Int(bodyH / nfTblRowH), 1), rowW.f = nfTblW - Neon_S(14.0), key.s = "table" + Str(nfTblID)
  If nfTblGiven < 0
    nfTblRow = Int(nfTblTop) : If nfTblRow < 0 : nfTblRow = 0 : EndIf
    If nfTblFirst > 0
      nfHideRow(nfTblX, bodyY - nfTblRowH, rowW, nfTblRowH, Neon_HotKey(52, nfTblID, nfTblFirst - 1), key, *nfTblTopPtr, nfTblFirst - 1)
    EndIf
  ElseIf nfTblRow = nfTblGiven
    nfTblRow + 1
  EndIf
  NeonF_RowY = bodyY + (nfTblRow - nfTblTop) * nfTblRowH
  If nfTblRow >= nfTblLazy Or NeonF_RowY >= bodyY + bodyH
    If nfTblFirst + vis < nfTblLazy
      nfHideRow(nfTblX, bodyY + vis * nfTblRowH, rowW, nfTblRowH, Neon_HotKey(52, nfTblID, nfTblFirst + vis), key, *nfTblTopPtr, nfTblFirst + 1)
    EndIf
    ProcedureReturn #False
  EndIf
  nfTblGiven = nfTblRow : *Row\i = nfTblRow
  NeonF_RowX = nfTblX : NeonF_RowW = rowW : NeonF_RowH = nfTblRowH
  ProcedureReturn #True
EndProcedure

; ----------------------------------------------------------------------------
; CIRCLE AVATAR (Textured circle or monogram initials + status dot)
; ----------------------------------------------------------------------------
Procedure NeonF_Avatar(CX.f, CY.f, Radius.f, Initials.s = "", TextureID.l = 0, StatusStyle.i = -1)
  If Radius <= 0.0 : ProcedureReturn : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If TextureID <> 0
    nfDrawTexturedCircle(CX, CY, Radius, TextureID)
    NeonF_Ring(CX, CY, Radius, Neon_S(1.2), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)
  Else
    NeonF_Circle(CX, CY, Radius, *T\PrimaryContR, *T\PrimaryContG, *T\PrimaryContB, 1.0)
    If Initials <> ""
      Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
      Protected lh.f = Neon_S(16.0) : If *fb : lh = *fb\LineHeight : EndIf
      Neon_TextCentre(*fb, CX - Radius, Radius * 2.0, CY - lh * 0.5, Left(Initials, 3),
                      *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB)
    EndIf
  EndIf

  If StatusStyle >= 0
    Protected dotR.f = nfMax(Radius * 0.26, Neon_S(4.5))
    Protected dx.f = CX + Radius * 0.68, dy.f = CY + Radius * 0.68
    Protected sr.f = *T\PrimaryR, sg.f = *T\PrimaryG, sb.f = *T\PrimaryB
    Select StatusStyle
      Case #NEONF_BADGE_SUCCESS : sr = *T\SuccessR : sg = *T\SuccessG : sb = *T\SuccessB
      Case #NEONF_BADGE_WARNING : sr = *T\WarningR : sg = *T\WarningG : sb = *T\WarningB
      Case #NEONF_BADGE_ERROR   : sr = *T\ErrorR   : sg = *T\ErrorG   : sb = *T\ErrorB
    EndSelect
    NeonF_Circle(dx, dy, dotR + Neon_S(2.0), *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    NeonF_Circle(dx, dy, dotR, sr, sg, sb, 1.0)
  EndIf
EndProcedure

; ----------------------------------------------------------------------------
; CAROUSEL / PAGE VIEW (Sliding curved cards + animated pill dots)
; ----------------------------------------------------------------------------
Procedure.b NeonF_Carousel(ID.i, X.f, Y.f, W.f, H.f, Titles.s, Subtitles.s, *ActivePage.Integer, ShowArrows.b = #True)
  If Not *ActivePage : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Titles, "|") + 1
  If count < 1 : ProcedureReturn #False : EndIf
  If *ActivePage\i < 0 : *ActivePage\i = 0 : ElseIf *ActivePage\i >= count : *ActivePage\i = count - 1 : EndIf

  Protected changed.b = #False
  Protected dotsH.f = Neon_S(24.0)
  Protected cardH.f = nfMax(H - dotsH, Neon_S(60.0))
  Protected rad.f = Neon_S(*T\RadiusLarge)
  Protected slidePos.f = Neon_Animate("nfcar:" + Str(ID), *ActivePage\i * 1.0, 14.0, *ActivePage\i * 1.0)

  ; Clipped sliding deck
  NeonF_ClipRoundBegin(X, Y, W, cardH, rad)
  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected *fu.GLFont = *Neon_FontUI
  Protected blh.f = Neon_S(18.0) : If *fb : blh = *fb\LineHeight : EndIf
  Protected i.i, px.f
  For i = 0 To count - 1
    px = X + (i - slidePos) * W
    If px + W <= X Or px >= X + W : Continue : EndIf
    Protected r1.f = *T\PrimaryContR, g1.f = *T\PrimaryContG, b1.f = *T\PrimaryContB
    Protected r2.f = *T\SecondaryContR, g2.f = *T\SecondaryContG, b2.f = *T\SecondaryContB
    If i % 3 = 1 : Swap r1, r2 : Swap g1, g2 : Swap b1, b2 : EndIf
    If i % 3 = 2 : r2 = *T\SurfaceHighestR : g2 = *T\SurfaceHighestG : b2 = *T\SurfaceHighestB : EndIf
    NeonF_RoundRectGrad(px, Y, W, cardH, rad, r1, g1, b1, 1.0, r2, g2, b2, 1.0, #True)
    Neon_TextCentre(*fb, px + Neon_S(44.0), W - Neon_S(88.0), Y + cardH * 0.34 - blh * 0.5,
                    Neon_FitText(*fb, StringField(Titles, i + 1, "|"), W - Neon_S(96.0)),
                    *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB)
    Neon_TextCentre(*fu, px + Neon_S(44.0), W - Neon_S(88.0), Y + cardH * 0.56,
                    Neon_FitText(*fu, StringField(Subtitles, i + 1, "|"), W - Neon_S(96.0)),
                    *T\OnPrimaryContR, *T\OnPrimaryContG, *T\OnPrimaryContB, 0.85)
  Next
  NeonF_ClipRoundEnd()
  NeonF_RoundBorder(X, Y, W, cardH, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.45)

  If ShowArrows And count > 1
    Protected btnS.f = Neon_S(32.0), btnY.f = Y + (cardH - btnS) * 0.5
    If NeonF_IconButton(X + Neon_S(10.0), btnY, btnS, #NEONF_ICON_CHEVRON_LEFT, #False, #NEONF_BTN_TONAL)
      *ActivePage\i - 1 : If *ActivePage\i < 0 : *ActivePage\i = count - 1 : EndIf
      changed = #True
    EndIf
    If NeonF_IconButton(X + W - btnS - Neon_S(10.0), btnY, btnS, #NEONF_ICON_CHEVRON_RIGHT, #False, #NEONF_BTN_TONAL)
      *ActivePage\i + 1 : If *ActivePage\i >= count : *ActivePage\i = 0 : EndIf
      changed = #True
    EndIf
  EndIf

  ; Animated pill page indicators
  Protected dotH.f = Neon_S(8.0), gap.f = Neon_S(8.0)
  Protected totalDotsW.f = (count - 1) * (dotH + gap) + Neon_S(22.0)
  Protected dx.f = X + (W - totalDotsW) * 0.5, dy.f = Y + cardH + (dotsH - dotH) * 0.5
  For i = 0 To count - 1
    Protected activeF.f = Neon_Animate("nfcardot:" + Str(ID) + ":" + Str(i), Bool(*ActivePage\i = i), 20.0, Bool(*ActivePage\i = i))
    Protected dw.f = nfLerp(dotH, Neon_S(22.0), activeF)
    If nfCanHit(dx - Neon_S(3.0), dy - Neon_S(4.0), dw + Neon_S(6.0), dotH + Neon_S(8.0)) And Neon_MouseClicked
      If *ActivePage\i <> i : *ActivePage\i = i : changed = #True : EndIf
    EndIf
    NeonF_RoundRect(dx, dy, dw, dotH, dotH * 0.5,
                    nfLerp(*T\OutlineR, *T\PrimaryR, activeF),
                    nfLerp(*T\OutlineG, *T\PrimaryG, activeF),
                    nfLerp(*T\OutlineB, *T\PrimaryB, activeF), nfLerp(0.45, 1.0, activeF))
    dx + dw + gap
  Next
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; FLUTTER-STYLE AUTO-LAYOUT HELPERS (Row, Column, Wrap, Padding)
; ----------------------------------------------------------------------------
Procedure nfLayoutPush(Mode.i, X.f, Y.f, W.f, H.f, GapX.f, GapY.f, Pad.f)
  If nfLayoutDepth >= 16 : nfLayoutOver + 1 : ProcedureReturn : EndIf
  nfLayoutStack(nfLayoutDepth)\Mode = Mode
  nfLayoutStack(nfLayoutDepth)\X = X + Pad
  nfLayoutStack(nfLayoutDepth)\Y = Y + Pad
  nfLayoutStack(nfLayoutDepth)\W = nfMax(W - Pad * 2.0, 0.0)
  nfLayoutStack(nfLayoutDepth)\H = nfMax(H - Pad * 2.0, 0.0)
  nfLayoutStack(nfLayoutDepth)\CurX = X + Pad
  nfLayoutStack(nfLayoutDepth)\CurY = Y + Pad
  nfLayoutStack(nfLayoutDepth)\RowMaxH = 0.0
  nfLayoutStack(nfLayoutDepth)\GapX = GapX
  nfLayoutStack(nfLayoutDepth)\GapY = GapY
  nfLayoutStack(nfLayoutDepth)\Vertical = #False : nfLayoutStack(nfLayoutDepth)\RemMain = 0.0
  nfLayoutStack(nfLayoutDepth)\AutoKey = "" : nfLayoutStack(nfLayoutDepth)\AccN = 0 : nfLayoutStack(nfLayoutDepth)\AccMain = 0.0
  nfLayoutStack(nfLayoutDepth)\AccCross = 0.0 : nfLayoutStack(nfLayoutDepth)\AccWeight = 0.0
  nfLayoutStack(nfLayoutDepth)\Cross = 0 : nfLayoutStack(nfLayoutDepth)\Weight = 0.0
  nfLayoutDepth + 1
EndProcedure

Procedure NeonF_LayoutRow(X.f, Y.f, W.f, H.f, Gap.f = -1.0, Pad.f = 0.0)
  If Gap < 0.0 : Gap = Neon_S(8.0) : EndIf
  nfLayoutPush(0, X, Y, W, H, Gap, Gap, Pad)
EndProcedure

Procedure NeonF_LayoutColumn(X.f, Y.f, W.f, H.f, Gap.f = -1.0, Pad.f = 0.0)
  If Gap < 0.0 : Gap = Neon_S(8.0) : EndIf
  nfLayoutPush(1, X, Y, W, H, Gap, Gap, Pad)
EndProcedure

Procedure NeonF_LayoutWrap(X.f, Y.f, W.f, H.f, GapX.f = -1.0, GapY.f = -1.0, Pad.f = 0.0)
  If GapX < 0.0 : GapX = Neon_S(8.0) : EndIf
  If GapY < 0.0 : GapY = Neon_S(8.0) : EndIf
  nfLayoutPush(2, X, Y, W, H, GapX, GapY, Pad)
EndProcedure

; The next cell of the grid on top of the stack.
Procedure nfGridNext(*L.nfLayoutFrame, *OutX.Float, *OutY.Float, *OutW.Float, *OutH.Float)
  Protected cellW.f = (*L\W - (*L\Cols - 1) * *L\GapX) / *L\Cols
  Protected col.i = *L\Index % *L\Cols, gridRow.i = *L\Index / *L\Cols
  If *OutX : *OutX\f = *L\X + col * (cellW + *L\GapX) : EndIf
  If *OutY : *OutY\f = *L\Y + gridRow * (*L\RowH + *L\GapY) : EndIf
  If *OutW : *OutW\f = cellW : EndIf
  If *OutH : *OutH\f = *L\RowH : EndIf
  *L\Index + 1
EndProcedure

Procedure NeonF_LayoutNext(ItemW.f, ItemH.f, *OutX.Float, *OutY.Float)
  If nfLayoutDepth <= 0 Or Not *OutX Or Not *OutY : ProcedureReturn : EndIf
  Protected *L.nfLayoutFrame = @nfLayoutStack(nfLayoutDepth - 1)
  Select *L\Mode
    Case 0 ; Row
      *OutX\f = *L\CurX : *OutY\f = *L\CurY
      *L\CurX + ItemW + *L\GapX
    Case 1 ; Column
      *OutX\f = *L\CurX : *OutY\f = *L\CurY
      *L\CurY + ItemH + *L\GapY
    Case 2 ; Wrap
      If *L\CurX > *L\X And (*L\CurX + ItemW > *L\X + *L\W)
        *L\CurX = *L\X
        *L\CurY + *L\RowMaxH + *L\GapY
        *L\RowMaxH = 0.0
      EndIf
      *OutX\f = *L\CurX : *OutY\f = *L\CurY
      *L\CurX + ItemW + *L\GapX
      If ItemH > *L\RowMaxH : *L\RowMaxH = ItemH : EndIf
    Case 3 ; Flex
      *OutX\f = *L\CurX : *OutY\f = *L\CurY
      If *L\AutoKey <> ""
        *L\AccN + 1
        If *L\Vertical
          *OutX\f + (*L\W - ItemW) * *L\Cross * 0.5 : *L\AccMain + ItemH : *L\AccCross = nfMax(*L\AccCross, ItemW)
        Else
          *OutY\f + (*L\H - ItemH) * *L\Cross * 0.5 : *L\AccMain + ItemW : *L\AccCross = nfMax(*L\AccCross, ItemH)
        EndIf
      EndIf
      If *L\Vertical : *L\CurY + ItemH + *L\GapY : Else : *L\CurX + ItemW + *L\GapX : EndIf
    Case 4 ; Grid
      nfGridNext(*L, *OutX, *OutY, 0, 0)
  EndSelect
EndProcedure

Procedure NeonF_LayoutSpace(Amount.f)
  If nfLayoutDepth <= 0 : ProcedureReturn : EndIf
  Protected *L.nfLayoutFrame = @nfLayoutStack(nfLayoutDepth - 1)
  If *L\Mode = 1 Or (*L\Mode = 3 And *L\Vertical) : *L\CurY + Amount : Else : *L\CurX + Amount : EndIf
EndProcedure

Declare nfAutoStore(*L.nfLayoutFrame)

Procedure NeonF_LayoutEnd()
  If nfLayoutOver > 0 : nfLayoutOver - 1 : ProcedureReturn : EndIf
  If nfLayoutDepth <= 0 : ProcedureReturn : EndIf
  nfLayoutDepth - 1
  If nfLayoutStack(nfLayoutDepth)\AutoKey <> "" : nfAutoStore(@nfLayoutStack(nfLayoutDepth)) : EndIf
EndProcedure
