; SPDX-License-Identifier: MIT
; GlUIFlutterView.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterView.pbi - sizes from content, pages, mixed-style text, charts
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; Provides:
;   NeonF_Measure, NeonF_AutoBegin, NeonF_AutoWidth, NeonF_AutoHeight,
;   NeonF_PageNext, NeonF_RichText, NeonF_RichHeight,
;   NeonF_ChartBegin, NeonF_ChartSeries, NeonF_ChartEnd, NeonF_PieChart,
;   NeonF_ChartColor.
; ============================================================================

#NEONF_SIZE_BUTTON   = 0
#NEONF_SIZE_CHIP     = 1
#NEONF_SIZE_SWITCH   = 2
#NEONF_SIZE_CHECKBOX = 3          ; and a radio button
#NEONF_SIZE_BADGE    = 4
#NEONF_SIZE_FIELD    = 5
#NEONF_SIZE_TEXT     = 6
#NEONF_SIZE_SMALL    = 7
#NEONF_SIZE_BOLD     = 8

#NEONF_CROSS_START   = 0
#NEONF_CROSS_CENTER  = 1
#NEONF_CROSS_END     = 2

#NEONF_PAGE_SLIDE    = 0
#NEONF_PAGE_FADE     = 1

#NEONF_CHART_LINE    = 0
#NEONF_CHART_AREA    = 1
#NEONF_CHART_BAR     = 2

Structure nfAutoState Align #PB_Structure_AlignC
  Count.i
  Main.f
  Cross.f
  Weight.f
EndStructure
Global NewMap nfAuto.nfAutoState()

Structure nfPageState Align #PB_Structure_AlignC
  Cur.i
  Old.i
  T.f
  Moving.b
  Step.i
  Frame.i
  Clipped.b
EndStructure
Global NewMap nfPages.nfPageState()

Structure nfRichToken Align #PB_Structure_AlignC
  Text.s
  Run.i
  Style.i
  HasColor.b
  R.f : G.f : B.f
  Link.s
  Ends.b                          ; a space or a line break follows inside it: the line may break here
  NewLine.b
EndStructure

Structure nfRichPiece Align #PB_Structure_AlignC
  Start.i
  Text.s
  Run.i
  Style.i
  HasColor.b
  R.f : G.f : B.f
  Link.s
  Line.i
  X.f
  W.f
EndStructure

Structure nfRichState Align #PB_Structure_AlignC
  Source.s
  Room.f
  Scale.f
  *Font
  Plain.s
  Height.f
  Anchor.i
  Caret.i
  LineCount.i
  Array LineY.f(0)
  Array LineH.f(0)
  List Pieces.nfRichPiece()
EndStructure
Global NewMap nfRich.nfRichState()
Global nfRichDragID.i = 0

Structure nfChartSeries Align #PB_Structure_AlignC
  Name.s
  Kind.i
  *Values
  Count.i
  Slot.i
EndStructure
Global nfChartOpen.b = #False, nfChartID.i, nfChartX.f, nfChartY.f, nfChartW.f, nfChartH.f
Global nfChartTitle.s, nfChartLabels.s, nfChartMin.f, nfChartMax.f, nfChartUnit.s
Global NewList nfChartList.nfChartSeries()
Global NewMap nfChartIndex.i()               ; the place the keyboard's focus stands at in a chart
Global NeonF_WordOther.s = "Other"

; What the pointer is told about a chart, drawn over everything at the end of the frame
Structure nfChartLine Align #PB_Structure_AlignC
  Text.s
  Value.s
  Slot.i
EndStructure
Global nfTipOn.b = #False, nfTipX.f, nfTipY.f, nfTipHead.s
Global NewList nfTipLines.nfChartLine()

; One colour of a $RRGGBB number, 0 to 1
Procedure.f nfHexPart(Colour.i, Shift.i)
  Protected v.i = (Colour >> Shift) & 255
  ProcedureReturn v / 255.0
EndProcedure

Procedure nfResetView()
  ClearMap(nfAuto()) : ClearMap(nfPages()) : ClearMap(nfRich()) : ClearMap(nfChartIndex())
  ClearList(nfChartList()) : ClearList(nfTipLines())
  nfRichDragID = 0 : nfChartOpen = #False : nfTipOn = #False
EndProcedure

; Lines broken for the fonts of before are broken again
Procedure nfFontsNew()
  ForEach nfEdits() : nfEdits()\LineCount = 0 : nfEdits()\DrawFont = 0 : Next
  ForEach nfRich() : nfRich()\LineCount = 0 : Next
EndProcedure

