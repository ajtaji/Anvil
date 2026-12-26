; SPDX-License-Identifier: MIT
; GlUIFlutterEdit.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterEdit.pbi - the text editing every NeonF_ text input shares
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; One engine for NeonF_TextField, NeonF_SearchBar, NeonF_SpinBox and
; NeonF_TextArea: caret, selection (Shift + keys, Shift + click, drag), undo
; and redo, the clipboard, and the text area's lines. Also the list of
; suggestions NeonF_SearchBar and NeonF_ComboBox open below themselves.
; Everything here but NeonF_KeyShift is private.
; ============================================================================

#nfEditUndoSteps = 100              ; steps kept for one input
#nfEditUndoChars = 4000000          ; and characters: the oldest steps go first

; Shift is held for this frame's key or click. A host may set it after Neon_ChromeBeginFrame, as it sets
; Neon_KeyCtrl; the keyboard itself is asked as well. NeonF_OverlayEnd clears it.
Global NeonF_KeyShift.b = #False

Structure nfEditSnap Align #PB_Structure_AlignC
  Text.s
  Caret.i
  Anchor.i
EndStructure

Structure nfEditState Align #PB_Structure_AlignC
  Text.s                            ; the text as this engine last left it: another text is the program's doing
  Caret.i                           ; characters before the caret
  Anchor.i                          ; the selection's other end; = Caret when nothing is selected
  ScrollX.f
  Top.i                             ; text area: the first visible line
  GoalX.f                           ; text area: the column Up and Down keep (-1 = none)
  AtLineEnd.b                       ; the caret stands at the end of a wrapped line, not at the start of the next
  Moved.b                           ; the caret was moved or the text changed: bring the caret into view
  Kind.i                            ; what the newest undo step is collecting (1 typing, 2 Backspace, 3 Delete)
  UndoChars.i
  List Undo.nfEditSnap()
  List Redo.nfEditSnap()
  WrapText.s                        ; what the lines below were made from
  WrapRoom.f
  WrapLineH.f
  *WrapFont
  WrapOn.b
  LineCount.i
  Array LineStart.i(0)              ; characters before the line
  Array LineLen.i(0)
  Array LineSoft.b(0)               ; the line ends because the box does, not at a line break
  *DrawFont                         ; where its text was drawn last, in the window's direction: the left end of the first
  DrawX.f : DrawY.f : DrawH.f       ; line shown, how far the lines are apart, and between what sides it shows
  DrawLeft.f : DrawRoom.f
  DrawLines.i                       ; lines shown at once, 0 = a field of one line
EndStructure

Structure nfSuggestState Align #PB_Structure_AlignC
  Open.b
  Shut.b                            ; closed by Escape or a click elsewhere: stays shut until the text changes
  ID.i
  X.f : Y.f : W.f : H.f             ; the input it belongs to
  Options.s
  *Text.String
  ShowAll.b
  BlockLast.b
  Hi.i                              ; the marked row (-1 = none)
  Scroll.i
  Seen.b                            ; its input was drawn this frame
  Picked.b                          ; a row was clicked: the input reports it on its next call
  PtrX.f : PtrY.f
  List Rows.s()
EndStructure

Global NewMap nfEdits.nfEditState()
Global nfEditDragID.i = 0
Global nfEditDragT.f = 0.0
Global nfNavWant.b = #False         ; Tab moved the focus this frame: a text input it reached takes the keyboard
Global nfSearchPop.nfSuggestState
Global nfCombo.nfSuggestState
nfSearchPop\Hi = -1 : nfCombo\Hi = -1

; What the last call of the engine found, for the input that made it.
Global nfEdFocused.b, nfEdChanged.b, nfEdShown.b, nfEdEscaped.b, nfEdPlace.b, nfEdExtend.b
Global nfEdText.s, nfEdCaretX.f, nfEdLo.i, nfEdHi.i, nfEdTextW.f, nfEdOff.f, nfEdRoom.f, nfEdComp.i = -1
; What the system's input method is putting together (Chinese, Japanese, Korean), and what it has finished
Global nfCompText.s = "", nfCompCaret.i = 0, nfTextIn.s = ""
Global nfImeWanted.b = #False                   ; a text input that is no password has the keyboard this frame
Global nfImeOff.b = #False                      ; one that takes no such text has it
Global nfImeX.f, nfImeY.f, nfImeH.f             ; where its caret is, on the canvas as it lies in the window
Global nfAreaAtEnd.b
Global nfEdClicks.i                                          ; clicks on this place in a row, 0 when this frame has none
Global nfClickMs.q, nfClickN.i, nfClickX.f, nfClickY.f, nfClickID.i
Global nfEditCmd.i = 0, nfEditCmdID.i = 0                    ; what the input's menu asks of it: a key, as with Ctrl

Procedure nfResetEdit()
  ClearMap(nfEdits())
  nfEditDragID = 0 : nfEditDragT = 0.0
  nfNavWant = #False : NeonF_KeyShift = #False
  nfClickN = 0 : nfClickID = 0 : nfEditCmd = 0 : nfEditCmdID = 0
  nfCompText = "" : nfTextIn = "" : nfCompCaret = 0
EndProcedure

