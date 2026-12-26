; SPDX-License-Identifier: MIT
; GlUIFlutterAccess.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterAccess.pbi - what a screen reader is told, and what it asks for
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; Every widget says what it is while it is drawn. NeonF_OverlayEnd makes a tree
; of that; on Windows the OpenGL gadget's window gives it out through UI
; Automation, which Narrator, NVDA and JAWS read. What they ask for - press,
; toggle, set a value, take the focus - is done by the next frame the way the
; keyboard would do it.
; Texts a program draws with Neon_Text are in the tree by themselves, unless a
; widget covers them. Provides NeonF_Describe, NeonF_NameNext, NeonF_Announce.
; ============================================================================

; What a thing is
#NEONF_ROLE_TEXT     = 0
#NEONF_ROLE_BUTTON   = 1
#NEONF_ROLE_CHECK    = 2
#NEONF_ROLE_RADIO    = 3
#NEONF_ROLE_SLIDER   = 4
#NEONF_ROLE_PROGRESS = 5
#NEONF_ROLE_SPINNER  = 6
#NEONF_ROLE_EDIT     = 7
#NEONF_ROLE_COMBO    = 8
#NEONF_ROLE_TAB      = 9
#NEONF_ROLE_LIST     = 10
#NEONF_ROLE_LISTITEM = 11
#NEONF_ROLE_TABLE    = 12
#NEONF_ROLE_ROW      = 13
#NEONF_ROLE_HEADER   = 14
#NEONF_ROLE_TREE     = 15
#NEONF_ROLE_TREEITEM = 16
#NEONF_ROLE_MENU     = 17
#NEONF_ROLE_MENUITEM = 18
#NEONF_ROLE_DIALOG   = 19
#NEONF_ROLE_LINK     = 20
#NEONF_ROLE_IMAGE    = 21
#NEONF_ROLE_GROUP    = 22
#NEONF_ROLE_DOCUMENT = 23

; How it stands, added up
#NEONF_IS_DISABLED   = 1
#NEONF_IS_CHECKED    = 2
#NEONF_IS_SELECTED   = 4
#NEONF_IS_EXPANDABLE = 8
#NEONF_IS_EXPANDED   = 16
#NEONF_IS_PASSWORD   = 32
#NEONF_IS_READONLY   = 64
#NEONF_IS_MULTILINE  = 128
#nfIsHidden          = 4096        ; scrolled out of sight
#nfIsRanged          = 8192
#nfIsIcon            = 16384       ; called after its icon, for want of a better name

Structure nfAccNode Align #PB_Structure_AlignC
  ID.i                             ; the same as long as the thing is there
  Key.s
  Role.i
  Name.s
  Value.s
  Help.s
  X.f : Y.f : W.f : H.f
  Zone.i
  Parent.i                         ; its place in the tree, -1 = the window
  Flags.i
  Num.f : MinV.f : MaxV.f : StepV.f
  Pos.i : Count.i                  ; the how manieth of how many
  Level.i                          ; how deep in a tree, from 1
  Caret.i : Anchor.i               ; in a text input
  Edit.i                           ; its ID: how it broke its lines, and where they are
EndStructure

Structure nfAccText Align #PB_Structure_AlignC
  Text.s
  X.f : Y.f : W.f : H.f
  Before.i                         ; the widgets that had spoken before it
  Parent.i
EndStructure