; ----------------------------------------------------------------------------
; SIZES FROM CONTENT
; ----------------------------------------------------------------------------
; How much room a widget wants for Text (#NEONF_SIZE_). For a text MaxW > 0 breaks it into lines of that width.
Procedure NeonF_Measure(Kind.i, Text.s, *WPtr.Float, *HPtr.Float, Icon.i = 0, MaxW.f = 0.0)
  Protected *f.GLFont = *Neon_FontUI, w.f, h.f, lh.f, n.i, i.i
  Select Kind
    Case #NEONF_SIZE_CHIP, #NEONF_SIZE_BADGE, #NEONF_SIZE_SMALL : *f = *Neon_FontSmall
    Case #NEONF_SIZE_BOLD : *f = *Neon_FontBold
  EndSelect
  If Not *f : *f = *Neon_FontUI : EndIf
  lh = Neon_S(16.0)
  If *f : lh = *f\LineHeight : w = Neon_TextWidth(*f, Text) : EndIf
  Select Kind
    Case #NEONF_SIZE_BUTTON
      w + Neon_S(48.0) : If Icon : w + Neon_S(26.0) : EndIf
      h = nfMax(Neon_S(40.0), lh + Neon_S(16.0))
    Case #NEONF_SIZE_CHIP     : w + Neon_S(42.0) : h = Neon_S(32.0)          ; room for its tick, so that it does not jump
    Case #NEONF_SIZE_SWITCH   : h = Neon_S(32.0) : If Text <> "" : w + Neon_S(64.0) : Else : w = Neon_S(52.0) : EndIf
    Case #NEONF_SIZE_CHECKBOX : h = Neon_S(28.0) : If Text <> "" : w + Neon_S(36.0) : Else : w = Neon_S(28.0) : EndIf
    Case #NEONF_SIZE_BADGE    : h = nfMax(lh + Neon_S(6.0), Neon_S(20.0)) : w = nfMax(w + Neon_S(14.0), h)
    Case #NEONF_SIZE_FIELD    : w = nfMax(w + Neon_S(32.0), Neon_S(200.0)) : h = nfMax(Neon_S(42.0), lh + Neon_S(18.0))
    Default
      h = lh
      If *f
        n = CountString(Text, #LF$) + 1
        If n > 1 Or (MaxW > 0.0 And w > MaxW)
          Protected t.String, *S.nfEditState = nahScratchEdit()
          t\s = Text
          If *S
            nfAreaWrap(*S, @t, *f, nfMax(MaxW, 1.0), Bool(MaxW > 0.0))
            w = 0.0
            For i = 0 To *S\LineCount - 1 : w = nfMax(w, Neon_TextWidth(*f, RTrim(nfAreaText(*S, i)))) : Next
            h = *S\LineCount * lh
            nahScratchDone()
          EndIf
        EndIf
      EndIf
  EndSelect
  If *WPtr : *WPtr\f = w : EndIf
  If *HPtr : *HPtr\f = h : EndIf
EndProcedure

; A row or a column that works its own sizes out: nobody has to tell it how many items there are or how much room they
; take, it remembers that from the frame before. W or H = 0: as large as what is in it. Place the items with
; NeonF_LayoutNext, or with NeonF_LayoutExpanded(Weight, 0, ...) to share what is left, and close with NeonF_LayoutEnd.
; Cross says where an item stands across the row (#NEONF_CROSS_).
Procedure NeonF_AutoBegin(ID.i, X.f, Y.f, W.f, H.f, Vertical.b = #False, Align.i = #NEONF_ALIGN_START, Gap.f = -1.0, Pad.f = 0.0, Cross.i = #NEONF_CROSS_START)
  Protected key.s = Str(ID), full.b = Bool(nfLayoutDepth >= 16), seen.nfAutoState, *L.nfLayoutFrame, gaps.f
  If Gap < 0.0 : Gap = Neon_S(8.0) : EndIf
  If FindMapElement(nfAuto(), key) : nahCopy_nfAutoState(@nfAuto(), @seen) : EndIf
  gaps = nfMax(seen\Count - 1, 0) * Gap
  If W <= 0.0 : If Vertical : W = seen\Cross + Pad * 2.0 : Else : W = seen\Main + gaps + Pad * 2.0 : EndIf : EndIf
  If H <= 0.0 : If Vertical : H = seen\Main + gaps + Pad * 2.0 : Else : H = seen\Cross + Pad * 2.0 : EndIf : EndIf
  NeonF_LayoutFlexBegin(X, Y, W, H, seen\Count, Vertical, Align, Gap, Pad, seen\Main)
  If full Or nfLayoutDepth <= 0 : ProcedureReturn : EndIf
  *L = @nfLayoutStack(nfLayoutDepth - 1)
  *L\AutoKey = key : *L\Cross = Cross : *L\Weight = seen\Weight
EndProcedure

; Called by NeonF_LayoutEnd
Procedure nfAutoStore(*L.nfLayoutFrame)
  If Not FindMapElement(nfAuto(), *L\AutoKey) : AddMapElement(nfAuto(), *L\AutoKey) : EndIf
  If nfAuto()\Count <> *L\AccN Or Abs(nfAuto()\Main - *L\AccMain) > 0.5 Or Abs(nfAuto()\Cross - *L\AccCross) > 0.5 Or Abs(nfAuto()\Weight - *L\AccWeight) > 0.001
    Neon_AnimationActive = #True                  ; the next frame has the right sizes
  EndIf
  nfAuto()\Count = *L\AccN : nfAuto()\Main = *L\AccMain : nfAuto()\Cross = *L\AccCross : nfAuto()\Weight = *L\AccWeight
EndProcedure

; What the content of an auto container came to the last time, without its padding: to draw a card round it first.
Procedure.f nfAutoSize(ID.i, Gap.f, Along.b)
  If Gap < 0.0 : Gap = Neon_S(8.0) : EndIf
  If Not FindMapElement(nfAuto(), Str(ID)) : ProcedureReturn 0.0 : EndIf
  If Along : ProcedureReturn nfAuto()\Main + nfMax(nfAuto()\Count - 1, 0) * Gap : EndIf
  ProcedureReturn nfAuto()\Cross
EndProcedure

Procedure.f NeonF_AutoWidth(ID.i, Vertical.b = #False, Gap.f = -1.0)
  ProcedureReturn nfAutoSize(ID, Gap, Bool(Not Vertical))
EndProcedure

Procedure.f NeonF_AutoHeight(ID.i, Vertical.b = #False, Gap.f = -1.0)
  ProcedureReturn nfAutoSize(ID, Gap, Vertical)
EndProcedure

; ----------------------------------------------------------------------------
; FROM ONE PAGE TO ANOTHER
; ----------------------------------------------------------------------------
; Draws the page Page in this rectangle, and when Page has changed the way from the old one to it:
;   While NeonF_PageNext(1, Screen, X, Y, W, H, @Draw, @MoveX)
;     Select Draw : Case 0 : DrawHome(X + MoveX, Y) : Case 1 : ... : EndSelect
;   Wend
; While it moves both pages may be asked for in one frame, and neither takes input. Do not leave the loop early.
Procedure.b NeonF_PageNext(ID.i, Page.i, X.f, Y.f, W.f, H.f, *Draw.Integer, *MoveX.Float, Style.i = #NEONF_PAGE_SLIDE)
  Protected key.s = Str(ID), *P.nfPageState, e.f, dir.f, veil.f
  If Not *Draw Or Not *MoveX : ProcedureReturn #False : EndIf
  If Not FindMapElement(nfPages(), key)
    AddMapElement(nfPages(), key) : nfPages()\Cur = Page : nfPages()\Old = Page : nfPages()\Frame = -1
  EndIf
  *P = @nfPages()
  If *P\Frame <> nfFrameNo                          ; the first call of this frame
    *P\Frame = nfFrameNo : *P\Step = 0 : *P\Clipped = #False
    If Page <> *P\Cur : *P\Old = *P\Cur : *P\Cur = Page : *P\T = 0.0 : *P\Moving = #True : EndIf
    If *P\Moving
      *P\T + nfClamp(Neon_DeltaTime, 0.0, 0.05) / 0.30
      If *P\T >= 1.0 : *P\Moving = #False : Else : Neon_AnimationActive = #True : EndIf
    EndIf
  EndIf
  *P\Step + 1

  If Not *P\Moving
    If *P\Step > 1 : ProcedureReturn #False : EndIf
    *Draw\i = *P\Cur : *MoveX\f = 0.0
    ProcedureReturn #True
  EndIf

  e = NeonF_Ease(#NEONF_CURVE_EASE_IN_OUT, *P\T)
  dir = 1.0 : If *P\Cur < *P\Old : dir = -1.0 : EndIf
  If *P\Step = 1 : nfScissorPush(X, Y, W, H) : nfPageHold = #True : *P\Clipped = #True : EndIf
  If Style = #NEONF_PAGE_FADE
    If *P\Step = 1
      If *P\T < 0.5 : *Draw\i = *P\Old : Else : *Draw\i = *P\Cur : EndIf
      *MoveX\f = 0.0
      ProcedureReturn #True
    EndIf
    veil = 1.0 - Abs(e * 2.0 - 1.0)
    NeonF_RoundRect(X, Y, W, H, 0.0, NeonF_Theme\SurfaceR, NeonF_Theme\SurfaceG, NeonF_Theme\SurfaceB, veil)
  Else
    If *P\Step = 1 : *Draw\i = *P\Old : *MoveX\f = Round(-dir * W * e, #PB_Round_Nearest) : ProcedureReturn #True : EndIf
    If *P\Step = 2 : *Draw\i = *P\Cur : *MoveX\f = Round(dir * W * (1.0 - e), #PB_Round_Nearest) : ProcedureReturn #True : EndIf
  EndIf
  If *P\Clipped : nfScissorPop() : *P\Clipped = #False : EndIf
  nfPageHold = #False
  ProcedureReturn #False
EndProcedure

; ----------------------------------------------------------------------------
; TEXT OF SEVERAL STYLES, THAT CAN BE SELECTED
; ----------------------------------------------------------------------------
; <b> bold  <i> italic  <m> monospaced  <s> small  <t> title  <h> headline  <c=RRGGBB> colour  <a=name> link, each ended
; by </b> ... </a>; a line break is a line break; <lt> is the character itself. A tag it does not know is shown as text.
Procedure.i nfRichFont(Style.i)
  Protected *f
  Select Style
    Case 1 : *f = *Neon_FontBold
    Case 2 : *f = *Neon_FontItalic
    Case 3 : *f = *Neon_FontMono
    Case 4 : *f = *Neon_FontSmall
    Case 5 : *f = NeonF_FontOf(#NEONF_TYPE_TITLE)
    Case 6 : *f = NeonF_FontOf(#NEONF_TYPE_HEADLINE)
  EndSelect
  If Not *f : *f = *Neon_FontUI : EndIf
  ProcedureReturn *f
EndProcedure

Procedure nfRichAdd(List Tok.nfRichToken(), Text.s, Run.i, Style.i, HasColor.b, R.f, G.f, B.f, Link.s)
  Protected i.i, n.i = Len(Text), from.i = 1, c.i
  For i = 1 To n
    c = Asc(Mid(Text, i, 1))
    If c = 10 Or (c = 32 And (i = n Or Asc(Mid(Text, i + 1, 1)) <> 32)) Or i = n
      AddElement(Tok())
      Tok()\Run = Run : Tok()\Style = Style : Tok()\HasColor = HasColor : Tok()\R = R : Tok()\G = G : Tok()\B = B : Tok()\Link = Link
      Tok()\NewLine = Bool(c = 10) : Tok()\Ends = Bool(c = 10 Or c = 32)
      Tok()\Text = Mid(Text, from, i - from + 1 - Bool(c = 10))
      from = i + 1
    EndIf
  Next
EndProcedure

Procedure nfRichMake(*S.nfRichState, Source.s, Room.f)
  Protected NewList tok.nfRichToken()
  Protected Dim styles.i(31), Dim links.s(31), Dim cols.i(31), sd.i, ld.i, cd.i
  Protected pos.i = 1, n.i = Len(Source), open.i, close.i, tag.s, run.i, known.b, hex.i, r.f, g.f, b.f, buf.s
  cols(0) = -1
  While pos <= n + 1
    open = 0 : If pos <= n : open = FindString(Source, "<", pos) : EndIf
    If open = 0 : open = n + 1 : EndIf
    buf + Mid(Source, pos, open - pos)
    close = 0 : If open <= n : close = FindString(Source, ">", open) : EndIf
    tag = "" : known = #False
    If close : tag = Mid(Source, open + 1, close - open - 1) : EndIf
    Select LCase(tag)
      Case "b", "i", "m", "s", "t", "h", "/b", "/i", "/m", "/s", "/t", "/h", "/a", "/c", "lt" : known = #True
      Default : known = Bool(LCase(Left(tag, 2)) = "a=" Or (LCase(Left(tag, 2)) = "c=" And Len(tag) = 8))
    EndSelect
    If LCase(tag) = "lt"
      buf + "<"
    ElseIf known Or open > n
      If buf <> ""
        hex = cols(cd) : r = nfHexPart(hex, 16) : g = nfHexPart(hex, 8) : b = nfHexPart(hex, 0)
        nfRichAdd(tok(), buf, run, styles(sd), Bool(hex >= 0), r, g, b, links(ld)) : run + 1 : buf = ""
      EndIf
      Select LCase(tag)
        Case "b", "i", "m", "s", "t", "h" : If sd < 31 : sd + 1 : EndIf : styles(sd) = FindString("bimsth", LCase(tag))
        Case "/b", "/i", "/m", "/s", "/t", "/h" : If sd > 0 : sd - 1 : EndIf
        Case "/a" : If ld > 0 : ld - 1 : EndIf
        Case "/c" : If cd > 0 : cd - 1 : EndIf
        Default
          If LCase(Left(tag, 2)) = "a=" : If ld < 31 : ld + 1 : EndIf : links(ld) = Mid(tag, 3) : EndIf
          If LCase(Left(tag, 2)) = "c=" : If cd < 31 : cd + 1 : EndIf : cols(cd) = Val("$" + Mid(tag, 3)) & $FFFFFF : EndIf
      EndSelect
    Else
      If close : buf + Mid(Source, open, close - open + 1) : Else : buf + Mid(Source, open) : close = n : EndIf
    EndIf
    If open > n : Break : EndIf
    pos = close + 1
  Wend

  ; Lines: what hangs together without a space stays together, a word longer than the line is cut where the line ends
  Protected x.f, y.f, lineH.f, line.i, groupW.f, w.f, *f.GLFont, fit.i, part.s, rest.s, again.b
  ClearList(*S\Pieces()) : *S\Plain = "" : *S\LineCount = 0
  ReDim *S\LineY(CountString(Source, #LF$) + ListSize(tok()) * 2 + Len(Source) + 2)
  ReDim *S\LineH(ArraySize(*S\LineY()))
  *f = nfRichFont(0) : If *f : lineH = *f\LineHeight : Else : lineH = Neon_S(16.0) : EndIf
  ForEach tok()
    *f = nfRichFont(tok()\Style)
    If x > 0.0
      groupW = 0.0
      PushListPosition(tok())
      Repeat
        groupW + Neon_TextWidth(nfRichFont(tok()\Style), RTrim(tok()\Text))
        If tok()\Ends : Break : EndIf
      Until NextElement(tok()) = 0
      PopListPosition(tok())
      again = #False : If ListIndex(tok()) > 0 : PushListPosition(tok()) : PreviousElement(tok()) : again = Bool(Not tok()\Ends) : PopListPosition(tok()) : EndIf
      If Not again And x + groupW > Room
        *S\LineY(line) = y : *S\LineH(line) = lineH : y + lineH : line + 1 : x = 0.0 : lineH = 0.0
      EndIf
    EndIf
    rest = tok()\Text
    Repeat
      part = rest : w = Neon_TextWidth(*f, part)
      If *f And part <> "" And x + Neon_TextWidth(*f, RTrim(part)) > Room
        fit = nfAreaFit(*f, @part, Len(part), nfMax(Room - x, 1.0))
        If fit < 1 And x = 0.0 : fit = 1 : EndIf
        part = Left(part, fit) : w = Neon_TextWidth(*f, part)
      EndIf
      rest = Mid(rest, Len(part) + 1)
      If *f : lineH = nfMax(lineH, *f\LineHeight) : EndIf
      If part <> ""
        again = #False
        If LastElement(*S\Pieces())
          again = Bool(*S\Pieces()\Run = tok()\Run And *S\Pieces()\Line = line)
        EndIf
        If again
          *S\Pieces()\Text + part : *S\Pieces()\W + w
        Else
          AddElement(*S\Pieces())
          *S\Pieces()\Start = Len(*S\Plain) : *S\Pieces()\Text = part : *S\Pieces()\Run = tok()\Run : *S\Pieces()\Style = tok()\Style
          *S\Pieces()\HasColor = tok()\HasColor : *S\Pieces()\R = tok()\R : *S\Pieces()\G = tok()\G : *S\Pieces()\B = tok()\B
          *S\Pieces()\Link = tok()\Link : *S\Pieces()\Line = line : *S\Pieces()\X = x : *S\Pieces()\W = w
        EndIf
        *S\Plain + part : x + w
      EndIf
      If rest <> "" : *S\LineY(line) = y : *S\LineH(line) = lineH : y + lineH : line + 1 : x = 0.0 : lineH = 0.0 : EndIf
    Until rest = ""
    If tok()\NewLine
      *S\Plain + #LF$
      *S\LineY(line) = y : *S\LineH(line) = lineH : y + lineH : line + 1 : x = 0.0
      *f = nfRichFont(0) : If *f : lineH = *f\LineHeight : EndIf
    EndIf
  Next
  *S\LineY(line) = y : *S\LineH(line) = lineH : *S\LineCount = line + 1 : *S\Height = y + lineH
EndProcedure

Procedure.i nfRichFor(ID.i, Source.s, Room.f)
  Protected key.s = Str(ID), *S.nfRichState
  If Not FindMapElement(nfRich(), key) : AddMapElement(nfRich(), key) : EndIf
  *S = @nfRich()
  If *S\Source <> Source Or *S\Room <> Room Or *S\Scale <> Neon_UIScale Or *S\Font <> *Neon_FontUI Or *S\LineCount = 0
    If *S\Source <> Source : *S\Anchor = 0 : *S\Caret = 0 : EndIf
    *S\Source = Source : *S\Room = Room : *S\Scale = Neon_UIScale : *S\Font = *Neon_FontUI
    nfRichMake(*S, Source, Room)
  EndIf
  ProcedureReturn *S
EndProcedure

; The place in the plain text nearest to this point, measured from the text's own corner.
Procedure.i nfRichHit(*S.nfRichState, Px.f, Py.f)
  Protected line.i = 0, best.i = 0, found.b = #False
  While line < *S\LineCount - 1 And Py >= *S\LineY(line + 1) : line + 1 : Wend
  ForEach *S\Pieces()
    If *S\Pieces()\Line > line : Break : EndIf
    If *S\Pieces()\Line = line
      If Px < *S\Pieces()\X And found : Break : EndIf
      best = *S\Pieces()\Start + nfEditHit(nfRichFont(*S\Pieces()\Style), *S\Pieces()\Text, Px - *S\Pieces()\X) : found = #True
    ElseIf Not found
      best = *S\Pieces()\Start + Len(*S\Pieces()\Text)
    EndIf
  Next
  ProcedureReturn best
EndProcedure

; The height Source takes at the width W, whether or not it has been drawn.
Procedure.f NeonF_RichHeight(ID.i, W.f, Source.s)
  Protected *S.nfRichState = nfRichFor(ID, Source, W)
  ProcedureReturn *S\Height
EndProcedure

; Draws Source with its tags, broken into lines of the width W. Returns the name of the link clicked this frame.
Procedure.s NeonF_RichText(ID.i, X.f, Y.f, W.f, Source.s, Selectable.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme, *S.nfRichState = nfRichFor(ID, Source, W)
  Protected clicked.s = "", focused.b, over.b, lo.i, hi.i, a.i, b.i, py.f, *f.GLFont, r.f, g.f, bl.f, x1.f, x2.f, onLink.b, pos.i, linkNo.i

  over = nfCanHit(X, Y, W, *S\Height)
  focused = Bool(Neon_FocusID = ID And ID <> 0)
  nfSayBegin(#NEONF_ROLE_DOCUMENT, *S\Plain, X, Y, W, *S\Height)
  ; links first: a press on one is not the start of a selection
  ForEach *S\Pieces()
    If *S\Pieces()\Link <> ""
      linkNo + 1
      py = Y + *S\LineY(*S\Pieces()\Line)
      If Not NeonF_OverlayBlocksMouse() : nfZone(X + *S\Pieces()\X, py, *S\Pieces()\W, *S\LineH(*S\Pieces()\Line), Neon_HotKey(65, ID, linkNo)) : EndIf
      nfSay(#NEONF_ROLE_LINK, Trim(*S\Pieces()\Text), X + *S\Pieces()\X, py, *S\Pieces()\W, *S\LineH(*S\Pieces()\Line), Neon_HotKey(65, ID, linkNo))
      If nfCanHit(X + *S\Pieces()\X, py, *S\Pieces()\W, *S\LineH(*S\Pieces()\Line))
        onLink = #True : If Neon_MouseClicked : clicked = *S\Pieces()\Link : EndIf
      EndIf
    EndIf
  Next

  nfSayEnd()
  If Selectable
    If nfEditCmd And nfEditCmdID = ID
      Neon_FocusID = ID : focused = #True : Neon_KeyCode = nfEditCmd : Neon_KeyChar = 0 : Neon_KeyCtrl = #True
      nfEditCmd = 0 : nfEditCmdID = 0
    EndIf
    If Neon_MouseClicked And Not Neon_NavOn
      If over And Not onLink
        Neon_FocusID = ID : focused = #True
        pos = nfRichHit(*S, Neon_MX - X, Neon_MY - Y) : *S\Caret = pos
        If Not nfShift() : *S\Anchor = pos : EndIf
        nfRichDragID = ID
        Select nfClicks(ID)
          Case 1
          Case 2 : nfWordAt(*S\Plain, pos, @lo, @hi) : *S\Anchor = lo : *S\Caret = hi : nfRichDragID = 0
          Default : *S\Anchor = 0 : *S\Caret = Len(*S\Plain) : nfRichDragID = 0 : nfClickN = 0
        EndSelect
      ElseIf focused And Not over And Not NeonF_OverlayBlocksMouse()
        Neon_FocusID = 0 : focused = #False : *S\Anchor = *S\Caret
      EndIf
    ElseIf nfRichDragID = ID
      If Neon_MouseDown : *S\Caret = nfRichHit(*S, Neon_MX - X, Neon_MY - Y) : Else : nfRichDragID = 0 : EndIf
    EndIf
    If NeonF_RightClicked And over
      NeonF_RightClicked = #False : Neon_FocusID = ID : focused = #True
      nfEditMenuOpen(ID, Bool(*S\Plain <> ""), Bool(*S\Anchor <> *S\Caret), #False, #True)
    EndIf
    If focused And Neon_KeyCode And nfCtrlKey()
      Select Neon_KeyCode
        Case #PB_Shortcut_A : *S\Anchor = 0 : *S\Caret = Len(*S\Plain) : Neon_KeyCode = 0
        Case #PB_Shortcut_C
          lo = *S\Anchor : hi = *S\Caret : If lo > hi : Swap lo, hi : EndIf
          If hi > lo : nbClipPut(Mid(*S\Plain, lo + 1, hi - lo)) : EndIf
          Neon_KeyCode = 0
      EndSelect
    EndIf
    If (over And Not onLink) Or (nfRichDragID = ID And Neon_MouseDown) : NeonF_CursorSet(#PB_Cursor_IBeam) : EndIf
  EndIf

  lo = *S\Anchor : hi = *S\Caret : If lo > hi : Swap lo, hi : EndIf
  linkNo = 0
  ForEach *S\Pieces()
    *f = nfRichFont(*S\Pieces()\Style)
    If Not *f : Continue : EndIf
    ; styles of different heights stand on about the same line
    py = Y + *S\LineY(*S\Pieces()\Line) + Int((*S\LineH(*S\Pieces()\Line) - *f\LineHeight) * 0.78)
    a = lo - *S\Pieces()\Start : b = hi - *S\Pieces()\Start
    If Selectable And hi > lo And a < Len(*S\Pieces()\Text) And b > 0
      If a < 0 : a = 0 : EndIf
      x1 = Neon_TextWidth(*f, Left(*S\Pieces()\Text, a)) : x2 = Neon_TextWidth(*f, Left(*S\Pieces()\Text, b))
      NeonF_RoundRect(X + *S\Pieces()\X + x1, Y + *S\LineY(*S\Pieces()\Line), x2 - x1, *S\LineH(*S\Pieces()\Line), Neon_S(2.0),
                      *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.30)
    EndIf
    r = *T\OnSurfaceR : g = *T\OnSurfaceG : bl = *T\OnSurfaceB
    If *S\Pieces()\HasColor : r = *S\Pieces()\R : g = *S\Pieces()\G : bl = *S\Pieces()\B : EndIf
    If *S\Pieces()\Link <> "" : r = *T\PrimaryR : g = *T\PrimaryG : bl = *T\PrimaryB : EndIf
    Neon_Text(*f, X + *S\Pieces()\X, py, *S\Pieces()\Text, r, g, bl)
    If *S\Pieces()\Link <> ""
      x1 = 0.45 : If nfCanHit(X + *S\Pieces()\X, Y + *S\LineY(*S\Pieces()\Line), *S\Pieces()\W, *S\LineH(*S\Pieces()\Line)) : x1 = 1.0 : EndIf
      NeonF_RoundRect(X + *S\Pieces()\X, py + *f\LineHeight - Neon_S(2.0), Neon_TextWidth(*f, RTrim(*S\Pieces()\Text)), Neon_S(1.2), 0.0, r, g, bl, x1)
    EndIf
  Next
  ProcedureReturn clicked
EndProcedure

; ----------------------------------------------------------------------------
; CHARTS
; ----------------------------------------------------------------------------
; Eight colours in a fixed order: neighbours stay apart for readers who are colour-blind, on the kit's dark and light
; surfaces. A series keeps its slot when others come or go. There is no ninth: a pie puts the rest together.
Procedure NeonF_ChartColor(Slot.i, *R.Float, *G.Float, *B.Float)
  Protected c.i
  Slot = Slot % 8 : If Slot < 0 : Slot + 8 : EndIf
  If NeonF_Theme\IsDark
    Select Slot
      Case 0 : c = $338CED : Case 1 : c = $E76624 : Case 2 : c = $00A888 : Case 3 : c = $D28E05
      Case 4 : c = $E24D8B : Case 5 : c = $0AAC23 : Case 6 : c = $9887EF : Default : c = $EB6263
    EndSelect
  Else
    Select Slot
      Case 0 : c = $257DE0 : Case 1 : c = $F47230 : Case 2 : c = $00B894 : Case 3 : c = $F2A600
      Case 4 : c = $EE7FAC : Case 5 : c = $008A17 : Case 6 : c = $6A4CE2 : Default : c = $EC4647
    EndSelect
  EndIf
  *R\f = nfHexPart(c, 16) : *G\f = nfHexPart(c, 8) : *B\f = nfHexPart(c, 0)
EndProcedure

; A number for an axis or a value: 12,500 below 100,000 and 125K, 3.2M above; as many decimals as Step needs.
Procedure.s nfChartNumber(V.d, StepSize.d)
  Protected dec.i = 0, s.s, a.d = Abs(V), whole.s, i.i, tail.s = ""
  If a >= 1000000.0 : V / 1000000.0 : StepSize / 1000000.0 : tail = "M" : ElseIf a >= 100000.0 : V / 1000.0 : StepSize / 1000.0 : tail = "K" : EndIf
  While StepSize > 0.0 And dec < 6 And Abs(StepSize * Pow(10, dec) - Round(StepSize * Pow(10, dec), #PB_Round_Nearest)) > 0.001 : dec + 1 : Wend
  s = StrD(Abs(V), dec) : whole = StringField(s, 1, ".")
  For i = Len(whole) - 3 To 1 Step -3 : whole = Left(whole, i) + "," + Mid(whole, i + 1) : Next
  If dec > 0 : whole + "." + StringField(s, 2, ".") : EndIf
  If V < 0.0 And Val(ReplaceString(ReplaceString(whole, ",", ""), ".", "")) <> 0 : whole = "-" + whole : EndIf
  ProcedureReturn whole + tail
EndProcedure

; The decimals a value itself needs, at most three.
Procedure.d nfValueStep(V.d)
  Protected dec.i
  While dec < 3 And Abs(V * Pow(10, dec) - Round(V * Pow(10, dec), #PB_Round_Nearest)) > 0.0005 * Pow(10, dec) + 0.0001 : dec + 1 : Wend
  ProcedureReturn Pow(10, -dec)
EndProcedure

Procedure.d nfNiceStep(Span.d, Wanted.i)
  Protected raw.d, mag.d, f.d
  If Wanted < 1 : Wanted = 1 : EndIf
  If Span <= 0.0 : ProcedureReturn 1.0 : EndIf
  raw = Span / Wanted : mag = Pow(10, Round(Log10(raw), #PB_Round_Down)) : f = raw / mag
  If f <= 1.0 : f = 1.0 : ElseIf f <= 2.0 : f = 2.0 : ElseIf f <= 2.5 : f = 2.5 : ElseIf f <= 5.0 : f = 5.0 : Else : f = 10.0 : EndIf
  ProcedureReturn f * mag
EndProcedure

Procedure nfTipBegin(X.f, Y.f, Head.s)
  nfTipOn = #True : nfTipX = X : nfTipY = Y : nfTipHead = Head : ClearList(nfTipLines())
EndProcedure

Procedure nfTipAdd(Text.s, Value.s, Slot.i)
  AddElement(nfTipLines()) : nfTipLines()\Text = Text : nfTipLines()\Value = Value : nfTipLines()\Slot = Slot
EndProcedure

; Called by NeonF_OverlayEnd: over everything drawn before
Procedure nfViewFlush()
  Protected *T.NeonFTheme = @NeonF_Theme, *f.GLFont = *Neon_FontSmall, w.f, h.f, lh.f, x.f, y.f, r.f, g.f, b.f, tw.f, vw.f
  If Not nfTipOn : ProcedureReturn : EndIf
  nfTipOn = #False
  If Not *f : *f = *Neon_FontUI : EndIf
  If Not *f : ProcedureReturn : EndIf
  lh = *f\LineHeight + Neon_S(3.0)
  tw = Neon_TextWidth(*f, nfTipHead)
  ForEach nfTipLines()
    vw = nfMax(vw, Neon_TextWidth(*f, nfTipLines()\Value)) : tw = nfMax(tw, Neon_TextWidth(*f, nfTipLines()\Text) + Neon_S(16.0) + vw + Neon_S(18.0))
  Next
  w = tw + Neon_S(22.0) : h = lh * (ListSize(nfTipLines()) + Bool(nfTipHead <> "")) + Neon_S(14.0)
  x = nfTipX + Neon_S(14.0) : If x + w > Util_BaseWidth - Neon_S(6.0) : x = nfTipX - w - Neon_S(14.0) : EndIf
  y = nfClamp(nfTipY - h * 0.5, Neon_S(6.0), nfMax(Util_BaseHeight - h - Neon_S(6.0), Neon_S(6.0)))
  NeonF_Shadow(x, y, w, h, Neon_S(8.0), 3.0)
  NeonF_RoundRect(x, y, w, h, Neon_S(8.0), *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 0.98)
  y + Neon_S(7.0)
  If nfTipHead <> "" : Neon_Text(*f, x + Neon_S(11.0), y, nfTipHead, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB) : y + lh : EndIf
  ForEach nfTipLines()
    NeonF_ChartColor(nfTipLines()\Slot, @r, @g, @b)
    NeonF_RoundRect(x + Neon_S(11.0), y + lh * 0.5 - Neon_S(6.0), Neon_S(9.0), Neon_S(9.0), Neon_S(2.5), r, g, b)
    Neon_Text(*f, x + Neon_S(27.0), y, nfTipLines()\Text, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    Neon_TextRight(*f, x + w - Neon_S(11.0), y, nfTipLines()\Value, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    y + lh
  Next
EndProcedure

; A chart with one axis for its values. Labels are the names along it, "|" between them; MinV = MaxV lets it find the
; range itself. Give it its series, then end it:
;   NeonF_ChartBegin(1, X, Y, W, H, "Visitors", "Jan|Feb|Mar")
;   NeonF_ChartSeries("2025", #NEONF_CHART_BAR, @Last(0), 3) : NeonF_ChartSeries("2026", #NEONF_CHART_BAR, @This(0), 3)
;   Shown = NeonF_ChartEnd()
Procedure NeonF_ChartBegin(ID.i, X.f, Y.f, W.f, H.f, Title.s = "", Labels.s = "", MinV.f = 0.0, MaxV.f = 0.0, Unit.s = "")
  nfChartOpen = #True : nfChartID = ID : nfChartX = X : nfChartY = Y : nfChartW = W : nfChartH = H
  nfChartTitle = Title : nfChartLabels = Labels : nfChartMin = MinV : nfChartMax = MaxV : nfChartUnit = Unit
  ClearList(nfChartList())
EndProcedure

; *Values: Count floats (.f), one after another; they are read when the chart ends. Slot fixes the colour, -1 takes the
; next. A value that is not a number (NaN()) is a gap.
Procedure NeonF_ChartSeries(Name.s, Kind.i, *Values, Count.i, Slot.i = -1)
  If Not nfChartOpen Or Not *Values Or Count < 1 Or ListSize(nfChartList()) >= 8 : ProcedureReturn : EndIf
  If Slot < 0 : Slot = ListSize(nfChartList()) : EndIf
  AddElement(nfChartList())
  nfChartList()\Name = Name : nfChartList()\Kind = Kind : nfChartList()\Values = *Values : nfChartList()\Count = Count : nfChartList()\Slot = Slot
EndProcedure

; Draws it. Returns the place the pointer is at (0 = the first), -1 when it is elsewhere.
Procedure.i NeonF_ChartEnd()
  If Not nfChartOpen : ProcedureReturn -1 : EndIf
  nfChartOpen = #False : nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme, *f.GLFont = *Neon_FontSmall, *fb.GLFont = *Neon_FontBold
  Protected x.f = nfChartX, y.f = nfChartY, w.f = nfChartW, h.f = nfChartH, lh.f, i.i, n.i, v.f, lo.d, hi.d, any.b, bars.i, barNo.i, zero.b
  If Not *f : *f = *Neon_FontUI : EndIf
  If Not *fb : *fb = *f : EndIf
  If Not *f Or ListSize(nfChartList()) = 0 : ProcedureReturn -1 : EndIf
  lh = *f\LineHeight

  If nfChartTitle <> "" : Neon_Text(*fb, x, y, Neon_FitText(*fb, nfChartTitle, w), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB) : y + *fb\LineHeight + Neon_S(6.0) : EndIf
  Protected r.f, g.f, b.f, lx.f = x
  If ListSize(nfChartList()) > 1
    ForEach nfChartList()
      NeonF_ChartColor(nfChartList()\Slot, @r, @g, @b)
      v = Neon_TextWidth(*f, nfChartList()\Name) + Neon_S(32.0)
      If lx > x And lx + v - Neon_S(16.0) > x + w : lx = x : y + lh + Neon_S(3.0) : EndIf
      NeonF_RoundRect(lx, y + lh * 0.5 - Neon_S(4.0), Neon_S(10.0), Neon_S(10.0), Neon_S(2.5), r, g, b)
      Neon_Text(*f, lx + Neon_S(15.0), y, nfChartList()\Name, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
      lx + v
    Next
    y + lh + Neon_S(8.0)
  EndIf

  ForEach nfChartList()
    If nfChartList()\Count > n : n = nfChartList()\Count : EndIf
    If nfChartList()\Kind = #NEONF_CHART_BAR : bars + 1 : EndIf
    If nfChartList()\Kind <> #NEONF_CHART_LINE : zero = #True : EndIf            ; a bar or an area is read from zero
    For i = 0 To nfChartList()\Count - 1
      v = PeekF(nfChartList()\Values + i * 4)
      If IsNAN(v) Or IsInfinity(v) : Continue : EndIf
      If Not any : lo = v : hi = v : any = #True : EndIf
      If v < lo : lo = v : EndIf
      If v > hi : hi = v : EndIf
    Next
  Next
  If zero : If lo > 0.0 : lo = 0.0 : EndIf : If hi < 0.0 : hi = 0.0 : EndIf : EndIf
  If nfChartMax > nfChartMin : lo = nfChartMin : hi = nfChartMax : EndIf
  If hi - lo < 0.0000001 : hi = lo + 1.0 : EndIf

  Protected bottom.f = nfChartY + h, plotY.f = y + lh * 0.5, plotH.f, stepV.d, first.d, tick.d, tickW.f, ty.f
  If nfChartLabels <> "" : bottom - lh - Neon_S(6.0) : EndIf
  plotH = bottom - plotY
  If plotH < Neon_S(20.0) : ProcedureReturn -1 : EndIf
  stepV = nfNiceStep(hi - lo, Int(plotH / Neon_S(46.0)))
  If nfChartMax <= nfChartMin
    lo = Round(lo / stepV + 0.0000001, #PB_Round_Down) * stepV : hi = Round(hi / stepV - 0.0000001, #PB_Round_Up) * stepV
  EndIf
  first = Round(lo / stepV - 0.0000001, #PB_Round_Up) * stepV
  For i = 0 To 40
    tick = first + i * stepV : If tick > hi + stepV * 0.001 : Break : EndIf
    tickW = nfMax(tickW, Neon_TextWidth(*f, nfChartNumber(tick, stepV) + nfChartUnit))
  Next
  Protected plotX.f = x + tickW + Neon_S(10.0), plotW.f = w - tickW - Neon_S(14.0)
  If plotW < Neon_S(20.0) : ProcedureReturn -1 : EndIf
  For i = 0 To 40
    tick = first + i * stepV : If tick > hi + stepV * 0.001 : Break : EndIf
    ty = Round(plotY + plotH * (1.0 - (tick - lo) / (hi - lo)), #PB_Round_Nearest)
    NeonF_RoundRect(plotX, ty, plotW, nfMax(1.0, Neon_S(1.0)), 0.0, *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, nfLerp(0.35, 0.95, Bool(Abs(tick) < stepV * 0.001)))
    Neon_TextRight(*f, plotX - Neon_S(8.0), ty - lh * 0.5, nfChartNumber(tick, stepV) + nfChartUnit, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Next

  Protected band.f, start.f, hover.i = -1, grow.f = Neon_Animate("nfch:" + Str(nfChartID), 1.0, 7.0, 0.0), over.b
  If bars : band = plotW / n : start = plotX + band * 0.5 : Else : band = plotW / nfMax(n - 1, 1) : start = plotX : EndIf
  If n = 1 And Not bars : start = plotX + plotW * 0.5 : EndIf

  ; Names along the axis, as many as fit side by side
  Protected name.s, widest.f, every.i = 1
  If nfChartLabels <> ""
    For i = 0 To n - 1 : widest = nfMax(widest, Neon_TextWidth(*f, StringField(nfChartLabels, i + 1, "|"))) : Next
    While band * every < widest + Neon_S(10.0) And every < n : every + 1 : Wend
    For i = 0 To n - 1
      If i % every : Continue : EndIf
      name = StringField(nfChartLabels, i + 1, "|") : v = Neon_TextWidth(*f, name)
      Neon_Text(*f, nfClamp(start + i * band - v * 0.5, x, x + w - v), bottom + Neon_S(6.0), name, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
    Next
  EndIf

  ; The pointer, or with the keyboard's focus the arrows
  over = nfCanHit(plotX - Neon_S(4.0), plotY - Neon_S(4.0), plotW + Neon_S(8.0), plotH + Neon_S(8.0))
  If Not NeonF_OverlayBlocksMouse() : nfZone(plotX, plotY, plotW, plotH, Neon_HotKey(67, nfChartID, 0)) : EndIf
  If over
    If Neon_NavOn
      i = nfChartIndex(Str(nfChartID))
      If Neon_KeyCode = #PB_Shortcut_Left : i - 1 : Neon_KeyCode = 0 : ElseIf Neon_KeyCode = #PB_Shortcut_Right : i + 1 : Neon_KeyCode = 0 : EndIf
      hover = i
    Else
      hover = Int(Round((Neon_MX - start) / band, #PB_Round_Nearest))
    EndIf
    If hover < 0 : hover = 0 : EndIf
    If hover >= n : hover = n - 1 : EndIf
    nfChartIndex(Str(nfChartID)) = hover
  EndIf

  If nfAccOn
    ; its numbers, series by series; along it with the arrows each place is spoken as it is reached
    Protected told.s = "", mark.s
    ForEach nfChartList()
      told + nfChartList()\Name + ": "
      For i = 0 To nfChartList()\Count - 1
        If i >= 60 : told + "..." : Break : EndIf
        v = PeekF(nfChartList()\Values + i * 4) : If IsNAN(v) Or IsInfinity(v) : Continue : EndIf
        told + Trim(StringField(nfChartLabels, i + 1, "|") + " " + nfChartNumber(v, nfValueStep(v)) + nfChartUnit) + ", "
      Next
      If hover >= 0 And hover < nfChartList()\Count
        v = PeekF(nfChartList()\Values + hover * 4)
        If Not (IsNAN(v) Or IsInfinity(v)) : mark + ", " + Trim(nfChartList()\Name + " " + nfChartNumber(v, nfValueStep(v)) + nfChartUnit) : EndIf
      EndIf
    Next
    nfSay(#NEONF_ROLE_IMAGE, nfChartTitle, nfChartX, nfChartY, nfChartW, nfChartH, Neon_HotKey(67, nfChartID, 0), #NEONF_IS_READONLY, Left(told, Len(told) - 2))
    If hover >= 0 And Neon_NavOn : nfAccMarked(StringField(nfChartLabels, hover + 1, "|") + mark) : EndIf
  EndIf

  Protected base.f = plotY + plotH * (1.0 - (nfClamp(0.0, lo, hi) - lo) / (hi - lo)), vy.f, px.f, py.f, cx.f, barW.f, group.f, gap.f = Neon_S(2.0), rad.f, was.b
  nfScissorPush(plotX - Neon_S(6.0), plotY - Neon_S(6.0), plotW + Neon_S(12.0), plotH + Neon_S(8.0))
  If hover >= 0
    If bars
      NeonF_RoundRect(start + hover * band - band * 0.5, plotY, band, plotH, 0.0, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.05)
    Else
      NeonF_RoundRect(start + hover * band - Neon_S(0.5), plotY, Neon_S(1.0), plotH, 0.0, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, 0.6)
    EndIf
  EndIf
  ; Bars: thin, side by side with a gap, round where the value is and flat where they stand
  If bars
    barW = nfMin((band * 0.72 - gap * (bars - 1)) / bars, Neon_S(24.0)) : If barW < 1.0 : barW = 1.0 : EndIf
    group = barW * bars + gap * (bars - 1)
    ForEach nfChartList()
      If nfChartList()\Kind <> #NEONF_CHART_BAR : Continue : EndIf
      NeonF_ChartColor(nfChartList()\Slot, @r, @g, @b)
      For i = 0 To nfChartList()\Count - 1
        v = PeekF(nfChartList()\Values + i * 4) : If IsNAN(v) Or IsInfinity(v) : Continue : EndIf
        vy = base + (plotY + plotH * (1.0 - (nfClamp(v, lo, hi) - lo) / (hi - lo)) - base) * grow
        cx = start + i * band - group * 0.5 + barNo * (barW + gap)
        rad = nfMin(Neon_S(4.0), nfMin(barW * 0.5, Abs(vy - base)))
        If vy < base
          NeonF_RoundRect4(cx, vy, barW, base - vy, rad, rad, 0.0, 0.0, r, g, b)
        ElseIf vy > base
          NeonF_RoundRect4(cx, base, barW, vy - base, 0.0, 0.0, rad, rad, r, g, b)
        EndIf
      Next
      barNo + 1
    Next
  EndIf
  ; Areas are a wash, lines run over them
  Protected pass.i
  For pass = 0 To 1
    ForEach nfChartList()
      If nfChartList()\Kind = #NEONF_CHART_BAR Or (pass = 0 And nfChartList()\Kind <> #NEONF_CHART_AREA) : Continue : EndIf
      NeonF_ChartColor(nfChartList()\Slot, @r, @g, @b)
      was = #False
      For i = 0 To nfChartList()\Count - 1
        v = PeekF(nfChartList()\Values + i * 4)
        If IsNAN(v) Or IsInfinity(v) : was = #False : Continue : EndIf
        cx = start + i * band : vy = base + (plotY + plotH * (1.0 - (nfClamp(v, lo, hi) - lo) / (hi - lo)) - base) * grow
        If was
          If pass = 0
            nfDrawQuad(px, plotY, cx - px, plotH, (px + cx) * 0.5, plotY + plotH * 0.5, 12, (cx - px) * 0.5, plotH * 0.5, 0.0, 0.0, 0.0, 0.0,
                       r, g, b, 0.13, 0.0, 0.0, 0.0, 0.0, py - plotY - plotH * 0.5, vy - plotY - plotH * 0.5, base - plotY - plotH * 0.5, 0.0)
          Else
            NeonF_Segment(px, py, cx, vy, Neon_S(2.0), r, g, b)
          EndIf
        ElseIf pass = 1 And nfChartList()\Count = 1
          NeonF_Circle(cx, vy, Neon_S(4.5), r, g, b)
        EndIf
        px = cx : py = vy : was = #True
      Next
    Next
  Next
  If hover >= 0
    ForEach nfChartList()
      If nfChartList()\Kind = #NEONF_CHART_BAR Or hover >= nfChartList()\Count : Continue : EndIf
      v = PeekF(nfChartList()\Values + hover * 4) : If IsNAN(v) Or IsInfinity(v) : Continue : EndIf
      NeonF_ChartColor(nfChartList()\Slot, @r, @g, @b)
      vy = base + (plotY + plotH * (1.0 - (nfClamp(v, lo, hi) - lo) / (hi - lo)) - base) * grow
      NeonF_Circle(start + hover * band, vy, Neon_S(6.5), *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB)
      NeonF_Circle(start + hover * band, vy, Neon_S(4.5), r, g, b)
    Next
  EndIf
  nfScissorPop()

  If hover >= 0
    nfTipBegin(start + hover * band + band * 0.5 * Bool(bars > 0), nfClamp(Neon_MY, plotY, plotY + plotH), StringField(nfChartLabels, hover + 1, "|"))
    ForEach nfChartList()
      If hover >= nfChartList()\Count : Continue : EndIf
      v = PeekF(nfChartList()\Values + hover * 4)
      If IsNAN(v) Or IsInfinity(v) : name = "-" : Else : name = nfChartNumber(v, nfValueStep(v)) + nfChartUnit : EndIf
      nfTipAdd(nfChartList()\Name, name, nfChartList()\Slot)
    Next
  EndIf
  ProcedureReturn hover
EndProcedure

; Parts of a whole. *Values: Count floats, none below 0; Labels their names, "|" between them. More than eight are drawn
; as the first seven and the rest together. Donut leaves the middle free and writes the sum there. Returns the part the
; pointer is on, -1 for none.
Procedure.i NeonF_PieChart(ID.i, X.f, Y.f, W.f, H.f, Title.s, *Values, Count.i, Labels.s, Donut.b = #True, Unit.s = "")
  Protected *T.NeonFTheme = @NeonF_Theme, *f.GLFont = *Neon_FontSmall, *fb.GLFont = *Neon_FontBold
  Protected i.i, n.i = Count, total.d, rest.d, v.d, lh.f, hover.i = -1, name.s, r.f, g.f, b.f
  Protected Dim part.d(7)
  nfEnsureTheme()
  If Not *f : *f = *Neon_FontUI : EndIf
  If Not *fb : *fb = *f : EndIf
  If Not *f Or Not *Values Or Count < 1 : ProcedureReturn -1 : EndIf
  lh = *f\LineHeight
  If n > 8 : n = 8 : EndIf
  For i = 0 To Count - 1
    v = PeekF(*Values + i * 4) : If IsNAN(v) Or v < 0.0 : v = 0.0 : EndIf
    total + v
    If Count > 8 And i >= 7 : rest + v : Else : part(i) = v : EndIf
  Next
  If Count > 8 : part(7) = rest : EndIf
  If Title <> "" : Neon_Text(*fb, X, Y, Neon_FitText(*fb, Title, W), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB) : Y + *fb\LineHeight + Neon_S(8.0) : H - *fb\LineHeight - Neon_S(8.0) : EndIf
  If total <= 0.0 : ProcedureReturn -1 : EndIf

  Protected rad.f = nfMin(H * 0.5, W * 0.29) - Neon_S(4.0), cx.f = X + rad + Neon_S(4.0), cy.f = Y + H * 0.5
  If rad < Neon_S(12.0) : ProcedureReturn -1 : EndIf
  Protected inner.f = 0.0 : If Donut : inner = rad * 0.62 : EndIf
  Protected dx.f = Neon_MX - cx, told.s, dy.f = Neon_MY - cy, dist.f = Sqr(dx * dx + dy * dy), ang.f, from.f = -#PI * 0.5, sweep.f
  Protected grow.f = Neon_Animate("nfpie:" + Str(ID), 1.0, 6.0, 0.0), lift.f, legendX.f = cx + rad + Neon_S(22.0), ly.f = cy - n * (lh + Neon_S(6.0)) * 0.5
  Protected legendW.f = X + W - legendX

  If Neon_MirrorX And Not nbKeepOn : dx = -dx : EndIf              ; its slices go round as they always do
  If nfCanHit(X, Y, W, H)
    If dist <= rad And dist >= inner
      ang = ATan2(dx, dy) + #PI * 0.5 : If ang < 0.0 : ang + 2.0 * #PI : EndIf
      v = 0.0
      For i = 0 To n - 1 : v + part(i) : If ang <= v / total * 2.0 * #PI : hover = i : Break : EndIf : Next
    ElseIf Neon_MX >= legendX And Neon_MY >= ly And Neon_MY < ly + n * (lh + Neon_S(6.0))
      hover = Int((Neon_MY - ly) / (lh + Neon_S(6.0)))
    EndIf
  EndIf
  For i = 0 To n - 1
    sweep = part(i) / total * 2.0 * #PI * grow
    NeonF_ChartColor(i, @r, @g, @b)
    lift = Neon_Animate("nfpie:" + Str(ID) + ":" + Str(i), Bool(hover = i), 18.0, 0.0) * Neon_S(4.0)
    If sweep > 0.0005
      nfDrawQuad(cx - rad - Neon_S(6.0), cy - rad - Neon_S(6.0), (rad + Neon_S(6.0)) * 2.0, (rad + Neon_S(6.0)) * 2.0, cx, cy, 11,
                 rad + lift, rad + lift, 0.0, 0.0, 0.0, 0.0, r, g, b, 1.0, 0.0, 0.0, 0.0, 0.0,
                 inner, from + sweep * 0.5, sweep * 0.5, Neon_S(1.0) * Bool(n > 1))
    EndIf
    from + sweep
    name = StringField(Labels, i + 1, "|") : If Count > 8 And i = 7 : name = NeonF_WordOther : EndIf
    If nfAccOn : told + name + " " + nfChartNumber(part(i), nfValueStep(part(i))) + Unit + " (" + StrD(part(i) / total * 100.0, 1) + "%), " : EndIf
    If legendW > Neon_S(60.0)
      If hover = i : NeonF_RoundRect(legendX - Neon_S(6.0), ly - Neon_S(2.0), legendW + Neon_S(6.0), lh + Neon_S(4.0), Neon_S(6.0), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.08) : EndIf
      NeonF_RoundRect(legendX, ly + lh * 0.5 - Neon_S(4.0), Neon_S(10.0), Neon_S(10.0), Neon_S(2.5), r, g, b)
      Neon_Text(*f, legendX + Neon_S(16.0), ly, Neon_FitText(*f, name, legendW - Neon_S(66.0)), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
      Neon_TextRight(*f, X + W - Neon_S(4.0), ly, StrD(part(i) / total * 100.0, 1) + "%", *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
    EndIf
    If hover = i : nfTipBegin(Neon_MX, Neon_MY, "") : nfTipAdd(name, nfChartNumber(part(i), nfValueStep(part(i))) + Unit, i) : EndIf
    ly + lh + Neon_S(6.0)
  Next
  nfSay(#NEONF_ROLE_IMAGE, Title, X, Y, W, H, 0, #NEONF_IS_READONLY, Left(told, Len(told) - 2))
  If Donut
    Neon_TextCentre(*fb, cx - inner, inner * 2.0, cy - *fb\LineHeight * 0.5, nfChartNumber(total, nfValueStep(total)) + Unit, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf
  ProcedureReturn hover
EndProcedure
