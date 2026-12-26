; SPDX-License-Identifier: MIT
; GlUIFlutterPro.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterPro.pbi - ScrollView, TreeView, SplitView, Reorder, Dismissible,
; Shimmer, Rating, ComboBox, FocusHalo, Flex/Grid Layout, Typography Scale,
; Spring Physics & Frosted Glass Backdrop Blur for GlUIFlutter
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; ============================================================================

; --- Private state ---
Structure nfSpringState Align #PB_Structure_AlignC
  Pos.f
  Vel.f
EndStructure

Structure nfScrollViewFrame Align #PB_Structure_AlignC
  ID.i
  X.f : Y.f : W.f : H.f : ContentH.f : Radius.f
  ShowBar.b
  DrawSurface.b
  UsedRoundClip.b
  *ScrollYPtr.Float
  OffsetY.f
EndStructure

Structure nfMirrorFrame Align #PB_Structure_AlignC
  X.f : Y.f : W.f : H.f
  FlipX.b : FlipY.b
EndStructure

Global Dim nfSvStack.nfScrollViewFrame(7)
Global nfSvDepth.i = 0
Global Dim nfMirrorStack.nfMirrorFrame(3)
Global nfMirrorDepth.i = 0

Global nfTreeInside.b = #False, nfTreeID.i = 0
Global nfTreeX.f, nfTreeY.f, nfTreeW.f, nfTreeH.f, nfTreeRowH.f
Global nfTreeRow.i = 0, nfTreeTop.f = 0.0
Global *nfTreeTopPtr.Integer = 0
Global NewMap nfTreeCount.i()

Global nfDragSplitID.i = 0, nfDragSplitVert.i = 0

Global nfReoInside.b = #False, nfReoID.i = 0
Global nfReoX.f, nfReoY.f, nfReoW.f, nfReoH.f, nfReoRowH.f, nfReoCount.i = 0
Global nfReoDragID.i = 0, nfReoDragIdx.i = -1, nfReoDropIdx.i = -1
Global nfReoDragGrabY.f = 0.0, nfReoDragLabel.s = "", nfReoDragSub.s = ""

Global nfDisDragID.i = 0, nfDisStartX.f = 0.0
Global NewMap nfDisOffset.f()

Global NewMap nfSprings.nfSpringState()
Global Dim nfTypeFonts.i(4)
Global Dim nfChromeMade.i(4)       ; the five NeonF_ChromeFonts made last
Global nfHostScale.f = 0.0         ; the scale NeonF_HostFit made the fonts for
Global nfHostWant.f = 0.0          ; and the one they are to be made for, when the window has come to rest
Global nfHostMs.q = 0              ; its last change

; The keyboard's focus (NeonF_KeyboardNav): on from Tab until the mouse is used, with where the mouse was.
Global nfKbdOn.b = #False, nfKbdMX.f = 0.0, nfKbdMY.f = 0.0

Global NewMap nfReoScroll.f()
Global nfReoContentH.f, nfReoOffset.f, nfReoBar.b
Global nfReoGrabID.i = 0, nfReoGrabIdx.i = -1, nfReoGrabTo.i = -1   ; the row a key or pad has picked up
Global nfDisShownID.i = 0, nfDisShown.b = #False                    ; the row whose action a key or pad has revealed

Procedure.b nfProBlocksMouse()
  If nfCombo\BlockLast : ProcedureReturn #True : EndIf
  ProcedureReturn #False
EndProcedure

Procedure nfResetPro()
  nfSvDepth = 0
  nfMirrorDepth = 0
  nfTreeInside = #False : *nfTreeTopPtr = 0 : ClearMap(nfTreeCount())
  nfDragSplitID = 0
  nfReoInside = #False : nfReoDragID = 0 : nfReoDragIdx = -1 : nfReoDropIdx = -1
  nfDisDragID = 0 : ClearMap(nfDisOffset())
  nfSuggestReset(@nfCombo)
  ClearMap(nfSprings())
  nfKbdOn = #False
  ClearMap(nfReoScroll()) : nfReoGrabID = 0 : nfReoGrabIdx = -1 : nfReoGrabTo = -1
  nfDisShownID = 0 : nfDisShown = #False
EndProcedure

Procedure NeonF_FontsFree()
  Protected i.i
  For i = 0 To 4
    If nfTypeFonts(i) : FreeGLFont(nfTypeFonts(i)) : nfTypeFonts(i) = 0 : EndIf
  Next
EndProcedure

Procedure nfShutdownPro()
  NeonF_FontsFree()
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 4A: MATERIAL 3 TYPOGRAPHY SCALE
; ----------------------------------------------------------------------------
; A letter of these fonts advances by its own width, a whole number of pixels. The engine's own rule adds 5 percent of
; the point size, and with every letter then set on a whole pixel one gap in two or three came out a pixel wider.

