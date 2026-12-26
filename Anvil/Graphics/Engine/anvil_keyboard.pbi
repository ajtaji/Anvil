; SPDX-License-Identifier: MIT
; ======================================================================
;  A KEYBOARD ON THE SCREEN, FOR A PANEL WITHOUT ONE BESIDE IT
; ======================================================================
;  Included after the engine's files and before anvil_host_draw.pbi. It comes
;  up when a text input is chosen with a finger and goes when it is left, at
;  the lower edge, or at the upper one when the input is down there. A key of
;  a real keyboard sends it away. NeonApp_KeyboardAuto = #False keeps it off.
;
;  The kit never hears of the touches on it: what they type comes to its
;  inputs as from any keyboard.
; ----------------------------------------------------------------------
#NAK_ROWS = 4
Global NeonApp_KeyboardAuto.b = #True
Global nakShown.b, nakTop.b, nakShift.b, nakSigns.b, nakTappedAt.i
Global nakContact.i = -1, nakRow.i = -1, nakKey.i = -1, nakNextAt.i
Global nakX.f, nakY.f, nakW.f, nakH.f

; The keys of a row, and how wide each is, a letter being 2.
Procedure.s nakRowOf(row.i)
  If nakSigns
    ProcedureReturn StringField("1 2 3 4 5 6 7 8 9 0~@ # $ % & - + ( ) /~abc * = : ; ! ? _ Back~Hide ' Space , . Left Right Enter", row + 1, "~")
  EndIf
  ProcedureReturn StringField("q w e r t y u i o p~a s d f g h j k l~Shift z x c v b n m Back~Hide 123 , Space . Left Right Enter", row + 1, "~")
EndProcedure
Procedure.f nakWide(name.s)
  Select name
    Case "Space" : ProcedureReturn 7.0
    Case "Shift", "Back", "Enter", "abc", "123", "Hide" : ProcedureReturn 3.0
  EndSelect
  ProcedureReturn 2.0
EndProcedure
; Where a key lies. The rows are 20 wide at most and stand in the middle.
Procedure.s nakPlace(row.i, key.i, *x.Float, *y.Float, *w.Float, *h.Float)
  Protected keys.s = nakRowOf(row), n.i = CountString(keys, " ") + 1, k.i, unit.f, all.f, at.f, name.s
  For k = 1 To n : all + nakWide(StringField(keys, k, " ")) : Next
  unit = (nakW - Neon_S(16.0)) / nfMax(all, 20.0) : at = nakX + (nakW - all * unit) * 0.5
  For k = 0 To key - 1 : at + nakWide(StringField(keys, k + 1, " ")) * unit : Next
  name = StringField(keys, key + 1, " ")
  *h\f = (nakH - Neon_S(16.0)) / #NAK_ROWS : *w\f = nakWide(name) * unit : *x\f = at : *y\f = nakY + Neon_S(8.0) + row * *h\f
  ProcedureReturn name
EndProcedure