#nfAccMax = 1023
Global Dim nfSaid.nfAccNode(#nfAccMax), nfSaidCount.i = 0          ; being said this frame
Global Dim nfAcc.nfAccNode(#nfAccMax * 2 + 1), nfAccCount.i = 0    ; the whole tree of the frame just gone
Global Dim nfAccTexts.nfAccText(#nfAccMax), nfAccTextCount.i = 0
Global Dim nfAccStack.i(15), nfAccDepth.i = 0
Global NewMap nfAccIDs.i(), nfAccNextID.i = 1
Global NewMap nfAccTwins.i()
Global nfAccNextName.s = "", nfAccNextHelp.s = ""
Global nfAccFocusID.i = 0                                          ; the thing with the focus, 0 = none

; What was asked for from outside, done by the next frame
#nfAskNone  = 0
#nfAskFocus = 1
#nfAskPress = 2
#nfAskText  = 3
#nfAskNum   = 4
#nfAskCaret = 5
Global nfAsk.i = 0, nfAskZone.i = 0, nfAskText.s = "", nfAskNum.f = 0.0
Structure nfAskWait Align #PB_Structure_AlignC
  What.i
  Zone.i
  Text.s
  Num.f
EndStructure
Global NewList nfAskNext.nfAskWait()                               ; one a frame
Global nfAccNavAs.i = 0                                            ; the focus is on a part of the control Neon_NavID names
Global nfAccAsCombo.i = 0                                          ; the text field drawn next belongs to a combo box: 1 shut, 2 open
Global nfAccSaid.s = ""                                           ; announced last, for the check
Global nfAccHush.b = #False                                        ; what is written now is said some other way
Global nfAccMark.s = "", nfAccMarkNow.s = ""

Declare nfAccAnnounce(Text.s, Now.b = #False)
Declare nfAccChanged(Tree.b, Focus.b)
Declare nfAccSync()
Declare.i nfEditAfter(Text.s, Pos.i)
Declare nfWordAt(Text.s, Pos.i, *From.Integer, *Till.Integer)
Declare.b nfLineOf(Edit.i, Text.s, Pos.i, *A.Integer, *B.Integer)
Declare.b nfLineSpot(Edit.i, Text.s, Line.i, A.i, B.i, *X.Float, *Y.Float, *W.Float, *H.Float)
Declare.i nfTextHit(Edit.i, Text.s, X.f, Y.f)
Declare nfAccTextSeen(X.f, Y.f, W.f, H.f, Text.s)

; Everything here costs next to nothing until a screen reader, or a program like one, looks at the window. A program or a
; test can have the tree without one: NeonF_Access().
Global nfAccOn.b = #False

; A program that answers screen readers, or works with input methods, itself sets these to #False before the first frame.
Global NeonF_AccessAuto.b = #True, NeonF_ImeAuto.b = #True
Procedure NeonF_Access(State.b = #True)
  nfAccOn = State
  If State : nbTold = @nfAccTextSeen() : Else : nbTold = 0 : EndIf
EndProcedure

; The words a screen reader is given that are not in the program's own texts: a program may put them in its language.
Global NeonF_WordIcons.s = "|Add|Close|Done|Play|Edit|Search|Menu|Settings|Open|Close|Previous|Next|Back|Forward|Home|Folder|File|Save|Delete|" +
                           "Star|Heart|Refresh|Information|Warning|Lock|Show|Volume|Download|Upload|More|Less|Copy|Pause|Power|Security|List|" +
                           "Web|Colour|Wi-Fi|Adjust|Notifications|Expand"
Global NeonF_WordClear.s = "Clear", NeonF_WordRemove.s = "Remove", NeonF_WordIncrease.s = "Increase", NeonF_WordDecrease.s = "Decrease"
Global NeonF_WordFromTo.s = "from|to", NeonF_WordDivider.s = "Divider", NeonF_WordSorted.s = "sorted down|sorted up"
Global NeonF_WordColourParts.s = "Saturation and brightness|Hue|Opacity", NeonF_WordTime.s = "Hour|Minute"

Procedure nfResetAccess()
  nfSaidCount = 0 : nfAccCount = 0 : nfAccTextCount = 0 : nfAccDepth = 0
  nfAccNextName = "" : nfAccNextHelp = "" : nfAccFocusID = 0
  nfAsk = #nfAskNone : nfAskZone = 0 : ClearList(nfAskNext())
  nfAccHush = #False : nfAccNavAs = 0 : nfAccAsCombo = 0 : nfAccMark = "" : nfAccMarkNow = ""
EndProcedure

; ----------------------------------------------------------------------------
; SAYING
; ----------------------------------------------------------------------------
Procedure.i nfSayIf(Condition.i, Flag.i)
  If Condition : ProcedureReturn Flag : EndIf
  ProcedureReturn 0
EndProcedure

Procedure nfSay(Role.i, Name.s, X.f, Y.f, W.f, H.f, Zone.i = 0, Flags.i = 0, Value.s = "", Always.b = #False)
  Protected *N.nfAccNode, p.i, x1.f, y1.f, x2.f, y2.f, dx.f = nbX(X, W)
  If Not nfAccOn : ProcedureReturn : EndIf
  X = nfOutside(X, W)
  If nfAccNextName <> "" : Flags & ~#nfIsIcon : Name = nfAccNextName : nfAccNextName = "" : EndIf
  If nfSaidCount > #nfAccMax Or nfPageHold : nfAccNextHelp = "" : ProcedureReturn : EndIf
  If Not Always And NeonF_OverlayBlocksMouse() : nfAccNextHelp = "" : ProcedureReturn : EndIf
  *N = @nfSaid(nfSaidCount) : nfSaidCount + 1
  *N\Role = Role : *N\Name = Name : *N\Value = Value : *N\Help = nfAccNextHelp : nfAccNextHelp = ""
  *N\X = X : *N\Y = Y : *N\W = W : *N\H = H : *N\Zone = Zone : *N\Flags = Flags
  *N\Num = 0.0 : *N\MinV = 0.0 : *N\MaxV = 0.0 : *N\StepV = 0.0 : *N\Pos = 0 : *N\Count = 0 : *N\Level = 0
  *N\Caret = 0 : *N\Anchor = 0 : *N\Edit = 0
  *N\Parent = -1 : If nfAccDepth > 0 : *N\Parent = nfAccStack(nfAccDepth - 1) : EndIf
  If nfScissorDepth > 0
    p = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
    x1 = nfMax(dx, nfScissorStack(p)\X) : x2 = nfMin(dx + W, nfScissorStack(p)\X + nfScissorStack(p)\W)
    y1 = nfMax(Y, nfScissorStack(p)\Y) : y2 = nfMin(Y + H, nfScissorStack(p)\Y + nfScissorStack(p)\H)
    If x2 - x1 < 1.0 Or y2 - y1 < 1.0 : *N\Flags | #nfIsHidden : EndIf
  EndIf
EndProcedure

; More about the thing said last
Procedure nfSayRange(Num.f, MinV.f, MaxV.f, StepV.f)
  If nfSaidCount <= 0 Or Not nfAccOn : ProcedureReturn : EndIf
  nfSaid(nfSaidCount - 1)\Num = Num : nfSaid(nfSaidCount - 1)\MinV = MinV : nfSaid(nfSaidCount - 1)\MaxV = MaxV
  nfSaid(nfSaidCount - 1)\StepV = StepV : nfSaid(nfSaidCount - 1)\Flags | #nfIsRanged
EndProcedure

Procedure nfSayPlace(Pos.i, Count.i)
  If nfSaidCount <= 0 Or Not nfAccOn : ProcedureReturn : EndIf
  nfSaid(nfSaidCount - 1)\Pos = Pos : nfSaid(nfSaidCount - 1)\Count = Count
EndProcedure

; Icons have no words of their own
Procedure.s nfIconName(Icon.i)
  ProcedureReturn StringField(NeonF_WordIcons, Icon + 1, "|")
EndProcedure

; What has no words is called by its icon
Procedure nfSayIcon(Icon.i)
  If nfSaidCount <= 0 Or Not nfAccOn : ProcedureReturn : EndIf
  If nfSaid(nfSaidCount - 1)\Name = "" : nfSaid(nfSaidCount - 1)\Name = nfIconName(Icon) : nfSaid(nfSaidCount - 1)\Flags | #nfIsIcon : EndIf
EndProcedure

Procedure.s nfSayJoin(A.s, B.s, C.s = "")
  If B <> "" : A + ", " + B : EndIf
  If C <> "" : A + ", " + C : EndIf
  ProcedureReturn A
EndProcedure

; A text input: its label, or else what stands in it while it is empty
Procedure nfSayInput(Label.s, Placeholder.s, X.f, Y.f, W.f, H.f, Zone.i, Value.s, Enabled.b, Blocked.b, Secret.b, Multi.b = #False)
  Protected role.i = #NEONF_ROLE_EDIT, flags.i, was.i = nfSaidCount
  If Not nfAccOn Or Blocked : ProcedureReturn : EndIf
  If Label = "" : Label = Placeholder : Placeholder = "" : EndIf
  If nfAccAsCombo : role = #NEONF_ROLE_COMBO : flags = #NEONF_IS_EXPANDABLE | nfSayIf(Bool(nfAccAsCombo = 2), #NEONF_IS_EXPANDED) : EndIf
  If Not Enabled : flags | #NEONF_IS_DISABLED : EndIf
  If Secret : flags | #NEONF_IS_PASSWORD : Value = "" : EndIf
  If Multi : flags | #NEONF_IS_MULTILINE : EndIf
  nfSay(role, Label, X, Y, W, H, Zone, flags, Value, #True)
  If nfSaidCount > was And nfSaid(nfSaidCount - 1)\Help = "" : nfSaid(nfSaidCount - 1)\Help = Placeholder : EndIf
EndProcedure

; Where the caret of the text input said last is
Procedure nfSayCaret(Edit.i, Caret.i, Anchor.i)
  If nfSaidCount <= 0 Or Not nfAccOn : ProcedureReturn : EndIf
  nfSaid(nfSaidCount - 1)\Edit = Edit : nfSaid(nfSaidCount - 1)\Caret = Caret : nfSaid(nfSaidCount - 1)\Anchor = Anchor
EndProcedure

Procedure nfSayHelp(Text.s)
  If nfSaidCount > 0 And nfAccOn : nfSaid(nfSaidCount - 1)\Help = Text : EndIf
EndProcedure

Procedure nfSayMore(Value.s, Level.i = 0)
  If nfSaidCount <= 0 Or Not nfAccOn : ProcedureReturn : EndIf
  nfSaid(nfSaidCount - 1)\Value = Value : nfSaid(nfSaidCount - 1)\Level = Level
EndProcedure

; A tooltip belongs to what stands in the same place; what only had its icon's name is called by it
Procedure nfSayTip(X.f, Y.f, W.f, H.f, Text.s)
  Protected i.i
  If Not nfAccOn : ProcedureReturn : EndIf
  X = nfOutside(X, W)
  For i = nfSaidCount - 1 To 0 Step -1
    If Abs(nfSaid(i)\X - X) < 2.0 And Abs(nfSaid(i)\Y - Y) < 2.0 And Abs(nfSaid(i)\W - W) < 4.0 And Abs(nfSaid(i)\H - H) < 4.0
      If nfSaid(i)\Flags & #nfIsIcon : nfSaid(i)\Name = Text : nfSaid(i)\Flags & ~#nfIsIcon : ElseIf nfSaid(i)\Name <> Text : nfSaid(i)\Help = Text : EndIf
      Break
    EndIf
  Next
EndProcedure

; What is said between these two is inside the thing said first
Procedure nfSayBegin(Role.i, Name.s, X.f, Y.f, W.f, H.f, Always.b = #False)
  Protected was.i = nfSaidCount
  If Not nfAccOn : ProcedureReturn : EndIf
  nfSay(Role, Name, X, Y, W, H, 0, 0, "", Always)
  If nfAccDepth < 16
    If nfSaidCount > was
      nfAccStack(nfAccDepth) = nfSaidCount - 1
    ElseIf nfAccDepth > 0
      nfAccStack(nfAccDepth) = nfAccStack(nfAccDepth - 1)
    Else
      nfAccStack(nfAccDepth) = -1
    EndIf
  EndIf
  nfAccDepth + 1
EndProcedure

Procedure nfSayEnd()
  If nfAccDepth > 0 : nfAccDepth - 1 : EndIf
EndProcedure

; Neon_Text tells what it draws (GlUIChrome.pbi, nbTold)
Procedure nfAccTextSeen(X.f, Y.f, W.f, H.f, Text.s)
  Protected p.i
  If nfAccTextCount > #nfAccMax Or nfAccHush Or nfPageHold Or Trim(Text) = "" Or NeonF_OverlayBlocksMouse() : ProcedureReturn : EndIf
  If nfScissorDepth > 0
    p = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
    If Y + H * 0.5 < nfScissorStack(p)\Y Or Y + H * 0.5 > nfScissorStack(p)\Y + nfScissorStack(p)\H : ProcedureReturn : EndIf
    If nbX(X, W) + W * 0.5 < nfScissorStack(p)\X Or nbX(X, W) + W * 0.5 > nfScissorStack(p)\X + nfScissorStack(p)\W : ProcedureReturn : EndIf
  EndIf
  X = nfOutside(X, W)
  nfAccTexts(nfAccTextCount)\Text = Text : nfAccTexts(nfAccTextCount)\Before = nfSaidCount
  nfAccTexts(nfAccTextCount)\X = X : nfAccTexts(nfAccTextCount)\Y = Y : nfAccTexts(nfAccTextCount)\W = W : nfAccTexts(nfAccTextCount)\H = H
  nfAccTexts(nfAccTextCount)\Parent = -1 : If nfAccDepth > 0 : nfAccTexts(nfAccTextCount)\Parent = nfAccStack(nfAccDepth - 1) : EndIf
  nfAccTextCount + 1
EndProcedure

; What there is to read in a text input or a styled text, and the piece of it around a place: 0 a character, 1 a word with
; the spaces after it, 2 the line as it is shown, 3 a paragraph, 4 all. A line has its line break with it.
Procedure.s nfAccTextOf(Index.i)
  If nfAcc(Index)\Role = #NEONF_ROLE_DOCUMENT : ProcedureReturn nfAcc(Index)\Name : EndIf
  ProcedureReturn nfAcc(Index)\Value
EndProcedure

Procedure nfAccPiece(Index.i, Text.s, Pos.i, Kind.i, *APtr.Integer, *BPtr.Integer)
  Protected a.i, b.i, n.i = Len(Text), lo.i, hi.i
  If Pos > n : Pos = n : EndIf
  If Pos < 0 : Pos = 0 : EndIf
  a = Pos : b = Pos
  Select Kind
    Case 0 : If Pos < n : b = nfEditAfter(Text, Pos) : EndIf
    Case 1
      If Pos < n And Mid(Text, Pos + 1, 1) = #LF$
        b = Pos + 1
      ElseIf Pos < n
        nfWordAt(Text, Pos, @lo, @hi) : a = lo : b = hi
        If Trim(Mid(Text, a + 1, b - a)) = "" And a > 0 And Mid(Text, a, 1) <> #LF$ : nfWordAt(Text, a - 1, @lo, @hi) : a = lo : EndIf      ; the spaces go with the word before
        While b < n And Mid(Text, b + 1, 1) = " " : b + 1 : Wend
        lo = FindString(Text, #LF$, a + 1) - 1 : If lo > a And lo < b : b = lo : EndIf
      EndIf
    Case 4 : a = 0 : b = n
    Default
      If Kind <> 2 Or Not nfLineOf(nfAcc(Index)\Edit, Text, Pos, @a, @b)
        While a > 0 And Mid(Text, a, 1) <> #LF$ : a - 1 : Wend
        While b < n And Mid(Text, b + 1, 1) <> #LF$ : b + 1 : Wend
        If b < n : b + 1 : EndIf
      EndIf
  EndSelect
  *APtr\i = a : *BPtr\i = b
EndProcedure

; The row of a list the arrows stand on while the focus is elsewhere: spoken once
Procedure nfAccMarked(Text.s)
  nfAccMarkNow = Text
EndProcedure

; ----------------------------------------------------------------------------
; FOR THE PROGRAM
; ----------------------------------------------------------------------------
; Tells a screen reader about something the program draws itself: its role (#NEONF_ROLE_), name, value and state
; (#NEONF_IS_). Zone is the hot zone it answers to, 0 when it cannot be pressed.
Procedure NeonF_Describe(Role.i, Name.s, X.f, Y.f, W.f, H.f, Value.s = "", Flags.i = 0, Zone.i = 0)
  nfSay(Role, Name, X, Y, W, H, Zone, Flags & $FFF, Value)
EndProcedure

; The name, and a word of help, for the widget drawn next: for a button that shows only an icon.
Procedure NeonF_NameNext(Name.s, Help.s = "")
  nfAccNextName = Name : nfAccNextHelp = Help
EndProcedure

; Has a screen reader say Text now, whatever has the focus.
Procedure NeonF_Announce(Text.s)
  If Text <> "" : nfAccAnnounce(Text) : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; THE TREE OF A FRAME
; ----------------------------------------------------------------------------
Procedure nfAccPut(*N.nfAccNode)
  Protected key.s, kind.i = (*N\Zone >> 42) & $3FFFFF
  If nfAccCount > #nfAccMax * 2 : ProcedureReturn : EndIf
  ; A thing with a number of its own is known by that; one known by its place, and a text, by its words
  If *N\Zone And Not ((kind >= 20 And kind <= 22) Or kind = 64)
    key = "z" + Str(*N\Zone) + "." + Str(*N\Role)
  Else
    key = Str(*N\Role) + ":" + *N\Name
  EndIf
  nfAccTwins(key) + 1
  If nfAccTwins(key) > 1 : key + "#" + Str(nfAccTwins(key)) : EndIf
  If Not FindMapElement(nfAccIDs(), key) : nfAccIDs(key) = nfAccNextID : nfAccNextID + 1 : EndIf
  nahCopy_nfAccNode(*N, @nfAcc(nfAccCount))
  nfAcc(nfAccCount)\Key = key : nfAcc(nfAccCount)\ID = nfAccIDs(key)
  nfAccCount + 1
EndProcedure

Global NewMap nfAccZones.b(), nfAccDialog.i = 0, nfAccNodeAt.i = 0

; Has the program draw a frame, whatever it is waiting for

; Called by NeonF_OverlayEnd
Procedure nfAccBuild()
  Protected i.i, j.i, t.i, inside.b, cx.f, cy.f, node.nfAccNode, over.i, sum.q, focus.i = 0
  Static lastSum.q
  Protected Dim place.i(#nfAccMax)
  Protected nav.i = Neon_NavID, kind.i, said.s
  If nfAccNavAs : nav = nfAccNavAs : nfAccNavAs = 0 : EndIf
  nfAsk = #nfAskNone : nfAskZone = 0                                  ; what nobody took this frame is not done later
  If FirstElement(nfAskNext())
    nfAsk = nfAskNext()\What : nfAskZone = nfAskNext()\Zone : nfAskText = nfAskNext()\Text : nfAskNum = nfAskNext()\Num
    DeleteElement(nfAskNext()) : nfAccWake()
  EndIf
  If Not nfAccOn : ProcedureReturn : EndIf

  ; What registered a place to press but said nothing - the standard kit, a program's own - is called by the texts in it
  ForEach nfAccZones() : nfAccZones() = 0 : Next
  over = NeonF_OverlayBlocksMouse()
  For i = 0 To nfSaidCount - 1 : If nfSaid(i)\Zone : nfAccZones(Str(nfSaid(i)\Zone)) = 1 : EndIf : Next
  For i = 0 To Neon_HotCount - 1
    kind = (Neon_Hot(i)\id >> 42) & $3FFFFF
    If over And (kind < 2 Or kind > 4) : Continue : EndIf                       ; something lies over it
    If nfSaidCount > #nfAccMax Or kind = 31 Or kind = 32 Or kind = 48 Or nfAccZones(Str(Neon_Hot(i)\id)) : Continue : EndIf
    nfAccZones(Str(Neon_Hot(i)\id)) = 1 : said = ""
    For t = 0 To nfAccTextCount - 1
      cx = nfAccTexts(t)\X + nfAccTexts(t)\W * 0.5 : cy = nfAccTexts(t)\Y + nfAccTexts(t)\H * 0.5
      If cx >= Neon_Hot(i)\x And cx < Neon_Hot(i)\x + Neon_Hot(i)\w And cy >= Neon_Hot(i)\y And cy < Neon_Hot(i)\y + Neon_Hot(i)\h
        If said <> "" : said + ", " : EndIf
        said + nfAccTexts(t)\Text
      EndIf
    Next
    t = #NEONF_ROLE_BUTTON
    Select kind
      Case 2, 3, 4 : t = #NEONF_ROLE_MENUITEM
      Case 5, 6    : t = #NEONF_ROLE_TAB
      Case 9       : t = #NEONF_ROLE_EDIT
      Case 10      : t = #NEONF_ROLE_LISTITEM
    EndSelect
    nfAccDepth = 0 : nfAccNextName = ""
    nfSay(t, said, Neon_Hot(i)\x, Neon_Hot(i)\y, Neon_Hot(i)\w, Neon_Hot(i)\h, Neon_Hot(i)\id, nfSayIf(Bool(kind = 9), #NEONF_IS_READONLY), "", #True)
    nfAccNodeAt = nfSaidCount - 1
    If kind = 9 : nfSaid(nfAccNodeAt)\Value = said : nfSaid(nfAccNodeAt)\Name = "" : EndIf
  Next
  t = 0
  nfAccCount = 0 : ClearMap(nfAccTwins())
  If MapSize(nfAccIDs()) > 20000 : ClearMap(nfAccIDs()) : EndIf       ; a program that has shown very many different things
  For i = 0 To nfSaidCount
    ; the program's own texts, where they were drawn between the widgets
    While t < nfAccTextCount And nfAccTexts(t)\Before <= i
      cx = nfAccTexts(t)\X + nfAccTexts(t)\W * 0.5 : cy = nfAccTexts(t)\Y + nfAccTexts(t)\H * 0.5 : inside = #False
      For j = 0 To nfSaidCount - 1
        Select nfSaid(j)\Role
          Case #NEONF_ROLE_LIST, #NEONF_ROLE_TABLE, #NEONF_ROLE_TREE, #NEONF_ROLE_MENU, #NEONF_ROLE_DIALOG, #NEONF_ROLE_GROUP
            If nfSaid(j)\Name = nfAccTexts(t)\Text And cy > nfSaid(j)\Y - nfAccTexts(t)\H And cy < nfSaid(j)\Y + nfSaid(j)\H : inside = #True : EndIf
          Default
            If cx >= nfSaid(j)\X And cx < nfSaid(j)\X + nfSaid(j)\W And cy >= nfSaid(j)\Y And cy < nfSaid(j)\Y + nfSaid(j)\H
              inside = #True
            ElseIf nfSaid(j)\Name = nfAccTexts(t)\Text And Abs(cy - nfSaid(j)\Y) < nfAccTexts(t)\H * 1.5 And cx >= nfSaid(j)\X - 2.0 And cx < nfSaid(j)\X + nfSaid(j)\W
              inside = #True                                          ; its label, on or above its edge
            EndIf
        EndSelect
        If inside : Break : EndIf
      Next
      If Not inside
        If nfAccTexts(t)\Parent >= 0 : over = place(nfAccTexts(t)\Parent) : Else : over = -1 : EndIf
        node\Role = #NEONF_ROLE_TEXT : node\Name = nfAccTexts(t)\Text : node\Parent = over : node\Zone = 0 : node\Flags = 0
        node\X = nfAccTexts(t)\X : node\Y = nfAccTexts(t)\Y : node\W = nfAccTexts(t)\W : node\H = nfAccTexts(t)\H
        nfAccPut(@node)
      EndIf
      t + 1
    Wend
    If i < nfSaidCount
      place(i) = nfAccCount
      If nfSaid(i)\Parent >= 0 : nfSaid(i)\Parent = place(nfSaid(i)\Parent) : EndIf
      nfAccPut(@nfSaid(i))
    EndIf
  Next

  ; Who has the focus: the text input with the keyboard, else what the focus stands on
  For i = 0 To nfAccCount - 1
    sum = (sum * 31 + nfAcc(i)\ID) & $FFFFFFFFFFFF
    If nfAcc(i)\Zone And focus = 0
      If Neon_FocusID <> 0
        If nfAcc(i)\Zone = Neon_HotKey(9, Neon_FocusID, 0) Or nfAcc(i)\Zone = Neon_HotKey(46, Neon_FocusID, 0) : focus = nfAcc(i)\ID : EndIf
      ElseIf Neon_NavOn And nfAcc(i)\Zone = nav
        focus = nfAcc(i)\ID
      EndIf
    EndIf
  Next
  kind = (nav >> 42) & $3FFFFF
  If focus = 0 And Neon_FocusID = 0 And Neon_NavOn And ((kind >= 20 And kind <= 22) Or kind = 42 Or kind = 43)
    ; known by its place, and that is moving: a dialog coming up
    cx = Neon_NavX + Neon_NavW * 0.5 : cy = Neon_NavY + Neon_NavH * 0.5
    For i = 0 To nfAccCount - 1
      If ((nfAcc(i)\Zone >> 42) & $3FFFFF) = kind And cx >= nfAcc(i)\X And cx < nfAcc(i)\X + nfAcc(i)\W And cy >= nfAcc(i)\Y And cy < nfAcc(i)\Y + nfAcc(i)\H : focus = nfAcc(i)\ID : EndIf
    Next
  EndIf
  nfSaidCount = 0 : nfAccTextCount = 0 : nfAccDepth = 0 : nfAccNextName = "" : nfAccNextHelp = ""
  ; a dialog that has just come up is spoken with what stands under its title
  t = 0
  For i = 0 To nfAccCount - 1
    If nfAcc(i)\Role = #NEONF_ROLE_DIALOG And (nfAcc(i)\Name <> "" Or nfAcc(i)\Help <> "") : t = nfAcc(i)\ID : j = i : EndIf
  Next
  If t And t <> nfAccDialog : nfAccAnnounce(nfAcc(j)\Name + ". " + nfAcc(j)\Help) : EndIf
  nfAccDialog = t
  If nfAccMarkNow <> nfAccMark : nfAccMark = nfAccMarkNow : If nfAccMark <> "" : nfAccAnnounce(nfAccMark, #True) : EndIf : EndIf
  nfAccMarkNow = ""
  If sum <> lastSum Or focus <> nfAccFocusID
    i = Bool(focus <> nfAccFocusID And focus <> 0) : nfAccFocusID = focus
    nfAccChanged(Bool(sum <> lastSum), i)
    lastSum = sum
  EndIf
  nfAccSync()
EndProcedure

Procedure.i nfAccFind(ID.i)
  Protected i.i
  For i = 0 To nfAccCount - 1 : If nfAcc(i)\ID = ID : ProcedureReturn i : EndIf : Next
  ProcedureReturn -1
EndProcedure

; Asked for from outside: kept for the next frame, and the program is woken for it
Procedure nfAccAsk(What.i, Zone.i, Text.s = "", Num.f = 0.0)
  If nfAsk = #nfAskNone Or (nfAsk = #nfAskFocus And nfAskZone = Zone And ListSize(nfAskNext()) = 0 And What = #nfAskPress)      ; a press brings the focus with it
    nfAsk = What : nfAskZone = Zone : nfAskText = Text : nfAskNum = Num
  ElseIf ListSize(nfAskNext()) < 64
    LastElement(nfAskNext()) : AddElement(nfAskNext())
    nfAskNext()\What = What : nfAskNext()\Zone = Zone : nfAskNext()\Text = Text : nfAskNext()\Num = Num
  EndIf
  nfAccWake()
EndProcedure

; A number or a text set from outside, for the widget whose zone this is. Once.
Procedure.b nfAskedNum(Zone.i, *Num.Float)
  If nfAsk <> #nfAskNum Or nfAskZone <> Zone : ProcedureReturn #False : EndIf
  *Num\f = nfAskNum : nfAsk = #nfAskNone
  ProcedureReturn #True
EndProcedure

Procedure.b nfAskedCaret(Zone.i, Length.i, *Pos.Integer, *Anchor.Integer)
  If nfAsk <> #nfAskCaret Or nfAskZone <> Zone : ProcedureReturn #False : EndIf
  *Pos\i = nfClamp(nfAskNum, 0, Length) : *Anchor\i = *Pos\i
  If nfAskText <> "" : *Anchor\i = nfClamp(Val(nfAskText), 0, Length) : EndIf          ; the other end of what is to be selected
  nfAsk = #nfAskNone
  ProcedureReturn #True
EndProcedure

Procedure.b nfAskedText(Zone.i)
  If nfAsk <> #nfAskText Or nfAskZone <> Zone : ProcedureReturn #False : EndIf
  nfAsk = #nfAskNone
  ProcedureReturn #True
EndProcedure