Procedure.b nfShift()
  ProcedureReturn Bool(NeonF_KeyShift Or GL_KeyHeld(#GL_Key_Shift))
EndProcedure

; Is this frame's key a shortcut with Ctrl? Not when AltGr made a character with it: Windows reports AltGr as Ctrl and
; Alt held together. A shortcut comes with no character, a control character or the key's own letter.
Procedure.b nfCtrlKey()
  If Not Neon_KeyCtrl : ProcedureReturn #False : EndIf
  If Neon_KeyChar >= 32 And UCase(Chr(Neon_KeyChar)) <> UCase(Chr(Neon_KeyCode & $FFFF)) : ProcedureReturn #False : EndIf
  If Neon_KeyCode And GL_KeyHeld(#GL_Key_Alt) : ProcedureReturn #False : EndIf
  ProcedureReturn #True
EndProcedure

; ----------------------------------------------------------------------------
; ONE LINE, WHICHEVER WAY IT RUNS
; ----------------------------------------------------------------------------
; Which way a line of input runs: as its first letter says; an empty one with the canvas.
Procedure.i nfBaseOf(Text.s)
  Protected *L.nbLine
  If Text = "" : ProcedureReturn Neon_MirrorX : EndIf
  If Not nbNeeded(Text) : ProcedureReturn 0 : EndIf
  *L = nbFor(Text, -1)
  ProcedureReturn *L\Base
EndProcedure

; Its order when that differs from the text's, else 0
Procedure.i nfRowFor(Text.s)
  If nbNeeded(Text) : ProcedureReturn nbFor(Text, -1) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.f nfRowWidth(*f.GLFont, Text.s)
  Protected *L.nbLine = nfRowFor(Text)
  If *L : ProcedureReturn GetGLTextWidth(*f, *L\Shown) : EndIf
  ProcedureReturn GetGLTextWidth(*f, Text)
EndProcedure

; A line that runs to the left stands at the right end of its room, and every line does when the canvas is turned round.
Procedure.f nfRowOff(*f.GLFont, Text.s, Room.f)
  If (Not Neon_MirrorX And nfBaseOf(Text) = 0) Or Not *f : ProcedureReturn 0.0 : EndIf
  ProcedureReturn nfMax(Room - nfRowWidth(*f, Text), 0.0)
EndProcedure

; Where the caret stands before the character Pos, from the line's left end
Procedure.f nfRowX(*f.GLFont, Text.s, Pos.i)
  Protected *L.nbLine = nfRowFor(Text), v.i, x1.f, x2.f
  If Not *f : ProcedureReturn 0.0 : EndIf
  If Not *L : ProcedureReturn GetGLTextWidth(*f, Left(Text, Pos)) : EndIf
  If Pos >= *L\Count : If *L\Base : ProcedureReturn 0.0 : EndIf : ProcedureReturn GetGLTextWidth(*f, *L\Shown) : EndIf
  v = *L\ToShown(Pos)
  x1 = GetGLTextWidth(*f, Left(*L\Shown, v)) : x2 = GetGLTextWidth(*f, Left(*L\Shown, v + 1))
  If *L\Half(Pos) : ProcedureReturn (x1 + x2) * 0.5 : EndIf
  If *L\Level(Pos) & 1 : ProcedureReturn x2 : EndIf
  ProcedureReturn x1
EndProcedure

Procedure nfRowDraw(*f.GLFont, Text.s, X.f, Y.f, R.f, G.f, B.f, A.f)
  Protected *L.nbLine = nfRowFor(Text), shown.s = Text
  If Not *f Or Text = "" : ProcedureReturn : EndIf
  If *L : shown = *L\Shown : EndIf
  nbDraw(*f, X, GetGLTextWidth(*f, shown), Y, Text, shown, R, G, B, A)
EndProcedure

; Runs over what is drawn of the characters Lo to Hi - 1: in a line of two directions these are several places.
; Under: a line below them, else a field behind them.
Procedure nfRowParts(*f.GLFont, Text.s, Lo.i, Hi.i, X.f, Y.f, H.f, A.f, Under.b)
  Protected *L.nbLine = nfRowFor(Text), v.i, i.i, from.i = -1, x1.f, x2.f, n.i = Len(Text), in.b
  If Lo < 0 : Lo = 0 : EndIf
  If Hi > n : Hi = n : EndIf
  If Hi <= Lo Or Not *f : ProcedureReturn : EndIf
  If *L : n = *L\ShownCount : EndIf
  For v = 0 To n
    in = #False
    If v < n : i = v : If *L : i = *L\FromShown(v) : EndIf : in = Bool(i >= Lo And i < Hi) : EndIf
    If Not *L And v < n And v <> Lo And v <> Hi : Continue : EndIf
    If in And from < 0
      from = v
    ElseIf Not in And from >= 0
      If *L
        x1 = GetGLTextWidth(*f, Left(*L\Shown, from)) : x2 = GetGLTextWidth(*f, Left(*L\Shown, v))
      Else
        x1 = GetGLTextWidth(*f, Left(Text, from)) : x2 = GetGLTextWidth(*f, Left(Text, v))
      EndIf
      If Under
        NeonF_RoundRect(X + x1, Y, x2 - x1, Neon_S(1.4), 0.0, NeonF_Theme\OnSurfaceR, NeonF_Theme\OnSurfaceG, NeonF_Theme\OnSurfaceB, A)
      Else
        NeonF_RoundRect(X + x1 - Neon_S(1.0), Y, x2 - x1 + Neon_S(2.0), H, Neon_S(3.0), NeonF_Theme\PrimaryR, NeonF_Theme\PrimaryG, NeonF_Theme\PrimaryB, A)
      EndIf
      from = -1
    EndIf
  Next
EndProcedure

Procedure nfRowSel(*f.GLFont, Text.s, Lo.i, Hi.i, X.f, Y.f, H.f, A.f)
  nfRowParts(*f, Text, Lo, Hi, X, Y, H, A, #False)
EndProcedure

Procedure nfRowMark(*f.GLFont, Text.s, Lo.i, Hi.i, X.f, Y.f)
  nfRowParts(*f, Text, Lo, Hi, X, Y, 0.0, 0.9, #True)
EndProcedure

; Tells the input method where to put its window of candidates
Procedure nfImeAt(X.f, Y.f, H.f)
  nfImeX = nbX(X, 0.0) : nfImeY = Y : nfImeH = H + Neon_S(4.0)          ; the candidates open below the underline, not on it
EndProcedure

; A unit that belongs to the character before it: Neon_IsJoinedUnit, and the vowel marks of Hebrew and Arabic
Procedure.b nfJoined(c.i)
  If Neon_IsJoinedUnit(c) : ProcedureReturn #True : EndIf
  ProcedureReturn Bool(c >= $591 And c <= $8FF And nbReady And nbClass(c) = #nbNSM)
EndProcedure

; ----------------------------------------------------------------------------
; WORDS
; ----------------------------------------------------------------------------
; 0 = space, 1 = part of a word, 2 = a sign
Procedure.i nfCharKind(c.i)
  If c <= 32 Or c = 160 : ProcedureReturn 0 : EndIf
  If (c >= '0' And c <= '9') Or (c >= 'a' And c <= 'z') Or (c >= 'A' And c <= 'Z') Or c = '_' : ProcedureReturn 1 : EndIf
  If c < 192 And c <> 170 And c <> 181 And c <> 186 : ProcedureReturn 2 : EndIf
  If c = 215 Or c = 247 Or (c >= $2000 And c <= $206F) Or (c >= $3000 And c <= $303F) : ProcedureReturn 2 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i nfWordBefore(Text.s, Pos.i)
  Protected kind.i
  While Pos > 0 And nfCharKind(Asc(Mid(Text, Pos, 1))) = 0 : Pos - 1 : Wend
  If Pos > 0 : kind = nfCharKind(Asc(Mid(Text, Pos, 1))) : EndIf
  While Pos > 0 And nfCharKind(Asc(Mid(Text, Pos, 1))) = kind : Pos - 1 : Wend
  ProcedureReturn Pos
EndProcedure

Procedure.i nfWordAfter(Text.s, Pos.i)
  Protected n.i = Len(Text), kind.i
  If Pos < n : kind = nfCharKind(Asc(Mid(Text, Pos + 1, 1))) : EndIf
  While kind And Pos < n And nfCharKind(Asc(Mid(Text, Pos + 1, 1))) = kind : Pos + 1 : Wend
  While Pos < n And nfCharKind(Asc(Mid(Text, Pos + 1, 1))) = 0 : Pos + 1 : Wend
  ProcedureReturn Pos
EndProcedure

; The word, the run of signs or the space around Pos.
Procedure nfWordAt(Text.s, Pos.i, *From.Integer, *To.Integer)
  Protected n.i = Len(Text), a.i = Pos, b.i = Pos, kind.i
  If n = 0 : *From\i = 0 : *To\i = 0 : ProcedureReturn : EndIf
  If Pos >= n Or (Pos > 0 And nfCharKind(Asc(Mid(Text, Pos + 1, 1))) = 0) : a = Pos - 1 : b = Pos - 1 : EndIf
  If a < 0 : a = 0 : b = 0 : EndIf
  kind = nfCharKind(Asc(Mid(Text, a + 1, 1)))
  While a > 0 And nfCharKind(Asc(Mid(Text, a, 1))) = kind : a - 1 : Wend
  While b < n And nfCharKind(Asc(Mid(Text, b + 1, 1))) = kind : b + 1 : Wend
  *From\i = a : *To\i = b
EndProcedure

; One more click on this place, or the first.
Procedure.i nfClicks(ID.i)
  Protected now.q = ElapsedMilliseconds()
  If ID = nfClickID And now - nfClickMs < 450 And Abs(Neon_MX - nfClickX) < Neon_S(5.0) And Abs(Neon_MY - nfClickY) < Neon_S(5.0)
    nfClickN + 1
  Else
    nfClickN = 1
  EndIf
  nfClickID = ID : nfClickMs = now : nfClickX = Neon_MX : nfClickY = Neon_MY
  ProcedureReturn nfClickN
EndProcedure

; ----------------------------------------------------------------------------
; STATE
; ----------------------------------------------------------------------------
Procedure.i nfEditFor(ID.i, *Text.String, *CaretPos.Integer)
  Protected key.s = Str(ID), n.i = Len(*Text\s), want.i
  Protected *S.nfEditState
  If FindMapElement(nfEdits(), key)
    *S = @nfEdits()
    If *S\Text <> *Text\s
      ; The program changed the text: its history does not lead there.
      *S\Text = *Text\s
      ClearList(*S\Undo()) : ClearList(*S\Redo()) : *S\UndoChars = 0
      *S\Kind = 0 : *S\Caret = n : *S\Anchor = n : *S\GoalX = -1.0 : *S\AtLineEnd = #False
    EndIf
  Else
    AddMapElement(nfEdits(), key)
    *S = @nfEdits()
    *S\Text = *Text\s : *S\Caret = n : *S\Anchor = n : *S\GoalX = -1.0
  EndIf
  If *CaretPos And *CaretPos\i <> *S\Caret
    want = *CaretPos\i
    If want > n : want = n : EndIf
    If want < 0 : want = 0 : EndIf
    *S\Caret = want : *S\Anchor = want : *S\Kind = 0 : *S\GoalX = -1.0 : *S\AtLineEnd = #False
  EndIf
  ProcedureReturn *S
EndProcedure

Procedure nfEditRange(*S.nfEditState, *Lo.Integer, *Hi.Integer)
  If *S\Anchor < *S\Caret
    *Lo\i = *S\Anchor : *Hi\i = *S\Caret
  Else
    *Lo\i = *S\Caret : *Hi\i = *S\Anchor
  EndIf
EndProcedure

Procedure nfEditMove(*S.nfEditState, Pos.i, KeepAnchor.b)
  *S\Moved = #True                 ; also when it is there already: a key brings the caret back into view
  *S\Caret = Pos
  If Not KeepAnchor : *S\Anchor = Pos : EndIf
  *S\Kind = 0 : *S\GoalX = -1.0 : *S\AtLineEnd = #False
  nfEdShown = #True
EndProcedure

; ----------------------------------------------------------------------------
; EDITS, UNDO AND REDO
; ----------------------------------------------------------------------------
; Keep the text as it is now, before a change. A run of the same kind (typing, Backspace, Delete) is one step.
Procedure nfEditRemember(*S.nfEditState, Kind.i, Fresh.b)
  If Not Fresh And Kind <> 0 And Kind = *S\Kind And ListSize(*S\Undo()) > 0 : ProcedureReturn : EndIf
  LastElement(*S\Undo())
  AddElement(*S\Undo())
  *S\Undo()\Text = *S\Text : *S\Undo()\Caret = *S\Caret : *S\Undo()\Anchor = *S\Anchor
  *S\UndoChars + Len(*S\Text)
  While ListSize(*S\Undo()) > 1 And (ListSize(*S\Undo()) > #nfEditUndoSteps Or *S\UndoChars > #nfEditUndoChars)
    FirstElement(*S\Undo())
    *S\UndoChars - Len(*S\Undo()\Text)
    DeleteElement(*S\Undo())
  Wend
  *S\Kind = Kind
EndProcedure

; The selection becomes New.
Procedure nfEditPut(*S.nfEditState, *Text.String, New.s)
  Protected lo.i, hi.i
  nfEditRange(*S, @lo, @hi)
  *Text\s = Left(*Text\s, lo) + New + Mid(*Text\s, hi + 1)
  *S\Text = *Text\s
  *S\Caret = lo + Len(New) : *S\Anchor = *S\Caret
  *S\GoalX = -1.0 : *S\AtLineEnd = #False : *S\Moved = #True
  ClearList(*S\Redo())
  nfEdShown = #True
EndProcedure

Procedure nfEditReplace(*S.nfEditState, *Text.String, New.s, Kind.i, Secret.b)
  If Not Secret : nfEditRemember(*S, Kind, Bool(*S\Caret <> *S\Anchor)) : EndIf
  nfEditPut(*S, *Text, New)
EndProcedure

; One step back or forward through the history.
Procedure.b nfEditStep(*S.nfEditState, *Text.String, Back.b)
  If Back
    If LastElement(*S\Undo()) = 0 : ProcedureReturn #False : EndIf
    LastElement(*S\Redo()) : AddElement(*S\Redo())
    *S\Redo()\Text = *S\Text : *S\Redo()\Caret = *S\Caret : *S\Redo()\Anchor = *S\Anchor
    *Text\s = *S\Undo()\Text : *S\Caret = *S\Undo()\Caret : *S\Anchor = *S\Undo()\Anchor
    *S\UndoChars - Len(*Text\s)
    DeleteElement(*S\Undo())
  Else
    If LastElement(*S\Redo()) = 0 : ProcedureReturn #False : EndIf
    LastElement(*S\Undo()) : AddElement(*S\Undo())
    *S\Undo()\Text = *S\Text : *S\Undo()\Caret = *S\Caret : *S\Undo()\Anchor = *S\Anchor
    *S\UndoChars + Len(*S\Text)
    *Text\s = *S\Redo()\Text : *S\Caret = *S\Redo()\Caret : *S\Anchor = *S\Redo()\Anchor
    DeleteElement(*S\Redo())
  EndIf
  *S\Text = *Text\s
  *S\Kind = 0 : *S\GoalX = -1.0 : *S\AtLineEnd = #False : *S\Moved = #True
  nfEdShown = #True
  ProcedureReturn #True
EndProcedure

; The caret's place one character back / on: never between the units of one character.
Procedure.i nfEditBefore(Text.s, Pos.i)
  If Pos <= 0 : ProcedureReturn 0 : EndIf
  Pos - 1
  While Pos > 0 And nfJoined(Asc(Mid(Text, Pos + 1, 1))) : Pos - 1 : Wend
  ProcedureReturn Pos
EndProcedure

Procedure.i nfEditAfter(Text.s, Pos.i)
  Protected n.i = Len(Text)
  If Pos >= n : ProcedureReturn n : EndIf
  Pos + 1
  While Pos < n And nfJoined(Asc(Mid(Text, Pos + 1, 1))) : Pos + 1 : Wend
  ProcedureReturn Pos
EndProcedure

; The keys every input understands. Home, End, Return and Escape are the caller's. #True when the text changed.
Procedure.b nfEditKeys(*S.nfEditState, *Text.String, Multi.b, Secret.b)
  Protected lo.i, hi.i, clip.s, changed.b = #False, shift.b = #False, ctrl.b = nfCtrlKey(), place.i
  If Neon_KeyCode : shift = nfShift() : EndIf
  nfEditRange(*S, @lo, @hi)
  ; the canvas may have turned the arrows round already
  If nfBaseOf(*Text\s) <> Bool(Neon_MirrorX And Not nbKeepOn) : nbTurnKey() : EndIf

  If ctrl And Neon_KeyCode
    Select Neon_KeyCode
      Case #PB_Shortcut_A
        *S\Anchor = 0 : *S\Caret = Len(*Text\s) : *S\Kind = 0 : *S\GoalX = -1.0 : *S\AtLineEnd = #False
        nfEdShown = #True : Neon_KeyCode = 0
      Case #PB_Shortcut_C
        If Not Secret And *Text\s <> ""
          If hi > lo : nbClipPut(Mid(*Text\s, lo + 1, hi - lo)) : Else : nbClipPut(*Text\s) : EndIf
        EndIf
        Neon_KeyCode = 0
      Case #PB_Shortcut_X
        If Not Secret And hi > lo
          If nbClipPut(Mid(*Text\s, lo + 1, hi - lo)) : nfEditReplace(*S, *Text, "", 0, Secret) : changed = #True : EndIf      ; cut only what is safe in the clipboard
        EndIf
        Neon_KeyCode = 0
      Case #PB_Shortcut_V
        If Multi
          clip = ReplaceString(ReplaceString(nbClipGet(), #CRLF$, #LF$), #CR$, #LF$)
        Else
          clip = Neon_ClipboardLine()
        EndIf
        If clip <> "" : nfEditReplace(*S, *Text, clip, 0, Secret) : changed = #True : EndIf
        Neon_KeyCode = 0
      Case #PB_Shortcut_Z
        changed = nfEditStep(*S, *Text, Bool(Not shift)) : Neon_KeyCode = 0
      Case #PB_Shortcut_Y
        changed = nfEditStep(*S, *Text, #False) : Neon_KeyCode = 0
    EndSelect
    Neon_KeyChar = 0
  EndIf

  Select Neon_KeyCode
    Case #PB_Shortcut_Back
      If hi > lo
        nfEditReplace(*S, *Text, "", 0, Secret) : changed = #True
      ElseIf *S\Caret > 0
        If Not Secret : nfEditRemember(*S, 2, ctrl) : EndIf
        If Not ctrl : place = nfEditBefore(*Text\s, *S\Caret) : ElseIf Secret : place = 0 : Else : place = nfWordBefore(*Text\s, *S\Caret) : EndIf
        *S\Anchor = place
        nfEditPut(*S, *Text, "") : changed = #True
      EndIf
      Neon_KeyCode = 0
    Case #PB_Shortcut_Delete
      If hi > lo
        nfEditReplace(*S, *Text, "", 0, Secret) : changed = #True
      ElseIf *S\Caret < Len(*Text\s)
        If Not Secret : nfEditRemember(*S, 3, ctrl) : EndIf
        If Not ctrl : place = nfEditAfter(*Text\s, *S\Caret) : ElseIf Secret : place = Len(*Text\s) : Else : place = nfWordAfter(*Text\s, *S\Caret) : EndIf
        *S\Anchor = place
        nfEditPut(*S, *Text, "") : changed = #True
      EndIf
      Neon_KeyCode = 0
    Case #PB_Shortcut_Left
      If hi > lo And Not shift And Not ctrl
        place = lo
      ElseIf Not ctrl : place = nfEditBefore(*Text\s, *S\Caret)
      ElseIf Secret : place = 0
      Else : place = nfWordBefore(*Text\s, *S\Caret) : EndIf
      nfEditMove(*S, place, shift)
      Neon_KeyCode = 0
    Case #PB_Shortcut_Right
      If hi > lo And Not shift And Not ctrl
        place = hi
      ElseIf Not ctrl : place = nfEditAfter(*Text\s, *S\Caret)
      ElseIf Secret : place = Len(*Text\s)
      Else : place = nfWordAfter(*Text\s, *S\Caret) : EndIf
      nfEditMove(*S, place, shift)
      Neon_KeyCode = 0
  EndSelect

  If Neon_KeyChar >= 32 And Neon_KeyChar <> 127
    nfEditReplace(*S, *Text, Chr(Neon_KeyChar), 1, Secret) : changed = #True
    Neon_KeyChar = 0 : Neon_CaretPhase = 0.0
  EndIf
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; FOCUS AND POINTER
; ----------------------------------------------------------------------------
; An input whose own suggestions are open still gets the pointer; every other thing that blocks it still does.
Procedure.b nfEditBlocked(ID.i)
  Protected blocked.b, sWas.b = nfSearchPop\BlockLast, cWas.b = nfCombo\BlockLast
  If nfSearchPop\ID = ID : nfSearchPop\BlockLast = #False : EndIf
  If nfCombo\ID = ID : nfCombo\BlockLast = #False : EndIf
  blocked = NeonF_OverlayBlocksMouse()
  nfSearchPop\BlockLast = sWas : nfCombo\BlockLast = cWas
  ProcedureReturn blocked
EndProcedure

; Who has the keyboard after this frame's click or Tab; nfEdPlace: the caret goes to the pointer.
Procedure.b nfEditFocus(ID.i, *S.nfEditState, *Text.String, Over.b, Inside.b, Zone.i, Enabled.b, Secret.b = #False)
  Protected focused.b = Bool(Enabled And Neon_FocusID = ID)
  nfEdPlace = #False : nfEdExtend = #False : nfEdClicks = 0
  If nfEditCmd And nfEditCmdID = ID And Enabled                 ; picked in its menu: the same as the keys
    Neon_FocusID = ID : focused = #True
    Neon_KeyCode = nfEditCmd : Neon_KeyChar = 0 : Neon_KeyCtrl = #True
    nfEditCmd = 0 : nfEditCmdID = 0
  EndIf

  If Enabled And nfNavWant And Neon_NavID = Zone
    Neon_FocusID = ID : focused = #True
  EndIf
  If Enabled And Neon_MouseClicked
    If Over
      Neon_FocusID = ID : focused = #True : nfEdShown = #True
      If Neon_NavOn
        nfEditMove(*S, Len(*Text\s), #False)      ; pressed by a pad or a key: there is no pointer to go to
      Else
        nfEdPlace = #True : nfEdExtend = nfShift() : nfEditDragID = ID : nfEditDragT = 0.0
        nfEdClicks = nfClicks(ID) : If nfEdExtend : nfEdClicks = 1 : nfClickN = 1 : EndIf
      EndIf
    ElseIf focused And Not Inside And Not NeonF_OverlayBlocksMouse()
      Neon_FocusID = 0 : focused = #False
    EndIf
  ElseIf nfEditDragID = ID
    If Neon_MouseDown And focused
      nfEdPlace = #True : nfEdExtend = #True
    Else
      nfEditDragID = 0
    EndIf
  EndIf

  If Enabled And NeonF_RightClicked And Over
    NeonF_RightClicked = #False
    Neon_FocusID = ID : focused = #True : nfEdShown = #True
    If *S\Anchor = *S\Caret : nfEdPlace = #True : EndIf          ; keep what is selected, else go to the pointer
    nfEditMenuOpen(ID, Bool(*Text\s <> ""), Bool(*S\Anchor <> *S\Caret), Secret, #False)
  EndIf

  If Neon_TextAllID = ID                          ; the chrome's way to ask for the whole text
    Neon_TextAllID = 0 : *S\Anchor = 0 : *S\Caret = Len(*Text\s)
  EndIf
  If focused And Zone <> 0 And ((Zone >> 42) & $3FFFFF) = 46 : nfImeWanted = #True : EndIf
  If focused And Secret : nfImeOff = #True : EndIf
  If focused And Neon_CaretFocusID <> ID : Neon_CaretFocusID = ID : nfEdShown = #True : EndIf
  If Not focused And Neon_CaretFocusID = ID : Neon_CaretFocusID = 0 : EndIf
  If Not focused : *S\Kind = 0 : EndIf
  ProcedureReturn focused
EndProcedure

; The caret's place nearest to Px, measured from the start of Text.
Procedure.i nfEditHit(*f.GLFont, Text.s, Px.f)
  Protected n.i = Len(Text), lo.i = 0, hi.i = n, half.i, after.i, shown.s = Text, *L.nbLine = nfRowFor(Text), x1.f, x2.f, i.i
  If n = 0 : ProcedureReturn 0 : EndIf
  If *L : shown = *L\Shown : n = *L\ShownCount : hi = n : EndIf
  If Not *f Or n = 0 : ProcedureReturn Len(Text) : EndIf
  If Px <= 0.0 : If *L : ProcedureReturn *L\Base * *L\Count : EndIf : ProcedureReturn 0 : EndIf
  While lo < hi
    half = (lo + hi + 1) / 2
    If GetGLTextWidth(*f, Left(shown, half)) <= Px : lo = half : Else : hi = half - 1 : EndIf
  Wend
  If *L
    If lo >= n : If *L\Base : ProcedureReturn 0 : EndIf : ProcedureReturn *L\Count : EndIf
    x1 = GetGLTextWidth(*f, Left(shown, lo)) : x2 = GetGLTextWidth(*f, Left(shown, lo + 1))
    i = *L\FromShown(lo)
    If i + 1 < *L\Count And *L\Half(i + 1)                  ; two letters in one sign: right half, left half
      If Px > x1 + (x2 - x1) * 0.75 : ProcedureReturn i : ElseIf Px > x1 + (x2 - x1) * 0.25 : ProcedureReturn i + 1 : EndIf
      i + 1
    ElseIf Bool(Px > (x1 + x2) * 0.5) = Bool(*L\Level(i) & 1)
      ProcedureReturn i
    EndIf
    i + 1 : While i < *L\Count And nfJoined(Asc(Mid(Text, i + 1, 1))) : i + 1 : Wend
    ProcedureReturn i
  EndIf
  While lo > 0 And lo < n And nfJoined(Asc(Mid(Text, lo + 1, 1))) : lo - 1 : Wend
  If lo < n
    after = nfEditAfter(Text, lo)
    If Px > (GetGLTextWidth(*f, Left(Text, lo)) + GetGLTextWidth(*f, Left(Text, after))) * 0.5 : lo = after : EndIf
  EndIf
  ProcedureReturn lo
EndProcedure

; Text an input method has finished goes in as one step. #True when there was some.
Procedure.b nfImeTake(*S.nfEditState, *Text.String, Multi.b)
  Protected t.s = nfTextIn
  If t = "" : ProcedureReturn #False : EndIf
  nfTextIn = "" : t = ReplaceString(t, #CR$, "")
  If Not Multi : t = ReplaceString(t, #LF$, " ") : EndIf
  nfEditReplace(*S, *Text, t, 0, #False)
  ProcedureReturn #True
EndProcedure

; A drag held outside its box moves on at this pace, whatever the frame rate.
Procedure.b nfEditDragDue()
  Neon_AnimationActive = #True
  nfEditDragT + nfClamp(Neon_DeltaTime, 0.0, 0.05)
  If nfEditDragT < 0.04 : ProcedureReturn #False : EndIf
  nfEditDragT = 0.0
  ProcedureReturn #True
EndProcedure

; ----------------------------------------------------------------------------
; ONE LINE OF TEXT
; ----------------------------------------------------------------------------
Procedure.s nfEditMasked(Text.s, Mask.s)
  If Mask = "" Or Text = "" : ProcedureReturn Text : EndIf
  ProcedureReturn LSet("", Len(Text), Mask)
EndProcedure

; Runs one single-line input for this frame: the text starts at TextX and Room is the width it shows in.
; #True when Return submitted it.
Procedure.b nfEditLine(ID.i, *S.nfEditState, *Text.String, *CaretPos.Integer, *f.GLFont, TextX.f, Room.f, Mask.s,
                       Over.b, Inside.b, Zone.i, Enabled.b, Ime.b = #True)
  Protected submitted.b = #False, px.f, pos.i, lo.i, hi.i
  nfEdChanged = #False : nfEdShown = #False : nfEdEscaped = #False
  Protected anchor.i
  If nfAskedText(Zone) And Enabled                            ; a screen reader's user has dictated it, or another program set it
    *S\Anchor = 0 : *S\Caret = Len(*Text\s)
    nfEditReplace(*S, *Text, ReplaceString(ReplaceString(nfAskText, #CR$, ""), #LF$, " "), 0, Bool(Mask <> "")) : nfEdChanged = #True
  EndIf
  If Enabled And nfAskedCaret(Zone, Len(*Text\s), @pos, @anchor) : *S\Anchor = anchor : nfEditMove(*S, pos, #True) : EndIf
  If Enabled And Neon_FocusID = ID And Mask = "" And Ime      ; finished as the pointer went elsewhere: it still belongs here
    If nfImeTake(*S, *Text, #False) : nfEdChanged = #True : EndIf
  EndIf
  nfEdFocused = nfEditFocus(ID, *S, *Text, Over, Inside, Zone, Enabled, Bool(Mask <> ""))

  nfEdText = nfEditMasked(*Text\s, Mask) : nfEdOff = nfRowOff(*f, nfEdText, Room) : nfEdRoom = Room : nfEdComp = -1
  If nfEdPlace And *f
    px = Neon_MX - TextX
    pos = nfEditHit(*f, nfEdText, nfClamp(px, 0.0, Room) + *S\ScrollX - nfEdOff)
    If nfEdExtend And (px < 0.0 Or px > Room)
      If nfEditDragDue()
        If Bool(px < 0.0) <> nfBaseOf(nfEdText) : pos = nfEditBefore(*Text\s, pos) : Else : pos = nfEditAfter(*Text\s, pos) : EndIf
      EndIf
    EndIf
    nfEditMove(*S, pos, nfEdExtend)
    If nfEdClicks >= 3 Or (nfEdClicks = 2 And Mask <> "")
      *S\Anchor = 0 : *S\Caret = Len(*Text\s) : nfEditDragID = 0 : If nfEdClicks >= 3 : nfClickN = 0 : EndIf
    ElseIf nfEdClicks = 2
      nfWordAt(*Text\s, pos, @lo, @hi) : *S\Anchor = lo : *S\Caret = hi : nfEditDragID = 0
    EndIf
  EndIf

  If nfEdFocused
    Neon_CaretPhase + Neon_DeltaTime * 3.4
    If nfEditKeys(*S, *Text, #False, Bool(Mask <> "")) : nfEdChanged = #True : EndIf
    If Not Ime : nfImeOff = #True : EndIf
    If Mask = "" And Ime
      nfImeWanted = #True
      If nfCompText <> "" And *S\Caret <> *S\Anchor : nfEditReplace(*S, *Text, "", 0, #False) : nfEdChanged = #True : EndIf      ; it takes the place of what is selected
      If nfImeTake(*S, *Text, #False) : nfEdChanged = #True : EndIf
    EndIf
    Select Neon_KeyCode
      Case #PB_Shortcut_Home   : nfEditMove(*S, 0, nfShift()) : Neon_KeyCode = 0
      Case #PB_Shortcut_End    : nfEditMove(*S, Len(*Text\s), nfShift()) : Neon_KeyCode = 0
      Case #PB_Shortcut_Return : submitted = #True : Neon_KeyCode = 0
      Case #PB_Shortcut_Escape : Neon_FocusID = 0 : nfEdFocused = #False : nfEdEscaped = #True : Neon_KeyCode = 0
    EndSelect
  EndIf
  If nfEdShown : Neon_CaretMs = ElapsedMilliseconds() : EndIf
  If nfEdFocused : Neon_CaretDrawn = #True : EndIf
  If *CaretPos : *CaretPos\i = *S\Caret : EndIf
  *S\Moved = #False

  nfEdText = nfEditMasked(*Text\s, Mask)
  nfEditRange(*S, @lo, @hi) : pos = *S\Caret
  If nfEdFocused And nfCompText <> "" And Mask = "" And Ime                      ; what is being put together, at the caret
    nfEdText = Left(nfEdText, pos) + nfCompText + Mid(nfEdText, pos + 1)
    nfEdComp = pos : pos + nfCompCaret : lo = pos : hi = pos
  EndIf
  nfEdLo = lo : nfEdHi = hi : nfEdCaretX = 0.0 : nfEdTextW = 0.0
  If *f : nfEdTextW = nfRowWidth(*f, nfEdText) : nfEdCaretX = nfRowX(*f, nfEdText, pos) : EndIf
  nfEdOff = nfRowOff(*f, nfEdText, Room)
  If nfEdTextW <= Room
    *S\ScrollX = 0.0
  ElseIf Not nfEdFocused
    *S\ScrollX = (nfEdTextW - Room) * nfBaseOf(nfEdText)                         ; its beginning shows
  Else
    If nfEdCaretX - *S\ScrollX > Room : *S\ScrollX = nfEdCaretX - Room : EndIf
    If nfEdCaretX - *S\ScrollX < 0.0 : *S\ScrollX = nfEdCaretX : EndIf
    *S\ScrollX = nfClamp(*S\ScrollX, 0.0, nfEdTextW - Room)
  EndIf
  ProcedureReturn submitted
EndProcedure

; Draws what nfEditLine just ran: selection, text or placeholder, caret. The caller has set the clip.
Procedure nfEditLineDraw(*S.nfEditState, *f.GLFont, TextX.f, TextY.f, LineH.f, Alpha.f, Placeholder.s, PlaceAlpha.f)
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected x0.f = TextX - *S\ScrollX + nfEdOff
  *S\DrawFont = *f : *S\DrawX = nbX(x0, 0.0) : *S\DrawY = TextY : *S\DrawH = LineH : *S\DrawLeft = nbX(TextX, 0.0) : *S\DrawRoom = nfEdRoom : *S\DrawLines = 0
  If nfEdFocused : nfRowSel(*f, nfEdText, nfEdLo, nfEdHi, x0, TextY, LineH, 0.30) : EndIf
  If nfEdText = "" And Placeholder <> ""
    nfRowDraw(*f, Placeholder, TextX + nfRowOff(*f, Placeholder, nfEdRoom), TextY, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, PlaceAlpha)
    If Neon_MirrorX : x0 = TextX + nfEdRoom : EndIf
  Else
    nfRowDraw(*f, nfEdText, x0, TextY, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, Alpha)
  EndIf
  If nfEdComp >= 0 : nfRowMark(*f, nfEdText, nfEdComp, nfEdComp + Len(nfCompText), x0, TextY + LineH - Neon_S(1.0)) : EndIf
  If nfEdFocused : nfImeAt(x0 + nfEdCaretX, TextY, LineH) : EndIf
  If nfEdFocused And Neon_CaretOn()
    NeonF_RoundRect(x0 + nfEdCaretX, TextY, Neon_S(1.8), LineH, Neon_S(0.9), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  EndIf
EndProcedure

; ----------------------------------------------------------------------------
; THE LINES OF A TEXT AREA
; ----------------------------------------------------------------------------
Procedure nfAreaAdd(*S.nfEditState, Start.i, Length.i, Soft.b)
  If *S\LineCount > ArraySize(*S\LineStart())
    Protected size.i = *S\LineCount * 2 + 15
    ReDim *S\LineStart(size) : ReDim *S\LineLen(size) : ReDim *S\LineSoft(size)
  EndIf
  *S\LineStart(*S\LineCount) = Start : *S\LineLen(*S\LineCount) = Length : *S\LineSoft(*S\LineCount) = Soft
  *S\LineCount + 1
EndProcedure

; How many of the Count characters at *At fit in Room.
Procedure.i nfAreaFit(*f.GLFont, *At, Count.i, Room.f)
  Protected lo.i = 0, hi.i = 32, half.i
  If hi > Count : hi = Count : EndIf
  While Neon_TextWidth(*f, nahPiece(*At, hi)) <= Room
    lo = hi
    If hi = Count : ProcedureReturn Count : EndIf
    hi * 2 : If hi > Count : hi = Count : EndIf
  Wend
  While lo < hi - 1
    half = (lo + hi) / 2
    If Neon_TextWidth(*f, nahPiece(*At, half)) <= Room : lo = half : Else : hi = half : EndIf
  Wend
  ProcedureReturn lo
EndProcedure

; Finds the lines again when the text, the width or the font is another one than last time.
Procedure nfAreaWrap(*S.nfEditState, *Text.String, *f.GLFont, Room.f, Wrap.b)
  Protected lineH.f = 0.0 : If *f : lineH = *f\LineHeight : EndIf
  If *S\LineCount > 0 And *S\WrapRoom = Room And *S\WrapFont = *f And *S\WrapLineH = lineH And *S\WrapOn = Wrap
    If *S\WrapText = *Text\s : ProcedureReturn : EndIf
  EndIf
  *S\WrapText = *Text\s : *S\WrapRoom = Room : *S\WrapFont = *f : *S\WrapLineH = lineH : *S\WrapOn = Wrap
  *S\LineCount = 0

  Protected n.i = Len(*S\WrapText), *base = @*S\WrapText, unit.i = SizeOf(Character)
  Protected at.i = 0, rowEnd.i, cut.i, k.i, c.i
  If n = 0 : nfAreaAdd(*S, 0, 0, #False) : ProcedureReturn : EndIf
  Repeat
    rowEnd = at
    While rowEnd < n And PeekC(*base + rowEnd * unit) <> 10 : rowEnd + 1 : Wend
    If Not Wrap Or Not *f Or at = rowEnd
      nfAreaAdd(*S, at, rowEnd - at, #False)
    Else
      While at < rowEnd
        cut = nfAreaFit(*f, *base + at * unit, rowEnd - at, Room)
        If cut >= rowEnd - at
          nfAreaAdd(*S, at, rowEnd - at, #False)
          Break
        EndIf
        ; back to the last space; a word longer than the box is cut where the box ends
        k = cut
        While k >= 0 And PeekC(*base + (at + k) * unit) <> 32 : k - 1 : Wend
        If k >= 0
          cut = k + 1
        Else
          If cut < 1 : cut = 1 : EndIf
          While cut > 1 And nfJoined(PeekC(*base + (at + cut) * unit)) : cut - 1 : Wend
        EndIf
        nfAreaAdd(*S, at, cut, Bool(at + cut < rowEnd))
        at + cut
      Wend
    EndIf
    at = rowEnd + 1
  Until rowEnd >= n
EndProcedure

Procedure.s nfAreaText(*S.nfEditState, Line.i)
  If *S\LineLen(Line) <= 0 : ProcedureReturn "" : EndIf
  ProcedureReturn nahPiece(@*S\WrapText + *S\LineStart(Line) * SizeOf(Character), *S\LineLen(Line))
EndProcedure

; The line the caret stands in.
Procedure.i nfAreaLine(*S.nfEditState)
  Protected lo.i = 0, hi.i = *S\LineCount - 1, half.i
  While lo < hi
    half = (lo + hi + 1) / 2
    If *S\LineStart(half) <= *S\Caret : lo = half : Else : hi = half - 1 : EndIf
  Wend
  If *S\AtLineEnd And lo > 0 And *S\LineStart(lo) = *S\Caret And *S\LineSoft(lo - 1) : lo - 1 : EndIf
  ProcedureReturn lo
EndProcedure

; The caret's place in Line nearest to Px. nfAreaAtEnd: it is the end of a line cut inside a word, which is
; also the start of the next one.
; Where a line stands: one broken at a space does not leave a gap for it at the right end
Procedure.f nfAreaOff(*S.nfEditState, *f.GLFont, Line.i)
  Protected row.s = nfAreaText(*S, Line)
  If *S\LineSoft(Line) And nfBaseOf(row) = 0 : row = RTrim(row) : EndIf
  ProcedureReturn nfRowOff(*f, row, *S\WrapRoom)
EndProcedure

Procedure.i nfAreaHit(*S.nfEditState, *f.GLFont, Line.i, Px.f)
  Protected row.s = nfAreaText(*S, Line), pos.i = nfEditHit(*f, row, Px - nfAreaOff(*S, *f, Line))
  nfAreaAtEnd = #False
  If *S\LineSoft(Line) And pos >= *S\LineLen(Line)
    If Right(row, 1) = " " : pos = *S\LineLen(Line) - 1 : Else : nfAreaAtEnd = #True : EndIf
  EndIf
  ProcedureReturn *S\LineStart(Line) + pos
EndProcedure

; ----------------------------------------------------------------------------
; LINES FOR A SCREEN READER
; ----------------------------------------------------------------------------
; The line a place is in, as the text area shows it; #False when it has none.
Procedure.b nfLineOf(Edit.i, Text.s, Pos.i, *A.Integer, *B.Integer)
  Protected *S.nfEditState, lo.i, hi.i, half.i
  If Edit = 0 Or Not FindMapElement(nfEdits(), Str(Edit)) : ProcedureReturn #False : EndIf
  *S = @nfEdits()
  If *S\LineCount <= 0 Or *S\WrapText <> Text : ProcedureReturn #False : EndIf
  hi = *S\LineCount - 1
  While lo < hi : half = (lo + hi + 1) / 2 : If *S\LineStart(half) <= Pos : lo = half : Else : hi = half - 1 : EndIf : Wend
  *A\i = *S\LineStart(lo) : *B\i = Len(Text) : If lo < *S\LineCount - 1 : *B\i = *S\LineStart(lo + 1) : EndIf
  ProcedureReturn #True
EndProcedure

; The place of the characters A to B - 1 in one line, on the canvas as it lies in the window. #False: none of them show.
Procedure.b nfLineSpot(Edit.i, Text.s, Line.i, A.i, B.i, *X.Float, *Y.Float, *W.Float, *H.Float)
  Protected *S.nfEditState, row.s = Text, start.i = 0, x1.f, x2.f, off.f = 0.0
  If Edit = 0 Or Not FindMapElement(nfEdits(), Str(Edit)) : ProcedureReturn #False : EndIf
  *S = @nfEdits()
  If Not *S\DrawFont : ProcedureReturn #False : EndIf
  If *S\DrawLines > 0
    If *S\WrapText <> Text Or Line < *S\Top Or Line >= *S\Top + *S\DrawLines Or Line >= *S\LineCount : ProcedureReturn #False : EndIf
    row = nfAreaText(*S, Line) : start = *S\LineStart(Line) : off = nfAreaOff(*S, *S\DrawFont, Line)
    *Y\f = *S\DrawY + (Line - *S\Top) * *S\DrawH
  Else
    If Line > 0 : ProcedureReturn #False : EndIf
    *Y\f = *S\DrawY
  EndIf
  A = nfClamp(A - start, 0, Len(row)) : B = nfClamp(B - start, 0, Len(row))
  x1 = nfRowX(*S\DrawFont, row, A) : x2 = nfRowX(*S\DrawFont, row, B) : If x1 > x2 : Swap x1, x2 : EndIf
  x1 = nfClamp(*S\DrawX + off + x1, *S\DrawLeft, *S\DrawLeft + *S\DrawRoom) : x2 = nfClamp(*S\DrawX + off + x2, *S\DrawLeft, *S\DrawLeft + *S\DrawRoom)
  *X\f = x1 : *W\f = x2 - x1 : *H\f = *S\DrawH
  ProcedureReturn #True
EndProcedure

; The place in the text nearest to a point of the canvas as it lies in the window; -1 = not known
Procedure.i nfTextHit(Edit.i, Text.s, X.f, Y.f)
  Protected *S.nfEditState, line.i, atEnd.b = nfAreaAtEnd, pos.i
  If Edit = 0 Or Not FindMapElement(nfEdits(), Str(Edit)) : ProcedureReturn -1 : EndIf
  *S = @nfEdits()
  If Not *S\DrawFont Or (*S\DrawLines > 0 And *S\WrapText <> Text) : ProcedureReturn -1 : EndIf
  If *S\DrawLines = 0 : ProcedureReturn nfEditHit(*S\DrawFont, Text, X - *S\DrawX) : EndIf
  line = nfClamp(*S\Top + Round((Y - *S\DrawY) / *S\DrawH, #PB_Round_Down), 0, *S\LineCount - 1)
  pos = nfAreaHit(*S, *S\DrawFont, line, X - *S\DrawX) : nfAreaAtEnd = atEnd
  ProcedureReturn pos
EndProcedure

Procedure.f nfAreaCaretX(*S.nfEditState, *f.GLFont, Line.i)
  If Not *f : ProcedureReturn 0.0 : EndIf
  Protected row.s = nfAreaText(*S, Line)
  ProcedureReturn nfRowX(*f, row, *S\Caret - *S\LineStart(Line)) + nfAreaOff(*S, *f, Line)
EndProcedure

; ----------------------------------------------------------------------------
; THE SUGGESTIONS BELOW A SEARCH BAR OR A COMBO BOX
; ----------------------------------------------------------------------------
Procedure nfSuggestShow(*P.nfSuggestState, Row.i, MaxRows.i)
  If Row < *P\Scroll : *P\Scroll = Row : EndIf
  If Row >= *P\Scroll + MaxRows : *P\Scroll = Row - MaxRows + 1 : EndIf
  If *P\Scroll < 0 : *P\Scroll = 0 : EndIf
EndProcedure

Procedure nfSuggestReset(*P.nfSuggestState)
  *P\Open = #False : *P\Shut = #False : *P\BlockLast = #False : *P\Picked = #False
  *P\Hi = -1 : *P\Scroll = 0 : *P\ID = 0 : *P\Text = 0
  ClearList(*P\Rows())
EndProcedure

; The keys the open list takes before its input sees them. #True: Return took the marked row.
Procedure.b nfSuggestKeys(*P.nfSuggestState, ID.i, MaxRows.i)
  Protected rows.i = ListSize(*P\Rows())
  If Not *P\Open Or *P\ID <> ID Or Neon_FocusID <> ID : ProcedureReturn #False : EndIf
  Select Neon_KeyCode
    Case #PB_Shortcut_Down
      If *P\Hi < rows - 1 : *P\Hi + 1 : nfSuggestShow(*P, *P\Hi, MaxRows) : EndIf
      Neon_KeyCode = 0
    Case #PB_Shortcut_Up
      If *P\Hi > -1 : *P\Hi - 1 : nfSuggestShow(*P, *P\Hi, MaxRows) : EndIf
      Neon_KeyCode = 0
    Case #PB_Shortcut_Escape
      *P\Open = #False : *P\Shut = #True : *P\Hi = -1 : Neon_KeyCode = 0
    Case #PB_Shortcut_Return
      If *P\Hi >= 0 And *P\Text And SelectElement(*P\Rows(), *P\Hi)
        *P\Text\s = *P\Rows()
        *P\Open = #False : *P\Shut = #True : *P\Hi = -1 : Neon_KeyCode = 0
        ProcedureReturn #True
      EndIf
  EndSelect
  ProcedureReturn #False
EndProcedure

; Draws the open list over everything else and takes its clicks.
Procedure nfSuggestFlush(*P.nfSuggestState, Tag.i, MaxRows.i)
  *P\BlockLast = #False
  If *P\Open And Not *P\Seen : nfSuggestReset(*P) : EndIf      ; the input is gone, and its text may be too
  *P\Seen = #False
  If Not *P\Open Or Not *P\Text : ProcedureReturn : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected want.s, i.i, cand.s, total.i = CountString(*P\Options, "|") + 1
  If Not *P\ShowAll : want = LCase(*P\Text\s) : EndIf
  ClearList(*P\Rows())
  For i = 1 To total
    cand = StringField(*P\Options, i, "|")
    If cand <> "" And (want = "" Or FindString(LCase(cand), want) > 0)
      AddElement(*P\Rows()) : *P\Rows() = cand
    EndIf
  Next
  Protected count.i = ListSize(*P\Rows()), vis.i = count
  If *P\Hi >= count : *P\Hi = count - 1 : EndIf
  If count = 0 : ProcedureReturn : EndIf
  If vis > MaxRows : vis = MaxRows : EndIf
  If *P\Scroll > count - vis : *P\Scroll = count - vis : EndIf

  Protected pad.f = Neon_S(6.0), rowH.f = Neon_S(32.0), gap.f = Neon_S(4.0)
  Protected popH.f = vis * rowH + pad * 2.0
  Protected popY.f = *P\Y + *P\H + gap
  If popY + popH > Util_BaseHeight - Neon_S(8.0) And *P\Y - gap - popH >= Neon_S(4.0) : popY = *P\Y - gap - popH : EndIf
  Protected overPop.b = Neon_Hit(*P\X, popY, *P\W, popH)

  If Neon_MouseClicked And Not overPop And Not Neon_Hit(*P\X, *P\Y, *P\W, *P\H)
    *P\Open = #False : *P\Shut = #True : *P\Hi = -1
    If Neon_FocusID = *P\ID : Neon_FocusID = 0 : EndIf
    ProcedureReturn
  EndIf
  *P\BlockLast = #True
  If Neon_Wheel <> 0 And overPop And count > vis
    *P\Scroll - Neon_Wheel : Neon_Wheel = 0
    If *P\Scroll > count - vis : *P\Scroll = count - vis : EndIf
    If *P\Scroll < 0 : *P\Scroll = 0 : EndIf
  EndIf
  Protected moved.b = Bool(Abs(Neon_MX - *P\PtrX) > 0.5 Or Abs(Neon_MY - *P\PtrY) > 0.5)
  *P\PtrX = Neon_MX : *P\PtrY = Neon_MY

  Protected rad.f = Neon_S(*T\RadiusMedium)
  NeonF_Shadow(*P\X, popY, *P\W, popH, rad, 4.0)
  NeonF_RoundRect(*P\X, popY, *P\W, popH, rad, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
  NeonF_RoundBorder(*P\X, popY, *P\W, popH, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.7)

  Protected *f.GLFont = *Neon_FontUI, lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  nfSayBegin(#NEONF_ROLE_LIST, "", *P\X, popY, *P\W, popH, #True)
  Protected rowY.f, rowW.f = *P\W - pad * 2.0, row.i, over.b
  For i = 0 To vis - 1
    row = *P\Scroll + i
    If SelectElement(*P\Rows(), row) = 0 : Break : EndIf
    rowY = popY + pad + i * rowH
    over = Neon_Hit(*P\X + pad, rowY, rowW, rowH)
    nfZone(*P\X + pad, rowY, rowW, rowH, Neon_HotKey(Tag, *P\ID, row))
    If over And moved : *P\Hi = row : EndIf
    nfSay(#NEONF_ROLE_LISTITEM, *P\Rows(), *P\X + pad, rowY, rowW, rowH, Neon_HotKey(Tag, *P\ID, row), nfSayIf(Bool(*P\Hi = row), #NEONF_IS_SELECTED), "", #True)
    nfSayPlace(row + 1, count)
    If *P\Hi = row And Not over : nfAccMarked(*P\Rows()) : EndIf          ; gone to with the arrows, while the keyboard stays in the input
    If *P\Hi = row
      NeonF_RoundRect(*P\X + pad, rowY, rowW, rowH, Neon_S(*T\RadiusSmall), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.10)
    EndIf
    Neon_Text(*f, *P\X + pad + Neon_S(10.0), rowY + (rowH - lh) * 0.5, Neon_FitText(*f, *P\Rows(), rowW - Neon_S(16.0)),
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    If over And Neon_MouseClicked
      *P\Text\s = *P\Rows()
      *P\Picked = #True : *P\Open = #False : *P\Shut = #True : *P\Hi = -1
      Neon_AnimationActive = #True
      ProcedureReturn
    EndIf
  Next
  nfSayEnd()
  If count > vis
    Protected barH.f = popH - rad * 2.0, thumb.f = nfMax(barH * vis / count, Neon_S(14.0))
    NeonF_RoundRect(*P\X + *P\W - Neon_S(5.0), popY + rad + (barH - thumb) * *P\Scroll / (count - vis), Neon_S(3.0), thumb,
                    Neon_S(1.5), *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.8)
  EndIf
EndProcedure