Procedure nakPress(name.s)
  Protected c.i
  Select name
    Case "Shift" : nakShift ! 1
    Case "123" : nakSigns = #True
    Case "abc" : nakSigns = #False
    Case "Hide" : nakShown = #False
    Case "Back" : nfHostKey(#PB_Shortcut_Back, 0)
    Case "Enter" : nfHostKey(#PB_Shortcut_Return, 0)
    Case "Left" : nfHostKey(#PB_Shortcut_Left, 0)
    Case "Right" : nfHostKey(#PB_Shortcut_Right, 0)
    Case "Space" : nfHostKey(0, 32)
    Default
      If nakShift : name = UCase(name) : nakShift = #False : EndIf
      c = PeekA(@name) : nfHostKey(0, c)
  EndSelect
EndProcedure

; A touch at (px, py) in canvas units: #True when it is the keyboard's. Value as in the input service: 0 down, 1 move, 2 up, 3 none any more.
Procedure.b nakTouch(contact.i, value.i, px.f, py.f)
  Protected row.i, key.i, x.f, y.f, w.f, h.f, name.s
  If value = 0
    If nakShown = #False Or px < nakX Or px >= nakX + nakW Or py < nakY Or py >= nakY + nakH : nakTappedAt = nahMicros() | 1 : ProcedureReturn #False : EndIf
    nakContact = contact
    For row = 0 To #NAK_ROWS - 1
      For key = 0 To CountString(nakRowOf(row), " ")
        name = nakPlace(row, key, @x, @y, @w, @h)
        If px >= x And px < x + w And py >= y And py < y + h
          nakRow = row : nakKey = key : nakNextAt = nahMicros() + 450000 : nakPress(name)
          ProcedureReturn #True
        EndIf
      Next
    Next
    ProcedureReturn #True
  EndIf
  If nakContact < 0 Or (contact <> nakContact And contact <> -1) : ProcedureReturn #False : EndIf
  If value >= 2 : nakContact = -1 : nakRow = -1 : nakKey = -1 : EndIf
  ProcedureReturn Bool(contact <> -1)
EndProcedure

; Called by the kit at a frame's end: a text input has the keyboard, with its caret at nfImeX, nfImeY, or none.
; A finger that chose the input brings the keys up: the input has the keyboard a frame or two after the finger came down.
Procedure nfImeFrame()
  Protected want.b = Bool(nfImeWanted Or nfImeOff Or Neon_FocusID), low.f
  low = nahMouseY * Util_BaseHeight / Util_WinHeight : If nfImeWanted : low = nfImeY + nfImeH : EndIf
  nfImeWanted = #False : nfImeOff = #False
  If want = #False
    nakShown = #False
  ElseIf nakShown = #False And NeonApp_KeyboardAuto And nakTappedAt <> 0 And nahMicros() - nakTappedAt < 1500000
    nakW = nfMin(Util_BaseWidth, Neon_S(980.0)) : nakH = Neon_S(248.0) : nakX = (Util_BaseWidth - nakW) * 0.5
    nakTop = Bool(low > Util_BaseHeight - nakH - Neon_S(12.0)) : nakY = 0.0 : If nakTop = #False : nakY = Util_BaseHeight - nakH : EndIf
    nakShown = #True : nakShift = #False : nakSigns = #False : nakTappedAt = 0
  EndIf
EndProcedure

; On top of everything else.
Procedure nakDraw()
  Protected *T.NeonFTheme = @NeonF_Theme, row.i, key.i, x.f, y.f, w.f, h.f, name.s, gap.f = Neon_S(3.0), lit.b, *f.GLFont
  If nakShown = #False : ProcedureReturn : EndIf
  If nakContact >= 0 And nakKey >= 0 And nahMicros() > nakNextAt              ; a key held down goes on
    name = StringField(nakRowOf(nakRow), nakKey + 1, " ")
    If name = "Back" Or name = "Left" Or name = "Right" Or name = "Space" : nakPress(name) : EndIf
    nakNextAt = nahMicros() + 60000
  EndIf
  NeonF_Shadow(nakX, nakY, nakW, nakH, Neon_S(16.0), 6.0)
  NeonF_RoundRect(nakX, nakY, nakW, nakH, Neon_S(16.0), *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB)
  For row = 0 To #NAK_ROWS - 1
    For key = 0 To CountString(nakRowOf(row), " ")
      name = nakPlace(row, key, @x, @y, @w, @h) : lit = Bool((row = nakRow And key = nakKey) Or (name = "Shift" And nakShift))
      If lit : NeonF_RoundRect(x + gap, y + gap, w - gap * 2.0, h - gap * 2.0, Neon_S(8.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB)
      Else : NeonF_RoundRect(x + gap, y + gap, w - gap * 2.0, h - gap * 2.0, Neon_S(8.0), *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB) : EndIf
      *f = *Neon_FontBold : If Len(name) > 1 : *f = *Neon_FontSmall : ElseIf nakShift : name = UCase(name) : EndIf
      If name = "Left" : name = "<" : *f = *Neon_FontBold : ElseIf name = "Right" : name = ">" : *f = *Neon_FontBold : EndIf
      If lit : Neon_TextCentre(*f, x, w, y + (h - *f\LineHeight) * 0.5, name, *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB)
      Else : Neon_TextCentre(*f, x, w, y + (h - *f\LineHeight) * 0.5, name, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB) : EndIf
    Next
  Next
EndProcedure