; Sizes below are the height of a line, as Neon_CreateFontPx takes it: a letter's own size is about three quarters
; of it, so a line of 19 holds Flutter's body text of 14, and one of 17 its small text of 12 to 13.
Procedure.b nfFontsMake(Array Made.i(1), Array Lines.f(1), Array Kinds.i(1), Scale.f)
  Protected i.i, face.s
  For i = 0 To 4
    face = Neon_FaceUI : If Kinds(i) < 0 : face = Neon_FaceMono : EndIf
    Made(i) = Neon_CreateFontPx(face, Round(Lines(i) * Scale, #PB_Round_Nearest), nfMax(Kinds(i), 0))
    If Made(i) = 0
      For i = 0 To 4 : If Made(i) : FreeGLFont(Made(i)) : Made(i) = 0 : EndIf : Next
      ProcedureReturn #False
    EndIf
    nfFontEven(Made(i))
  Next
  ProcedureReturn #True
EndProcedure

Procedure.b NeonF_FontsInit(Scale.f = 1.0)
  If Scale <= 0.0 : Scale = 1.0 : EndIf
  Protected Dim made.i(4), Dim lines.f(4), Dim kinds.i(4), i.i
  lines(0) = 44.0 : kinds(0) = #PB_Font_Bold   ; Display
  lines(1) = 32.0 : kinds(1) = #PB_Font_Bold   ; Headline
  lines(2) = 23.0 : kinds(2) = #PB_Font_Bold   ; Title
  lines(3) = 19.0                              ; Body
  lines(4) = 17.0 : kinds(4) = #PB_Font_Bold   ; Label
  If Not nfFontsMake(made(), lines(), kinds(), Scale) : ProcedureReturn #False : EndIf
  NeonF_FontsFree()
  For i = 0 To 4 : nfTypeFonts(i) = made(i) : Next
  ProcedureReturn #True
EndProcedure

; The five fonts every widget draws with (*Neon_FontUI, Small, Bold, Mono, Italic), at sizes one can read, from the
; typefaces selected with Neon_UseFaceSet / Neon_SetFaces. Fonts the program made itself are not freed.
Declare nfFontsNew()
Procedure.b NeonF_ChromeFonts(Scale.f = 1.0)
  If Scale <= 0.0 : Scale = 1.0 : EndIf
  Protected Dim made.i(4), Dim lines.f(4), Dim kinds.i(4), i.i
  lines(0) = 19.0                              ; UI
  lines(1) = 17.0                              ; small
  lines(2) = 20.0 : kinds(2) = #PB_Font_Bold   ; bold
  lines(3) = 18.0 : kinds(3) = -1              ; mono
  lines(4) = 19.0 : kinds(4) = #PB_Font_Italic ; italic
  If Not nfFontsMake(made(), lines(), kinds(), Scale) : ProcedureReturn #False : EndIf
  If *Neon_FontUI = nfChromeMade(0) And nfChromeMade(0) : FreeGLFont(nfChromeMade(0)) : EndIf
  If *Neon_FontSmall = nfChromeMade(1) And nfChromeMade(1) : FreeGLFont(nfChromeMade(1)) : EndIf
  If *Neon_FontBold = nfChromeMade(2) And nfChromeMade(2) : FreeGLFont(nfChromeMade(2)) : EndIf
  If *Neon_FontMono = nfChromeMade(3) And nfChromeMade(3) : FreeGLFont(nfChromeMade(3)) : EndIf
  If *Neon_FontItalic = nfChromeMade(4) And nfChromeMade(4) : FreeGLFont(nfChromeMade(4)) : EndIf
  *Neon_FontUI = made(0) : *Neon_FontSmall = made(1) : *Neon_FontBold = made(2)
  *Neon_FontMono = made(3) : *Neon_FontItalic = made(4)
  For i = 0 To 4 : nfChromeMade(i) = made(i) : Next
  nfFontsNew()                                 ; a new font may stand where an old one stood
  ProcedureReturn #True
EndProcedure

; Making ten fonts takes some hundredths of a second, too long for every step of a window's edge being dragged: the
; first are made at once, later ones by NeonF_OverlayEnd when the size has rested for a moment.
; What the fonts are made from: a program that selects other faces has them made again at the end of the frame
Global nfHostFaces.s = ""

Procedure.b nfHostFonts()
  nfHostFaces = nfFacesNow()
  If Not NeonF_ChromeFonts(nfHostWant) Or Not NeonF_FontsInit(nfHostWant) : ProcedureReturn #False : EndIf
  nfHostScale = nfHostWant
  ProcedureReturn #True
EndProcedure

Procedure nfHostSettle()
  If nfHostScale <= 0.0 : ProcedureReturn : EndIf
  If nfFacesNow() <> nfHostFaces : Neon_AnimationActive = #True : nfHostFonts() : ProcedureReturn : EndIf
  If Abs(nfHostWant - nfHostScale) < 0.005 : ProcedureReturn : EndIf
  Neon_AnimationActive = #True                      ; a program that draws only when asked to draws on until it is done
  If ElapsedMilliseconds() - nfHostMs >= 120 : nfHostFonts() : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; HOSTING: ONE CANVAS UNIT IS ONE PIXEL, ON WINDOWS AND ON LINUX
; ----------------------------------------------------------------------------
; Text is sharp only when a letter is drawn at the size it was made. A canvas of a fixed size that the letterbox
; (GL_HandleResize) stretches over the window stretches the letters with it. This does instead what the hosting notes
; at the top of GlUIChrome.pbi ask of an application (blocks 4 and 5a), for both systems:
;   Windows - the program is built /DPIAWARE; the drawable is the window's client rectangle in real pixels
;             (GL_ClientPixels), which is more than the window's own size on a scaled desktop.
;   Linux   - there is no such switch: GTK gives the window's scale, read here every time because the window may have
;             gone to another screen (GL_HostScaleRead), and the drawable is the window's size times that.
; The pointer goes into Neon_ChromeBeginFrame as WindowMouseX / WindowMouseY give it on both: they are pixels on
; Windows and the toolkit's units on Linux, where MapPhysicalToVirtual multiplies them itself.
;
; Call it after the window is open and its typefaces are selected, and again at every #PB_Event_SizeWindow and
; #PB_Event_MoveWindow, in place of GL_HandleResize. Without a design size Neon_UIScale is the display's scale: a
; bigger window shows more. With one, it is what makes DesignW x DesignH fill the window, centred. Write every
; measure of the program's own as Neon_S(). The OpenGL context has to be current. The first call makes the fonts and
; returns #True when it could; later ones leave that to NeonF_OverlayEnd and return #False.

Procedure.i NeonF_FontOf(Role.i)
  If Role >= 0 And Role <= 4 And nfTypeFonts(Role)
    ProcedureReturn nfTypeFonts(Role)
  EndIf
  Select Role
    Case #NEONF_TYPE_DISPLAY, #NEONF_TYPE_HEADLINE, #NEONF_TYPE_TITLE
      If *Neon_FontBold : ProcedureReturn *Neon_FontBold : EndIf
      ProcedureReturn *Neon_FontUI
    Case #NEONF_TYPE_LABEL
      If *Neon_FontSmall : ProcedureReturn *Neon_FontSmall : EndIf
      ProcedureReturn *Neon_FontUI
    Default
      ProcedureReturn *Neon_FontUI
  EndSelect
EndProcedure

Procedure NeonF_Text(Role.i, X.f, Y.f, Text.s, R.f = -1.0, G.f = -1.0, B.f = -1.0, A.f = 1.0)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If R < 0.0 : R = *T\OnSurfaceR : G = *T\OnSurfaceG : B = *T\OnSurfaceB : EndIf
  Protected *f.GLFont = NeonF_FontOf(Role)
  If *f : Neon_Text(*f, X, Y, Text, R, G, B, A) : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 4B: FLUTTER EASING CURVES & SUB-STEPPED SPRING PHYSICS
; ----------------------------------------------------------------------------
Procedure.f NeonF_Ease(Curve.i, T.f)
  T = nfClamp(T, 0.0, 1.0)
  Protected u.f, c1.f, c3.f
  Select Curve
    Case #NEONF_CURVE_EASE_OUT_CUBIC
      u = 1.0 - T : ProcedureReturn 1.0 - u * u * u
    Case #NEONF_CURVE_EASE_IN_OUT
      If T < 0.5 : ProcedureReturn 4.0 * T * T * T : EndIf
      u = -2.0 * T + 2.0 : ProcedureReturn 1.0 - (u * u * u) * 0.5
    Case #NEONF_CURVE_EASE_OUT_BACK
      c1 = 1.70158 : c3 = c1 + 1.0 : u = T - 1.0
      ProcedureReturn 1.0 + c3 * u * u * u + c1 * u * u
    Case #NEONF_CURVE_ELASTIC_OUT
      If T <= 0.0 : ProcedureReturn 0.0 : EndIf
      If T >= 1.0 : ProcedureReturn 1.0 : EndIf
      ProcedureReturn Pow(2.0, -10.0 * T) * Sin((T * 10.0 - 0.75) * (2.0 * #PI / 3.0)) + 1.0
    Case #NEONF_CURVE_BOUNCE_OUT
      If T < 1.0 / 2.75
        ProcedureReturn 7.5625 * T * T
      ElseIf T < 2.0 / 2.75
        T - 1.5 / 2.75 : ProcedureReturn 7.5625 * T * T + 0.75
      ElseIf T < 2.5 / 2.75
        T - 2.25 / 2.75 : ProcedureReturn 7.5625 * T * T + 0.9375
      Else
        T - 2.625 / 2.75 : ProcedureReturn 7.5625 * T * T + 0.984375
      EndIf
    Default
      ProcedureReturn T
  EndSelect
EndProcedure

; Frame-rate-independent damped harmonic spring (sub-stepped <= 2 ms so 60 Hz & 240 Hz match).
Procedure.f NeonF_Spring(Key.s, Target.f, Stiffness.f = 260.0, Damping.f = 20.0, Initial.f = -999999.0)
  If Not FindMapElement(nfSprings(), Key)
    AddMapElement(nfSprings(), Key)
    If Initial <= -999998.0 : nfSprings()\Pos = Target : Else : nfSprings()\Pos = Initial : EndIf
    nfSprings()\Vel = 0.0
  EndIf
  Protected pos.f = nfSprings()\Pos, vel.f = nfSprings()\Vel
  Protected remDt.f = nfClamp(Neon_DeltaTime, 0.0, 0.05)
  Protected stepDt.f, acc.f
  While remDt > 0.00001
    stepDt = nfMin(remDt, 0.002)
    acc = Stiffness * (Target - pos) - Damping * vel
    vel + acc * stepDt
    pos + vel * stepDt
    remDt - stepDt
  Wend
  If Abs(Target - pos) < 0.001 And Abs(vel) < 0.01
    pos = Target : vel = 0.0
  Else
    Neon_AnimationActive = #True
  EndIf
  nfSprings()\Pos = pos : nfSprings()\Vel = vel
  ProcedureReturn pos
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 4C: FROSTED GLASS / BACKDROP BLUR CARD
; ----------------------------------------------------------------------------
Procedure NeonF_GlassCard(X.f, Y.f, W.f, H.f, Radius.f = -1.0, BlurStrength.f = 1.0, TintAlpha.f = 0.28)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius
  If rad < 0.0 : rad = Neon_S(*T\RadiusLarge) : EndIf
  NeonF_Shadow(X, Y, W, H, rad, 2.5)
  nfDrawGlassQuad(X, Y, W, H, rad, BlurStrength, *T\SurfaceR, *T\SurfaceG, *T\SurfaceB, nfClamp(TintAlpha, 0.0, 0.95))
  ; Subtle luminous glass rim
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.2), 1.0, 1.0, 1.0, 0.22)
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 1: GENERAL SCROLLABLE VIEWPORT (SingleChildScrollView)
; ----------------------------------------------------------------------------
Procedure NeonF_ScrollViewBegin(ID.i, X.f, Y.f, W.f, H.f, ContentH.f, *ScrollY.Float, Radius.f = -1.0, ShowBar.b = #True, DrawSurface.b = #True)
  If nfSvDepth >= 8 Or Not *ScrollY : ProcedureReturn : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius
  If rad < 0.0
    If DrawSurface : rad = Neon_S(*T\RadiusMedium) : Else : rad = 0.0 : EndIf
  EndIf
  Protected maxScr.f = nfMax(ContentH - H, 0.0)
  Protected key.s = "nfsvt:" + Str(ID)
  Protected target.f = *ScrollY\f
  If FindMapElement(Neon_Animation(), key) : target = Neon_Animation() : EndIf

  Protected scrollKey.s = "view" + Str(ID), drag.f = nfGlideTake(scrollKey)
  If drag <> 0.0
    target = *ScrollY\f - drag : Neon_Animation("nfsv:" + Str(ID)) = nfClamp(target, 0.0, maxScr)
  EndIf
  If Neon_Wheel <> 0 And nfScrollMine(scrollKey) And nfCanHit(X, Y, W, H) And maxScr > 0.0
    target - Neon_Wheel * Neon_S(48.0)
    Neon_Wheel = 0
  EndIf
  target = nfClamp(target, 0.0, maxScr)
  Neon_Animation(key) = target

  Protected curY.f = Neon_Animate("nfsv:" + Str(ID), target, 18.0, *ScrollY\f)
  curY = nfClamp(curY, 0.0, maxScr)
  *ScrollY\f = curY

  Protected clipW.f = W - Bool(ShowBar) * Neon_S(12.0)
  Protected useRound.b = Bool(rad > 0.5)
  nfSvStack(nfSvDepth)\ID = ID
  nfSvStack(nfSvDepth)\X = X : nfSvStack(nfSvDepth)\Y = Y
  nfSvStack(nfSvDepth)\W = W : nfSvStack(nfSvDepth)\H = H
  nfSvStack(nfSvDepth)\ContentH = ContentH : nfSvStack(nfSvDepth)\Radius = rad
  nfSvStack(nfSvDepth)\ShowBar = ShowBar
  nfSvStack(nfSvDepth)\DrawSurface = DrawSurface
  nfSvStack(nfSvDepth)\UsedRoundClip = useRound
  nfSvStack(nfSvDepth)\ScrollYPtr = *ScrollY
  nfSvStack(nfSvDepth)\OffsetY = curY
  nfSvDepth + 1
  If nfViewDepth < 8
    nfViewStack(nfViewDepth)\Key = Str(ID) : nfViewStack(nfViewDepth)\Kind = 0
    nfViewStack(nfViewDepth)\Y = Y : nfViewStack(nfViewDepth)\H = H
    nfViewStack(nfViewDepth)\Off = curY : nfViewStack(nfViewDepth)\MaxOff = maxScr
  EndIf
  nfViewDepth + 1

  If DrawSurface
    NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  EndIf
  If useRound
    NeonF_ClipRoundBegin(X, Y, clipW, H, rad)
  Else
    nfScissorPush(X, Y, clipW, H)
  EndIf
EndProcedure

Procedure.f NeonF_ScrollOffsetY()
  If nfSvDepth <= 0 : ProcedureReturn 0.0 : EndIf
  ProcedureReturn nfSvStack(nfSvDepth - 1)\OffsetY
EndProcedure

Procedure NeonF_ScrollViewEnd()
  If nfSvDepth <= 0 : ProcedureReturn : EndIf
  nfSvDepth - 1 : If nfViewDepth > 0 : nfViewDepth - 1 : EndIf
  Protected *S.nfScrollViewFrame = @nfSvStack(nfSvDepth)
  If *S\UsedRoundClip
    NeonF_ClipRoundEnd()
  Else
    nfScissorPop()
  EndIf
  If *S\DrawSurface
    NeonF_RoundBorder(*S\X, *S\Y, *S\W, *S\H, *S\Radius, Neon_S(1.0),
                      NeonF_Theme\OutlineVarR, NeonF_Theme\OutlineVarG, NeonF_Theme\OutlineVarB, 0.5)
  EndIf
  If *S\ShowBar
    Protected totalPx.i = Int(*S\ContentH), visPx.i = Int(*S\H), topPx.i = Int(*S\OffsetY)
    If NeonF_ScrollBarV(*S\ID + 650000, *S\X + *S\W - Neon_S(11.0), *S\Y + Neon_S(6.0),
                        Neon_S(9.0), *S\H - Neon_S(12.0), totalPx, visPx, @topPx)
      *S\ScrollYPtr\f = topPx * 1.0
      Neon_Animation("nfsvt:" + Str(*S\ID)) = *S\ScrollYPtr\f
      Neon_Animation("nfsv:" + Str(*S\ID)) = *S\ScrollYPtr\f
    EndIf
  EndIf
  nfScrollSeen("view" + Str(*S\ID), *S\X, *S\Y, *S\W, *S\H, Bool(*S\ContentH > *S\H + 0.5))
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2A: FORM VALIDATION / HELPER & ERROR CAPTIONS
; ----------------------------------------------------------------------------
Procedure NeonF_FieldDecorate(X.f, Y.f, W.f, H.f, HelperText.s = "", ErrorText.s = "", CurLen.i = -1, MaxLen.i = -1)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected hasErr.b = Bool(ErrorText <> "" Or (MaxLen > 0 And CurLen > MaxLen))
  If hasErr
    NeonF_RoundBorder(X, Y, W, H, Neon_S(*T\RadiusMedium), Neon_S(1.8), *T\ErrorR, *T\ErrorG, *T\ErrorB, 1.0)
  EndIf
  Protected capY.f = Y + H + Neon_S(4.0)
  Protected msg.s = HelperText : If ErrorText <> "" : msg = ErrorText : EndIf
  Protected mr.f = *T\OnSurfaceVarR, mg.f = *T\OnSurfaceVarG, mb.f = *T\OnSurfaceVarB
  If hasErr : mr = *T\ErrorR : mg = *T\ErrorG : mb = *T\ErrorB : EndIf
  If msg <> ""
    Neon_Text(*fs, X + Neon_S(12.0), capY, Neon_FitText(*fs, msg, W - Neon_S(64.0)), mr, mg, mb)
  EndIf
  If ErrorText <> "" : nfSayHelp(ErrorText) : ElseIf HelperText <> "" : nfSayHelp(HelperText) : EndIf
  If MaxLen > 0 And CurLen >= 0
    Neon_TextRight(*fs, X + W - Neon_S(10.0), capY, Str(CurLen) + "/" + Str(MaxLen), mr, mg, mb)
  EndIf
EndProcedure

Procedure.b NeonF_ValidatedField(ID.i, X.f, Y.f, W.f, H.f, *Text.String, Label.s, Placeholder.s, ErrorText.s, HelperText.s = "", MaxLen.i = 0, Style.i = #NEONF_FIELD_OUTLINED, *CaretPos.Integer = 0, ObscureText.b = #False)
  Protected sub.b = NeonF_TextField(ID, X, Y, W, H, *Text, Label, Placeholder, Style, *CaretPos, #True, ObscureText)
  Protected cLen.i = -1 : If *Text : cLen = Len(*Text\s) : EndIf
  NeonF_FieldDecorate(X, Y, W, H, HelperText, ErrorText, cLen, MaxLen)
  If Label <> "" And (ErrorText <> "" Or (MaxLen > 0 And cLen > MaxLen)) And Not (Style = #NEONF_FIELD_FILLED And H >= Neon_S(46.0))
    ; the error border has just been drawn through the label that sits on it: the label again, over it
    Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
    If *fs
      NeonF_RoundRect(X + Neon_S(10.0), Y - *fs\LineHeight * 0.55, Neon_TextWidth(*fs, Label) + Neon_S(8.0), *fs\LineHeight + Neon_S(2.0),
                      Neon_S(3.0), NeonF_Theme\SurfaceLowR, NeonF_Theme\SurfaceLowG, NeonF_Theme\SurfaceLowB, 1.0)
      Neon_Text(*fs, X + Neon_S(14.0), Y - *fs\LineHeight * 0.5, Label, NeonF_Theme\ErrorR, NeonF_Theme\ErrorG, NeonF_Theme\ErrorB)
    EndIf
  EndIf
  ProcedureReturn sub
EndProcedure

; ----------------------------------------------------------------------------
; SWITCH LIST TILE (Flutter SwitchListTile: left title/subtitle + right switch)
; ----------------------------------------------------------------------------
Procedure.b NeonF_SwitchTile(ID.i, X.f, Y.f, W.f, H.f, Title.s, *State.Integer, Subtitle.s = "", Icon.i = #NEONF_ICON_NONE, Enabled.b = #True, DrawSurface.b = #False)
  If Not *State : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Neon_S(*T\RadiusMedium)
  Protected hotKey.i = Neon_HotKey(62, ID, 0)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, W, H))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, W, H, hotKey)
  EndIf

  Protected keyStr.s = "nfswt:" + Str(ID)
  Protected hover.f = Neon_Animate(keyStr + "h", Bool(over), 18.0, 0.0)
  Protected changed.b = #False
  If over And Neon_MouseClicked
    If *State\i : *State\i = 0 : Else : *State\i = 1 : EndIf
    changed = #True
    NeonF_RippleTrigger(keyStr, Neon_MX, Neon_MY, Sqr(W * W + H * H) * 0.65)
  EndIf

  nfSay(#NEONF_ROLE_CHECK, nfSayJoin(Title, Subtitle), X, Y, W, H, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(*State\i, #NEONF_IS_CHECKED))
  If DrawSurface
    NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.45)
  EndIf
  If Enabled And hover > 0.005
    NeonF_RoundRect(X, Y, W, H, rad, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hover * 0.07)
  EndIf
  NeonF_RippleDraw(keyStr, X, Y, W, H, rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.16)

  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf
  Protected trackW.f = Neon_S(52.0), trackH.f = Neon_S(32.0)
  Protected swX.f = X + W - Neon_S(14.0) - trackW
  Protected swY.f = Y + (H - trackH) * 0.5
  Protected leftX.f = X + Neon_S(14.0)

  If Icon <> #NEONF_ICON_NONE
    Protected icoS.f = Neon_S(20.0)
    NeonF_Icon(Icon, leftX + icoS * 0.5, Y + H * 0.5, icoS, *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
    leftX + icoS + Neon_S(12.0)
  EndIf

  Protected availW.f = nfMax(swX - leftX - Neon_S(12.0), Neon_S(24.0))
  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(13.0) : If *fs : slh = *fs\LineHeight : EndIf

  If Subtitle <> "" And H >= lh + slh + Neon_S(8.0)
    Protected ty.f = Y + (H - (lh + slh + Neon_S(2.0))) * 0.5
    Neon_Text(*f, leftX, ty, Neon_FitText(*f, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
    Neon_Text(*fs, leftX, ty + lh + Neon_S(2.0), Neon_FitText(*fs, Subtitle, availW), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
  Else
    Neon_Text(*f, leftX, Y + (H - lh) * 0.5, Neon_FitText(*f, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
  EndIf

  ; Right-aligned Material 3 switch visual (driven by the tile's state)
  Protected isOn.f = Bool(*State\i <> 0)
  Protected anim.f = Neon_Animate(keyStr + "a", isOn, 20.0, isOn)
  Protected trR.f = nfLerp(*T\SurfaceHighestR, *T\PrimaryR, anim)
  Protected trG.f = nfLerp(*T\SurfaceHighestG, *T\PrimaryG, anim)
  Protected trB.f = nfLerp(*T\SurfaceHighestB, *T\PrimaryB, anim)
  Protected trA.f = 1.0 : If Not Enabled : trA = 0.32 : EndIf
  NeonF_RoundRect(swX, swY, trackW, trackH, trackH * 0.5, trR, trG, trB, trA)
  If anim < 0.99
    NeonF_RoundBorder(swX, swY, trackW, trackH, trackH * 0.5, Neon_S(1.8),
                      *T\OutlineR, *T\OutlineG, *T\OutlineB, (1.0 - anim) * trA)
  EndIf
  Protected offCX.f = swX + trackH * 0.5
  Protected onCX.f  = swX + trackW - trackH * 0.5
  Protected thumbCX.f = nfLerp(offCX, onCX, anim)
  Protected thumbCY.f = swY + trackH * 0.5
  Protected thumbR.f  = Neon_S(nfLerp(8.0, 12.0, anim))
  If over And Neon_MouseDown : thumbR = Neon_S(13.5) : EndIf
  Protected thR.f = nfLerp(*T\OutlineR, *T\OnPrimaryR, anim)
  Protected thG.f = nfLerp(*T\OutlineG, *T\OnPrimaryG, anim)
  Protected thB.f = nfLerp(*T\OutlineB, *T\OnPrimaryB, anim)
  NeonF_Circle(thumbCX, thumbCY, thumbR, thR, thG, thB, trA)
  If anim > 0.35
    NeonF_Icon(#NEONF_ICON_CHECK, thumbCX, thumbCY, thumbR * 1.15,
               *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, nfClamp((anim - 0.35) / 0.65, 0.0, 1.0) * trA)
  EndIf
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; HUD MIRRORING (Canvas/Region Mirror & Standalone Mirrored Text)
; ----------------------------------------------------------------------------
Procedure NeonF_MirrorRect(X.f, Y.f, W.f, H.f, FlipX.b = #True, FlipY.b = #False)
  nfDrawMirrorQuad(X, Y, W, H, FlipX, FlipY)
EndProcedure

Procedure NeonF_MirrorBegin(X.f = 0.0, Y.f = 0.0, W.f = 0.0, H.f = 0.0, FlipX.b = #True, FlipY.b = #False)
  If nfMirrorDepth >= 4 : ProcedureReturn : EndIf
  If W <= 0.0 : X = 0.0 : W = Util_BaseWidth : EndIf
  If H <= 0.0 : Y = 0.0 : H = Util_BaseHeight : EndIf
  nfMirrorStack(nfMirrorDepth)\X = X : nfMirrorStack(nfMirrorDepth)\Y = Y
  nfMirrorStack(nfMirrorDepth)\W = W : nfMirrorStack(nfMirrorDepth)\H = H
  nfMirrorStack(nfMirrorDepth)\FlipX = FlipX : nfMirrorStack(nfMirrorDepth)\FlipY = FlipY
  nfMirrorDepth + 1
  nfScissorPush(X, Y, W, H)
EndProcedure

Procedure NeonF_MirrorEnd()
  If nfMirrorDepth <= 0 : ProcedureReturn : EndIf
  nfMirrorDepth - 1
  Protected *M.nfMirrorFrame = @nfMirrorStack(nfMirrorDepth)
  nfScissorPop()
  nfDrawMirrorQuad(*M\X, *M\Y, *M\W, *M\H, *M\FlipX, *M\FlipY)
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2B: CURVED TREE VIEW
; ----------------------------------------------------------------------------
Procedure NeonF_TreeBegin(ID.i, X.f, Y.f, W.f, H.f, RowH.f, *Top.Integer, CardStyle.i = #NEONF_CARD_FILLED)
  nfEnsureTheme()
  nfTreeID = ID : nfTreeX = X : nfTreeY = Y : nfTreeW = W : nfTreeH = H
  nfTreeRowH = nfMax(RowH, Neon_S(26.0)) : nfTreeRow = 0 : *nfTreeTopPtr = *Top : nfTreeInside = #True

  Protected pad.f = Neon_S(6.0), innerH.f = nfMax(H - pad * 2.0, 1.0)
  Protected vis.i = nfMax(Int(innerH / nfTreeRowH), 1)
  Protected total.i = nfTreeCount(Str(ID))
  Protected maxTop.i = total - vis : If maxTop < 0 : maxTop = 0 : EndIf

  Protected scrollKey.s = "tree" + Str(ID)
  If Neon_Wheel <> 0 And nfScrollMine(scrollKey) And nfCanHit(X, Y, W, H) : *Top\i - Neon_Wheel * 3 : Neon_Wheel = 0 : EndIf
  *Top\i + nfGlideRows(scrollKey, nfTreeRowH)
  If *Top\i > maxTop : *Top\i = maxTop : EndIf
  If *Top\i < 0 : *Top\i = 0 : EndIf
  nfTreeTop = nfSmoothTop(scrollKey, *Top\i)

  NeonF_Card(X, Y, W, H, "", CardStyle, 1.5, Neon_S(NeonF_Theme\RadiusMedium))
  nfSayBegin(#NEONF_ROLE_TREE, "", X, Y, W, H)
  nfScissorPush(X + pad, Y + pad, W - Neon_S(14.0) - pad, innerH)
EndProcedure

Procedure.b NeonF_TreeNode(Label.s, Depth.i, HasChildren.b, *Expanded.Integer = 0, Selected.b = #False, Icon.i = 0)
  If Not nfTreeInside : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected idx.i = nfTreeRow : nfTreeRow + 1
  Protected pad.f = Neon_S(6.0), innerY.f = nfTreeY + pad, innerH.f = nfTreeH - pad * 2.0
  Protected ry.f = innerY + (idx - nfTreeTop) * nfTreeRowH
  Protected vis.i = nfMax(Int(innerH / nfTreeRowH), 1), firstRow.i = *nfTreeTopPtr\i
  Protected asked.f
  If HasChildren And *Expanded : If nfAskedNum(Neon_HotKey(53, nfTreeID, idx), @asked) : *Expanded\i = Bool(asked <> 0.0) : EndIf : EndIf
  If nfAccOn And idx >= firstRow - 1 And idx <= firstRow + vis
    Protected how.i = nfSayIf(Selected, #NEONF_IS_SELECTED)
    If HasChildren And *Expanded : how | #NEONF_IS_EXPANDABLE | nfSayIf(*Expanded\i, #NEONF_IS_EXPANDED) : EndIf
    nfSay(#NEONF_ROLE_TREEITEM, Label, nfTreeX + pad, ry, nfTreeW - pad * 2.0 - Neon_S(12.0), nfTreeRowH, Neon_HotKey(53, nfTreeID, idx), how)
    nfSayMore("", Depth + 1)
  EndIf
  If idx = firstRow - 1 Or idx = firstRow + vis
    nfHideRow(nfTreeX + pad, ry, nfTreeW - pad * 2.0 - Neon_S(12.0), nfTreeRowH, Neon_HotKey(53, nfTreeID, idx), "tree" + Str(nfTreeID),
              *nfTreeTopPtr, firstRow + Bool(idx > firstRow) * 2 - 1)
  EndIf
  If ry + nfTreeRowH <= innerY Or ry >= innerY + innerH : ProcedureReturn #False : EndIf

  Protected rx.f = nfTreeX + pad, rw.f = nfTreeW - pad * 2.0 - Neon_S(12.0)
  Protected indent.f = Depth * Neon_S(18.0)
  Protected chevX.f = rx + Neon_S(6.0) + indent, chevS.f = Neon_S(18.0)
  Protected overChev.b = Bool(HasChildren And *Expanded And nfCanHit(chevX, ry + (nfTreeRowH - chevS) * 0.5, chevS, chevS))
  Protected overRow.b = Bool(nfCanHit(rx, ry, rw, nfTreeRowH) And Neon_MY >= innerY And Neon_MY < innerY + innerH And Not overChev)
  If idx >= firstRow And idx < firstRow + vis And Not NeonF_OverlayBlocksMouse() : nfZone(rx, ry, rw, nfTreeRowH, Neon_HotKey(53, nfTreeID, idx)) : EndIf

  If overChev And Neon_MouseClicked
    If *Expanded\i : *Expanded\i = 0 : Else : *Expanded\i = 1 : EndIf
  EndIf
  If Neon_NavOn And overRow And HasChildren And *Expanded     ; by key or pad: Right opens the branch, Left closes it
    If Neon_KeyCode = #PB_Shortcut_Right : *Expanded\i = 1 : Neon_KeyCode = 0 : EndIf
    If Neon_KeyCode = #PB_Shortcut_Left : *Expanded\i = 0 : Neon_KeyCode = 0 : EndIf
  EndIf

  If Selected
    NeonF_RoundRect(rx, ry + Neon_S(1.0), rw, nfTreeRowH - Neon_S(2.0), Neon_S(*T\RadiusSmall),
                    *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)
  ElseIf overRow
    NeonF_RoundRect(rx, ry + Neon_S(1.0), rw, nfTreeRowH - Neon_S(2.0), Neon_S(*T\RadiusSmall),
                    *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.08)
  EndIf

  ; Indentation guide hairlines
  Protected d.i
  For d = 0 To Depth - 1
    NeonF_RoundRect(rx + Neon_S(14.0) + d * Neon_S(18.0), ry, Neon_S(1.0), nfTreeRowH, 0.0,
                    *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.45)
  Next

  Protected fr.f = *T\OnSurfaceR, fg.f = *T\OnSurfaceG, fb.f = *T\OnSurfaceB
  If Selected : fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB : EndIf

  If HasChildren
    Protected cIco.i = #NEONF_ICON_CHEVRON_RIGHT
    If *Expanded And *Expanded\i : cIco = #NEONF_ICON_CHEVRON_DOWN : EndIf
    NeonF_Icon(cIco, chevX + chevS * 0.5, ry + nfTreeRowH * 0.5, Neon_S(10.0), fr, fg, fb)
  EndIf

  Protected tx.f = chevX + chevS + Neon_S(4.0)
  If Icon <> #NEONF_ICON_NONE
    NeonF_Icon(Icon, tx + Neon_S(8.0), ry + nfTreeRowH * 0.5, Neon_S(14.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB)
    tx + Neon_S(22.0)
  EndIf
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Neon_Text(*f, tx, ry + (nfTreeRowH - lh) * 0.5, Neon_FitText(*f, Label, rx + rw - tx - Neon_S(6.0)), fr, fg, fb)
  ProcedureReturn Bool(overRow And Neon_MouseClicked)
EndProcedure

Procedure NeonF_TreeEnd()
  If Not nfTreeInside : ProcedureReturn : EndIf
  nfScissorPop()
  nfSayEnd()
  nfTreeCount(Str(nfTreeID)) = nfTreeRow
  Protected pad.f = Neon_S(6.0), vis.i = nfMax(Int((nfTreeH - pad * 2.0) / nfTreeRowH), 1)
  NeonF_ScrollBarV(nfTreeID + 680000, nfTreeX + nfTreeW - Neon_S(12.0), nfTreeY + pad,
                   Neon_S(10.0), nfTreeH - pad * 2.0, nfTreeRow, vis, *nfTreeTopPtr)
  nfScrollSeen("tree" + Str(nfTreeID), nfTreeX, nfTreeY, nfTreeW, nfTreeH, Bool(nfTreeRow > vis))
  nfTreeInside = #False
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2C: CURVED SPLIT VIEW (Draggable resizable panes)
; ----------------------------------------------------------------------------
Procedure.b NeonF_SplitView(ID.i, X.f, Y.f, W.f, H.f, *Ratio.Float, Vertical.b = #False, MinRatio.f = 0.15, MaxRatio.f = 0.85)
  If Not *Ratio : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  *Ratio\f = nfClamp(*Ratio\f, MinRatio, MaxRatio)
  Protected barS.f = Neon_S(10.0), changed.b = #False
  Protected bx.f, by.f, bw.f, bh.f

  If Vertical
    Protected splitY.f = Y + (H - barS) * *Ratio\f
    bx = X : by = splitY : bw = W : bh = barS
  Else
    Protected splitX.f = X + (W - barS) * *Ratio\f
    bx = splitX : by = Y : bw = barS : bh = H
  EndIf

  Protected over.b = nfCanHit(bx, by, bw, bh)
  If Not NeonF_OverlayBlocksMouse() : nfZone(bx, by, bw, bh, Neon_HotKey(54, ID, Bool(Vertical))) : EndIf
  Protected asked.f
  If nfAskedNum(Neon_HotKey(54, ID, Bool(Vertical)), @asked) : *Ratio\f = nfClamp(asked / 100.0, MinRatio, MaxRatio) : changed = #True : EndIf
  nfSay(#NEONF_ROLE_SLIDER, NeonF_WordDivider, bx, by, bw, bh, Neon_HotKey(54, ID, Bool(Vertical)))
  nfSayRange(Int(*Ratio\f * 100.0 + 0.5), MinRatio * 100.0, MaxRatio * 100.0, 2.0)
  If over And Neon_NavOn                 ; by key or pad: the arrows move the bar
    Protected navStep.f = 0.0
    Select Neon_KeyCode
      Case #PB_Shortcut_Left, #PB_Shortcut_Up    : navStep = -0.02
      Case #PB_Shortcut_Right, #PB_Shortcut_Down : navStep = 0.02
    EndSelect
    If navStep <> 0.0 : *Ratio\f = nfClamp(*Ratio\f + navStep, MinRatio, MaxRatio) : changed = #True : Neon_KeyCode = 0 : EndIf
  ElseIf over And Neon_MouseClicked
    nfDragSplitID = ID : nfDragSplitVert = Bool(Vertical)
  EndIf
  If Not Neon_MouseDown And nfDragSplitID = ID : nfDragSplitID = 0 : EndIf

  If nfDragSplitID = ID And Neon_MouseDown
    Protected nr.f
    If Vertical : nr = (Neon_MY - Y - barS * 0.5) / nfMax(H - barS, 1.0)
    Else : nr = (Neon_MX - X - barS * 0.5) / nfMax(W - barS, 1.0) : EndIf
    nr = nfClamp(nr, MinRatio, MaxRatio)
    If Abs(nr - *Ratio\f) > 0.0005 : *Ratio\f = nr : changed = #True : EndIf
  EndIf

  If Vertical
    splitY = Y + (H - barS) * *Ratio\f
    bx = X : by = splitY : bw = W : bh = barS
    NeonF_Split1X = X : NeonF_Split1Y = Y : NeonF_Split1W = W : NeonF_Split1H = splitY - Y
    NeonF_Split2X = X : NeonF_Split2Y = splitY + barS : NeonF_Split2W = W : NeonF_Split2H = (Y + H) - (splitY + barS)
  Else
    splitX = X + (W - barS) * *Ratio\f
    bx = splitX : by = Y : bw = barS : bh = H
    NeonF_Split1X = X : NeonF_Split1Y = Y : NeonF_Split1W = splitX - X : NeonF_Split1H = H
    NeonF_Split2X = splitX + barS : NeonF_Split2Y = Y : NeonF_Split2W = (X + W) - (splitX + barS) : NeonF_Split2H = H
  EndIf

  Protected act.f = Neon_Animate("nfspl:" + Str(ID), Bool(over Or nfDragSplitID = ID), 18.0, 0.0)
  Protected pillR.f = nfLerp(*T\OutlineR, *T\PrimaryR, act)
  Protected pillG.f = nfLerp(*T\OutlineG, *T\PrimaryG, act)
  Protected pillB.f = nfLerp(*T\OutlineB, *T\PrimaryB, act)
  If Vertical
    NeonF_RoundRect(bx + (bw - Neon_S(44.0)) * 0.5, by + Neon_S(3.0), Neon_S(44.0), Neon_S(4.0), Neon_S(2.0), pillR, pillG, pillB, nfLerp(0.55, 1.0, act))
  Else
    NeonF_RoundRect(bx + Neon_S(3.0), by + (bh - Neon_S(44.0)) * 0.5, Neon_S(4.0), Neon_S(44.0), Neon_S(2.0), pillR, pillG, pillB, nfLerp(0.55, 1.0, act))
  EndIf
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2D: REORDERABLE LIST (Drag-and-drop lifted card)
; ----------------------------------------------------------------------------
Procedure NeonF_ReorderBegin(ID.i, X.f, Y.f, W.f, H.f, RowH.f, Count.i)
  nfEnsureTheme()
  Protected pad.f = Neon_S(6.0), key.s = Str(ID), maxScr.f, pull.f, toRow.i
  nfReoID = ID : nfReoX = X : nfReoY = Y : nfReoW = W : nfReoH = H
  nfReoRowH = nfMax(RowH, Neon_S(32.0)) : nfReoCount = Count : nfReoInside = #True
  nfReoContentH = Count * nfReoRowH + pad * 2.0
  maxScr = nfMax(nfReoContentH - H, 0.0)
  nfReoBar = Bool(maxScr > 0.5)
  nfReoOffset = nfReoScroll(key)
  NeonF_Card(X, Y, W, H, "", #NEONF_CARD_FILLED, 0.0, Neon_S(NeonF_Theme\RadiusMedium))

  ; A row picked up by a key or a pad moves with Up / Down, and is let go when the focus leaves it
  nfReoGrabTo = -1
  If nfReoGrabID = ID And nfReoGrabIdx >= 0
    If Not Neon_NavOn Or Neon_NavID <> Neon_HotKey(59, ID, nfReoGrabIdx) Or nfReoGrabIdx >= Count
      nfReoGrabID = 0 : nfReoGrabIdx = -1
    Else
      toRow = nfReoGrabIdx
      If Neon_KeyCode = #PB_Shortcut_Up Or Neon_Wheel > 0 : toRow - 1 : EndIf
      If Neon_KeyCode = #PB_Shortcut_Down Or Neon_Wheel < 0 : toRow + 1 : EndIf
      If toRow <> nfReoGrabIdx
        Neon_KeyCode = 0 : Neon_Wheel = 0
        If toRow >= 0 And toRow < Count : nfReoGrabTo = toRow : EndIf
      EndIf
    EndIf
  EndIf

  nfReoOffset - nfGlideTake("reorder" + key)
  If Neon_Wheel <> 0 And nfReoBar And nfScrollMine("reorder" + key) And nfCanHit(X, Y, W, H)
    nfReoOffset - Neon_Wheel * nfReoRowH : Neon_Wheel = 0
  EndIf
  If nfReoDragID = ID And Neon_MouseDown
    ; held near the top or the bottom, the list goes on under the dragged row
    If nfReoBar
      If Neon_MY < Y + nfReoRowH * 0.6 : pull = -1.0 : ElseIf Neon_MY > Y + H - nfReoRowH * 0.6 : pull = 1.0 : EndIf
      If pull <> 0.0
        nfReoOffset + pull * nfReoRowH * 7.0 * nfClamp(Neon_DeltaTime, 0.0, 0.05) : Neon_AnimationActive = #True
      EndIf
    EndIf
    nfReoOffset = nfClamp(nfReoOffset, 0.0, maxScr)
    Protected rawIdx.i = Int((Neon_MY - (Y + pad) + nfReoOffset) / nfReoRowH)
    If rawIdx >= Count : rawIdx = Count - 1 : EndIf
    If rawIdx < 0 : rawIdx = 0 : EndIf
    nfReoDropIdx = rawIdx
  EndIf
  nfReoOffset = nfClamp(nfReoOffset, 0.0, maxScr)
  nfReoScroll(key) = nfReoOffset
  nfSayBegin(#NEONF_ROLE_LIST, "", X, Y, W, H)
  nfScissorPush(X, Y + Neon_S(2.0), W, H - Neon_S(4.0))
  If nfViewDepth < 8
    nfViewStack(nfViewDepth)\Key = key : nfViewStack(nfViewDepth)\Kind = 2
    nfViewStack(nfViewDepth)\Y = Y : nfViewStack(nfViewDepth)\H = H
    nfViewStack(nfViewDepth)\Off = nfReoOffset : nfViewStack(nfViewDepth)\MaxOff = maxScr
  EndIf
  nfViewDepth + 1
EndProcedure

Procedure.b NeonF_ReorderItem(Index.i, Label.s, Subtitle.s = "", *FromIdx.Integer = 0, *ToIdx.Integer = 0)
  If Not nfReoInside : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected pad.f = Neon_S(6.0), rx.f = nfReoX + pad, rw.f = nfReoW - pad * 2.0
  If nfReoBar : rw - Neon_S(10.0) : EndIf
  Protected ry.f = nfReoY + pad + Index * nfReoRowH - nfReoOffset
  Protected isDraggingMe.b = Bool(nfReoDragID = nfReoID And nfReoDragIdx = Index)
  Protected visible.b = Bool(ry + nfReoRowH > nfReoY And ry < nfReoY + nfReoH)
  Protected reordered.b = #False, zone.i = Neon_HotKey(59, nfReoID, Index), newOff.f

  If Not NeonF_OverlayBlocksMouse() : nfZone(rx, ry, rw, nfReoRowH, zone) : EndIf
  nfSay(#NEONF_ROLE_LISTITEM, nfSayJoin(Label, Subtitle), rx, ry, rw, nfReoRowH, zone, nfSayIf(Bool(nfReoGrabID = nfReoID And nfReoGrabIdx = Index), #NEONF_IS_SELECTED)) : nfSayPlace(Index + 1, nfReoCount)
  If visible And nfCanHit(rx, ry, rw, nfReoRowH) And Neon_MouseClicked And Neon_MY >= nfReoY And Neon_MY < nfReoY + nfReoH
    If Neon_NavOn
      If Neon_NavID = zone
        If nfReoGrabID = nfReoID And nfReoGrabIdx = Index
          nfReoGrabID = 0 : nfReoGrabIdx = -1
        Else
          nfReoGrabID = nfReoID : nfReoGrabIdx = Index
        EndIf
      EndIf
    ElseIf nfReoDragID = 0
      nfReoDragID = nfReoID : nfReoDragIdx = Index : nfReoDropIdx = Index
      nfReoDragGrabY = Neon_MY - ry : nfReoDragLabel = Label : nfReoDragSub = Subtitle
      isDraggingMe = #True
    EndIf
  EndIf
  If isDraggingMe
    nfReoDragLabel = Label : nfReoDragSub = Subtitle
    If Not Neon_MouseDown
      If nfReoDropIdx >= 0 And nfReoDropIdx <> nfReoDragIdx
        If *FromIdx : *FromIdx\i = nfReoDragIdx : EndIf
        If *ToIdx : *ToIdx\i = nfReoDropIdx : EndIf
        reordered = #True
      EndIf
      nfReoDragID = 0 : nfReoDragIdx = -1 : nfReoDropIdx = -1
      isDraggingMe = #False
    EndIf
  EndIf
  If nfReoGrabTo >= 0 And nfReoGrabIdx = Index
    nfAccAnnounce(Label + ", " + Str(nfReoGrabTo + 1) + " / " + Str(nfReoCount), #True)
    If *FromIdx : *FromIdx\i = Index : EndIf
    If *ToIdx : *ToIdx\i = nfReoGrabTo : EndIf
    reordered = #True
    ; the focus goes with the row, and the list to where the row can be seen
    newOff = nfReoOffset
    If nfReoGrabTo * nfReoRowH < newOff : newOff = nfReoGrabTo * nfReoRowH : EndIf
    If (nfReoGrabTo + 1) * nfReoRowH + pad * 2.0 - nfReoH > newOff : newOff = (nfReoGrabTo + 1) * nfReoRowH + pad * 2.0 - nfReoH : EndIf
    nfReoScroll(Str(nfReoID)) = newOff
    Neon_NavID = Neon_HotKey(59, nfReoID, nfReoGrabTo)
    Neon_HotZone(rx, nfReoY + pad + nfReoGrabTo * nfReoRowH - newOff, rw, nfReoRowH, Neon_NavID)
    nfReoGrabIdx = nfReoGrabTo : nfReoGrabTo = -1
    Neon_AnimationActive = #True
  EndIf
  If Not visible : ProcedureReturn reordered : EndIf

  Protected rad.f = Neon_S(*T\RadiusSmall)
  If isDraggingMe
    ; Dashed/tinted placeholder slot
    NeonF_RoundRect(rx, ry + Neon_S(2.0), rw, nfReoRowH - Neon_S(4.0), rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.12)
    NeonF_RoundBorder(rx, ry + Neon_S(2.0), rw, nfReoRowH - Neon_S(4.0), rad, Neon_S(1.2), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.6)
  Else
    If nfReoDragID = nfReoID And nfReoDropIdx = Index
      NeonF_RoundRect(rx, ry, rw, Neon_S(3.0), Neon_S(1.5), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
    EndIf
    NeonF_RoundRect(rx, ry + Neon_S(2.0), rw, nfReoRowH - Neon_S(4.0), rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    If nfReoGrabID = nfReoID And nfReoGrabIdx = Index
      NeonF_RoundRect(rx, ry + Neon_S(2.0), rw, nfReoRowH - Neon_S(4.0), rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.22)
      NeonF_RoundBorder(rx, ry + Neon_S(2.0), rw, nfReoRowH - Neon_S(4.0), rad, Neon_S(1.4), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.9)
    EndIf
    NeonF_Icon(#NEONF_ICON_MENU, rx + Neon_S(18.0), ry + nfReoRowH * 0.5, Neon_S(13.0), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
    Protected *f.GLFont = *Neon_FontUI
    Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
    Neon_Text(*f, rx + Neon_S(36.0), ry + (nfReoRowH - lh) * 0.5, Neon_FitText(*f, Label, rw - Neon_S(48.0)),
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf
  ProcedureReturn reordered
EndProcedure

Procedure NeonF_ReorderEnd()
  If Not nfReoInside : ProcedureReturn : EndIf
  nfScissorPop() : If nfViewDepth > 0 : nfViewDepth - 1 : EndIf
  If nfReoDragID = nfReoID And nfReoDragIdx >= 0 And Neon_MouseDown
    Protected *T.NeonFTheme = @NeonF_Theme
    Protected pad.f = Neon_S(6.0), rx.f = nfReoX + pad, rw.f = nfReoW - pad * 2.0
    If nfReoBar : rw - Neon_S(10.0) : EndIf
    Protected fy.f = nfClamp(Neon_MY - nfReoDragGrabY, nfReoY, nfReoY + nfReoH - nfReoRowH)
    Protected rad.f = Neon_S(*T\RadiusSmall)
    NeonF_Shadow(rx, fy, rw, nfReoRowH - Neon_S(4.0), rad, 4.5)
    NeonF_RoundRect(rx, fy, rw, nfReoRowH - Neon_S(4.0), rad, *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 1.0)
    NeonF_RoundBorder(rx, fy, rw, nfReoRowH - Neon_S(4.0), rad, Neon_S(1.4), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.9)
    NeonF_Icon(#NEONF_ICON_MENU, rx + Neon_S(18.0), fy + (nfReoRowH - Neon_S(4.0)) * 0.5, Neon_S(13.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB)
    Protected *f.GLFont = *Neon_FontUI
    Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
    Neon_Text(*f, rx + Neon_S(36.0), fy + (nfReoRowH - Neon_S(4.0) - lh) * 0.5, nfReoDragLabel, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf
  If nfReoBar
    Protected topPx.i = Int(nfReoScroll(Str(nfReoID)))
    If NeonF_ScrollBarV(nfReoID + 660000, nfReoX + nfReoW - Neon_S(12.0), nfReoY + Neon_S(6.0), Neon_S(9.0),
                        nfReoH - Neon_S(12.0), Int(nfReoContentH), Int(nfReoH), @topPx)
      nfReoScroll(Str(nfReoID)) = topPx
    EndIf
  EndIf
  nfScrollSeen("reorder" + Str(nfReoID), nfReoX, nfReoY, nfReoW, nfReoH, nfReoBar)
  nfReoInside = #False
  nfSayEnd()
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2E: SWIPE-TO-DISMISS ROW
; ----------------------------------------------------------------------------
Procedure.b NeonF_DismissibleRow(ID.i, X.f, Y.f, W.f, H.f, Label.s, Subtitle.s = "", ActionLabel.s = "DELETE", ActionStyle.i = #NEONF_BADGE_ERROR)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected key.s = Str(ID), rad.f = Neon_S(*T\RadiusMedium)
  Protected offX.f = nfDisOffset(key)
  Protected dismissed.b = #False

  ; By a key or a pad: a press shows the action, a second one (or Delete) does it, leaving the row hides it
  Protected over.b = nfCanHit(X, Y, W, H), rest.f = 0.0
  If Not NeonF_OverlayBlocksMouse() : nfZone(X, Y, W, H, Neon_HotKey(60, ID, 0)) : EndIf
  nfAccNextHelp = ActionLabel
  nfSay(#NEONF_ROLE_LISTITEM, nfSayJoin(Label, Subtitle), X, Y, W, H, Neon_HotKey(60, ID, 0), nfSayIf(Bool(nfDisShown And nfDisShownID = ID), #NEONF_IS_SELECTED))
  If nfDisShown And nfDisShownID = ID And Not (Neon_NavOn And over) : nfDisShown = #False : EndIf
  If Neon_NavOn And over
    If Neon_KeyCode = #PB_Shortcut_Delete And Neon_FocusID = 0
      dismissed = #True : Neon_KeyCode = 0
    ElseIf Neon_MouseClicked
      If nfDisShown And nfDisShownID = ID : dismissed = #True : Else : nfDisShown = #True : nfDisShownID = ID : nfAccAnnounce(ActionLabel, #True) : EndIf
    EndIf
    If dismissed : nfDisShown = #False : nfDisOffset(key) = 0.0 : offX = 0.0 : EndIf
  ElseIf nfDisDragID = 0 And over And Neon_MouseClicked
    nfDisDragID = ID : nfDisStartX = Neon_MX - offX
    If FindMapElement(nfSprings(), "nfdis:" + key) : DeleteMapElement(nfSprings()) : EndIf   ; the way back starts where it is let go
  EndIf
  If nfDisShown And nfDisShownID = ID : rest = -W * 0.34 : EndIf
  If nfDisDragID = ID
    If Neon_MouseDown
      offX = nfClamp(Neon_MX - nfDisStartX, -W * 0.85, W * 0.85)
      nfDisOffset(key) = offX
    Else
      If Abs(offX) >= W * 0.38
        dismissed = #True : nfDisOffset(key) = 0.0
      EndIf
      nfDisDragID = 0
    EndIf
  ElseIf Abs(offX - rest) > 0.2 Or rest <> 0.0
    offX = NeonF_Spring("nfdis:" + key, rest, 280.0, 24.0, offX)
    nfDisOffset(key) = offX
  Else
    nfDisOffset(key) = 0.0 : offX = 0.0
  EndIf

  ; Colored reveal backdrop
  Protected bgR.f = *T\ErrorR, bgG.f = *T\ErrorG, bgB.f = *T\ErrorB
  If ActionStyle = #NEONF_BADGE_SUCCESS : bgR = *T\SuccessR : bgG = *T\SuccessG : bgB = *T\SuccessB
  ElseIf ActionStyle = #NEONF_BADGE_PRIMARY : bgR = *T\PrimaryR : bgG = *T\PrimaryG : bgB = *T\PrimaryB : EndIf

  NeonF_ClipRoundBegin(X, Y, W, H, rad)
  If Abs(offX) > 1.0
    NeonF_RoundRect(X, Y, W, H, rad, bgR, bgG, bgB, 1.0)
    Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
    Protected slh.f = Neon_S(14.0) : If *fs : slh = *fs\LineHeight : EndIf
    If offX < 0.0
      NeonF_Icon(#NEONF_ICON_TRASH, X + W - Neon_S(24.0), Y + H * 0.5, Neon_S(16.0), *T\OnErrorR, *T\OnErrorG, *T\OnErrorB)
      Neon_TextRight(*fs, X + W - Neon_S(42.0), Y + (H - slh) * 0.5, ActionLabel, *T\OnErrorR, *T\OnErrorG, *T\OnErrorB)
    Else
      NeonF_Icon(#NEONF_ICON_TRASH, X + Neon_S(24.0), Y + H * 0.5, Neon_S(16.0), *T\OnErrorR, *T\OnErrorG, *T\OnErrorB)
      Neon_Text(*fs, X + Neon_S(42.0), Y + (H - slh) * 0.5, ActionLabel, *T\OnErrorR, *T\OnErrorG, *T\OnErrorB)
    EndIf
  EndIf

  ; Foreground sliding card
  NeonF_RoundRect(X + offX, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X + offX, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)
  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected *fsub.GLFont = *Neon_FontSmall : If Not *fsub : *fsub = *f : EndIf
  Protected sublh.f = Neon_S(14.0) : If *fsub : sublh = *fsub\LineHeight : EndIf
  If Subtitle <> "" And H >= lh + sublh + Neon_S(4.0)
    Protected topY.f = Y + (H - lh - sublh) * 0.5
    Neon_Text(*f, X + offX + Neon_S(14.0), topY, Neon_FitText(*f, Label, W - Neon_S(28.0)), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    Neon_Text(*fsub, X + offX + Neon_S(14.0), topY + lh, Neon_FitText(*fsub, Subtitle, W - Neon_S(28.0)), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Else
    Neon_Text(*f, X + offX + Neon_S(14.0), Y + (H - lh) * 0.5, Neon_FitText(*f, Label, W - Neon_S(28.0)), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf
  NeonF_ClipRoundEnd()
  ProcedureReturn dismissed
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2F: SHIMMER / SKELETON LOADER, RATING BAR & COMBOBOX
; ----------------------------------------------------------------------------
Procedure NeonF_Shimmer(X.f, Y.f, W.f, H.f, Radius.f = -1.0)
  nfEnsureTheme()
  nfTickClock()
  Neon_AnimationActive = #True
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius : If rad < 0.0 : rad = nfMin(H * 0.5, Neon_S(*T\RadiusSmall)) : EndIf
  Protected cyc.f = nfClock * 0.85
  cyc = (cyc - Int(cyc)) * 1.8 - 0.4
  Protected r1.f = *T\SurfaceHighR, g1.f = *T\SurfaceHighG, b1.f = *T\SurfaceHighB
  Protected r2.f = nfLerp(r1, *T\OnSurfaceR, 0.16)
  Protected g2.f = nfLerp(g1, *T\OnSurfaceG, 0.16)
  Protected b2.f = nfLerp(b1, *T\OnSurfaceB, 0.16)
  nfDrawShimmerQuad(X, Y, W, H, rad, cyc, r1, g1, b1, r2, g2, b2)
EndProcedure

Procedure.b NeonF_RatingBar(ID.i, X.f, Y.f, StarSize.f, *Rating.Float, MaxStars.i = 5, AllowHalf.b = #True, Enabled.b = #True)
  If Not *Rating Or MaxStars < 1 : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected gap.f = Neon_S(6.0), changed.b = #False
  Protected i.i, sx.f, over.b, preview.f = *Rating\f

  nfSayBegin(#NEONF_ROLE_GROUP, "", X, Y, MaxStars * (StarSize + gap) - gap, StarSize) : nfSayMore(StrF(*Rating\f, Bool(*Rating\f <> Int(*Rating\f))) + " / " + Str(MaxStars))
  For i = 0 To MaxStars - 1
    sx = X + i * (StarSize + gap)
    over = Bool(Enabled And nfCanHit(sx, Y, StarSize + gap * 0.5, StarSize))
    If Enabled And Not NeonF_OverlayBlocksMouse()
      nfZone(sx, Y, StarSize, StarSize, Neon_HotKey(55, ID, i))
    EndIf
    nfSay(#NEONF_ROLE_RADIO, Str(i + 1) + " / " + Str(MaxStars), sx, Y, StarSize, StarSize, Neon_HotKey(55, ID, i), nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(Bool(Int(*Rating\f + 0.5) = i + 1), #NEONF_IS_SELECTED))
    If over
      Protected localFrac.f = (Neon_MX - sx) / nfMax(StarSize, 1.0)
      If AllowHalf And localFrac < 0.5 : preview = i + 0.5 : Else : preview = i + 1.0 : EndIf
      If Neon_MouseClicked And Abs(preview - *Rating\f) > 0.01
        *Rating\f = preview : changed = #True
      EndIf
    EndIf
  Next
  nfSayEnd()

  For i = 0 To MaxStars - 1
    sx = X + i * (StarSize + gap)
    Protected cx.f = sx + StarSize * 0.5, cy.f = Y + StarSize * 0.5
    Protected fillAmt.f = nfClamp(preview - i, 0.0, 1.0)
    If fillAmt >= 0.99
      NeonF_Icon(#NEONF_ICON_STAR, cx, cy, StarSize * 0.92, *T\WarningR, *T\WarningG, *T\WarningB, 1.0)
    ElseIf fillAmt >= 0.45
      NeonF_Icon(#NEONF_ICON_STAR, cx, cy, StarSize * 0.92, *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.45)
      nfScissorPush(sx, Y, StarSize * 0.5, StarSize)
      NeonF_Icon(#NEONF_ICON_STAR, cx, cy, StarSize * 0.92, *T\WarningR, *T\WarningG, *T\WarningB, 1.0)
      nfScissorPop()
    Else
      NeonF_Icon(#NEONF_ICON_STAR, cx, cy, StarSize * 0.92, *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.45)
    EndIf
  Next
  ProcedureReturn changed
EndProcedure

Procedure.b NeonF_ComboBox(ID.i, X.f, Y.f, W.f, H.f, *Text.String, Options.s, Label.s = "", Placeholder.s = "", *CaretPos.Integer = 0)
  If Not *Text : ProcedureReturn #False : EndIf
  Protected picked.b = nfSuggestKeys(@nfCombo, ID, 7)
  If nfCombo\Picked And nfCombo\ID = ID : nfCombo\Picked = #False : picked = #True : EndIf
  If picked And *CaretPos : *CaretPos\i = Len(*Text\s) : EndIf
  Protected isOpen.b = Bool(nfCombo\Open And nfCombo\ID = ID), openAll.b = #False
  If Not isOpen And Neon_FocusID = ID And Neon_KeyCode = #PB_Shortcut_Down : openAll = #True : Neon_KeyCode = 0 : EndIf

  Protected asked.f
  If nfAskedNum(Neon_HotKey(9, ID, 0), @asked)                 ; opened or shut from outside
    If asked = 0.0 : nfCombo\Open = Bool(nfCombo\Open And Not isOpen) : isOpen = #False : ElseIf Not isOpen : openAll = #True : Neon_FocusID = ID : EndIf
  EndIf
  nfAccAsCombo = 1 + isOpen
  Protected submitted.b = NeonF_TextField(ID, X, Y, W, H, *Text, Label, Placeholder, #NEONF_FIELD_OUTLINED, *CaretPos)
  nfAccAsCombo = 0
  Protected typed.b = nfEdChanged
  If submitted And isOpen : nfCombo\Open = #False : isOpen = #False : EndIf

  ; The chevron works while the box's own list is open: it closes it
  Protected btnS.f = nfMin(H - Neon_S(8.0), Neon_S(30.0)), blockWas.b = nfCombo\BlockLast
  Protected ico.i = #NEONF_ICON_CHEVRON_DOWN : If isOpen : ico = #NEONF_ICON_CHEVRON_UP : EndIf
  If nfCombo\ID = ID : nfCombo\BlockLast = #False : EndIf
  If NeonF_IconButton(X + W - btnS - Neon_S(6.0), Y + (H - btnS) * 0.5, btnS, ico, #False, #NEONF_BTN_TEXT)
    If isOpen : nfCombo\Open = #False : isOpen = #False : Else : openAll = #True : EndIf
  EndIf
  nfCombo\BlockLast = blockWas

  If openAll Or typed
    If nfCombo\ID <> ID : nfSuggestReset(@nfCombo) : nfCombo\ID = ID : EndIf
    nfCombo\Open = #True : nfCombo\ShowAll = openAll : nfCombo\Hi = -1 : nfCombo\Scroll = 0
    isOpen = #True
  EndIf
  If isOpen
    nfCombo\Seen = #True
    nfCombo\X = X : nfCombo\Y = Y : nfCombo\W = W : nfCombo\H = H
    nfCombo\Options = Options : nfCombo\Text = *Text
  EndIf
  ProcedureReturn Bool(submitted Or picked)
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 2G: KEYBOARD TAB TRAVERSAL & MATERIAL FOCUS HALO
; ----------------------------------------------------------------------------
Procedure NeonF_FocusHalo(Radius.f = -1.0)
  If Not Neon_NavOn Or Neon_NavW <= 0.0 Or Neon_NavH <= 0.0 : ProcedureReturn : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius : If rad < 0.0 : rad = nfMin(Neon_NavH * 0.5, Neon_S(*T\RadiusMedium)) : EndIf
  NeonF_RoundBorder(Neon_NavX - Neon_S(3.0), Neon_NavY - Neon_S(3.0), Neon_NavW + Neon_S(6.0), Neon_NavH + Neon_S(6.0),
                    rad + Neon_S(3.0), Neon_S(2.2), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.90)
EndProcedure

Declare NeonF_BeginNav(Action.i, Dt.f, KeyChar.i = 0)
Declare.b nfAskGo(Dt.f)

; Call after Neon_ChromeBeginFrame (and after setting Neon_KeyCtrl): Tab and Shift+Tab move the focus, Return and
; Space press what has it, and it stays until the mouse is moved or pressed. A text input reached by Tab takes the
; keyboard. A frame the host already drives with Neon_ChromeBeginNav is left alone.
Procedure NeonF_KeyboardNav(Dt.f)
  If Neon_NavOn : ProcedureReturn : EndIf
  Protected act.i = #NEON_NAV_NONE, code.i = Neon_KeyCode, char.i = Neon_KeyChar
  Protected ctrl.b = Neon_KeyCtrl, wheel.i = Neon_Wheel, released.b = Neon_MouseReleased
  If nfKbdOn And (Neon_MouseDown Or Abs(Neon_MX - nfKbdMX) > 1.0 Or Abs(Neon_MY - nfKbdMY) > 1.0) : nfKbdOn = #False : EndIf
  nfKbdMX = Neon_MX : nfKbdMY = Neon_MY
  If nfAskGo(Dt) : ProcedureReturn : EndIf           ; a screen reader has pressed something, or moved the focus

  If code = #PB_Shortcut_Tab And Not ctrl And Not Neon_MouseDown
    act = #NEON_NAV_NEXT : If nfShift() : act = #NEON_NAV_PREV : EndIf
    code = 0 : char = 0
    nfKbdOn = #True : nfNavWant = #True : Neon_FocusID = 0
  ElseIf nfKbdOn And Neon_FocusID = 0 And (code = #PB_Shortcut_Return Or code = #PB_Shortcut_Space)
    If Not (nfDrop\Open And nfDrop\Hi >= 0)          ; an open dropdown takes its marked option itself
      act = #NEON_NAV_ACTIVATE : code = 0 : char = 0
    EndIf
  EndIf
  If Not nfKbdOn : ProcedureReturn : EndIf

  NeonF_BeginNav(act, Dt, char)
  Neon_KeyCode = code : Neon_KeyCtrl = ctrl : Neon_Wheel = wheel : Neon_MouseReleased = released
EndProcedure

; ----------------------------------------------------------------------------
; GROUP 3: FLUTTER FLEX ALIGNMENT & GRID LAYOUT HELPERS
; ----------------------------------------------------------------------------
Procedure NeonF_LayoutFlexBegin(X.f, Y.f, W.f, H.f, TotalItems.i, Vertical.b = #False, Align.i = #NEONF_ALIGN_START, Gap.f = -1.0, Pad.f = 0.0, TotalFixed.f = 0.0)
  If Gap < 0.0 : Gap = Neon_S(8.0) : EndIf
  Protected full.b = Bool(nfLayoutDepth >= 16)
  nfLayoutPush(3, X, Y, W, H, Gap, Gap, Pad)
  If full : ProcedureReturn : EndIf
  Protected *L.nfLayoutFrame = @nfLayoutStack(nfLayoutDepth - 1)
  Protected mainSpan.f = *L\W : If Vertical : mainSpan = *L\H : EndIf
  Protected freeSpace.f = nfMax(mainSpan - TotalFixed, 0.0)
  Protected effGap.f = Gap, startOff.f = 0.0

  Select Align
    Case #NEONF_ALIGN_CENTER
      startOff = nfMax((mainSpan - (TotalFixed + nfMax(TotalItems - 1, 0) * Gap)) * 0.5, 0.0)
    Case #NEONF_ALIGN_END
      startOff = nfMax(mainSpan - (TotalFixed + nfMax(TotalItems - 1, 0) * Gap), 0.0)
    Case #NEONF_ALIGN_SPACE_BETWEEN
      If TotalItems > 1 : effGap = freeSpace / (TotalItems - 1) : EndIf
    Case #NEONF_ALIGN_SPACE_EVENLY
      If TotalItems > 0
        effGap = freeSpace / (TotalItems + 1)
        startOff = effGap
      EndIf
  EndSelect

  *L\Vertical = Vertical
  *L\GapX = effGap : *L\GapY = effGap
  *L\RemMain = nfMax(mainSpan - TotalFixed - nfMax(TotalItems - 1, 0) * effGap, 0.0)
  If Vertical : *L\CurY + startOff : Else : *L\CurX + startOff : EndIf
EndProcedure

Procedure NeonF_LayoutExpanded(Weight.f, TotalWeight.f, *OutX.Float, *OutY.Float, *OutW.Float, *OutH.Float)
  If nfLayoutDepth <= 0 : ProcedureReturn : EndIf
  Protected *L.nfLayoutFrame = @nfLayoutStack(nfLayoutDepth - 1)
  If *L\Mode <> 3 : ProcedureReturn : EndIf
  If *L\AutoKey <> "" : *L\AccN + 1 : *L\AccWeight + Weight : EndIf
  If TotalWeight <= 0.0 : TotalWeight = nfMax(*L\Weight, Weight) : EndIf      ; an auto container knows it from the frame before
  If TotalWeight <= 0.0 : ProcedureReturn : EndIf
  Protected share.f = *L\RemMain * (Weight / TotalWeight)
  If *OutX : *OutX\f = *L\CurX : EndIf
  If *OutY : *OutY\f = *L\CurY : EndIf
  If *L\Vertical
    If *OutW : *OutW\f = *L\W : EndIf
    If *OutH : *OutH\f = share : EndIf
    *L\CurY + share + *L\GapY
  Else
    If *OutW : *OutW\f = share : EndIf
    If *OutH : *OutH\f = *L\H : EndIf
    *L\CurX + share + *L\GapX
  EndIf
EndProcedure

Procedure NeonF_LayoutGrid(X.f, Y.f, W.f, H.f, Columns.i, GapX.f = -1.0, GapY.f = -1.0, Pad.f = 0.0, RowH.f = 0.0)
  If GapX < 0.0 : GapX = Neon_S(10.0) : EndIf
  If GapY < 0.0 : GapY = Neon_S(10.0) : EndIf
  Protected full.b = Bool(nfLayoutDepth >= 16)
  If Columns < 1 : Columns = 1 : EndIf
  nfLayoutPush(4, X, Y, W, H, GapX, GapY, Pad)
  If full : ProcedureReturn : EndIf
  Protected *L.nfLayoutFrame = @nfLayoutStack(nfLayoutDepth - 1)
  *L\Cols = Columns : *L\Index = 0 : *L\RowH = RowH
  If RowH <= 0.0 : *L\RowH = (*L\W - (Columns - 1) * GapX) / Columns : EndIf
EndProcedure

Procedure NeonF_LayoutGridNext(*OutX.Float, *OutY.Float, *OutW.Float, *OutH.Float)
  If nfLayoutDepth <= 0 : ProcedureReturn : EndIf
  If nfLayoutStack(nfLayoutDepth - 1)\Mode <> 4 : ProcedureReturn : EndIf
  nfGridNext(@nfLayoutStack(nfLayoutDepth - 1), *OutX, *OutY, *OutW, *OutH)
EndProcedure

; ----------------------------------------------------------------------------
; OVERLAY FLUSH HOOK (ComboBox popup & Focus Halo)
; ----------------------------------------------------------------------------
Procedure nfOverlayFlushPro()
  nfSuggestFlush(@nfCombo, 57, 7)
  If Neon_NavOn : NeonF_FocusHalo() : EndIf
  nfHostSettle()
EndProcedure
