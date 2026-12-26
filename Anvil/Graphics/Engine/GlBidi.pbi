; SPDX-License-Identifier: MIT
; GlBidi.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlBidi.pbi - text that runs from right to left
; ============================================================================
; Included by GlUIChrome.pbi. Needs nothing but PureBasic.
; Hebrew and Arabic are stored in the order they are read and shown from right
; to left, numbers and foreign words among them from left to right; Arabic
; letters join and have up to four forms. Neon_ShownText turns a text into the
; string to draw from left to right, after the Unicode Bidirectional Algorithm
; (UAX #9) without its explicit embeddings, with the joined forms of the
; Arabic Presentation Forms and turned brackets. Vowel marks of a right-to-left
; text are left out of the picture: the fonts here are drawn sign by sign.
; A text without such letters comes back as it is, after one look at it.
; ============================================================================

#nbL = 0 : #nbR = 1 : #nbAL = 2 : #nbEN = 3 : #nbES = 4 : #nbET = 5 : #nbAN = 6 : #nbCS = 7 : #nbNSM = 8 : #nbBN = 9
#nbB = 10 : #nbS = 11 : #nbWS = 12 : #nbON = 13

Structure nbLine Align #PB_Structure_AlignC
  Shown.s                          ; as drawn, from left to right
  Count.i                          ; characters of the text
  ShownCount.i                     ; and of what is drawn: joined signs and left-out marks make it less
  Base.i                           ; 0 = the line runs to the right, 1 = to the left
  Array Level.a(0)                 ; odd = this character runs to the left
  Array ToShown.i(0)               ; where a character is drawn
  Array FromShown.i(0)             ; the first character of a drawn sign
  Array Half.a(0)                  ; 1 = the second character of a joined sign
EndStructure

Global Dim nbClass.a(65535)
Global nbReady.b = #False
Global NewMap nbForm.i()           ; letter -> its place in the table of forms
Global NewMap nbTurn.i()           ; a sign's other side
Global NewMap nbLamAlef.i()
Global NewMap nbLines.nbLine()

Procedure nbStart()
  Protected *p.Unicode = ?NeonBidiRanges, i.i, a.i, b.i, k.i
  If nbReady : ProcedureReturn : EndIf
  nbReady = #True
  While *p < ?NeonBidiRangesEnd
    a = *p\u : *p + 2 : b = *p\u : *p + 2 : k = *p\u : *p + 2
    For i = a To b : nbClass(i) = k : Next
  Wend
  *p = ?NeonBidiForms
  While *p < ?NeonBidiFormsEnd : nbForm(Str(*p\u)) = *p : *p + 10 : Wend
  *p = ?NeonBidiLamAlef
  While *p < ?NeonBidiLamAlefEnd : nbLamAlef(Str(*p\u)) = *p : *p + 6 : Wend
  *p = ?NeonBidiPairs
  While *p < ?NeonBidiPairsEnd
    a = *p\u : *p + 2 : b = *p\u : *p + 2
    nbTurn(Str(a)) = b : nbTurn(Str(b)) = a
  Wend
EndProcedure

; Has it a letter that runs to the left?
Procedure.b nbNeeded(Text.s)
  Protected *p.Character = @Text, c.i
  If Not *p : ProcedureReturn #False : EndIf
  While *p\c
    If *p\c >= $590
      If Not nbReady : nbStart() : EndIf
      c = nbClass(*p\c & $FFFF)
      If c = #nbR Or c = #nbAL Or c = #nbAN : ProcedureReturn #True : EndIf
    EndIf
    *p + SizeOf(Character)
  Wend
  ProcedureReturn #False
EndProcedure

; The form of an Arabic letter: 0 alone, 1 at the end, 2 at the beginning, 3 in the middle; 0 = it has none
Procedure.i nbFormOf(c.i, Which.i)
  If c < $621 Or c > $6FF Or Not FindMapElement(nbForm(), Str(c)) : ProcedureReturn 0 : EndIf
  ProcedureReturn PeekU(nbForm() + 2 + Which * 2)
EndProcedure

; Does it join the letter after it / before it?
Procedure.b nbJoinsNext(c.i)
  ProcedureReturn Bool(c = $640 Or c = $200D Or nbFormOf(c, 2) <> 0)
EndProcedure
Procedure.b nbJoinsBefore(c.i)
  ProcedureReturn Bool(c = $640 Or c = $200D Or nbFormOf(c, 1) <> 0)
EndProcedure

; Base: 0 = to the right, 1 = to the left, -1 = as its first letter that has a direction
Procedure nbMake(Text.s, Base.i, *L.nbLine)
  Protected n.i = Len(Text), i.i, j.i, k.i, c.i, last.i, strong.i, dir.i, t.i, before.i, after.i, other.i, foundE.b, foundO.b, m.i
  nbStart()
  *L\Count = n : *L\ShownCount = 0 : *L\Shown = ""
  Protected size.i = n : If size < 1 : size = 1 : EndIf
  ReDim *L\Level(size) : ReDim *L\ToShown(size) : ReDim *L\FromShown(size) : ReDim *L\Half(size)
  Protected Dim ch.i(size), Dim cl.a(size), Dim was.a(size), Dim order.i(size), Dim glyph.i(size)
  For i = 0 To n - 1
    ch(i) = Asc(Mid(Text, i + 1, 1)) & $FFFF : cl(i) = nbClass(ch(i)) : was(i) = cl(i) : *L\Half(i) = 0
  Next
  If Base < 0
    Base = 0
    For i = 0 To n - 1
      If cl(i) = #nbL : Break : EndIf
      If cl(i) = #nbR Or cl(i) = #nbAL : Base = 1 : Break : EndIf
    Next
  EndIf
  *L\Base = Base
  If n = 0 : ProcedureReturn : EndIf

  ; W1: a mark goes with what it stands on. W2, W3, W7: numbers after what was read before them
  last = Base
  For i = 0 To n - 1
    If cl(i) = #nbNSM Or cl(i) = #nbBN : cl(i) = last : EndIf
    last = cl(i)
  Next
  strong = Base
  For i = 0 To n - 1
    If cl(i) = #nbL Or cl(i) = #nbR Or cl(i) = #nbAL : strong = cl(i) : EndIf
    If cl(i) = #nbEN And strong = #nbAL : cl(i) = #nbAN : EndIf
  Next
  For i = 0 To n - 1 : If cl(i) = #nbAL : cl(i) = #nbR : EndIf : Next
  ; W4: one separator between two numbers belongs to them. W5: so do signs beside one
  For i = 1 To n - 2
    If cl(i) = #nbES And cl(i - 1) = #nbEN And cl(i + 1) = #nbEN : cl(i) = #nbEN
    ElseIf cl(i) = #nbCS And cl(i - 1) = cl(i + 1) And (cl(i - 1) = #nbEN Or cl(i - 1) = #nbAN) : cl(i) = cl(i - 1) : EndIf
  Next
  i = 0
  While i < n
    If cl(i) = #nbET
      j = i : While j < n And cl(j) = #nbET : j + 1 : Wend
      t = #nbON
      If i > 0 : If cl(i - 1) = #nbEN : t = #nbEN : EndIf : EndIf
      If j < n : If cl(j) = #nbEN : t = #nbEN : EndIf : EndIf
      For k = i To j - 1 : cl(k) = t : Next
      i = j
    Else
      i + 1
    EndIf
  Wend
  For i = 0 To n - 1 : If cl(i) = #nbES Or cl(i) = #nbCS : cl(i) = #nbON : EndIf : Next
  strong = Base
  For i = 0 To n - 1
    If cl(i) = #nbL Or cl(i) = #nbR : strong = cl(i) : EndIf
    If cl(i) = #nbEN And strong = #nbL : cl(i) = #nbL : EndIf
  Next

  ; N0: both brackets of a pair go the same way, that of what is in them
  Protected Dim opens.i(63), Dim pairOf.i(size), depth.i = 0
  For i = 0 To n - 1 : pairOf(i) = -1 : Next
  For i = 0 To n - 1
    If cl(i) <> #nbON Or Not FindMapElement(nbTurn(), Str(ch(i))) : Continue : EndIf
    Select ch(i)
      Case '(', '[', '{', $2045, $207D, $208D, $2329, $3008, $300A, $300C, $300E, $3010, $3014, $3016, $FF08, $FF3B, $FF5B, $FF5F, $FF62, $27E8, $27EA
        If depth > 62 : Break : EndIf
        opens(depth) = i : depth + 1
      Case ')', ']', '}', $2046, $207E, $208E, $232A, $3009, $300B, $300D, $300F, $3011, $3015, $3017, $FF09, $FF3D, $FF5D, $FF60, $FF63, $27E9, $27EB
        For j = depth - 1 To 0 Step -1
          If ch(opens(j)) = nbTurn() : pairOf(opens(j)) = i : depth = j : Break : EndIf
        Next
    EndSelect
  Next
  For i = 0 To n - 1
    If pairOf(i) < 0 : Continue : EndIf
    foundE = #False : foundO = #False
    For j = i + 1 To pairOf(i) - 1
      t = cl(j) : If t = #nbEN Or t = #nbAN : t = #nbR : EndIf
      If t = Base : foundE = #True : Break : ElseIf t = 1 - Base : foundO = #True : EndIf
    Next
    dir = -1
    If foundE
      dir = Base
    ElseIf foundO
      other = Base
      For j = i - 1 To 0 Step -1
        t = cl(j) : If t = #nbEN Or t = #nbAN : t = #nbR : EndIf
        If t = #nbL Or t = #nbR : other = t : Break : EndIf
      Next
      If other = 1 - Base : dir = other : Else : dir = Base : EndIf
    EndIf
    If dir >= 0
      cl(i) = dir : cl(pairOf(i)) = dir
      For k = 0 To 1                                              ; marks on a bracket go with it
        j = i + 1 : If k : j = pairOf(i) + 1 : EndIf
        While j < n And was(j) = #nbNSM : cl(j) = dir : j + 1 : Wend
      Next
    EndIf
  Next

  ; N1, N2: what has no direction takes that of its neighbours when they agree, else the line's
  i = 0
  While i < n
    If cl(i) >= #nbB Or cl(i) = #nbON
      j = i : While j < n And cl(j) >= #nbB : j + 1 : Wend
      before = Base : after = Base
      If i > 0 : before = cl(i - 1) : If before = #nbEN Or before = #nbAN : before = #nbR : EndIf : EndIf
      If j < n : after = cl(j) : If after = #nbEN Or after = #nbAN : after = #nbR : EndIf : EndIf
      t = Base : If before = after : t = before : EndIf
      For k = i To j - 1 : cl(k) = t : Next
      i = j
    Else
      i + 1
    EndIf
  Wend
  ; I1, I2, L1
  For i = 0 To n - 1
    Select cl(i)
      Case #nbL  : *L\Level(i) = Base * 2
      Case #nbR  : *L\Level(i) = 1
      Default    : *L\Level(i) = 2
    EndSelect
  Next
  For i = n - 1 To 0 Step -1
    If was(i) = #nbWS Or was(i) = #nbS Or was(i) = #nbB Or was(i) = #nbBN : *L\Level(i) = Base : Else : Break : EndIf
  Next
  For i = 0 To n - 1
    If was(i) = #nbS Or was(i) = #nbB
      *L\Level(i) = Base
      For j = i - 1 To 0 Step -1 : If was(j) = #nbWS Or was(j) = #nbBN : *L\Level(j) = Base : Else : Break : EndIf : Next
    EndIf
  Next

  ; Arabic letters join. glyph: what is drawn, -1 = nothing of its own
  last = 0
  For i = 0 To n - 1
    glyph(i) = ch(i)
    If was(i) = #nbNSM
      If *L\Level(i) & 1 : glyph(i) = -1 : EndIf
      Continue
    EndIf
    If was(i) = #nbBN And (*L\Level(i) & 1 Or ch(i) = $200D Or ch(i) = $200C Or ch(i) = $200E Or ch(i) = $200F) : glyph(i) = -1 : last = ch(i) : Continue : EndIf
    If *L\Half(i) : last = ch(i) : Continue : EndIf
    If nbFormOf(ch(i), 0) Or nbFormOf(ch(i), 1)
      before = Bool(nbJoinsNext(last) And nbJoinsBefore(ch(i)))
      j = i + 1 : While j < n And was(j) = #nbNSM : j + 1 : Wend
      If ch(i) = $644 And j < n And FindMapElement(nbLamAlef(), Str(ch(j)))
        glyph(i) = PeekU(nbLamAlef() + 2 + before * 2) : glyph(j) = -1 : *L\Half(j) = 1
      Else
        after = 0 : If j < n : after = Bool(nbJoinsNext(ch(i)) And nbJoinsBefore(ch(j))) : EndIf
        t = nbFormOf(ch(i), Bool(before) + after * 2) : If t : glyph(i) = t : EndIf
      EndIf
    EndIf
    last = ch(i)
  Next
  For i = 0 To n - 1 : If *L\Half(i) : glyph(i) = -1 : EndIf : Next

  ; L2: runs to the left are turned, from the highest level down
  For i = 0 To n - 1 : order(i) = i : Next
  For k = 2 To 1 Step -1
    i = 0
    While i < n
      If *L\Level(order(i)) >= k
        j = i : While j < n And *L\Level(order(j)) >= k : j + 1 : Wend
        For m = 0 To (j - i) / 2 - 1 : Swap order(i + m), order(j - 1 - m) : Next
        i = j
      Else
        i + 1
      EndIf
    Wend
  Next

  ; What is drawn, and where every character went
  Protected *out = AllocateMemory((n + 1) * SizeOf(Character)), v.i = 0
  If Not *out : *L\Shown = Text : ProcedureReturn : EndIf
  For i = 0 To n - 1 : *L\ToShown(i) = -1 : Next
  For i = 0 To n - 1
    j = order(i) : c = glyph(j) : If c < 0 : Continue : EndIf
    ; the two halves of a character beyond $FFFF keep their order
    If i < n - 1 And c >= $DC00 And c <= $DFFF
      If order(i + 1) = j - 1 And ch(j - 1) >= $D800 And ch(j - 1) <= $DBFF
        PokeC(*out + v * SizeOf(Character), ch(j - 1)) : *L\ToShown(j - 1) = v : *L\FromShown(v) = j - 1 : v + 1
        PokeC(*out + v * SizeOf(Character), c) : *L\ToShown(j) = v : *L\FromShown(v) = j : v + 1
        i + 1 : Continue
      EndIf
    EndIf
    If *L\Level(j) & 1 : If FindMapElement(nbTurn(), Str(c)) : c = nbTurn() : EndIf : EndIf
    PokeC(*out + v * SizeOf(Character), c)
    *L\ToShown(j) = v : *L\FromShown(v) = j : v + 1
  Next
  *L\ShownCount = v : *L\Shown = nahPiece(*out, v)
  FreeMemory(*out)
  last = 0
  For i = 0 To n - 1                                              ; a mark, or the alef of a lam-alef, is where its letter is
    If *L\ToShown(i) < 0 : *L\ToShown(i) = last : Else : last = *L\ToShown(i) : EndIf
  Next
EndProcedure

Global Neon_MirrorX.b = #False     ; the canvas is turned round from right to left (Neon_RightToLeft)
Global nbKeepOn.b = #False, nbKeepShift.f = 0.0      ; a part of it that keeps its own direction, only moved

; The line for a text, made once
Procedure.i nbFor(Text.s, Base.i)
  Protected key.s = Str(Base) + ":" + Text
  If FindMapElement(nbLines(), key) : ProcedureReturn @nbLines() : EndIf
  If MapSize(nbLines()) > 2000 : ClearMap(nbLines()) : EndIf
  AddMapElement(nbLines(), key) : nbMake(Text, Base, @nbLines())
  ProcedureReturn @nbLines()
EndProcedure

; ----------------------------------------------------------------------------
; Turns the whole canvas round for a language that is read from right to left: every shape, text, clip and the pointer
; change sides, texts and pictures themselves do not. Call it between two frames.
Procedure Neon_RightToLeft(State.b)
  Neon_MirrorX = State : nbKeepOn = #False : nbKeepShift = 0.0
EndProcedure

; Text as the string to draw from left to right. A text without Hebrew or Arabic letters comes back unchanged.
Procedure.s Neon_ShownText(Text.s)
  Protected *L.nbLine
  If Not nbNeeded(Text) : ProcedureReturn Text : EndIf
  If nbKeepOn : *L = nbFor(Text, -1) : Else : *L = nbFor(Text, Neon_MirrorX) : EndIf
  ProcedureReturn *L\Shown
EndProcedure

; Its width as drawn: joined letters are narrower than single ones.
Procedure.f Neon_TextWidth(*Font.GLFont, Text.s)
  ProcedureReturn GetGLTextWidth(*Font, Neon_ShownText(Text))
EndProcedure

; Where something X to X + W on the canvas is drawn from
Procedure.f nbX(X.f, W.f)
  If Not Neon_MirrorX : ProcedureReturn X : EndIf
  If nbKeepOn : ProcedureReturn X + nbKeepShift : EndIf
  ProcedureReturn Util_BaseWidth - X - W
EndProcedure

DataSection
  ; first, last, class - of every character that is not left-to-right (Unicode 15.1.0)
  NeonBidiRanges:
  Data.u $0000, $0008, $0009, $0009, $0009, $000B, $000A, $000A, $000A, $000B, $000B, $000B
  Data.u $000C, $000C, $000C, $000D, $000D, $000A, $000E, $001B, $0009, $001C, $001E, $000A
  Data.u $001F, $001F, $000B, $0020, $0020, $000C, $0021, $0022, $000D, $0023, $0025, $0005
  Data.u $0026, $002A, $000D, $002B, $002B, $0004, $002C, $002C, $0007, $002D, $002D, $0004
  Data.u $002E, $002F, $0007, $0030, $0039, $0003, $003A, $003A, $0007, $003B, $0040, $000D
  Data.u $005B, $0060, $000D, $007B, $007E, $000D, $007F, $0084, $0009, $0085, $0085, $000A
  Data.u $0086, $009F, $0009, $00A0, $00A0, $0007, $00A1, $00A1, $000D, $00A2, $00A5, $0005
  Data.u $00A6, $00A9, $000D, $00AB, $00AC, $000D, $00AD, $00AD, $0009, $00AE, $00AF, $000D
  Data.u $00B0, $00B1, $0005, $00B2, $00B3, $0003, $00B4, $00B4, $000D, $00B6, $00B8, $000D
  Data.u $00B9, $00B9, $0003, $00BB, $00BF, $000D, $00D7, $00D7, $000D, $00F7, $00F7, $000D
  Data.u $02B9, $02BA, $000D, $02C2, $02CF, $000D, $02D2, $02DF, $000D, $02E5, $02ED, $000D
  Data.u $02EF, $02FF, $000D, $0300, $036F, $0008, $0374, $0375, $000D, $037E, $037E, $000D
  Data.u $0384, $0385, $000D, $0387, $0387, $000D, $03F6, $03F6, $000D, $0483, $0489, $0008
  Data.u $058A, $058A, $000D, $058D, $058E, $000D, $058F, $058F, $0005, $0590, $0590, $0001
  Data.u $0591, $05BD, $0008, $05BE, $05BE, $0001, $05BF, $05BF, $0008, $05C0, $05C0, $0001
  Data.u $05C1, $05C2, $0008, $05C3, $05C3, $0001, $05C4, $05C5, $0008, $05C6, $05C6, $0001
  Data.u $05C7, $05C7, $0008, $05C8, $05FF, $0001, $0600, $0605, $0006, $0606, $0607, $000D
  Data.u $0608, $0608, $0002, $0609, $060A, $0005, $060B, $060B, $0002, $060C, $060C, $0007
  Data.u $060D, $060D, $0002, $060E, $060F, $000D, $0610, $061A, $0008, $061B, $064A, $0002
  Data.u $064B, $065F, $0008, $0660, $0669, $0006, $066A, $066A, $0005, $066B, $066C, $0006
  Data.u $066D, $066F, $0002, $0670, $0670, $0008, $0671, $06D5, $0002, $06D6, $06DC, $0008
  Data.u $06DD, $06DD, $0006, $06DE, $06DE, $000D, $06DF, $06E4, $0008, $06E5, $06E6, $0002
  Data.u $06E7, $06E8, $0008, $06E9, $06E9, $000D, $06EA, $06ED, $0008, $06EE, $06EF, $0002
  Data.u $06F0, $06F9, $0003, $06FA, $0710, $0002, $0711, $0711, $0008, $0712, $072F, $0002
  Data.u $0730, $074A, $0008, $074B, $07A5, $0002, $07A6, $07B0, $0008, $07B1, $07BF, $0002
  Data.u $07C0, $07EA, $0001, $07EB, $07F3, $0008, $07F4, $07F5, $0001, $07F6, $07F9, $000D
  Data.u $07FA, $07FC, $0001, $07FD, $07FD, $0008, $07FE, $0815, $0001, $0816, $0819, $0008
  Data.u $081A, $081A, $0001, $081B, $0823, $0008, $0824, $0824, $0001, $0825, $0827, $0008
  Data.u $0828, $0828, $0001, $0829, $082D, $0008, $082E, $0858, $0001, $0859, $085B, $0008
  Data.u $085C, $085F, $0001, $0860, $088F, $0002, $0890, $0891, $0006, $0892, $0897, $0002
  Data.u $0898, $089F, $0008, $08A0, $08C9, $0002, $08CA, $08E1, $0008, $08E2, $08E2, $0006
  Data.u $08E3, $0902, $0008, $093A, $093A, $0008, $093C, $093C, $0008, $0941, $0948, $0008
  Data.u $094D, $094D, $0008, $0951, $0957, $0008, $0962, $0963, $0008, $0981, $0981, $0008
  Data.u $09BC, $09BC, $0008, $09C1, $09C4, $0008, $09CD, $09CD, $0008, $09E2, $09E3, $0008
  Data.u $09F2, $09F3, $0005, $09FB, $09FB, $0005, $09FE, $09FE, $0008, $0A01, $0A02, $0008
  Data.u $0A3C, $0A3C, $0008, $0A41, $0A42, $0008, $0A47, $0A48, $0008, $0A4B, $0A4D, $0008
  Data.u $0A51, $0A51, $0008, $0A70, $0A71, $0008, $0A75, $0A75, $0008, $0A81, $0A82, $0008
  Data.u $0ABC, $0ABC, $0008, $0AC1, $0AC5, $0008, $0AC7, $0AC8, $0008, $0ACD, $0ACD, $0008
  Data.u $0AE2, $0AE3, $0008, $0AF1, $0AF1, $0005, $0AFA, $0AFF, $0008, $0B01, $0B01, $0008
  Data.u $0B3C, $0B3C, $0008, $0B3F, $0B3F, $0008, $0B41, $0B44, $0008, $0B4D, $0B4D, $0008
  Data.u $0B55, $0B56, $0008, $0B62, $0B63, $0008, $0B82, $0B82, $0008, $0BC0, $0BC0, $0008
  Data.u $0BCD, $0BCD, $0008, $0BF3, $0BF8, $000D, $0BF9, $0BF9, $0005, $0BFA, $0BFA, $000D
  Data.u $0C00, $0C00, $0008, $0C04, $0C04, $0008, $0C3C, $0C3C, $0008, $0C3E, $0C40, $0008
  Data.u $0C46, $0C48, $0008, $0C4A, $0C4D, $0008, $0C55, $0C56, $0008, $0C62, $0C63, $0008
  Data.u $0C78, $0C7E, $000D, $0C81, $0C81, $0008, $0CBC, $0CBC, $0008, $0CCC, $0CCD, $0008
  Data.u $0CE2, $0CE3, $0008, $0D00, $0D01, $0008, $0D3B, $0D3C, $0008, $0D41, $0D44, $0008
  Data.u $0D4D, $0D4D, $0008, $0D62, $0D63, $0008, $0D81, $0D81, $0008, $0DCA, $0DCA, $0008
  Data.u $0DD2, $0DD4, $0008, $0DD6, $0DD6, $0008, $0E31, $0E31, $0008, $0E34, $0E3A, $0008
  Data.u $0E3F, $0E3F, $0005, $0E47, $0E4E, $0008, $0EB1, $0EB1, $0008, $0EB4, $0EBC, $0008
  Data.u $0EC8, $0ECE, $0008, $0F18, $0F19, $0008, $0F35, $0F35, $0008, $0F37, $0F37, $0008
  Data.u $0F39, $0F39, $0008, $0F3A, $0F3D, $000D, $0F71, $0F7E, $0008, $0F80, $0F84, $0008
  Data.u $0F86, $0F87, $0008, $0F8D, $0F97, $0008, $0F99, $0FBC, $0008, $0FC6, $0FC6, $0008
  Data.u $102D, $1030, $0008, $1032, $1037, $0008, $1039, $103A, $0008, $103D, $103E, $0008
  Data.u $1058, $1059, $0008, $105E, $1060, $0008, $1071, $1074, $0008, $1082, $1082, $0008
  Data.u $1085, $1086, $0008, $108D, $108D, $0008, $109D, $109D, $0008, $135D, $135F, $0008
  Data.u $1390, $1399, $000D, $1400, $1400, $000D, $1680, $1680, $000C, $169B, $169C, $000D
  Data.u $1712, $1714, $0008, $1732, $1733, $0008, $1752, $1753, $0008, $1772, $1773, $0008
  Data.u $17B4, $17B5, $0008, $17B7, $17BD, $0008, $17C6, $17C6, $0008, $17C9, $17D3, $0008
  Data.u $17DB, $17DB, $0005, $17DD, $17DD, $0008, $17F0, $17F9, $000D, $1800, $180A, $000D
  Data.u $180B, $180D, $0008, $180E, $180E, $0009, $180F, $180F, $0008, $1885, $1886, $0008
  Data.u $18A9, $18A9, $0008, $1920, $1922, $0008, $1927, $1928, $0008, $1932, $1932, $0008
  Data.u $1939, $193B, $0008, $1940, $1940, $000D, $1944, $1945, $000D, $19DE, $19FF, $000D
  Data.u $1A17, $1A18, $0008, $1A1B, $1A1B, $0008, $1A56, $1A56, $0008, $1A58, $1A5E, $0008
  Data.u $1A60, $1A60, $0008, $1A62, $1A62, $0008, $1A65, $1A6C, $0008, $1A73, $1A7C, $0008
  Data.u $1A7F, $1A7F, $0008, $1AB0, $1ACE, $0008, $1B00, $1B03, $0008, $1B34, $1B34, $0008
  Data.u $1B36, $1B3A, $0008, $1B3C, $1B3C, $0008, $1B42, $1B42, $0008, $1B6B, $1B73, $0008
  Data.u $1B80, $1B81, $0008, $1BA2, $1BA5, $0008, $1BA8, $1BA9, $0008, $1BAB, $1BAD, $0008
  Data.u $1BE6, $1BE6, $0008, $1BE8, $1BE9, $0008, $1BED, $1BED, $0008, $1BEF, $1BF1, $0008
  Data.u $1C2C, $1C33, $0008, $1C36, $1C37, $0008, $1CD0, $1CD2, $0008, $1CD4, $1CE0, $0008
  Data.u $1CE2, $1CE8, $0008, $1CED, $1CED, $0008, $1CF4, $1CF4, $0008, $1CF8, $1CF9, $0008
  Data.u $1DC0, $1DFF, $0008, $1FBD, $1FBD, $000D, $1FBF, $1FC1, $000D, $1FCD, $1FCF, $000D
  Data.u $1FDD, $1FDF, $000D, $1FED, $1FEF, $000D, $1FFD, $1FFE, $000D, $2000, $200A, $000C
  Data.u $200B, $200D, $0009, $200F, $200F, $0001, $2010, $2027, $000D, $2028, $2028, $000C
  Data.u $2029, $2029, $000A, $202A, $202E, $0009, $202F, $202F, $0007, $2030, $2034, $0005
  Data.u $2035, $2043, $000D, $2044, $2044, $0007, $2045, $205E, $000D, $205F, $205F, $000C
  Data.u $2060, $2064, $0009, $2066, $206F, $0009, $2070, $2070, $0003, $2074, $2079, $0003
  Data.u $207A, $207B, $0004, $207C, $207E, $000D, $2080, $2089, $0003, $208A, $208B, $0004
  Data.u $208C, $208E, $000D, $20A0, $20C0, $0005, $20D0, $20F0, $0008, $2100, $2101, $000D
  Data.u $2103, $2106, $000D, $2108, $2109, $000D, $2114, $2114, $000D, $2116, $2118, $000D
  Data.u $211E, $2123, $000D, $2125, $2125, $000D, $2127, $2127, $000D, $2129, $2129, $000D
  Data.u $212E, $212E, $0005, $213A, $213B, $000D, $2140, $2144, $000D, $214A, $214D, $000D
  Data.u $2150, $215F, $000D, $2189, $218B, $000D, $2190, $2211, $000D, $2212, $2212, $0004
  Data.u $2213, $2213, $0005, $2214, $2335, $000D, $237B, $2394, $000D, $2396, $2426, $000D
  Data.u $2440, $244A, $000D, $2460, $2487, $000D, $2488, $249B, $0003, $24EA, $26AB, $000D
  Data.u $26AD, $27FF, $000D, $2900, $2B73, $000D, $2B76, $2B95, $000D, $2B97, $2BFF, $000D
  Data.u $2CE5, $2CEA, $000D, $2CEF, $2CF1, $0008, $2CF9, $2CFF, $000D, $2D7F, $2D7F, $0008
  Data.u $2DE0, $2DFF, $0008, $2E00, $2E5D, $000D, $2E80, $2E99, $000D, $2E9B, $2EF3, $000D
  Data.u $2F00, $2FD5, $000D, $2FF0, $2FFF, $000D, $3000, $3000, $000C, $3001, $3004, $000D
  Data.u $3008, $3020, $000D, $302A, $302D, $0008, $3030, $3030, $000D, $3036, $3037, $000D
  Data.u $303D, $303F, $000D, $3099, $309A, $0008, $309B, $309C, $000D, $30A0, $30A0, $000D
  Data.u $30FB, $30FB, $000D, $31C0, $31E3, $000D, $31EF, $31EF, $000D, $321D, $321E, $000D
  Data.u $3250, $325F, $000D, $327C, $327E, $000D, $32B1, $32BF, $000D, $32CC, $32CF, $000D
  Data.u $3377, $337A, $000D, $33DE, $33DF, $000D, $33FF, $33FF, $000D, $4DC0, $4DFF, $000D
  Data.u $A490, $A4C6, $000D, $A60D, $A60F, $000D, $A66F, $A672, $0008, $A673, $A673, $000D
  Data.u $A674, $A67D, $0008, $A67E, $A67F, $000D, $A69E, $A69F, $0008, $A6F0, $A6F1, $0008
  Data.u $A700, $A721, $000D, $A788, $A788, $000D, $A802, $A802, $0008, $A806, $A806, $0008
  Data.u $A80B, $A80B, $0008, $A825, $A826, $0008, $A828, $A82B, $000D, $A82C, $A82C, $0008
  Data.u $A838, $A839, $0005, $A874, $A877, $000D, $A8C4, $A8C5, $0008, $A8E0, $A8F1, $0008
  Data.u $A8FF, $A8FF, $0008, $A926, $A92D, $0008, $A947, $A951, $0008, $A980, $A982, $0008
  Data.u $A9B3, $A9B3, $0008, $A9B6, $A9B9, $0008, $A9BC, $A9BD, $0008, $A9E5, $A9E5, $0008
  Data.u $AA29, $AA2E, $0008, $AA31, $AA32, $0008, $AA35, $AA36, $0008, $AA43, $AA43, $0008
  Data.u $AA4C, $AA4C, $0008, $AA7C, $AA7C, $0008, $AAB0, $AAB0, $0008, $AAB2, $AAB4, $0008
  Data.u $AAB7, $AAB8, $0008, $AABE, $AABF, $0008, $AAC1, $AAC1, $0008, $AAEC, $AAED, $0008
  Data.u $AAF6, $AAF6, $0008, $AB6A, $AB6B, $000D, $ABE5, $ABE5, $0008, $ABE8, $ABE8, $0008
  Data.u $ABED, $ABED, $0008, $D83C, $D83E, $000D, $DC00, $DFFF, $000D, $FB1D, $FB1D, $0001
  Data.u $FB1E, $FB1E, $0008, $FB1F, $FB28, $0001, $FB29, $FB29, $0004, $FB2A, $FB4F, $0001
  Data.u $FB50, $FD3D, $0002, $FD3E, $FD4F, $000D, $FD50, $FDCE, $0002, $FDCF, $FDCF, $000D
  Data.u $FDF0, $FDFC, $0002, $FDFD, $FDFF, $000D, $FE00, $FE0F, $0008, $FE10, $FE19, $000D
  Data.u $FE20, $FE2F, $0008, $FE30, $FE4F, $000D, $FE50, $FE50, $0007, $FE51, $FE51, $000D
  Data.u $FE52, $FE52, $0007, $FE54, $FE54, $000D, $FE55, $FE55, $0007, $FE56, $FE5E, $000D
  Data.u $FE5F, $FE5F, $0005, $FE60, $FE61, $000D, $FE62, $FE63, $0004, $FE64, $FE66, $000D
  Data.u $FE68, $FE68, $000D, $FE69, $FE6A, $0005, $FE6B, $FE6B, $000D, $FE70, $FEFE, $0002
  Data.u $FEFF, $FEFF, $0009, $FF01, $FF02, $000D, $FF03, $FF05, $0005, $FF06, $FF0A, $000D
  Data.u $FF0B, $FF0B, $0004, $FF0C, $FF0C, $0007, $FF0D, $FF0D, $0004, $FF0E, $FF0F, $0007
  Data.u $FF10, $FF19, $0003, $FF1A, $FF1A, $0007, $FF1B, $FF20, $000D, $FF3B, $FF40, $000D
  Data.u $FF5B, $FF65, $000D, $FFE0, $FFE1, $0005, $FFE2, $FFE4, $000D, $FFE5, $FFE6, $0005
  Data.u $FFE8, $FFEE, $000D, $FFF9, $FFFD, $000D
  NeonBidiRangesEnd:
  ; letter, alone, at the end, at the beginning, in the middle of a word (0 = it has no such form)
  NeonBidiForms:
  Data.u $0621, $FE80, $0000, $0000, $0000, $0622, $FE81, $FE82, $0000, $0000
  Data.u $0623, $FE83, $FE84, $0000, $0000, $0624, $FE85, $FE86, $0000, $0000
  Data.u $0625, $FE87, $FE88, $0000, $0000, $0626, $FE89, $FE8A, $FE8B, $FE8C
  Data.u $0627, $FE8D, $FE8E, $0000, $0000, $0628, $FE8F, $FE90, $FE91, $FE92
  Data.u $0629, $FE93, $FE94, $0000, $0000, $062A, $FE95, $FE96, $FE97, $FE98
  Data.u $062B, $FE99, $FE9A, $FE9B, $FE9C, $062C, $FE9D, $FE9E, $FE9F, $FEA0
  Data.u $062D, $FEA1, $FEA2, $FEA3, $FEA4, $062E, $FEA5, $FEA6, $FEA7, $FEA8
  Data.u $062F, $FEA9, $FEAA, $0000, $0000, $0630, $FEAB, $FEAC, $0000, $0000
  Data.u $0631, $FEAD, $FEAE, $0000, $0000, $0632, $FEAF, $FEB0, $0000, $0000
  Data.u $0633, $FEB1, $FEB2, $FEB3, $FEB4, $0634, $FEB5, $FEB6, $FEB7, $FEB8
  Data.u $0635, $FEB9, $FEBA, $FEBB, $FEBC, $0636, $FEBD, $FEBE, $FEBF, $FEC0
  Data.u $0637, $FEC1, $FEC2, $FEC3, $FEC4, $0638, $FEC5, $FEC6, $FEC7, $FEC8
  Data.u $0639, $FEC9, $FECA, $FECB, $FECC, $063A, $FECD, $FECE, $FECF, $FED0
  Data.u $0641, $FED1, $FED2, $FED3, $FED4, $0642, $FED5, $FED6, $FED7, $FED8
  Data.u $0643, $FED9, $FEDA, $FEDB, $FEDC, $0644, $FEDD, $FEDE, $FEDF, $FEE0
  Data.u $0645, $FEE1, $FEE2, $FEE3, $FEE4, $0646, $FEE5, $FEE6, $FEE7, $FEE8
  Data.u $0647, $FEE9, $FEEA, $FEEB, $FEEC, $0648, $FEED, $FEEE, $0000, $0000
  Data.u $0649, $FEEF, $FEF0, $FBE8, $FBE9, $064A, $FEF1, $FEF2, $FEF3, $FEF4
  Data.u $0671, $FB50, $FB51, $0000, $0000, $0677, $FBDD, $0000, $0000, $0000
  Data.u $0679, $FB66, $FB67, $FB68, $FB69, $067A, $FB5E, $FB5F, $FB60, $FB61
  Data.u $067B, $FB52, $FB53, $FB54, $FB55, $067E, $FB56, $FB57, $FB58, $FB59
  Data.u $067F, $FB62, $FB63, $FB64, $FB65, $0680, $FB5A, $FB5B, $FB5C, $FB5D
  Data.u $0683, $FB76, $FB77, $FB78, $FB79, $0684, $FB72, $FB73, $FB74, $FB75
  Data.u $0686, $FB7A, $FB7B, $FB7C, $FB7D, $0687, $FB7E, $FB7F, $FB80, $FB81
  Data.u $0688, $FB88, $FB89, $0000, $0000, $068C, $FB84, $FB85, $0000, $0000
  Data.u $068D, $FB82, $FB83, $0000, $0000, $068E, $FB86, $FB87, $0000, $0000
  Data.u $0691, $FB8C, $FB8D, $0000, $0000, $0698, $FB8A, $FB8B, $0000, $0000
  Data.u $06A4, $FB6A, $FB6B, $FB6C, $FB6D, $06A6, $FB6E, $FB6F, $FB70, $FB71
  Data.u $06A9, $FB8E, $FB8F, $FB90, $FB91, $06AD, $FBD3, $FBD4, $FBD5, $FBD6
  Data.u $06AF, $FB92, $FB93, $FB94, $FB95, $06B1, $FB9A, $FB9B, $FB9C, $FB9D
  Data.u $06B3, $FB96, $FB97, $FB98, $FB99, $06BA, $FB9E, $FB9F, $0000, $0000
  Data.u $06BB, $FBA0, $FBA1, $FBA2, $FBA3, $06BE, $FBAA, $FBAB, $FBAC, $FBAD
  Data.u $06C0, $FBA4, $FBA5, $0000, $0000, $06C1, $FBA6, $FBA7, $FBA8, $FBA9
  Data.u $06C5, $FBE0, $FBE1, $0000, $0000, $06C6, $FBD9, $FBDA, $0000, $0000
  Data.u $06C7, $FBD7, $FBD8, $0000, $0000, $06C8, $FBDB, $FBDC, $0000, $0000
  Data.u $06C9, $FBE2, $FBE3, $0000, $0000, $06CB, $FBDE, $FBDF, $0000, $0000
  Data.u $06CC, $FBFC, $FBFD, $FBFE, $FBFF, $06D0, $FBE4, $FBE5, $FBE6, $FBE7
  Data.u $06D2, $FBAE, $FBAF, $0000, $0000, $06D3, $FBB0, $FBB1, $0000, $0000
  NeonBidiFormsEnd:
  ; lam and one of these make one sign: alef, alone, at the end
  NeonBidiLamAlef:
  Data.u $0622, $FEF5, $FEF6, $0623, $FEF7, $FEF8, $0625, $FEF9, $FEFA, $0627, $FEFB, $FEFC
  NeonBidiLamAlefEnd:
  ; signs that turn round, in pairs
  NeonBidiPairs:
  Data.u $0028, $0029, $005B, $005D, $007B, $007D, $003C, $003E, $00AB, $00BB, $2039, $203A
  Data.u $2045, $2046, $207D, $207E, $208D, $208E, $2264, $2265, $3008, $3009, $300A, $300B
  Data.u $300C, $300D, $300E, $300F, $3010, $3011, $3014, $3015, $3016, $3017, $FF08, $FF09
  Data.u $FF3B, $FF3D, $FF5B, $FF5D, $FF1C, $FF1E, $FF5F, $FF60, $FF62, $FF63, $27E8, $27E9
  Data.u $27EA, $27EB
  NeonBidiPairsEnd:
EndDataSection
