; SPDX-License-Identifier: MIT
; ======================================================================
;  WHAT THE ENGINE'S UI DRAWS WITH, AND WHERE ITS INPUT COMES FROM
; ======================================================================
;  Included after the engine's files; anvil_host.pbi says what this is.
;
;  A frame is written down first and drawn at its end. New letters have to be
;  made before a frame begins on the graphics unit, and a kit whose widgets
;  draw as they are called learns only on the way which letters it needs. So
;  shapes, texts and clips go into a list, NeonApp_FrameEnd sees to the
;  letters and then sends the list: every run of shapes is one request.
;
;  THE LIST IS SENT IN LONG RUNS. A kit draws a card, its title, the next card,
;  its title: shape, text, shape, text. Each change from one to the other is a
;  change of program for the graphics unit, about 25 microseconds on the
;  Raspberry Pi 4, and a frame had some 290 of them. Two things that do not
;  touch may be drawn in either order, so each shape and text joins the
;  earliest run of its kind that does not come before something it lies on -
;  texts of one font and color are a kind. What lies on what is asked of a
;  grid: things in one cell count as touching. A clip ends the runs; what is
;  clipped keeps its place between what is not.
; ----------------------------------------------------------------------
#NAH_SHAPES = 8192                     ; a frame, as many as the service takes
#NAH_ITEMS = 8192
#NAH_TEXT_BYTES = 262144
#NAH_LINE = 0 : #NAH_SHAPE = 1 : #NAH_TEXT = 2 : #NAH_CLIP = 3 : #NAH_FREE = 4
#NAH_MIRROR = 5 : #NAH_MIRROR_TEXT = 6                         ; a picture of the frame so far, or of one text, the other way round

Structure nahItem Align #PB_Structure_AlignC
  kind.l : count.l                     ; shapes: how many, from first on
  first.i                              ; shapes: the first; a text: where its bytes are
  font.i
  x.f : y.f : w.f : h.f                ; a clip; a text's place
  r.f : g.f : b.f : a.f
