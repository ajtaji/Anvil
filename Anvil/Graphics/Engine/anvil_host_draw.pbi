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
#NAH_GLASS = 7 : #NAH_PICTURE = 8                              ; a glass, count is its number; a picture in a circle, count is what the service calls it. first: the shape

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

; --- pictures ----------------------------------------------------------
; The engine's texture is here a number Anvil gave for a picture it keeps. A program has no OpenGL to make a
; texture with; it has the pixels, and hands them over once:
;   id = NeonApp_Picture(@pixels, width, height)       four bytes a pixel, red, green, blue, alpha, the top row first
;   NeonF_Avatar(x, y, radius, "NA", id)               as often as wanted
; Where the pixels come from is the program's business: worked out, compiled in, or read from a file through Anvil's
; file service and unpacked by Anvil/Graphics/neon_png_decode.pbi or neon_sprite_decode.pbi. NeonApp_Picture answers 0 when this
; Anvil keeps no pictures, and with 0 the engine shows the avatar's letters. A number that is none, or no
; more, shows the disc the letters would stand on.
Global Dim nahKept.i[#NEON_SERVICE_MAX_PICTURES]
Procedure.i nahKeptAt(id.i)
  Protected k.i
  If id > 0
    For k = 0 To #NEON_SERVICE_MAX_PICTURES - 1 : If nahKept[k] = id : ProcedureReturn k : EndIf : Next
  EndIf
  ProcedureReturn -1
EndProcedure
; Up to sixteen pictures, at most 1024 pixels a side. BlueFirst: the bytes are blue, green, red, alpha. 0: there is none.
Procedure.l NeonApp_Picture(*Pixels, Width.i, Height.i, BlueFirst.b = #False)
  Protected id.i, k.i
  If NeonServiceOffers(#NEON_SERVICE_PICTURES) = 0 : ProcedureReturn 0 : EndIf
  While k < #NEON_SERVICE_MAX_PICTURES And nahKept[k] <> 0 : k + 1 : Wend
  If k = #NEON_SERVICE_MAX_PICTURES : nahFail(#NEON_SERVICE_ERR_CAPACITY, "more pictures than sixteen") : ProcedureReturn 0 : EndIf
  id = NeonServicePictureLoad(*Pixels, Width, Height, Bool(BlueFirst))
  If id = 0 : nahFail(NeonServiceError(), "keeping a picture") : ProcedureReturn 0 : EndIf
  nahKept[k] = id
  ProcedureReturn id
EndProcedure
; Gives a picture back. A frame that shows it has to have been ended, and closing the screen gives back all of them.
Procedure NeonApp_PictureFree(ID.l)
  Protected k.i = nahKeptAt(ID)
  If k < 0 : ProcedureReturn : EndIf
  nahKept[k] = 0 : nahFail(NeonServicePictureFree(ID), "giving a picture back")
EndProcedure

; The next nfDrawQuad makes an entry of its own, of this kind; nahOwnDone behind it says what its count is.
Procedure nahOwnDone(k.i, count.i)
  If nahItems <> k + 2 : nahItems = k : ProcedureReturn : EndIf             ; there was no room for its shape
  nahItem[k]\first = nahItem[k + 1]\first : nahItem[k]\count = count : nahItems = k + 1
EndProcedure
Procedure nfDrawTexturedCircle(CX.f, CY.f, Radius.f, TexID.l, R.f = 1.0, G.f = 1.0, B.f = 1.0, A.f = 1.0)
  Protected k.i, pad.f = Radius + 2.0
  If Radius <= 0.0 : ProcedureReturn : EndIf
  If nahKeptAt(TexID) < 0 : NeonF_Circle(CX, CY, Radius, NeonF_Theme\PrimaryContR, NeonF_Theme\PrimaryContG, NeonF_Theme\PrimaryContB, A) : ProcedureReturn : EndIf
  k = nahNew(#NAH_PICTURE) : If k < 0 : ProcedureReturn : EndIf
  nfDrawQuad(CX - pad, CY - pad, pad * 2.0, pad * 2.0, CX, CY, 6, Radius, Radius, 0.0, 0.0, 0.0, 0.0, R, G, B, A, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
  nahOwnDone(k, TexID)
EndProcedure

; --- glass -------------------------------------------------------------
; On the PC the engine copies what the screen shows behind the glass and reads the copy at 13 places a pixel. A
; program here has no screen to copy from, but the list of what it has drawn. So what lies behind a glass is drawn
; once more, only what touches it and into a picture of half its size, and Anvil blurs that picture in the graphics
; chip and draws the glass from it (Anvil/Graphics/Vulkan/neon_vk_glass.pbi). The curve is as wide as the PC's 13
; places are spread, but smooth, where those show the edges behind the glass 13 times. Two pieces of glass share one
; picture of what is behind them when nothing was drawn between them that would be missing from it, or be in it by mistake.
;
; HOW GOOD, AND WHAT IT COSTS: NeonApp_GlassQuality, which may be changed at any time.
#NEONAPP_GLASS_TINT = 0                ; no blur: the tint alone, four shapes and nothing else
#NEONAPP_GLASS_FAST = 1                ; what is behind is drawn at half its size; a very narrow blur (a strength below 0.55) at its own
#NEONAPP_GLASS_FULL = 2                ; drawn at its own size and then made smaller: thin lines and letters behind it keep their weight
Global NeonApp_GlassQuality.i = #NEONAPP_GLASS_FAST
; Twelve in a frame; one more shows its tint. On an Anvil that has no glass all of them do.
Global nahGlassAsked.b, nahGlassThere.b, nahGlasses.i
Global Dim nahGlassItem.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassMade.b[#NEON_SERVICE_MAX_GLASS]
Global Dim nahGlassX.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassY.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassW.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassH.i[#NEON_SERVICE_MAX_GLASS]   ; what is blurred, in the frame's pixels
Global Dim nahGlassScale.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassWork.i[#NEON_SERVICE_MAX_GLASS], Dim nahGlassSigma.f[#NEON_SERVICE_MAX_GLASS]
Global nahGroupFrom.i = -1, nahGroupTo.i   ; what is being sent is what lies behind these
Global NeonApp_Glasses.i, NeonApp_GlassCaptures.i, NeonApp_GlassMicros.i     ; of the last frame; the microseconds are what handing it over took

; A number for a glass over this part of the canvas, or -1: it shows its tint.
Procedure.i nahGlassFor(X.f, Y.f, W.f, H.f, Strength.f)
  Protected j.i = nahGlasses, sx.f, sy.f, sigma.f, work.i = 4, scale.i = 2, right.i, bottom.i
  If NeonApp_GlassQuality <> #NEONAPP_GLASS_FAST And NeonApp_GlassQuality <> #NEONAPP_GLASS_FULL : ProcedureReturn -1 : EndIf
  If nahGlassAsked = #False : nahGlassAsked = #True : nahGlassThere = Bool(NeonServiceOffers(#NEON_SERVICE_GLASS)) : EndIf
  If nahGlassThere = #False Or j >= #NEON_SERVICE_MAX_GLASS Or Util_BaseWidth <= 0.0 Or Util_BaseHeight <= 0.0 : ProcedureReturn -1 : EndIf
  ; the PC's 13 places, with their weights, have the standard deviation of 1.6463 times their step, which is 2.2 pixels
  sigma = nfClamp(Strength, 0.25, 4.0) * 3.6219
  If NeonApp_GlassQuality = #NEONAPP_GLASS_FULL
    scale = 1 : If sigma < 4.0 : work = 1 : ElseIf sigma < 8.0 : work = 2 : EndIf
  Else
    If sigma < 2.0 : work = 1 : scale = 1 : ElseIf sigma < 6.5 : work = 2 : EndIf
  EndIf
  ; Its pixels, out to whole texels of the blur, counted from the corner of the frame: glass that moves over a picture
  ; that stands still finds the same texels again.
  sx = Util_WinWidth / Util_BaseWidth : sy = Util_WinHeight / Util_BaseHeight
  nahGlassX[j] = Int(nfClamp(X * sx, 0.0, Util_WinWidth)) / work * work : nahGlassY[j] = Int(nfClamp(Y * sy, 0.0, Util_WinHeight)) / work * work
  right = (Int(nfClamp((X + W) * sx + 0.999, 0.0, Util_WinWidth)) + work - 1) / work * work
  bottom = (Int(nfClamp((Y + H) * sy + 0.999, 0.0, Util_WinHeight)) + work - 1) / work * work
  nahGlassW[j] = right - nahGlassX[j] : nahGlassH[j] = bottom - nahGlassY[j]
  If nahGlassW[j] < 2 Or nahGlassH[j] < 2 Or nahGlassW[j] > #NEON_SERVICE_TARGET_DIMENSION Or nahGlassH[j] > #NEON_SERVICE_TARGET_DIMENSION : ProcedureReturn -1 : EndIf
  nahGlassWork[j] = work : nahGlassScale[j] = scale : nahGlassSigma[j] = sigma : nahGlassMade[j] = #False
  ProcedureReturn j
EndProcedure
Procedure nfDrawGlassQuad(X.f, Y.f, W.f, H.f, Radius.f, BlurStrength.f, TintR.f, TintG.f, TintB.f, TintA.f)
  Protected j.i, k.i, rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  If W <= 0.0 Or H <= 0.0 : ProcedureReturn : EndIf
  j = nahGlassFor(nbX(X, W), Y, W, H, BlurStrength)
  If j >= 0
    k = nahNew(#NAH_GLASS) : If k < 0 : ProcedureReturn : EndIf
    nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5, 9, W * 0.5, H * 0.5, rad, rad, rad, rad, TintR, TintG, TintB, TintA, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    nahOwnDone(k, j)
    If nahItems = k + 1 : nahGlassItem[j] = k : nahGlasses + 1 : EndIf
    ProcedureReturn
  EndIf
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
  nahGlassAsked = #False : nahGlasses = 0 : nahGroupFrom = -1
  For k = 0 To #NEON_SERVICE_MAX_PICTURES - 1 : nahKept[k] = 0 : Next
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

; What Anvil counted of the glass, NeonServiceGlassInfo in Anvil/Hal/neon_service_api.pbi: panels, pictures of what is
; behind them, passes of the graphics chip and microseconds of the core that draws, for the last frame that is through
; and for all of them, and how many pictures are kept. #False on an Anvil that has no glass.
Procedure.b NeonApp_GlassInfo(*info.NeonServiceGlassInfo)
  If NeonServiceOffers(#NEON_SERVICE_GLASS) = 0 : ProcedureReturn #False : EndIf
  ProcedureReturn Bool(NeonServiceGlassCounts(*info) = 0)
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
  nahShapes = 0 : nahItems = 0 : nahTextAt = 0 : nahPictures = 0 : nahGlasses = 0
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

; A glass, or a picture in a circle: the entry's shape, moved with the pass.
Procedure.i nahOwnOut(part.i)
  Protected n.i, j.i = nahItem[part]\count, rc.i, sx.f = Util_WinWidth / Util_BaseWidth, sy.f = Util_WinHeight / Util_BaseHeight, Dim one.f[32]
  For n = 0 To 15 : PokeQ(@one[0] + n * 8, PeekQ(@nahShape[nahItem[part]\first * 32] + n * 8)) : Next
  one[0] = one[0] - nahPassX : one[1] = one[1] - nahPassY : one[24] = one[24] - nahPassX : one[25] = one[25] - nahPassY
  If nahItem[part]\kind = #NAH_GLASS
    rc = NeonServiceGlassDraw(j, @one[0], nahGlassX[j] / sx - nahPassX, nahGlassY[j] / sy - nahPassY, nahGlassW[j] / sx, nahGlassH[j] / sy, nahPassW, nahPassH)
    ProcedureReturn nahFail(rc, "drawing a glass")
  EndIf
  If nahKeptAt(j) < 0 : ProcedureReturn 0 : EndIf                          ; given back since
  ProcedureReturn nahFail(NeonServicePictureDraw(j, @one[0], nahPassW, nahPassH), "drawing a picture")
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
      ElseIf nahRunKind[j] < 0
        For k = 0 To nahRunCount[j] - 1
          If nahOwnOut(-1 - nahOrder[at + k]) : ProcedureReturn nahError : EndIf
        Next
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

; Does this part of the canvas touch glass j, whose pixels are nahGlassX and so on?
Procedure.b nahGlassTouched(j.i, x.f, y.f, w.f, h.f)
  Protected sx.f = Util_WinWidth / Util_BaseWidth, sy.f = Util_WinHeight / Util_BaseHeight
  ProcedureReturn Bool(x * sx < nahGlassX[j] + nahGlassW[j] And y * sy < nahGlassY[j] + nahGlassH[j] And (x + w) * sx > nahGlassX[j] And (y + h) * sy > nahGlassY[j])
EndProcedure
; Does entry k, or the part of it that lies here, belong into the picture of what is behind the glass nahGroupFrom to
; nahGroupTo? When it touches one that was drawn after it, and none that was drawn before.
Procedure.b nahBehind(k.i, x.f, y.f, w.f, h.f)
  Protected j.i, yes.b
  For j = nahGroupFrom To nahGroupTo
    If nahGlassTouched(j, x, y, w, h)
      If nahGlassItem[j] <= k : ProcedureReturn #False : EndIf
      yes = #True
    EndIf
  Next
  ProcedureReturn yes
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
          If in And nahGroupFrom >= 0 : in = nahBehind(k, x, y, w, h) : EndIf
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
        If in And nahGroupFrom >= 0 : in = nahBehind(k, x - h, y - h, w + h + h, h + h + h) : EndIf
        If in
          ; texts of one font and one color are a kind: the monitor draws them in one state
          kind = 1 + ((nahItem[k]\font & $FFFF) << 32) + (Int(nahItem[k]\r * 255.0) << 24) + (Int(nahItem[k]\g * 255.0) << 16) + (Int(nahItem[k]\b * 255.0) << 8) + Int(nahItem[k]\a * 255.0)
          If nahJoin(-1 - k, kind, x - nahPassX, y - nahPassY, w, h, cell) = #False
            If nahRunsOut() : ProcedureReturn nahError : EndIf
            nahJoin(-1 - k, kind, x - nahPassX, y - nahPassY, w, h, cell)
          EndIf
        EndIf
      Case #NAH_GLASS, #NAH_PICTURE
        *p = @nahShape[nahItem[k]\first * 32] : x = PeekF(*p) : y = PeekF(*p + 4) : w = PeekF(*p + 8) : h = PeekF(*p + 12)
        in = #True
        If nahPassOn : in = Bool(x < right And y < bottom And x + w > nahPassX And y + h > nahPassY) : EndIf
        If in And nahGroupFrom >= 0 : in = nahBehind(k, x, y, w, h) : EndIf
        If in
          kind = -1 - k : If nahItem[k]\kind = #NAH_PICTURE : kind = -(1 << 40) - nahItem[k]\count : EndIf      ; the same picture several times is a kind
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
        If nahGroupFrom >= 0
          If nahBehind(k, nahPicX[j] * Util_BaseWidth / Util_WinWidth, nahPicY[j] * Util_BaseHeight / Util_WinHeight, nahPicW[j] * Util_BaseWidth / Util_WinWidth, nahPicH[j] * Util_BaseHeight / Util_WinHeight) = #False : Continue : EndIf
        EndIf
        rc = NeonServiceTargetDrawFlipped(nahPicture[j], nahPicX[j] - nahPassPX, nahPicY[j] - nahPassPY, nahPicW[j], nahPicH[j], nahPicFlip[j] & 1, (nahPicFlip[j] >> 1) & 1)
        If rc <> 0 : ProcedureReturn nahFail(rc, "drawing a mirror's picture") : EndIf
    EndSelect
  Next
  ProcedureReturn nahRunsOut()
EndProcedure

; What is being sent is the frame again, not a picture of a part of it.
Procedure nahWhole()
  nahPassOn = #False : nahPassX = 0.0 : nahPassY = 0.0 : nahPassPX = 0 : nahPassPY = 0 : nahPassW = Util_BaseWidth : nahPassH = Util_BaseHeight
EndProcedure

; Can glass j share the picture that is made for the glass from first to last, which were drawn before it? Not when
; something between them lies behind j and over one of those: one picture cannot have it and not have it.
Procedure.b nahShares(first.i, last.i, j.i)
  Protected k.i, i.i, *p, x.f, y.f, w.f, h.f, a.i, from.i, upTo.i
  For k = nahGlassItem[first] To nahGlassItem[j] - 1
    from = 0 : upTo = 0
    Select nahItem[k]\kind
      Case #NAH_SHAPE : from = nahItem[k]\first : upTo = from + nahItem[k]\count - 1
      Case #NAH_GLASS, #NAH_PICTURE : from = nahItem[k]\first : upTo = from
      Case #NAH_TEXT
        h = nahItem[k]\h : x = nahItem[k]\x - h : y = nahItem[k]\y - h : w = nahItem[k]\w + h + h : h = h + h + h
      Case #NAH_MIRROR, #NAH_MIRROR_TEXT
        a = nahItem[k]\count
        x = nahPicX[a] * Util_BaseWidth / Util_WinWidth : y = nahPicY[a] * Util_BaseHeight / Util_WinHeight
        w = nahPicW[a] * Util_BaseWidth / Util_WinWidth : h = nahPicH[a] * Util_BaseHeight / Util_WinHeight
      Default : Continue
    EndSelect
    For i = from To upTo
      If nahItem[k]\kind = #NAH_SHAPE Or nahItem[k]\kind = #NAH_GLASS Or nahItem[k]\kind = #NAH_PICTURE
        *p = @nahShape[i * 32] : x = PeekF(*p) : y = PeekF(*p + 4) : w = PeekF(*p + 8) : h = PeekF(*p + 12)
      EndIf
      If nahGlassTouched(j, x, y, w, h)
        For a = first To last
          If nahGlassItem[a] <= k And nahGlassTouched(a, x, y, w, h) : ProcedureReturn #False : EndIf
        Next
      EndIf
    Next
  Next
  ProcedureReturn #True
EndProcedure

; The blur of every glass in the list before entry `last` that has none yet, in front of the frame that begins next.
; 0, or what went wrong (it is kept).
Procedure.i nahGlassMake(last.i)
  Protected g.i, m.i, j.i, rc.i, left.i, top.i, right.i, bottom.i, l2.i, t2.i, r2.i, b2.i, area.i
  While g < nahGlasses
    If nahGlassItem[g] >= last : Break : EndIf
    If nahGlassMade[g] : g + 1 : Continue : EndIf
    left = nahGlassX[g] : top = nahGlassY[g] : right = left + nahGlassW[g] : bottom = top + nahGlassH[g]
    area = nahGlassW[g] * nahGlassH[g]
    m = g : j = g + 1
    While j < nahGlasses
      If nahGlassItem[j] >= last Or nahGlassMade[j] Or nahGlassScale[j] <> nahGlassScale[g] Or nahGlassWork[j] <> nahGlassWork[g] : Break : EndIf
      l2 = left : t2 = top : r2 = right : b2 = bottom
      If nahGlassX[j] < l2 : l2 = nahGlassX[j] : EndIf
      If nahGlassY[j] < t2 : t2 = nahGlassY[j] : EndIf
      If nahGlassX[j] + nahGlassW[j] > r2 : r2 = nahGlassX[j] + nahGlassW[j] : EndIf
      If nahGlassY[j] + nahGlassH[j] > b2 : b2 = nahGlassY[j] + nahGlassH[j] : EndIf
      area + nahGlassW[j] * nahGlassH[j]
      If (r2 - l2) * (b2 - t2) * 2 > area * 3 : Break : EndIf               ; too much between them: two small pictures cost less
      If nahShares(g, m, j) = #False : Break : EndIf
      left = l2 : top = t2 : right = r2 : bottom = b2 : m = j : j + 1
    Wend
    rc = NeonServiceGlassBegin(right - left, bottom - top, nahGlassScale[g], nahBackR, nahBackG, nahBackB)
    If rc <> 0 : ProcedureReturn nahFail(rc, "beginning what is behind a glass") : EndIf
    nahPassOn = #True : nahPassPX = left : nahPassPY = top
    nahPassX = left * Util_BaseWidth / Util_WinWidth : nahPassY = top * Util_BaseHeight / Util_WinHeight
    nahPassW = (right - left) * Util_BaseWidth / Util_WinWidth : nahPassH = (bottom - top) * Util_BaseHeight / Util_WinHeight
    nahGroupFrom = g : nahGroupTo = m
    rc = nahPass(0, nahGlassItem[m])
    nahGroupFrom = -1 : nahWhole()
    If rc <> 0 : ProcedureReturn rc : EndIf
    rc = NeonServiceGlassEnd() : If rc <> 0 : ProcedureReturn nahFail(rc, "ending what is behind a glass") : EndIf
    NeonApp_GlassCaptures + 1
    For j = g To m
      rc = NeonServiceGlassBlur(j, nahGlassX[j] - left, nahGlassY[j] - top, nahGlassW[j], nahGlassH[j], nahGlassWork[j], nahGlassSigma[j])
      If rc <> 0 : ProcedureReturn nahFail(rc, "blurring what is behind a glass") : EndIf
      nahGlassMade[j] = #True
    Next
    g = m + 1
  Wend
  ProcedureReturn 0
EndProcedure

; The picture a mirror of this frame shows: for a mirror the frame as it stood before it, for a mirrored text
; the text alone. 0, or what went wrong (it is kept).
Procedure.i nahPictureMake(j.i)
  Protected k.i = nahPicItem[j], i.i, rc.i, ended.i, sx.f = Util_WinWidth / Util_BaseWidth, sy.f = Util_WinHeight / Util_BaseHeight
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
  If nahItem[k]\kind = #NAH_MIRROR
    ; glass that is seen in the mirror is blurred before the mirror's frame, not before the window's
    For i = 0 To nahGlasses - 1
      If nahGlassItem[i] < k And nahGlassTouched(i, nahPicX[j] / sx, nahPicY[j] / sy, nahPicW[j] / sx, nahPicH[j] / sy) : rc = nahGlassMake(k) : Break : EndIf
    Next
  EndIf
  nahPassOn = #True : nahPassPX = nahPicX[j] : nahPassPY = nahPicY[j]
  nahPassX = nahPicX[j] / sx : nahPassY = nahPicY[j] / sy : nahPassW = nahPicW[j] / sx : nahPassH = nahPicH[j] / sy
  If rc <> 0                           ; its glass could not be made: nothing is begun
  ElseIf nahItem[k]\kind = #NAH_MIRROR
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
  nahWhole()
  If rc = 0 And ended <> 0 : rc = nahFail(ended, "turning back from a mirror's picture") : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i nahSend()
  Protected j.i, rc.i, t.i, was.i
  NeonApp_Runs = 0 : NeonApp_TextRuns = 0 : NeonApp_TextCount = 0 : NeonApp_ShapeMicros = 0 : NeonApp_TextMicros = 0 : NeonApp_MirrorMicros = 0
  NeonApp_Glasses = nahGlasses : NeonApp_GlassCaptures = 0 : NeonApp_GlassMicros = 0
  nahWhole()
  If nahPictures > 0
    ; the mirrors' pictures first, each in a frame of its own, in the order the mirrors were asked for: one that
    ; lies in another's rectangle is ready when that one is drawn
    was = nahMicros()
    For j = 0 To nahPictures - 1
      If nahPictureMake(j) : ProcedureReturn nahError : EndIf
    Next
    NeonApp_MirrorMicros = nahMicros() - was
  EndIf
  If nahGlasses > 0
    was = nahMicros()
    If nahGlassMake(nahItems) : NeonServiceAbort() : ProcedureReturn nahError : EndIf
    NeonApp_GlassMicros = nahMicros() - was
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