EndStructure
Global Dim nahShape.f[#NAH_SHAPES * 32]
Global Dim nahItem.nahItem[#NAH_ITEMS]
Global Dim nahText.a[#NAH_TEXT_BYTES]
Global nahShapes.i, nahItems.i, nahTextAt.i, nahLost.i
#NAH_GRID = 64                         ; cells across and down, at most
#NAH_RUNS = 255                        ; runs between two clips
Global Dim nahCell.w[#NAH_GRID * #NAH_GRID]                    ; the last run that drew in a cell, one more than its number
Global Dim nahRunKind.i[#NAH_RUNS + 1], Dim nahRunCount.i[#NAH_RUNS + 1], Dim nahRunAt.i[#NAH_RUNS + 1], nahRuns.i
Global Dim nahPart.i[#NAH_SHAPES + #NAH_ITEMS]                 ; a part of the frame: a shape's number, or -1 less a text's item
Global Dim nahPartRun.a[#NAH_SHAPES + #NAH_ITEMS], nahParts.i  ; and the run it joined
Global Dim nahOrder.i[#NAH_SHAPES + #NAH_ITEMS]                ; the parts run by run
Global Dim nahSorted.f[#NAH_SHAPES * 32]                       ; the shapes of a run, one after another
Global NewMap nahWarm.i()              ; font and text: the letters are made
Global NewMap nahWidth.f()             ; font and text: how wide
Global nahError.i, nahStep.s = "", nahServices.i, nahClock.i, nahLast.i, nahFonts.i
Global Dim nahFont.GLFont[32]
Global nahBackR.f, nahBackG.f, nahBackB.f
Global NeonApp_Frames.i, NeonApp_ShapeCount.i, NeonApp_TextCount.i, NeonApp_Runs.i, NeonApp_DrawMicros.i
; WHERE A FRAME'S TIME WENT, in microseconds, for the frame that has just ended: the program's own part from
; NeonApp_FrameBegin to NeonApp_FrameEnd, making letters that are new, and then the monitor's - beginning the
; frame, the shapes, the texts, and the end, which draws it and waits for the screen. The last four are only
; taken while NeonApp_Timing is set: they cost a look at the clock for every run of shapes and every text.
; WHERE ANVIL DRAWS ON A CORE OF ITS OWN (NeonApp_Drawing says so) the shapes, the texts and the beginning are what
; handing them over took, and the end is the wait until the frame before is on the display.
Global NeonApp_BuildMicros.i, NeonApp_PrepareMicros.i, NeonApp_BeginMicros.i, NeonApp_ShapeMicros.i, NeonApp_TextMicros.i, NeonApp_EndMicros.i
Global NeonApp_Timing.b, nahFrameAt.i, NeonApp_TextRuns.i
Global nahEvent.NativeInputEvent, nahInput.i, nahMouseX.i = -1, nahMouseY.i = -1, nahMods.i, nahContact.i = -1
Global nahClip.s = ""

Procedure.i nahNoClock()
  ProcedureReturn 0
EndProcedure
Prototype.i nahClockCall()
Prototype.i nahSwitchCall(on.i)
Global nahMicros.nahClockCall = @nahNoClock, nahPet.nahClockCall = @nahNoClock, nahCaches.nahSwitchCall, NeonApp_Cached.b
; THE NETWORK WHILE A PROGRAM OF THE KIT RUNS. Anvil keeps its network up from its prompt, and while a program has the
; processor it can do so only in time the program gives it (service 85: the radio's upkeep, the address's renewal, the
; network console's input). A program that never gives it leaves the radio alone for as long as it runs: after six
; hours of the gallery the access point had let the board go, and the board came back at another address. So the kit
; gives it a turn in every frame, in NeonApp_FrameEnd, where a frame otherwise only waits for the one before it
; (NeonApp_Network, which a program that draws no frames for a long time calls itself). NeonApp_NetMicros is what
; the last turn took: 106 microseconds on the Raspberry Pi 4 on average, 427 at most, and a frame takes what it
; took before. A monitor that has no network for programs is asked once and no more.
; A monitor whose network and console live on a core of their own while a program runs (ABI 1.19) does all of that by
; itself, and the call comes back at once.
Global nahNet.nahSwitchCall, nahNetOn.b, NeonApp_NetMicros.i
; ASKED TO END. Somebody types `stop` at Anvil's console, and Anvil keeps that for the program to look at (service
; 188). The kit looks once a frame: NeonApp_FrameEnd then shows the frame it was given and answers #False, with
; NeonApp_Error() 0 and this #True. A program whose loop ends when FrameEnd says #False has nothing to add.
Global nahStop.nahClockCall = @nahNoClock, NeonApp_Stopped.b

; The first thing that went wrong, and where.
Procedure.i nahFail(rc.i, step.s)
  If rc <> 0 And nahError = 0 : nahError = rc : nahStep = step : EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i NeonApp_Error() : ProcedureReturn nahError : EndProcedure
Procedure.s NeonApp_ErrorText()
  If nahError = 0 : ProcedureReturn "" : EndIf
  ProcedureReturn nahStep + ": " + Str(nahError)
EndProcedure

; --- shapes ------------------------------------------------------------
Procedure.i nahNew(kind.i)
  If nahItems >= #NAH_ITEMS : nahLost + 1 : ProcedureReturn -1 : EndIf
  nahItem[nahItems]\kind = kind : nahItems + 1
  ProcedureReturn nahItems - 1
EndProcedure
; Room for the 32 numbers of one more shape, or 0.
Procedure.i nahShapeRoom()
  Protected k.i
  If nahShapes >= #NAH_SHAPES : nahLost + 1 : ProcedureReturn 0 : EndIf
  k = nahItems - 1
  If k < 0 Or nahItem[k]\kind <> #NAH_SHAPE Or nahItem[k]\count >= #NEON_SERVICE_MAX_SHAPES
    k = nahNew(#NAH_SHAPE) : If k < 0 : ProcedureReturn 0 : EndIf
    nahItem[k]\first = nahShapes : nahItem[k]\count = 0
  EndIf
  nahItem[k]\count = nahItem[k]\count + 1 : nahShapes + 1
  ProcedureReturn @nahShape[(nahShapes - 1) * 32]
EndProcedure

; The engine's one drawing call: a quad in canvas units and the shape in it.
Procedure nfDrawQuad(qx.f, qy.f, qw.f, qh.f, cx.f, cy.f, Mode.i, hsX.f, hsY.f, rTR.f, rBR.f, rTL.f, rBL.f, ar.f, ag.f, ab.f, aa.f, br.f, bg.f, bb.f, ba.f, e1.f, e2.f, e3.f, e4.f)
  Protected *p, x1.f = qx, lx1.f = qx - cx, lx2.f = qx + qw - cx, top.i
  If qw <= 0.0 Or qh <= 0.0 Or Util_BaseWidth <= 0.0 : ProcedureReturn : EndIf
  If Neon_MirrorX
    ; from right to left the quad changes sides, and its shape turns round with it - but not a picture, an arc or a slice
    x1 = nbX(qx, qw)
    If nbKeepOn = 0
      If Mode = 2 Or Mode = 6 Or Mode = 9 Or Mode = 10 Or Mode = 11
        lx1 = x1 - (Util_BaseWidth - cx) : lx2 = x1 + qw - (Util_BaseWidth - cx)
      Else
        Swap lx1, lx2
      EndIf
    EndIf
  EndIf
  *p = nahShapeRoom() : If *p = 0 : ProcedureReturn : EndIf
  PokeF(*p, x1) : PokeF(*p + 4, qy) : PokeF(*p + 8, qw) : PokeF(*p + 12, qh)
  PokeF(*p + 16, lx1) : PokeF(*p + 20, qy - cy) : PokeF(*p + 24, lx2) : PokeF(*p + 28, qy + qh - cy)
  PokeF(*p + 32, rTR) : PokeF(*p + 36, rBR) : PokeF(*p + 40, rTL) : PokeF(*p + 44, rBL)
  PokeF(*p + 48, ar) : PokeF(*p + 52, ag) : PokeF(*p + 56, ab) : PokeF(*p + 60, aa)
  PokeF(*p + 64, br) : PokeF(*p + 68, bg) : PokeF(*p + 72, bb) : PokeF(*p + 76, ba)
  PokeF(*p + 80, e1) : PokeF(*p + 84, e2) : PokeF(*p + 88, e3) : PokeF(*p + 92, e4)
  If nfClipDepth > 0
    top = nfClipDepth - 1
    PokeF(*p + 96, nfClipStack(top)\X) : PokeF(*p + 100, nfClipStack(top)\Y) : PokeF(*p + 104, nfClipStack(top)\W) : PokeF(*p + 108, nfClipStack(top)\H)
    PokeF(*p + 120, nfClipStack(top)\R)
  Else
    PokeF(*p + 96, 0.0) : PokeF(*p + 100, 0.0) : PokeF(*p + 104, Util_BaseWidth) : PokeF(*p + 108, Util_BaseHeight)
    PokeF(*p + 120, -1.0)
  EndIf
  PokeF(*p + 112, hsX) : PokeF(*p + 116, hsY) : PokeF(*p + 124, Mode)
  GL_StatDrawCalls + 1
EndProcedure

Procedure Neon_Box(x.f, y.f, w.f, h.f, r.f, g.f, b.f, a.f = 1.0)
  nfDrawQuad(x, y, w, h, x, y, 13, w, h, 0.0, 0.0, 0.0, 0.0, r, g, b, a, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
EndProcedure

; Round corners clip in the shader, shape by shape; no stencil is needed for them.
Procedure.b nfStencilReady() : ProcedureReturn #False : EndProcedure
Procedure nfStencilShape(Level.i, Inward.b) : EndProcedure
Procedure nfStencilInside(Level.i) : EndProcedure

; --- the clip ----------------------------------------------------------
Procedure nbScissor(x.f, y.f, w.f, h.f)
  Protected k.i = nahNew(#NAH_CLIP)
  If k < 0 : ProcedureReturn : EndIf
  If w < 0.0 : w = 0.0 : EndIf
  If h < 0.0 : h = 0.0 : EndIf
  nahItem[k]\x = x : nahItem[k]\y = y : nahItem[k]\w = w : nahItem[k]\h = h
EndProcedure
Procedure Neon_ScissorClear()
  nahNew(#NAH_FREE)
EndProcedure
Procedure.f Neon_PhysWinWidth() : ProcedureReturn Util_WinWidth : EndProcedure
Procedure.f Neon_PhysWinHeight() : ProcedureReturn Util_WinHeight : EndProcedure

; --- fonts and texts ---------------------------------------------------
; A face by its slot: 0 is the board's own (Lato as Anvil ships), 4 the small
; one built into the monitor, which is always there.
Procedure.i nahFontMake(Slot.i, Pixels.i, Style.i)
  Protected h.i, *f.GLFont
  If nahFonts >= 32 : nahFail(#NEON_SERVICE_ERR_CAPACITY, "a font more than the service has room for") : ProcedureReturn 0 : EndIf
  h = NeonServiceFontRegister(Slot, 0, Pixels)
  If h = 0 And Slot <> 4 : h = NeonServiceFontRegister(4, 0, Pixels) : EndIf
  If h = 0 : nahFail(NeonServiceError(), "a font of " + Str(Pixels) + " pixels") : ProcedureReturn 0 : EndIf
  *f = @nahFont[nahFonts] : nahFonts + 1
  *f\Handle = h : *f\Pixels = Pixels : *f\Style = Style : *f\LineHeight = NeonServiceLineHeight(h)
  ProcedureReturn *f
EndProcedure
Procedure.i Neon_PointsForPixelHeight(FontName.s, WantPixels.i, Style.i = 0) : ProcedureReturn WantPixels : EndProcedure
Procedure.i Neon_CreateFontPx(FontName.s, WantPixels.i, Style.i = 0)
  ProcedureReturn nahFontMake(0, WantPixels, Style)
EndProcedure
Procedure.b Neon_ChromeFonts(Scale.f = 1.0)
  If Scale <= 0.0 : Scale = 1.0 : EndIf
  *Neon_FontUI = nahFontMake(0, Int(17.0 * Scale + 0.5), 0) : *Neon_FontSmall = nahFontMake(0, Int(14.0 * Scale + 0.5), 0)
  *Neon_FontBold = nahFontMake(0, Int(19.0 * Scale + 0.5), #PB_Font_Bold) : *Neon_FontMono = nahFontMake(4, Int(15.0 * Scale + 0.5), 0)
  *Neon_FontItalic = *Neon_FontUI
  ProcedureReturn Bool(*Neon_FontUI And *Neon_FontSmall And *Neon_FontBold And *Neon_FontMono)
EndProcedure
Procedure GLFontSetSnapToPixel(*f.GLFont, On.b)
  If *f : *f\SnapToPixel = On : EndIf
EndProcedure
; The faces here have the bullet and the ellipsis the engine asks about.
Procedure.i GLFontGlyphState(*f.GLFont, cp.i) : ProcedureReturn #GLF_RESIDENT : EndProcedure
Procedure.b Neon_IsJoinedUnit(c.i) : ProcedureReturn Bool(c >= $80 And c < $C0) : EndProcedure

Procedure.f GetGLTextWidth(*f.GLFont, Text.s)
  Protected key.s, w.f
  If *f = 0 Or Text = "" : ProcedureReturn 0.0 : EndIf
  key = Str(*f\Handle) + ":" + Text
  If FindMapElement(nahWidth(), key) : ProcedureReturn nahWidth() : EndIf
  If MapSize(nahWidth()) > 4000 : ClearMap(nahWidth()) : EndIf
  w = NeonServiceTextWidth(*f\Handle, @Text)
  If w < 0.0 : nahFail(NeonServiceError(), "the width of a text") : ProcedureReturn 0.0 : EndIf
  nahWidth(key) = w
  ProcedureReturn w
EndProcedure

Procedure nbDraw(*f.GLFont, x.f, w.f, y.f, t.s, shown.s, r.f, g.f, b.f, a.f)
  Protected k.i, n.i = Len(shown)
  If *f = 0 Or n = 0 : ProcedureReturn : EndIf
  If nbTold : nbTold(x, y, w, *f\LineHeight, t) : EndIf
  If nahTextAt + n + 1 > #NAH_TEXT_BYTES : nahLost + 1 : ProcedureReturn : EndIf
  k = nahNew(#NAH_TEXT) : If k < 0 : ProcedureReturn : EndIf
  PokeS(@nahText[nahTextAt], shown, -1, #PB_UTF8)
  nahItem[k]\first = nahTextAt : nahItem[k]\font = *f\Handle : nahItem[k]\x = nbX(x, w) : nahItem[k]\y = y
  If w <= 0.0 : w = GetGLTextWidth(*f, shown) : EndIf
  nahItem[k]\w = w : nahItem[k]\h = *f\LineHeight
  nahItem[k]\r = r : nahItem[k]\g = g : nahItem[k]\b = b : nahItem[k]\a = a
  nahTextAt + n + 1
EndProcedure

; Fonts are the service's until the screen is closed; nothing is given back before.
Procedure FreeGLFont(*f.GLFont) : EndProcedure
; The desktop's letters come from its system's own drawing, whose widths the kit evens out; these are the face's own.
Procedure nfFontEven(*f.GLFont) : GLFontSetSnapToPixel(*f, #True) : EndProcedure
Procedure.i ElapsedMilliseconds() : ProcedureReturn nahMicros() / 1000 : EndProcedure
Procedure.d ValD(s.s)
  Protected k.i, c.i, v.d, part.d = 1.0, minus.b, after.b
  For k = 0 To Len(s) - 1
    c = PeekA(@s + k)
    If c = 45 And k = 0 : minus = #True
    ElseIf c = 46 And after = #False : after = #True
    ElseIf c >= 48 And c <= 57
      If after : part * 0.1 : v + (c - 48) * part : Else : v = v * 10.0 + (c - 48) : EndIf
    Else : Break : EndIf
  Next
  If minus : v = -v : EndIf
  ProcedureReturn v
EndProcedure
Procedure.f ValF(s.s) : ProcedureReturn ValD(s) : EndProcedure

Procedure.d Log10(x.d) : ProcedureReturn Log(x) * 0.4342944819032518 : EndProcedure
; A number with so many places, a half away from zero. Right as long as it and its places fit into 53 bits.
Procedure.s StrD(v.d, places.i = 0)
  Protected scale.q = 1, q.q, k.i, minus.b = Bool(v < 0.0), s.s
  For k = 1 To places : scale * 10 : Next
  If minus : v = -v : EndIf
  q = Int(v * scale + 0.5) : s = Str(q / scale)
  If places > 0 : s + "." + RSet(Str(q % scale), places, "0") : EndIf
  If minus And q <> 0 : s = "-" + s : EndIf
  ProcedureReturn s
EndProcedure
Procedure.f PeekF(*at) : Protected *p.Float = *at : ProcedureReturn *p\f : EndProcedure
Procedure PokeF(*at, v.f) : Protected *p.Float = *at : *p\f = v : EndProcedure
; So many bytes of a text.
Procedure.s nahPiece(*at, bytes.i) : ProcedureReturn PeekS(*at, bytes, #PB_UTF8 | #PB_ByteLength) : EndProcedure
; What NeonF_Measure breaks a text into lines with.
Global nahEdit.nfEditState
Procedure.i nahScratchEdit() : ProcedureReturn @nahEdit : EndProcedure
Procedure nahScratchDone() : EndProcedure
; The faces do not change while a program runs, and the screen has one size.
Procedure.s nfFacesNow() : ProcedureReturn "" : EndProcedure
Procedure.b NeonF_HostFit(Gadget.i, DesignW.f = 0.0, DesignH.f = 0.0)
  If DesignW > 0.0 And DesignH > 0.0 : Util_BaseWidth = DesignW : Util_BaseHeight = DesignH : EndIf
  ProcedureReturn #False
EndProcedure

; --- pictures: not here yet --------------------------------------------
; An avatar's picture and glass that blurs what is behind it read a picture back. Until the service can, an avatar
; shows its letters and glass its tint.
Procedure nfDrawTexturedCircle(CX.f, CY.f, Radius.f, TexID.l, R.f = 1.0, G.f = 1.0, B.f = 1.0, A.f = 1.0) : EndProcedure
Procedure nfDrawGlassQuad(X.f, Y.f, W.f, H.f, Radius.f, BlurStrength.f, TintR.f, TintG.f, TintB.f, TintA.f)
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  If W <= 0.0 Or H <= 0.0 : ProcedureReturn : EndIf
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5, 0, W * 0.5, H * 0.5, rad, rad, rad, rad, TintR, TintG, TintB, TintA, TintR, TintG, TintB, TintA, 0.0, 0.0, 0.0, 0.0)
EndProcedure
; THE MIRROR. On the PC the engine copies the part of the screen that is to be mirrored and draws the copy the
; other way round. A program here has no screen to copy from: its frame is a list that goes to Anvil when the
; frame ends. So the list is what is mirrored. A mirror is an entry in it; when the frame ends, everything
; that came before the entry and touches its rectangle is drawn once more, into a picture of the rectangle's
; size (a target of the graphics service, begun with the frame's own back), and at the entry's place in the
; frame that picture is drawn with its ends changed over. What comes out is what the PC shows: the frame as
; it stood when the mirror was asked for, flipped. A text alone is mirrored the same way, on a picture that
; holds only the text. A mirror with neither flip is nothing, as on the PC. Twelve pictures a frame: the
; service has sixteen, and a program may want some for itself.
#NAH_MIRRORS = 12
Global Dim nahPicture.i[#NAH_MIRRORS], Dim nahPictureW.i[#NAH_MIRRORS], Dim nahPictureH.i[#NAH_MIRRORS]   ; the targets, and how big they were made
Global Dim nahPicItem.i[#NAH_MIRRORS], Dim nahPicFlip.i[#NAH_MIRRORS], nahPictures.i                     ; this frame's: the entry, 1 left to right + 2 top to bottom
Global Dim nahPicX.i[#NAH_MIRRORS], Dim nahPicY.i[#NAH_MIRRORS], Dim nahPicW.i[#NAH_MIRRORS], Dim nahPicH.i[#NAH_MIRRORS]   ; and the rectangle in pixels
Global nahMirrorAsked.b, nahMirrorThere.b
; What is being sent: the frame, or a picture of a part of it. Where that part begins in the frame, in the
; canvas's units and in pixels, and how big it is in units.
Global nahPassOn.b, nahPassX.f, nahPassY.f, nahPassW.f, nahPassH.f, nahPassPX.i, nahPassPY.i
Global NeonApp_MirrorMicros.i          ; what the frame's mirrors took, while NeonApp_Timing is set

; A picture for a rectangle of the canvas, or -1: there is none to be had.
Procedure.i nahPictureFor(X.f, Y.f, W.f, H.f, FlipX.b, FlipY.b)
  Protected j.i = nahPictures, sx.f, sy.f
  If nahMirrorAsked = #False
    nahMirrorAsked = #True
    nahMirrorThere = Bool(NeonServiceOffers(#NEON_SERVICE_TARGETS | #NEON_SERVICE_TARGET_FLIP))
    If nahMirrorThere = #False : nahFail(#NEON_SERVICE_ERR_ABI, "this Anvil's graphics service has no mirror") : EndIf
  EndIf
  If nahMirrorThere = #False : ProcedureReturn -1 : EndIf
  If j >= #NAH_MIRRORS : nahFail(#NEON_SERVICE_ERR_CAPACITY, "more mirrors in one frame than twelve") : ProcedureReturn -1 : EndIf
  sx = Util_WinWidth / Util_BaseWidth : sy = Util_WinHeight / Util_BaseHeight
  nahPicW[j] = Int(W * sx + 0.5) : nahPicH[j] = Int(H * sy + 0.5)
  nahPicX[j] = Int(X * sx + 0.5) : nahPicY[j] = Int(Y * sy + 0.5)
  If X < 0.0 : nahPicX[j] = 0 : EndIf
  If Y < 0.0 : nahPicY[j] = 0 : EndIf
  If nahPicW[j] < 1 Or nahPicH[j] < 1 : ProcedureReturn -1 : EndIf
  If nahPicW[j] > #NEON_SERVICE_TARGET_DIMENSION Or nahPicH[j] > #NEON_SERVICE_TARGET_DIMENSION
    nahFail(#NEON_SERVICE_ERR_CAPACITY, "a mirror larger than a picture can be") : ProcedureReturn -1
  EndIf
  nahPicFlip[j] = Bool(FlipX) | (Bool(FlipY) << 1)
  ProcedureReturn j
EndProcedure

Procedure nfDrawMirrorQuad(X.f, Y.f, W.f, H.f, FlipX.b, FlipY.b)
  Protected j.i, k.i
  If (Not FlipX And Not FlipY) Or W <= 0.0 Or H <= 0.0 Or Util_BaseWidth <= 0.0 Or Util_BaseHeight <= 0.0 : ProcedureReturn : EndIf
  j = nahPictureFor(nbX(X, W), Y, W, H, FlipX, FlipY) : If j < 0 : ProcedureReturn : EndIf
  k = nahNew(#NAH_MIRROR) : If k < 0 : ProcedureReturn : EndIf
  nahItem[k]\count = j : nahPicItem[j] = k : nahPictures + 1
EndProcedure

Procedure NeonF_TextMirrored(*Font.GLFont, X.f, Y.f, Text.s, R.f = 1.0, G.f = 1.0, B.f = 1.0, A.f = 1.0, FlipX.b = #True, FlipY.b = #False)
  Protected j.i, k.i, n.i = Len(Text), w.f
  If *Font = 0 Or n = 0 Or A <= 0.0 : ProcedureReturn : EndIf
  If Not FlipX And Not FlipY : Neon_Text(*Font, X, Y, Text, R, G, B, A) : ProcedureReturn : EndIf
  If Util_BaseWidth <= 0.0 Or Util_BaseHeight <= 0.0 : ProcedureReturn : EndIf
  If nahTextAt + n + 1 > #NAH_TEXT_BYTES : nahLost + 1 : ProcedureReturn : EndIf
  w = GetGLTextWidth(*Font, Text)
  j = nahPictureFor(X, Y, w, *Font\LineHeight, FlipX, FlipY) : If j < 0 : ProcedureReturn : EndIf
  k = nahNew(#NAH_MIRROR_TEXT) : If k < 0 : ProcedureReturn : EndIf
  PokeS(@nahText[nahTextAt], Text, -1, #PB_UTF8)
  nahItem[k]\count = j : nahItem[k]\first = nahTextAt : nahItem[k]\font = *Font\Handle
  nahItem[k]\x = X : nahItem[k]\y = Y : nahItem[k]\w = w : nahItem[k]\h = *Font\LineHeight
  nahItem[k]\r = R : nahItem[k]\g = G : nahItem[k]\b = B : nahItem[k]\a = A
  nahTextAt + n + 1 : nahPicItem[j] = k : nahPictures + 1
EndProcedure

; --- what the PC's host does and this one does not need ----------------
Procedure nfHostHook(State.b) : EndProcedure
Procedure nfAccChanged(Tree.b, Focus.b) : EndProcedure
Procedure nfAccAnnounce(Text.s, Now.b = #False) : EndProcedure
Procedure nfAccSync() : EndProcedure
Procedure nfAccWake() : EndProcedure
Procedure.s nbClipGet() : ProcedureReturn nahClip : EndProcedure
Procedure.b nbClipPut(Text.s) : nahClip = Text : ProcedureReturn #True : EndProcedure

XIncludeFile "Anvil/Graphics/Engine/anvil_keyboard.pbi"

; --- input -------------------------------------------------------------
Procedure.i WindowMouseX(Window.i, Mode.i = 0) : ProcedureReturn nahMouseX : EndProcedure
Procedure.i WindowMouseY(Window.i, Mode.i = 0) : ProcedureReturn nahMouseY : EndProcedure
Procedure.i GL_KeyEventCode(Key.i) : ProcedureReturn Key : EndProcedure
Procedure.i GL_KeyHeld(Key.i)
  If Key = #GL_Key_Control : ProcedureReturn Bool(nahMods & #AIM_CTRL) : EndIf
  If Key = #GL_Key_Shift : ProcedureReturn Bool(nahMods & #AIM_SHIFT) : EndIf
  If Key = #GL_Key_Alt : ProcedureReturn Bool(nahMods & #AIM_ALT) : EndIf
  ProcedureReturn 0
EndProcedure
Procedure MapPhysicalToVirtual(PhysX.i, PhysY.i, *VirtX.Float, *VirtY.Float)
  *VirtX\f = PhysX * Util_BaseWidth / Util_WinWidth : *VirtY\f = PhysY * Util_BaseHeight / Util_WinHeight
EndProcedure
Procedure.i nahKey(code.i)
  Select code
    Case #AIK_ENTER : ProcedureReturn #PB_Shortcut_Return
    Case #AIK_BACKSPACE : ProcedureReturn #PB_Shortcut_Back
    Case #AIK_DELETE : ProcedureReturn #PB_Shortcut_Delete
    Case #AIK_TAB : ProcedureReturn #PB_Shortcut_Tab
    Case #AIK_ESC : ProcedureReturn #PB_Shortcut_Escape
    Case #AIK_LEFT : ProcedureReturn #PB_Shortcut_Left
    Case #AIK_RIGHT : ProcedureReturn #PB_Shortcut_Right
    Case #AIK_UP : ProcedureReturn #PB_Shortcut_Up
    Case #AIK_DOWN : ProcedureReturn #PB_Shortcut_Down
    Case #AIK_HOME : ProcedureReturn #PB_Shortcut_Home
    Case #AIK_END : ProcedureReturn #PB_Shortcut_End
    Case #AIK_PAGE_UP : ProcedureReturn #PB_Shortcut_PageUp
    Case #AIK_PAGE_DOWN : ProcedureReturn #PB_Shortcut_PageDown
  EndSelect
  ProcedureReturn 0
EndProcedure
; One event of Anvil's input service, as the engine's queue wants it.
Procedure nahFeed(*e.NativeInputEvent)
  Protected key.i
  nahMods = *e\modifiers
  If *e\source = #AIS_PHYSICAL : nakShown = #False : EndIf                 ; there is a real one
  If *e\kind = #NUI_POINTER And *e\source = #NUI_SOURCE_TOUCH
    If nakTouch(*e\code, *e\value, *e\x * Util_BaseWidth / Util_WinWidth, *e\y * Util_BaseHeight / Util_WinHeight) : ProcedureReturn : EndIf
  EndIf
  Select *e\kind
    Case #AIE_CANCEL
      nfHostDown = #False : nahContact = -1
    Case #AIE_TEXT
      nfHostKey(0, *e\code)
    Case #AIE_KEY_DOWN
      key = nahKey(*e\code) : If key : nfModsNote(key, *e\modifiers & #AIM_CTRL, *e\modifiers & #AIM_SHIFT) : nfHostKey(key, 0) : EndIf
    Case #NUI_PHYSICAL_KEY
      ; letters with Ctrl do not come as text: A, C, V, X, Y and Z by their places on the keyboard
      If *e\value = 1 And (*e\modifiers & #AIM_CTRL)
        Select *e\code
          Case 4, 6, 25, 27, 28, 29 : key = *e\code - 4 + 65 : nfModsNote(key, 1, *e\modifiers & #AIM_SHIFT) : nfHostKey(key, 0)
        EndSelect
      EndIf
    Case #NUI_WHEEL
      nahMouseX = *e\x : nahMouseY = *e\y : nfHostWheel + *e\value
    Case #NUI_POINTER
      If *e\value = 3
        If *e\code = -1 Or *e\code = nahContact : nfHostDown = #False : nahContact = -1 : EndIf
        ProcedureReturn
      EndIf
      If nahContact >= 0 And *e\code <> nahContact : ProcedureReturn : EndIf             ; one pointer at a time
      nahMouseX = *e\x : nahMouseY = *e\y
      If *e\source = #NUI_SOURCE_MOUSE
        If *e\buttons & 2 : nfHostRight = #True : EndIf
        If *e\buttons & 1
          If nfHostDown = #False : nfHostClick = #True : nfHostFinger = #False : nahContact = *e\code : EndIf
          nfHostDown = #True
        Else
          nfHostDown = #False : nahContact = -1
        EndIf
      Else
        Select *e\value
          Case 0 : nfHostDown = #True : nfHostClick = #True : nfHostFinger = #True : nahContact = *e\code
          Case 2 : nfHostDown = #False : nahContact = -1
        EndSelect
      EndIf
  EndSelect
EndProcedure

; --- the program's side ------------------------------------------------
; Opens the screen and the input. Services is what Anvil gives a program at its start. Scale enlarges the kit's sizes;
; 0 finds the one that makes DesignW x DesignH units (Neon_S) fill the screen.
Procedure.b NeonApp_Open(Services.i, Scale.f = 1.0, DesignW.f = 0.0, DesignH.f = 0.0)
  Protected k.i
  nahServices = Services
  If nahFail(NeonServiceBind(Services, #NEON_SERVICE_VULKAN | #NEON_SERVICE_FONT_REFS | #NEON_SERVICE_MAPPING | #NEON_SERVICE_SHAPES), "this Anvil has no graphics service with shapes") : ProcedureReturn #False : EndIf
  nahMicros = PeekI(Services + 16 + 11 * 8) : nahPet = PeekI(Services + 16 + 6 * 8)
  For k = 0 To #NAH_MIRRORS - 1 : nahPicture[k] = 0 : Next
  nahMirrorAsked = #False : nahPictures = 0
  nahNetOn = #False
  If (PeekL(Services + 8) & $FFFFFFFF) >= 5 And (PeekL(Services + 12) & $FFFFFFFF) > 85
    nahNet = PeekI(Services + 16 + 85 * 8) : nahNetOn = #True
  EndIf
  ; A program starts with the processor's caches off. Everything here, the monitor's drawing too, is some thirty times faster with them.
  If (PeekL(Services + 8) & $FFFFFFFF) >= 18 And (PeekL(Services + 12) & $FFFFFFFF) > 187
    nahCaches = PeekI(Services + 16 + 187 * 8) : NeonApp_Cached = Bool(nahCaches(1) = 0)
  EndIf
  nahStop = @nahNoClock : NeonApp_Stopped = #False
  If (PeekL(Services + 8) & $FFFFFFFF) >= 19 And (PeekL(Services + 12) & $FFFFFFFF) > 188
    nahStop = PeekI(Services + 16 + 188 * 8)
  EndIf
  If nahFail(NeonServiceOpen(), "opening the screen") : ProcedureReturn #False : EndIf
  ; The kit draws frame after frame: where the board can, it builds the next one while the chip draws the last.
  If NeonServiceOffers(#NEON_SERVICE_LATER)
    If nahFail(NeonServiceFramesLater(1), "asking for frames that are shown while the next is built") : ProcedureReturn #False : EndIf
  EndIf
  Util_WinWidth = NeonServiceWidth() : Util_WinHeight = NeonServiceHeight()
  Util_BaseWidth = Util_WinWidth : Util_BaseHeight = Util_WinHeight
  GL_ViewportW = NeonServiceWidth() : GL_ViewportH = NeonServiceHeight()
  If Scale <= 0.0
    Scale = 1.0 : If DesignW > 0.0 And DesignH > 0.0 : Scale = nfMin(Util_WinWidth / DesignW, Util_WinHeight / DesignH) : EndIf
  EndIf
  Neon_UIScale = Scale
  If Neon_ChromeFonts(Scale) = #False : ProcedureReturn #False : EndIf
  nahInput = Bool(AnvilInputBind(Services, 0) = 0)                     ; a board without input still shows its picture
  If nahInput : nahInput = Bool(AnvilInputOpen() >= 0 And AnvilInputContext() <> 0) : EndIf
  nfEnsureTheme()
  nahLast = nahMicros()
  ProcedureReturn #True
EndProcedure
Procedure.b NeonF_Init() : nfEnsureTheme() : ProcedureReturn NeonServiceReady() : EndProcedure
Procedure NeonF_Shutdown() : EndProcedure
; The frame NeonApp_FrameEnd ended last is on the display when this returns. A program that draws a frame and
; then waits without drawing another calls it; one that draws frame after frame has no need to.
Procedure.b NeonApp_Show()
  If NeonServiceOffers(#NEON_SERVICE_LATER)
    If nahFail(NeonServiceShow(), "showing the last frame") : ProcedureReturn #False : EndIf
  EndIf
  ProcedureReturn #True
EndProcedure

; Which core draws this program's frames, and what that came to: Anvil/Hal/neon_service_api.pbi has the numbers of
; NeonServiceDrawingInfo. info\core is 0 while the program's own core draws. #False on an Anvil that does not say.
Procedure.b NeonApp_Drawing(*info.NeonServiceDrawingInfo)
  If NeonServiceOffers(#NEON_SERVICE_DRAWING) = 0 : ProcedureReturn #False : EndIf
  ProcedureReturn Bool(NeonServiceDrawing(*info) = 0)
EndProcedure

Procedure NeonApp_Close()
  If nahInput : AnvilInputClose() : nahInput = 0 : EndIf
  nahFail(NeonServiceClose(), "closing the screen")
EndProcedure

; Begins a frame with everything that was pressed, typed and moved since the last. The back is the theme's surface.
Procedure.f NeonApp_FrameBegin()
  Protected now.i = nahMicros(), dt.f, k.i, shown.i
  nahFrameAt = now
  nahPet()                                                              ; a deadman, when one is armed, sees that the program lives
  ; HOW FAR THE PICTURE MOVES ON is how much later it will be seen, not how long this loop took: the panel takes frames
  ; at even steps, and a frame that was drawn for 13 and then for 20 milliseconds would be seen to stumble. Anvil
  ; knows the step where it draws on a core of its own. When the two are far apart the program has waited somewhere
  ; outside NeonApp_FrameEnd, which Anvil sees a frame later: then it is the clock's.
  k = now - nahLast : nahLast = now
  shown = NeonServiceFrameStep()
  If shown > 0 And Abs(k - shown) * 2 < shown : k = shown : EndIf
  dt = k / 1000000.0
  If dt < 0.0 Or dt > 0.25 : dt = 0.016 : EndIf
  If nahInput
    For k = 1 To 64
      If AnvilInputPoll(@nahEvent) <> 1 : Break : EndIf
      nahFeed(@nahEvent)
    Next
  EndIf
  nahShapes = 0 : nahItems = 0 : nahTextAt = 0 : nahPictures = 0
  nahBackR = NeonF_Theme\SurfaceR : nahBackG = NeonF_Theme\SurfaceG : nahBackB = NeonF_Theme\SurfaceB
  NeonF_HostFrame(dt)
  ProcedureReturn dt
EndProcedure

; A part of the frame into the earliest run of its kind that is not before something it lies on.
; left, top, wide and high are on the canvas. #False: there is no room for another run.
Procedure.b nahJoin(part.i, kind.i, left.f, top.f, wide.f, high.f, cell.f)
  Protected x0.i, y0.i, x1.i, y1.i, cx.i, cy.i, from.i, j.i
  x0 = Int((left - 4.0) / cell) : y0 = Int((top - 4.0) / cell) : x1 = Int((left + wide + 4.0) / cell) : y1 = Int((top + high + 4.0) / cell)
  If x0 < 0 : x0 = 0 : EndIf : If y0 < 0 : y0 = 0 : EndIf
  If x1 > #NAH_GRID - 1 : x1 = #NAH_GRID - 1 : EndIf : If y1 > #NAH_GRID - 1 : y1 = #NAH_GRID - 1 : EndIf
  For cy = y0 To y1
    For cx = x0 To x1
      If nahCell[cy * #NAH_GRID + cx] > from : from = nahCell[cy * #NAH_GRID + cx] : EndIf
    Next
  Next
  j = from - 1 : If j < 0 : j = 0 : EndIf
  While j < nahRuns And nahRunKind[j] <> kind : j + 1 : Wend
  If j >= nahRuns
    If nahRuns >= #NAH_RUNS : ProcedureReturn #False : EndIf
    nahRunKind[nahRuns] = kind : nahRunCount[nahRuns] = 0 : j = nahRuns : nahRuns + 1
  EndIf
  nahPart[nahParts] = part : nahPartRun[nahParts] = j : nahParts + 1 : nahRunCount[j] + 1
  For cy = y0 To y1
    For cx = x0 To x1
      If nahCell[cy * #NAH_GRID + cx] < j + 1 : nahCell[cy * #NAH_GRID + cx] = j + 1 : EndIf
    Next
  Next
  ProcedureReturn #True
EndProcedure

; The runs that are gathered, to the monitor: each run of shapes a request, each text a call.
Procedure.i nahRunsOut()
  Protected k.i, j.i, n.i, rc.i, part.i, at.i, sent.i, many.i, request.NeonServiceShapesRequest, t.i, was.i
  If nahParts > 0
    n = 0 : For j = 0 To nahRuns - 1 : nahRunAt[j] = n : n + nahRunCount[j] : Next
    For k = 0 To nahParts - 1 : j = nahPartRun[k] : nahOrder[nahRunAt[j]] = nahPart[k] : nahRunAt[j] + 1 : Next
    at = 0
    For j = 0 To nahRuns - 1
      If NeonApp_Timing : was = nahMicros() : EndIf
      If nahRunKind[j] = 0
        For k = 0 To nahRunCount[j] - 1
          For n = 0 To 15 : PokeQ(@nahSorted[k * 32] + n * 8, PeekQ(@nahShape[nahOrder[at + k] * 32] + n * 8)) : Next
          If nahPassOn                  ; in a picture of a part of the frame, the part's corner is the picture's: the quad and its clip move
            nahSorted[k * 32] = nahSorted[k * 32] - nahPassX : nahSorted[k * 32 + 1] = nahSorted[k * 32 + 1] - nahPassY
            nahSorted[k * 32 + 24] = nahSorted[k * 32 + 24] - nahPassX : nahSorted[k * 32 + 25] = nahSorted[k * 32 + 25] - nahPassY
          EndIf
        Next
        sent = 0
        While sent < nahRunCount[j] And rc = 0
          many = nahRunCount[j] - sent : If many > #NEON_SERVICE_MAX_SHAPES : many = #NEON_SERVICE_MAX_SHAPES : EndIf
          request\data = @nahSorted[sent * 32] : request\count = many : request\sourceBytes = many * #NEON_SERVICE_SHAPE_BYTES
          request\canvasW = nahPassW : request\canvasH = nahPassH
          rc = NeonServiceRequestExtension(#NEON_SERVICE_SHAPES_DRAW, @request, SizeOf(NeonServiceShapesRequest), 1, #NEON_SERVICE_SHAPES, #NEON_SERVICE_SHAPES_MINOR, 0)
          sent + many : NeonApp_Runs + 1
        Wend
        If rc <> 0 : ProcedureReturn nahFail(rc, "drawing shapes") : EndIf
        If NeonApp_Timing : t = nahMicros() : NeonApp_ShapeMicros + t - was : EndIf
      Else
        For k = 0 To nahRunCount[j] - 1
          part = -1 - nahOrder[at + k]
          rc = NeonServiceText(nahItem[part]\font, nahItem[part]\x - nahPassX, nahItem[part]\y - nahPassY, @nahText[nahItem[part]\first], nahItem[part]\r, nahItem[part]\g, nahItem[part]\b, nahItem[part]\a)
          NeonApp_TextCount + 1
          If rc <> 0 : ProcedureReturn nahFail(rc, "drawing a text") : EndIf
        Next
        NeonApp_TextRuns + 1
        If NeonApp_Timing : t = nahMicros() : NeonApp_TextMicros + t - was : EndIf
      EndIf
      at + nahRunCount[j]
    Next
  EndIf
  nahParts = 0 : nahRuns = 0
  For k = 0 To #NAH_GRID * #NAH_GRID - 1 : nahCell[k] = 0 : Next
  ProcedureReturn 0
EndProcedure

; The entries of the frame's list from first up to last, into what is being recorded: the frame, or the picture
; of a part of it, which takes only what touches that part. 0, or what went wrong (it is kept).
Procedure.i nahPass(first.i, last.i)
  Protected k.i, i.i, j.i, rc.i, cell.f, kind.i, *p, x.f, y.f, w.f, h.f, right.f = nahPassX + nahPassW, bottom.f = nahPassY + nahPassH, in.b
  ; a cell of the grid: 32 of the canvas's units, more on a canvas that is too big for 64 of those
  cell = 32.0
  If nahPassW > cell * #NAH_GRID : cell = nahPassW / #NAH_GRID + 1.0 : EndIf
  If nahPassH > cell * #NAH_GRID : cell = nahPassH / #NAH_GRID + 1.0 : EndIf
  nahParts = 0 : nahRuns = 0
  For k = 0 To #NAH_GRID * #NAH_GRID - 1 : nahCell[k] = 0 : Next
  For k = first To last - 1
    Select nahItem[k]\kind
      Case #NAH_SHAPE
        For i = nahItem[k]\first To nahItem[k]\first + nahItem[k]\count - 1
          *p = @nahShape[i * 32] : x = PeekF(*p) : y = PeekF(*p + 4) : w = PeekF(*p + 8) : h = PeekF(*p + 12)
          in = #True
          If nahPassOn : in = Bool(x < right And y < bottom And x + w > nahPassX And y + h > nahPassY) : EndIf
          If in
            If nahJoin(i, 0, x - nahPassX, y - nahPassY, w, h, cell) = #False
              If nahRunsOut() : ProcedureReturn nahError : EndIf
              nahJoin(i, 0, x - nahPassX, y - nahPassY, w, h, cell)
            EndIf
          EndIf
        Next
      Case #NAH_TEXT
        x = nahItem[k]\x : y = nahItem[k]\y : w = nahItem[k]\w : h = nahItem[k]\h
        in = #True                      ; a letter may reach past its line: a line's height to spare on every side
        If nahPassOn : in = Bool(x - h < right And y - h < bottom And x + w + h > nahPassX And y + h + h > nahPassY) : EndIf
        If in
          ; texts of one font and one color are a kind: the monitor draws them in one state
          kind = 1 + ((nahItem[k]\font & $FFFF) << 32) + (Int(nahItem[k]\r * 255.0) << 24) + (Int(nahItem[k]\g * 255.0) << 16) + (Int(nahItem[k]\b * 255.0) << 8) + Int(nahItem[k]\a * 255.0)
          If nahJoin(-1 - k, kind, x - nahPassX, y - nahPassY, w, h, cell) = #False
            If nahRunsOut() : ProcedureReturn nahError : EndIf
            nahJoin(-1 - k, kind, x - nahPassX, y - nahPassY, w, h, cell)
          EndIf
        EndIf
      Case #NAH_CLIP, #NAH_FREE
        If nahRunsOut() : ProcedureReturn nahError : EndIf
        If nahItem[k]\kind = #NAH_CLIP : rc = NeonServiceScissorSet(nahItem[k]\x - nahPassX, nahItem[k]\y - nahPassY, nahItem[k]\w, nahItem[k]\h) : Else : rc = NeonServiceScissorClear() : EndIf
        If rc <> 0 : ProcedureReturn nahFail(rc, "setting a clip") : EndIf
      Case #NAH_MIRROR, #NAH_MIRROR_TEXT
        ; the picture that was made of it before the frame began, with its ends changed over
        If nahRunsOut() : ProcedureReturn nahError : EndIf
        j = nahItem[k]\count
        rc = NeonServiceTargetDrawFlipped(nahPicture[j], nahPicX[j] - nahPassPX, nahPicY[j] - nahPassPY, nahPicW[j], nahPicH[j], nahPicFlip[j] & 1, (nahPicFlip[j] >> 1) & 1)
        If rc <> 0 : ProcedureReturn nahFail(rc, "drawing a mirror's picture") : EndIf
    EndSelect
  Next
  ProcedureReturn nahRunsOut()
EndProcedure

; The picture a mirror of this frame shows: for a mirror the frame as it stood before it, for a mirrored text
; the text alone. 0, or what went wrong (it is kept).
Procedure.i nahPictureMake(j.i)
  Protected k.i = nahPicItem[j], rc.i, ended.i, sx.f = Util_WinWidth / Util_BaseWidth, sy.f = Util_WinHeight / Util_BaseHeight
  If nahPicture[j] = 0
    nahPicture[j] = NeonServiceTargetCreate(nahPicW[j], nahPicH[j], 0)
    If nahPicture[j] = 0 : ProcedureReturn nahFail(NeonServiceError(), "making a mirror's picture") : EndIf
    nahPictureW[j] = nahPicW[j] : nahPictureH[j] = nahPicH[j]
  ElseIf nahPictureW[j] <> nahPicW[j] Or nahPictureH[j] <> nahPicH[j]
    rc = NeonServiceTargetResize(nahPicture[j], nahPicW[j], nahPicH[j])
    If rc <> 0 : nahPicture[j] = 0 : ProcedureReturn nahFail(rc, "making a mirror's picture another size") : EndIf
    nahPictureW[j] = nahPicW[j] : nahPictureH[j] = nahPicH[j]
  EndIf
  rc = NeonServiceTargetBind(nahPicture[j]) : If rc <> 0 : ProcedureReturn nahFail(rc, "turning to a mirror's picture") : EndIf
  nahPassOn = #True : nahPassPX = nahPicX[j] : nahPassPY = nahPicY[j]
  nahPassX = nahPicX[j] / sx : nahPassY = nahPicY[j] / sy : nahPassW = nahPicW[j] / sx : nahPassH = nahPicH[j] / sy
  If nahItem[k]\kind = #NAH_MIRROR
    rc = NeonServiceBegin(nahBackR, nahBackG, nahBackB, 1.0)
    If rc = 0 : rc = nahPass(0, k) : Else : nahFail(rc, "beginning a mirror's picture") : EndIf
  Else
    ; a text alone: its own color everywhere and nothing of it there yet, so that its edges keep that color
    rc = NeonServiceBegin(nahItem[k]\r, nahItem[k]\g, nahItem[k]\b, 0.0)
    If rc = 0
      rc = NeonServiceText(nahItem[k]\font, nahItem[k]\x - nahPassX, nahItem[k]\y - nahPassY, @nahText[nahItem[k]\first], nahItem[k]\r, nahItem[k]\g, nahItem[k]\b, nahItem[k]\a)
    EndIf
    If rc <> 0 : nahFail(rc, "drawing a mirrored text") : EndIf
  EndIf
  If rc = 0
    rc = NeonServiceEnd() : If rc <> 0 : nahFail(rc, "ending a mirror's picture") : EndIf
  Else
    NeonServiceAbort()
  EndIf
  ended = NeonServiceTargetUnbind(nahPicture[j])
  nahPassOn = #False : nahPassX = 0.0 : nahPassY = 0.0 : nahPassPX = 0 : nahPassPY = 0 : nahPassW = Util_BaseWidth : nahPassH = Util_BaseHeight
  If rc = 0 And ended <> 0 : rc = nahFail(ended, "turning back from a mirror's picture") : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i nahSend()
  Protected j.i, rc.i, t.i, was.i
  NeonApp_Runs = 0 : NeonApp_TextRuns = 0 : NeonApp_TextCount = 0 : NeonApp_ShapeMicros = 0 : NeonApp_TextMicros = 0 : NeonApp_MirrorMicros = 0
  nahPassOn = #False : nahPassX = 0.0 : nahPassY = 0.0 : nahPassPX = 0 : nahPassPY = 0 : nahPassW = Util_BaseWidth : nahPassH = Util_BaseHeight
  If nahPictures > 0
    ; the mirrors' pictures first, each in a frame of its own, in the order the mirrors were asked for: one that
    ; lies in another's rectangle is ready when that one is drawn
    was = nahMicros()
    For j = 0 To nahPictures - 1
      If nahPictureMake(j) : ProcedureReturn nahError : EndIf
    Next
    NeonApp_MirrorMicros = nahMicros() - was
  EndIf
  If NeonApp_Timing : was = nahMicros() : EndIf
  rc = NeonServiceBegin(nahBackR, nahBackG, nahBackB, 1.0) : If rc <> 0 : ProcedureReturn nahFail(rc, "beginning the frame") : EndIf
  If NeonApp_Timing : t = nahMicros() : NeonApp_BeginMicros = t - was : EndIf
  If nahPass(0, nahItems) : NeonServiceAbort() : ProcedureReturn nahError : EndIf
  If NeonApp_Timing : t = nahMicros() : EndIf
  rc = NeonServiceEnd()
  If NeonApp_Timing : NeonApp_EndMicros = nahMicros() - t : EndIf
  ProcedureReturn nahFail(rc, "ending the frame")
EndProcedure

; Gives Anvil's network its turn (THE NETWORK WHILE A PROGRAM OF THE KIT RUNS, above). NeonApp_FrameEnd does it in
; every frame. A program that waits a long time without drawing a frame calls it meanwhile, a few times a second.
Procedure NeonApp_Network()
  Protected was.i
  If nahNetOn
    was = nahMicros()
    If nahNet(0) < 0 : nahNetOn = #False : EndIf
    NeonApp_NetMicros = nahMicros() - was
  EndIf
EndProcedure

; Ends the frame: overlays on top, the letters that are new, and the picture onto the screen.
; #False when something went wrong (NeonApp_Error) or when the program was asked to end (NeonApp_Stopped).
Procedure.b NeonApp_FrameEnd()
  Protected k.i, key.s, begun.i = nahMicros(), built.i
  NeonF_OverlayEnd()
  nakDraw()
  Neon_ChromeEndFrame()
  built = nahMicros() : NeonApp_BuildMicros = built - nahFrameAt
  For k = 0 To nahItems - 1
    If nahItem[k]\kind = #NAH_TEXT Or nahItem[k]\kind = #NAH_MIRROR_TEXT
      key = Str(nahItem[k]\font) + ":" + PeekS(@nahText[nahItem[k]\first])
      If FindMapElement(nahWarm(), key) = 0
        If MapSize(nahWarm()) > 4000 : ClearMap(nahWarm()) : EndIf
        If nahFail(NeonServicePrepare(nahItem[k]\font, @nahText[nahItem[k]\first]), "making the letters of a text") : ProcedureReturn #False : EndIf
        nahWarm(key) = 1
      EndIf
    EndIf
  Next
  NeonApp_PrepareMicros = nahMicros() - built
  NeonApp_Network()
  If nahSend() : ProcedureReturn #False : EndIf
  If nahLost : nahFail(#NEON_SERVICE_ERR_CAPACITY, "more in one frame than there is room for") : EndIf
  NeonApp_Frames + 1 : NeonApp_ShapeCount = nahShapes : NeonApp_DrawMicros = nahMicros() - begun
  If nahStop() > 0 : NeonApp_Stopped = #True : ProcedureReturn #False : EndIf
  ProcedureReturn #True
EndProcedure
