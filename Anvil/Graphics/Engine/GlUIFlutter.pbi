; SPDX-License-Identifier: MIT
; GlUIFlutter.pbi of the Neon Arcade Display Engine, commit 7426949201, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutter.pbi - Optional Curved Material-Style UI Kit for Neon Arcade
; ============================================================================
; An opt-in immediate-mode UI module that renders smooth, anti-aliased curved
; controls, soft elevation shadows, ink ripples, and tonal color themes using
; a dedicated OpenGL signed-distance-field (SDF) shader.
;
; Existing Neon Arcade UI modules (GlUI.pbi and GlUIChrome.pbi) are unchanged.
; Programs can use standard Neon UI, this curved kit, or both together.
;
; INCLUDE ORDER:
;   XIncludeFile "GlTypes.pbi"
;   XIncludeFile "GlUtilities.pbi"
;   XIncludeFile "GlMath.pbi"
;   XIncludeFile "GlUI.pbi"
;   XIncludeFile "GlUIChrome.pbi"
;   XIncludeFile "GlUIFlutter.pbi"
;
; FRAME FLOW:
;   Neon_ChromeBeginFrame(...)   ; or Neon_ChromeBeginNav(...)
;   ; ... draw NeonF_ cards, buttons, inputs, dropdowns, lists ...
;   NeonF_OverlayEnd()           ; draws deferred dropdown popups on top
;   Neon_ChromeEndFrame()
;
; Call NeonF_Shutdown() before closing the OpenGL context to release GPU objects.
; ============================================================================

; ----------------------------------------------------------------------------
; CONSTANTS
; ----------------------------------------------------------------------------
#NEONF_CARD_ELEVATED = 0
#NEONF_CARD_FILLED   = 1
#NEONF_CARD_OUTLINED = 2

#NEONF_BTN_FILLED    = 0
#NEONF_BTN_TONAL     = 1
#NEONF_BTN_OUTLINED  = 2
#NEONF_BTN_TEXT      = 3
#NEONF_BTN_ELEVATED  = 4
#NEONF_BTN_DANGER    = 5

#NEONF_BADGE_PRIMARY = 0
#NEONF_BADGE_TONAL   = 1
#NEONF_BADGE_SUCCESS = 2
#NEONF_BADGE_WARNING = 3
#NEONF_BADGE_ERROR   = 4

#NEONF_FIELD_OUTLINED = 0
#NEONF_FIELD_FILLED   = 1

#NEONF_TABS_PILL      = 0
#NEONF_TABS_UNDERLINE = 1

#NEONF_ICON_NONE     = 0
#NEONF_ICON_PLUS     = 1
#NEONF_ICON_CLOSE    = 2
#NEONF_ICON_CHECK    = 3
#NEONF_ICON_PLAY     = 4
#NEONF_ICON_EDIT     = 5
#NEONF_ICON_SEARCH   = 6
#NEONF_ICON_MENU     = 7
#NEONF_ICON_SETTINGS = 8
#NEONF_ICON_CHEVRON_DOWN  = 9
#NEONF_ICON_CHEVRON_UP    = 10
#NEONF_ICON_CHEVRON_LEFT  = 11
#NEONF_ICON_CHEVRON_RIGHT = 12
#NEONF_ICON_BACK          = 13
#NEONF_ICON_FORWARD       = 14
#NEONF_ICON_HOME          = 15
#NEONF_ICON_FOLDER        = 16
#NEONF_ICON_FILE          = 17
#NEONF_ICON_SAVE          = 18
#NEONF_ICON_TRASH         = 19
#NEONF_ICON_STAR          = 20
#NEONF_ICON_HEART         = 21
#NEONF_ICON_REFRESH       = 22
#NEONF_ICON_INFO          = 23
#NEONF_ICON_WARNING       = 24
#NEONF_ICON_LOCK          = 25
#NEONF_ICON_EYE           = 26
#NEONF_ICON_VOLUME        = 27
#NEONF_ICON_DOWNLOAD      = 28
#NEONF_ICON_UPLOAD        = 29
#NEONF_ICON_MORE_VERT     = 30
#NEONF_ICON_MINUS         = 31
#NEONF_ICON_COPY          = 32
#NEONF_ICON_PAUSE         = 33
#NEONF_ICON_POWER         = 34
#NEONF_ICON_SHIELD        = 35
#NEONF_ICON_LIST          = 36
#NEONF_ICON_GLOBE         = 37
#NEONF_ICON_PALETTE       = 38
#NEONF_ICON_WIFI          = 39
#NEONF_ICON_TUNE          = 40
#NEONF_ICON_BELL          = 41
#NEONF_ICON_EXPAND        = 42

#NEONF_LOG_ROUNDRECT = 1
#NEONF_LOG_BORDER    = 2
#NEONF_LOG_SHADOW    = 3
#NEONF_LOG_CIRCLE    = 4
#NEONF_LOG_RING      = 5
#NEONF_LOG_ARC       = 6
#NEONF_LOG_SEGMENT   = 7
#NEONF_LOG_RIPPLE    = 8

#NEONF_ALIGN_START         = 0
#NEONF_ALIGN_CENTER        = 1
#NEONF_ALIGN_END           = 2
#NEONF_ALIGN_SPACE_BETWEEN = 3
#NEONF_ALIGN_SPACE_EVENLY  = 4

#NEONF_TYPE_DISPLAY  = 0
#NEONF_TYPE_HEADLINE = 1
#NEONF_TYPE_TITLE    = 2
#NEONF_TYPE_BODY     = 3
#NEONF_TYPE_LABEL    = 4

#NEONF_CURVE_LINEAR         = 0
#NEONF_CURVE_EASE_OUT_CUBIC = 1
#NEONF_CURVE_EASE_IN_OUT    = 2
#NEONF_CURVE_EASE_OUT_BACK  = 3
#NEONF_CURVE_ELASTIC_OUT    = 4
#NEONF_CURVE_BOUNCE_OUT     = 5

; ----------------------------------------------------------------------------
; STRUCTURES & PUBLIC STATE
; ----------------------------------------------------------------------------
Structure NeonFTheme Align #PB_Structure_AlignC
  IsDark.b
  PrimaryR.f : PrimaryG.f : PrimaryB.f
  OnPrimaryR.f : OnPrimaryG.f : OnPrimaryB.f
  PrimaryContR.f : PrimaryContG.f : PrimaryContB.f
  OnPrimaryContR.f : OnPrimaryContG.f : OnPrimaryContB.f
  SecondaryR.f : SecondaryG.f : SecondaryB.f
  OnSecondaryR.f : OnSecondaryG.f : OnSecondaryB.f
  SecondaryContR.f : SecondaryContG.f : SecondaryContB.f
  OnSecondaryContR.f : OnSecondaryContG.f : OnSecondaryContB.f
  TertiaryR.f : TertiaryG.f : TertiaryB.f
  OnTertiaryR.f : OnTertiaryG.f : OnTertiaryB.f
  SurfaceR.f : SurfaceG.f : SurfaceB.f
  SurfaceLowR.f : SurfaceLowG.f : SurfaceLowB.f
  SurfaceContR.f : SurfaceContG.f : SurfaceContB.f
  SurfaceHighR.f : SurfaceHighG.f : SurfaceHighB.f
  SurfaceHighestR.f : SurfaceHighestG.f : SurfaceHighestB.f
  OnSurfaceR.f : OnSurfaceG.f : OnSurfaceB.f
  OnSurfaceVarR.f : OnSurfaceVarG.f : OnSurfaceVarB.f
  OutlineR.f : OutlineG.f : OutlineB.f
  OutlineVarR.f : OutlineVarG.f : OutlineVarB.f
  ErrorR.f : ErrorG.f : ErrorB.f
  OnErrorR.f : OnErrorG.f : OnErrorB.f
  SuccessR.f : SuccessG.f : SuccessB.f
  WarningR.f : WarningG.f : WarningB.f
  ShadowR.f : ShadowG.f : ShadowB.f
  ScrimAlpha.f
  RadiusSmall.f
  RadiusMedium.f
  RadiusLarge.f
  RadiusExtraLarge.f
EndStructure

Structure NeonFLogEntry Align #PB_Structure_AlignC
  Kind.i
  X.f : Y.f : W.f : H.f
  P1.f : P2.f : P3.f : P4.f
  R.f : G.f : B.f : A.f
EndStructure

Global NeonF_Theme.NeonFTheme
Global NeonF_LogOn.b = #False
Global NewList NeonF_Log.NeonFLogEntry()
Global NeonF_DialogX.f, NeonF_DialogY.f, NeonF_DialogW.f, NeonF_DialogH.f
Global NeonF_SheetX.f, NeonF_SheetY.f, NeonF_SheetW.f, NeonF_SheetH.f
Global NeonF_Split1X.f, NeonF_Split1Y.f, NeonF_Split1W.f, NeonF_Split1H.f
Global NeonF_Split2X.f, NeonF_Split2Y.f, NeonF_Split2W.f, NeonF_Split2H.f

; ----------------------------------------------------------------------------
; INTERNAL STATE (lowercase nf* names are module-private)
; ----------------------------------------------------------------------------
Structure nfRipple Align #PB_Structure_AlignC
  Key.s
  Active.b
  OriginX.f
  OriginY.f
  MaxRadius.f
  Age.f
  Duration.f
EndStructure

Structure nfDropdownState Align #PB_Structure_AlignC
  Open.b
  ID.i
  X.f : Y.f : W.f : H.f
  Options.s
  *Selected.Integer
  Scroll.i
  Changed.b
  ChangedID.i
  Hi.i                 ; the marked option (-1 = none)
  PtrX.f : PtrY.f
  Shown.b
  Seen.b               ; its widget was drawn this frame
EndStructure

; A hot zone that the clip in force hides, all of it or a part: what the keyboard's focus needs to bring it into view.
Structure nfHiddenZone Align #PB_Structure_AlignC
  ID.i
  Before.i             ; the visible hot zones registered before it
  Partial.b            ; it has a visible part, registered as Before - 1 of them
  X.f : Y.f : W.f : H.f
  Key.s                ; the view it is in
  Kind.i               ; 0 = scroll view (pixels), 1 = rows (*Top), 2 = reorder list (pixels)
  ViewY.f : ViewH.f
  Off.f : MaxOff.f
  *Top.Integer
  NewTop.i
EndStructure

Structure nfViewFrame Align #PB_Structure_AlignC
  Key.s
  Kind.i
  Y.f : H.f
  Off.f : MaxOff.f
EndStructure

Structure nfScissorRect Align #PB_Structure_AlignC
  X.f : Y.f : W.f : H.f
EndStructure

Structure nfClipRect Align #PB_Structure_AlignC
  X.f : Y.f : W.f : H.f : R.f
  OwnX.f : OwnY.f : OwnW.f : OwnH.f : OwnR.f      ; the shape it was begun with, before the clip around it cut it
  UsedStencil.b
EndStructure

Global nfError.s = ""
Global nfThemeReady.b = #False
Global nfProgram.l = 0, nfVAO.l = 0, nfVBO.l = 0
Global *nfQuadBuf = 0
Global nfLocMode.l = -1, nfLocHalfSize.l = -1, nfLocRadii.l = -1
Global nfLocColorA.l = -1, nfLocColorB.l = -1, nfLocExtra.l = -1
Global nfLocCenter.l = -1, nfLocClipRect.l = -1, nfLocClipRadius.l = -1, nfLocTex.l = -1
Global Dim nfClipStack.nfClipRect(7)
Global nfClipDepth.i = 0
Global Dim nfScissorStack.nfScissorRect(31)
Global nfScissorDepth.i = 0
Global nfGlassTex.l = 0, nfGlassW.i = 0, nfGlassH.i = 0

Global Dim nfHidden.nfHiddenZone(255), nfHiddenCount.i = 0
Global Dim nfHiddenPrev.nfHiddenZone(255), nfHiddenPrevCount.i = 0
Global Dim nfViewStack.nfViewFrame(7), nfViewDepth.i = 0
Global nfFrameNo.i = 0
Global nfPageHold.b = #False           ; a page on its way is drawn: nothing on it takes input
; Who scrolls: the innermost view under the pointer, found while a frame is drawn and used by the next one.
Global nfScrollNow.s = "", nfScrollPrev.s = ""
Global nfGlideKey.s = "", nfGlideDY.f = 0.0, nfGlideOn.b = #False
Global NewMap nfGlideRest.f()
; The right button was pressed this frame: NeonF_HostFrame sets it, or the host after Neon_ChromeBeginFrame.
Global NeonF_RightClicked.b = #False
; Where the row NeonF_ListNext or NeonF_TableNext gave last is, for a program that draws it itself.
Global NeonF_RowX.f, NeonF_RowY.f, NeonF_RowW.f, NeonF_RowH.f

Declare.b nfNavBlocksMouse()
Declare nfHostFlush()
Declare nfViewFlush()
Declare nfResetHost()
Declare nfResetView()
Declare nfResetAccess()
Declare nfAccBuild()
Declare nfHostHook(State.b)
Declare nfEditMenuOpen(ID.i, HasText.b, HasSelection.b, Secret.b, ReadOnly.b)
Declare nfOverlayFlushNav()
Declare nfResetEdit()
Declare nfResetNav()
Declare nfResetExtra()
Declare.b nfProBlocksMouse()
Declare nfOverlayFlushPro()
Declare nfResetPro()
Declare nfShutdownPro()
Declare nfFrameEndExtra()

Global Dim nfRipples.nfRipple(15)
Global nfClock.d = 0.0                  ; a double, and read through nfClockCycle and nfClockAngle only: see THE ANIMATION CLOCK
Global nfClockTicked.b = #False
Global nfDragSliderID.i = 0
Global nfDragScrollID.i = 0
Global nfDragScrollGrab.f = 0.0
Global nfDialogOpen.b = #False
Global nfDialogBlock.b = #False
Global nfDialogID.i = 0
Global nfDrop.nfDropdownState
nfDrop\Hi = -1
Global nfDropBlockLast.b = #False
Global nfDialogBlockLast.b = #False

Global nfListInside.b = #False
Global nfListID.i = 0
Global nfListX.f, nfListY.f, nfListW.f, nfListH.f, nfListRowH.f
Global nfListRow.i = 0, nfListTop.f = 0.0, nfListWant.i = 0
Global nfListLazy.i = -1, nfListGiven.i = -1       ; rows declared by NeonF_ListRows, the row given last
Global *nfListTopPtr.Integer = 0
Global NewMap nfListCount.i()

; ----------------------------------------------------------------------------
; INTERNAL MATH & COLOR HELPERS
; ----------------------------------------------------------------------------
Procedure.f nfClamp(v.f, lo.f, hi.f)
  If v < lo : ProcedureReturn lo : EndIf
  If v > hi : ProcedureReturn hi : EndIf
  ProcedureReturn v
EndProcedure

Procedure.f nfMin(a.f, b.f)
  If a < b : ProcedureReturn a : EndIf
  ProcedureReturn b
EndProcedure

Procedure.f nfMax(a.f, b.f)
  If a > b : ProcedureReturn a : EndIf
  ProcedureReturn b
EndProcedure

Procedure.f nfLerp(a.f, b.f, t.f)
  ProcedureReturn a + (b - a) * t
EndProcedure

Procedure.f nfHueToRgb(p.f, q.f, t.f)
  If t < 0.0 : t + 1.0 : EndIf
  If t > 1.0 : t - 1.0 : EndIf
  If t < 1.0 / 6.0 : ProcedureReturn p + (q - p) * 6.0 * t : EndIf
  If t < 0.5 : ProcedureReturn q : EndIf
  If t < 2.0 / 3.0 : ProcedureReturn p + (q - p) * (2.0 / 3.0 - t) * 6.0 : EndIf
  ProcedureReturn p
EndProcedure

Procedure nfHslToRgb(h.f, s.f, l.f, *r.Float, *g.Float, *b.Float)
  h = h - Int(h)
  If h < 0.0 : h + 1.0 : EndIf
  s = nfClamp(s, 0.0, 1.0)
  l = nfClamp(l, 0.0, 1.0)
  If s <= 0.0001
    *r\f = l : *g\f = l : *b\f = l
  Else
    Protected q.f, p.f
    If l < 0.5 : q = l * (1.0 + s) : Else : q = l + s - l * s : EndIf
    p = 2.0 * l - q
    *r\f = nfHueToRgb(p, q, h + 1.0 / 3.0)
    *g\f = nfHueToRgb(p, q, h)
    *b\f = nfHueToRgb(p, q, h - 1.0 / 3.0)
  EndIf
EndProcedure

Procedure nfRgbToHsl(r.f, g.f, b.f, *h.Float, *s.Float, *l.Float)
  r = nfClamp(r, 0.0, 1.0) : g = nfClamp(g, 0.0, 1.0) : b = nfClamp(b, 0.0, 1.0)
  Protected mx.f = nfMax(r, nfMax(g, b))
  Protected mn.f = nfMin(r, nfMin(g, b))
  Protected d.f = mx - mn
  *l\f = (mx + mn) * 0.5
  If d <= 0.0001
    *h\f = 0.0 : *s\f = 0.0
  Else
    If *l\f > 0.5 : *s\f = d / (2.0 - mx - mn) : Else : *s\f = d / (mx + mn) : EndIf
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

Procedure.f nfLuma(r.f, g.f, b.f)
  ProcedureReturn 0.2126 * r + 0.7152 * g + 0.0722 * b
EndProcedure

Procedure nfSetThemeRadii(*T.NeonFTheme)
  *T\RadiusSmall = 8.0
  *T\RadiusMedium = 12.0
  *T\RadiusLarge = 16.0
  *T\RadiusExtraLarge = 28.0
EndProcedure

; ----------------------------------------------------------------------------
; THEME SYSTEM (Material 3 Dark, Light, and Seed-Color Generator)
; ----------------------------------------------------------------------------

; Build a Material 3-style theme from a seed color (like ColorScheme.fromSeed).
Procedure NeonF_ThemeFromSeed(SeedR.f, SeedG.f, SeedB.f, Dark.b = #True)
  Protected h.f, s.f, l.f
  Protected *T.NeonFTheme = @NeonF_Theme
  nfRgbToHsl(SeedR, SeedG, SeedB, @h, @s, @l)
  Protected chroma.f = nfClamp(s, 0.35, 0.85)
  Protected secChroma.f = nfClamp(s * 0.32, 0.14, 0.34)
  Protected tertHue.f = h + (60.0 / 360.0)
  Protected tertChroma.f = nfClamp(s * 0.65, 0.28, 0.72)
  Protected neutChroma.f = nfClamp(s * 0.10, 0.04, 0.10)
  Protected nvarChroma.f = nfClamp(s * 0.16, 0.07, 0.16)

  *T\IsDark = Bool(Dark)
  nfSetThemeRadii(*T)
  *T\ShadowR = 0.0 : *T\ShadowG = 0.0 : *T\ShadowB = 0.0

  If Dark
    *T\ScrimAlpha = 0.56
    nfHslToRgb(h, chroma, 0.76, @*T\PrimaryR, @*T\PrimaryG, @*T\PrimaryB)
    nfHslToRgb(h, chroma, 0.16, @*T\OnPrimaryR, @*T\OnPrimaryG, @*T\OnPrimaryB)
    nfHslToRgb(h, chroma * 0.85, 0.27, @*T\PrimaryContR, @*T\PrimaryContG, @*T\PrimaryContB)
    nfHslToRgb(h, chroma * 0.75, 0.88, @*T\OnPrimaryContR, @*T\OnPrimaryContG, @*T\OnPrimaryContB)

    nfHslToRgb(h, secChroma, 0.74, @*T\SecondaryR, @*T\SecondaryG, @*T\SecondaryB)
    nfHslToRgb(h, secChroma, 0.18, @*T\OnSecondaryR, @*T\OnSecondaryG, @*T\OnSecondaryB)
    nfHslToRgb(h, secChroma * 1.1, 0.26, @*T\SecondaryContR, @*T\SecondaryContG, @*T\SecondaryContB)
    nfHslToRgb(h, secChroma, 0.89, @*T\OnSecondaryContR, @*T\OnSecondaryContG, @*T\OnSecondaryContB)

    nfHslToRgb(tertHue, tertChroma, 0.75, @*T\TertiaryR, @*T\TertiaryG, @*T\TertiaryB)
    nfHslToRgb(tertHue, tertChroma, 0.16, @*T\OnTertiaryR, @*T\OnTertiaryG, @*T\OnTertiaryB)

    nfHslToRgb(h, neutChroma, 0.09, @*T\SurfaceR, @*T\SurfaceG, @*T\SurfaceB)
    nfHslToRgb(h, neutChroma, 0.12, @*T\SurfaceLowR, @*T\SurfaceLowG, @*T\SurfaceLowB)
    nfHslToRgb(h, neutChroma, 0.15, @*T\SurfaceContR, @*T\SurfaceContG, @*T\SurfaceContB)
    nfHslToRgb(h, neutChroma, 0.19, @*T\SurfaceHighR, @*T\SurfaceHighG, @*T\SurfaceHighB)
    nfHslToRgb(h, neutChroma, 0.24, @*T\SurfaceHighestR, @*T\SurfaceHighestG, @*T\SurfaceHighestB)

    nfHslToRgb(h, neutChroma * 0.5, 0.91, @*T\OnSurfaceR, @*T\OnSurfaceG, @*T\OnSurfaceB)
    nfHslToRgb(h, nvarChroma, 0.72, @*T\OnSurfaceVarR, @*T\OnSurfaceVarG, @*T\OnSurfaceVarB)
    nfHslToRgb(h, nvarChroma, 0.48, @*T\OutlineR, @*T\OutlineG, @*T\OutlineB)
    nfHslToRgb(h, nvarChroma, 0.29, @*T\OutlineVarR, @*T\OutlineVarG, @*T\OutlineVarB)

    *T\ErrorR = 0.949 : *T\ErrorG = 0.545 : *T\ErrorB = 0.510
    *T\OnErrorR = 0.376 : *T\OnErrorG = 0.078 : *T\OnErrorB = 0.063
    *T\SuccessR = 0.412 : *T\SuccessG = 0.831 : *T\SuccessB = 0.596
    *T\WarningR = 0.941 : *T\WarningG = 0.725 : *T\WarningB = 0.302
  Else
    *T\ScrimAlpha = 0.38
    nfHslToRgb(h, chroma, 0.42, @*T\PrimaryR, @*T\PrimaryG, @*T\PrimaryB)
    *T\OnPrimaryR = 1.0 : *T\OnPrimaryG = 1.0 : *T\OnPrimaryB = 1.0
    nfHslToRgb(h, chroma * 0.85, 0.88, @*T\PrimaryContR, @*T\PrimaryContG, @*T\PrimaryContB)
    nfHslToRgb(h, chroma, 0.16, @*T\OnPrimaryContR, @*T\OnPrimaryContG, @*T\OnPrimaryContB)

    nfHslToRgb(h, secChroma, 0.38, @*T\SecondaryR, @*T\SecondaryG, @*T\SecondaryB)
    *T\OnSecondaryR = 1.0 : *T\OnSecondaryG = 1.0 : *T\OnSecondaryB = 1.0
    nfHslToRgb(h, secChroma * 1.1, 0.87, @*T\SecondaryContR, @*T\SecondaryContG, @*T\SecondaryContB)
    nfHslToRgb(h, secChroma, 0.16, @*T\OnSecondaryContR, @*T\OnSecondaryContG, @*T\OnSecondaryContB)

    nfHslToRgb(tertHue, tertChroma, 0.40, @*T\TertiaryR, @*T\TertiaryG, @*T\TertiaryB)
    *T\OnTertiaryR = 1.0 : *T\OnTertiaryG = 1.0 : *T\OnTertiaryB = 1.0

    nfHslToRgb(h, neutChroma, 0.97, @*T\SurfaceR, @*T\SurfaceG, @*T\SurfaceB)
    nfHslToRgb(h, neutChroma, 0.945, @*T\SurfaceLowR, @*T\SurfaceLowG, @*T\SurfaceLowB)
    nfHslToRgb(h, neutChroma, 0.92, @*T\SurfaceContR, @*T\SurfaceContG, @*T\SurfaceContB)
    nfHslToRgb(h, neutChroma, 0.89, @*T\SurfaceHighR, @*T\SurfaceHighG, @*T\SurfaceHighB)
    nfHslToRgb(h, neutChroma, 0.855, @*T\SurfaceHighestR, @*T\SurfaceHighestG, @*T\SurfaceHighestB)

    nfHslToRgb(h, neutChroma * 0.5, 0.12, @*T\OnSurfaceR, @*T\OnSurfaceG, @*T\OnSurfaceB)
    nfHslToRgb(h, nvarChroma, 0.34, @*T\OnSurfaceVarR, @*T\OnSurfaceVarG, @*T\OnSurfaceVarB)
    nfHslToRgb(h, nvarChroma, 0.50, @*T\OutlineR, @*T\OutlineG, @*T\OutlineB)
    nfHslToRgb(h, nvarChroma, 0.77, @*T\OutlineVarR, @*T\OutlineVarG, @*T\OutlineVarB)

    *T\ErrorR = 0.729 : *T\ErrorG = 0.102 : *T\ErrorB = 0.102
    *T\OnErrorR = 1.0 : *T\OnErrorG = 1.0 : *T\OnErrorB = 1.0
    *T\SuccessR = 0.133 : *T\SuccessG = 0.545 : *T\SuccessB = 0.322
    *T\WarningR = 0.741 : *T\WarningG = 0.455 : *T\WarningB = 0.039
  EndIf
  nfThemeReady = #True
EndProcedure

; Material 3 dark preset (default).
Procedure NeonF_ThemeDark()
  NeonF_ThemeFromSeed(0.32, 0.72, 0.95, #True)
EndProcedure

; Material 3 light preset.
Procedure NeonF_ThemeLight()
  NeonF_ThemeFromSeed(0.22, 0.49, 0.88, #False)
EndProcedure

Procedure NeonF_ThemeSet(*Theme.NeonFTheme)
  If Not *Theme : ProcedureReturn : EndIf
  nahCopy_NeonFTheme(*Theme, @NeonF_Theme)
  nfThemeReady = #True
EndProcedure

Procedure NeonF_ThemeGet(*Out.NeonFTheme)
  If Not *Out : ProcedureReturn : EndIf
  If Not nfThemeReady : NeonF_ThemeDark() : EndIf
  nahCopy_NeonFTheme(@NeonF_Theme, *Out)
EndProcedure

Procedure nfEnsureTheme()
  If Not nfThemeReady : NeonF_ThemeDark() : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; LOGGING & DIAGNOSTICS
; ----------------------------------------------------------------------------
Procedure.s NeonF_Error()
  ProcedureReturn nfError
EndProcedure

Procedure NeonF_LogStart()
  ClearList(NeonF_Log())
  NeonF_LogOn = #True
EndProcedure

Procedure NeonF_LogStop()
  NeonF_LogOn = #False
EndProcedure

Procedure.i NeonF_LogCount()
  ProcedureReturn ListSize(NeonF_Log())
EndProcedure

Procedure nfLogAdd(Kind.i, X.f, Y.f, W.f, H.f, P1.f, P2.f, P3.f, P4.f, R.f, G.f, B.f, A.f)
  If Not NeonF_LogOn : ProcedureReturn : EndIf
  AddElement(NeonF_Log())
  NeonF_Log()\Kind = Kind
  NeonF_Log()\X = X : NeonF_Log()\Y = Y : NeonF_Log()\W = W : NeonF_Log()\H = H
  NeonF_Log()\P1 = P1 : NeonF_Log()\P2 = P2 : NeonF_Log()\P3 = P3 : NeonF_Log()\P4 = P4
  NeonF_Log()\R = R : NeonF_Log()\G = G : NeonF_Log()\B = B : NeonF_Log()\A = A
EndProcedure

; ----------------------------------------------------------------------------
; GPU SDF SHADER PIPELINE (OpenGL 3.0 / GLSL 1.40)
; ----------------------------------------------------------------------------

; Initialize GPU shader and buffers. Called automatically on first draw.

; Release GPU shader and buffers before closing the OpenGL context.

; Forget all transient widget state (ripples, dropdowns, dialogs, drag, list counts).
Procedure NeonF_Reset()
  Protected i.i
  For i = 0 To 15 : nfRipples(i)\Active = #False : nfRipples(i)\Key = "" : Next
  nfClock = 0.0 : nfClockTicked = #False
  nfDragSliderID = 0 : nfDragScrollID = 0 : nfDragScrollGrab = 0.0
  nfDialogOpen = #False : nfDialogBlock = #False : nfDialogID = 0
  NeonF_DialogX = 0.0 : NeonF_DialogY = 0.0 : NeonF_DialogW = 0.0 : NeonF_DialogH = 0.0
  NeonF_SheetX = 0.0 : NeonF_SheetY = 0.0 : NeonF_SheetW = 0.0 : NeonF_SheetH = 0.0
  nfDrop\Open = #False : nfDrop\ID = 0 : nfDrop\Scroll = 0 : nfDrop\Changed = #False : nfDrop\ChangedID = 0 : nfDrop\Hi = -1
  nfDropBlockLast = #False : nfDialogBlockLast = #False
  nfClipDepth = 0 : nfScissorDepth = 0
  nfListInside = #False
  ClearMap(nfListCount())
  nfResetEdit()
  nfDrop\Selected = 0 : nfDrop\Seen = #False
  nfHiddenCount = 0 : nfHiddenPrevCount = 0 : nfViewDepth = 0 : nfPageHold = #False
  nfScrollNow = "" : nfScrollPrev = "" : nfGlideKey = "" : nfGlideDY = 0.0 : nfGlideOn = #False : ClearMap(nfGlideRest())
  NeonF_RightClicked = #False
  nfListLazy = -1
  nfResetNav()
  nfResetExtra()
  nfResetPro()
  nfResetHost()
  nfResetView()
  nfResetAccess()
EndProcedure

; Submit a single SDF quad in canvas coordinates (Y down, Scaled against Util_BaseWidth/Height).

; ----------------------------------------------------------------------------
; CURVY DRAWING PRIMITIVES
; ----------------------------------------------------------------------------
Procedure NeonF_RoundRect4(X.f, Y.f, W.f, H.f, RTL.f, RTR.f, RBR.f, RBL.f, R.f, G.f, B.f, A.f = 1.0)
  If W <= 0.0 Or H <= 0.0 Or A <= 0.0 : ProcedureReturn : EndIf
  Protected maxR.f = nfMin(W, H) * 0.5
  RTL = nfClamp(RTL, 0.0, maxR) : RTR = nfClamp(RTR, 0.0, maxR)
  RBR = nfClamp(RBR, 0.0, maxR) : RBL = nfClamp(RBL, 0.0, maxR)
  nfLogAdd(#NEONF_LOG_ROUNDRECT, X, Y, W, H, RTL, RTR, RBR, RBL, R, G, B, A)
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
             0, W * 0.5, H * 0.5, RTR, RBR, RTL, RBL, R, G, B, A, R, G, B, A, 0.0, 0.0, 0.0, 0.0)
EndProcedure

Procedure NeonF_RoundRect(X.f, Y.f, W.f, H.f, Radius.f, R.f, G.f, B.f, A.f = 1.0)
  NeonF_RoundRect4(X, Y, W, H, Radius, Radius, Radius, Radius, R, G, B, A)
EndProcedure

Procedure NeonF_RoundRectGrad(X.f, Y.f, W.f, H.f, Radius.f, R1.f, G1.f, B1.f, A1.f, R2.f, G2.f, B2.f, A2.f, Horizontal.b = #False)
  If W <= 0.0 Or H <= 0.0 : ProcedureReturn : EndIf
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  Protected hFlag.f = 0.0 : If Horizontal : hFlag = 1.0 : EndIf
  nfLogAdd(#NEONF_LOG_ROUNDRECT, X, Y, W, H, rad, rad, rad, rad, R1, G1, B1, A1)
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
             0, W * 0.5, H * 0.5, rad, rad, rad, rad, R1, G1, B1, A1, R2, G2, B2, A2, 0.0, hFlag, 0.0, 0.0)
EndProcedure

Procedure NeonF_RoundBorder4(X.f, Y.f, W.f, H.f, RTL.f, RTR.f, RBR.f, RBL.f, Thickness.f, R.f, G.f, B.f, A.f = 1.0)
  If W <= 0.0 Or H <= 0.0 Or Thickness <= 0.0 Or A <= 0.0 : ProcedureReturn : EndIf
  Protected maxR.f = nfMin(W, H) * 0.5
  RTL = nfClamp(RTL, 0.0, maxR) : RTR = nfClamp(RTR, 0.0, maxR)
  RBR = nfClamp(RBR, 0.0, maxR) : RBL = nfClamp(RBL, 0.0, maxR)
  nfLogAdd(#NEONF_LOG_BORDER, X, Y, W, H, RTL, Thickness, 0.0, 0.0, R, G, B, A)
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
             0, W * 0.5, H * 0.5, RTR, RBR, RTL, RBL, R, G, B, A, R, G, B, A, Thickness, 0.0, 0.0, 0.0)
EndProcedure

Procedure NeonF_RoundBorder(X.f, Y.f, W.f, H.f, Radius.f, Thickness.f, R.f, G.f, B.f, A.f = 1.0)
  NeonF_RoundBorder4(X, Y, W, H, Radius, Radius, Radius, Radius, Thickness, R, G, B, A)
EndProcedure

; Material 3 two-layer soft elevation shadow (ambient + downward-offset key shadow).
Procedure NeonF_Shadow(X.f, Y.f, W.f, H.f, Radius.f, Elevation.f)
  If W <= 0.0 Or H <= 0.0 Or Elevation <= 0.05 : ProcedureReturn : EndIf
  nfEnsureTheme()
  Protected el.f = nfClamp(Elevation, 0.0, 6.0)
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  Protected sr.f = NeonF_Theme\ShadowR, sg.f = NeonF_Theme\ShadowG, sb.f = NeonF_Theme\ShadowB
  Protected baseA.f = 0.24 : If Not NeonF_Theme\IsDark : baseA = 0.14 : EndIf

  nfLogAdd(#NEONF_LOG_SHADOW, X, Y, W, H, rad, el, 0.0, 0.0, sr, sg, sb, baseA)

  ; 1. Ambient soft spread
  Protected ambBlur.f = Neon_S(2.5 + el * 3.0)
  Protected ambPad.f = ambBlur * 2.4
  Protected ambA.f = baseA * (0.45 + el * 0.08)
  nfDrawQuad(X - ambPad, Y - ambPad, W + ambPad * 2.0, H + ambPad * 2.0,
             X + W * 0.5, Y + H * 0.5, 1, W * 0.5, H * 0.5, rad, rad, rad, rad,
             sr, sg, sb, ambA, 0.0, 0.0, 0.0, 0.0, ambBlur, 0.0, 0.0, 0.0)

  ; 2. Key shadow offset downward
  Protected keyY.f = Neon_S(0.8 + el * 1.4)
  Protected keyBlur.f = Neon_S(1.8 + el * 2.0)
  Protected keyPad.f = keyBlur * 2.4
  Protected keyA.f = baseA * (0.70 + el * 0.09)
  nfDrawQuad(X - keyPad, Y + keyY - keyPad, W + keyPad * 2.0, H + keyPad * 2.0,
             X + W * 0.5, Y + keyY + H * 0.5, 1, W * 0.5, H * 0.5, rad, rad, rad, rad,
             sr, sg, sb, keyA, 0.0, 0.0, 0.0, 0.0, keyBlur, 0.0, 0.0, 0.0)
EndProcedure

Procedure NeonF_Circle(CX.f, CY.f, Radius.f, R.f, G.f, B.f, A.f = 1.0)
  If Radius <= 0.0 Or A <= 0.0 : ProcedureReturn : EndIf
  nfLogAdd(#NEONF_LOG_CIRCLE, CX, CY, Radius * 2.0, Radius * 2.0, Radius, 0.0, 0.0, 0.0, R, G, B, A)
  Protected pad.f = Radius + 2.0
  nfDrawQuad(CX - pad, CY - pad, pad * 2.0, pad * 2.0, CX, CY,
             2, Radius, Radius, 0.0, 0.0, 0.0, 0.0, R, G, B, A, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.29, 0.0)
EndProcedure

Procedure NeonF_Ring(CX.f, CY.f, Radius.f, Thickness.f, R.f, G.f, B.f, A.f = 1.0)
  If Radius <= 0.0 Or Thickness <= 0.0 Or A <= 0.0 : ProcedureReturn : EndIf
  nfLogAdd(#NEONF_LOG_RING, CX, CY, Radius * 2.0, Radius * 2.0, Radius, Thickness, 0.0, 0.0, R, G, B, A)
  Protected pad.f = Radius + 2.0
  nfDrawQuad(CX - pad, CY - pad, pad * 2.0, pad * 2.0, CX, CY,
             2, Radius, Radius, 0.0, 0.0, 0.0, 0.0, R, G, B, A, 0.0, 0.0, 0.0, 0.0, Thickness, 0.0, 6.29, 0.0)
EndProcedure

; Anti-aliased circular arc with rounded endcaps (angles in radians, 0 = right, clockwise).
Procedure NeonF_Arc(CX.f, CY.f, Radius.f, Thickness.f, StartAngle.f, SweepAngle.f, R.f, G.f, B.f, A.f = 1.0)
  If Radius <= 0.0 Or Thickness <= 0.0 Or SweepAngle <= 0.001 Or A <= 0.0 : ProcedureReturn : EndIf
  If SweepAngle > 6.283185 : SweepAngle = 6.283185 : EndIf
  nfLogAdd(#NEONF_LOG_ARC, CX, CY, Radius * 2.0, Radius * 2.0, Radius, Thickness, StartAngle, SweepAngle, R, G, B, A)
  Protected pad.f = Radius + 2.0
  nfDrawQuad(CX - pad, CY - pad, pad * 2.0, pad * 2.0, CX, CY,
             2, Radius, Radius, 0.0, 0.0, 0.0, 0.0, R, G, B, A, 0.0, 0.0, 0.0, 0.0, Thickness, StartAngle, SweepAngle, 0.0)
EndProcedure

; Anti-aliased rounded-cap vector line segment.
Procedure NeonF_Segment(X1.f, Y1.f, X2.f, Y2.f, Thickness.f, R.f, G.f, B.f, A.f = 1.0)
  If Thickness <= 0.0 Or A <= 0.0 : ProcedureReturn : EndIf
  nfLogAdd(#NEONF_LOG_SEGMENT, X1, Y1, X2, Y2, Thickness, 0.0, 0.0, 0.0, R, G, B, A)
  Protected halfTh.f = Thickness * 0.5
  Protected pad.f = halfTh + 2.0
  Protected minX.f = nfMin(X1, X2) - pad, maxX.f = nfMax(X1, X2) + pad
  Protected minY.f = nfMin(Y1, Y2) - pad, maxY.f = nfMax(Y1, Y2) + pad
  Protected cx.f = (minX + maxX) * 0.5, cy.f = (minY + maxY) * 0.5
  nfDrawQuad(minX, minY, maxX - minX, maxY - minY, cx, cy,
             4, (maxX - minX) * 0.5, (maxY - minY) * 0.5, 0.0, 0.0, 0.0, 0.0,
             R, G, B, A, X1 - cx, Y1 - cy, X2 - cx, Y2 - cy, halfTh, 0.0, 0.0, 0.0)
EndProcedure

; Straight clips, nested: a clip is what is left of it inside the one around it, and ending it gives that one
; back. (Neon_ScissorSet / Clear hold a single rectangle.)
Procedure nfScissorPush(X.f, Y.f, W.f, H.f)
  X = nbX(X, W)                                  ; kept as it lies in the window
  Protected x2.f = X + nfMax(W, 0.0), y2.f = Y + nfMax(H, 0.0), p.i
  If nfScissorDepth > 0
    p = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
    X = nfMax(X, nfScissorStack(p)\X) : x2 = nfMin(x2, nfScissorStack(p)\X + nfScissorStack(p)\W)
    Y = nfMax(Y, nfScissorStack(p)\Y) : y2 = nfMin(y2, nfScissorStack(p)\Y + nfScissorStack(p)\H)
  EndIf
  W = nfMax(x2 - X, 0.0) : H = nfMax(y2 - Y, 0.0)
  If nfScissorDepth <= 31
    nfScissorStack(nfScissorDepth)\X = X : nfScissorStack(nfScissorDepth)\Y = Y
    nfScissorStack(nfScissorDepth)\W = W : nfScissorStack(nfScissorDepth)\H = H
  EndIf
  nfScissorDepth + 1
  nbScissor(X, Y, W, H)
EndProcedure

Procedure nfScissorPop()
  If nfScissorDepth <= 0 : ProcedureReturn : EndIf
  nfScissorDepth - 1
  If nfScissorDepth = 0
    Neon_ScissorClear()
  Else
    Protected p.i = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
    nbScissor(nfScissorStack(p)\X, nfScissorStack(p)\Y, nfScissorStack(p)\W, nfScissorStack(p)\H)
  EndIf
EndProcedure

; True rounded-rectangle clipping (up to 8 nested levels).
; Uses smooth analytical SDF clipping on every NeonF_ draw (works even on
; stencil-less FBOs), plus OpenGL stencil masking when the target has stencil
; bits so text and sprites also clip cleanly to the curved corners.
Procedure NeonF_ClipRoundBegin(X.f, Y.f, W.f, H.f, Radius.f)
  If nfClipDepth >= 8 : ProcedureReturn : EndIf
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(nfMax(W, 0.0), nfMax(H, 0.0)) * 0.5)
  Protected cx.f = nbX(X, W), cy.f = Y, cw.f = W, ch.f = H, dx.f = nbX(X, W)      ; dx: where it lies in the window
  If nfClipDepth > 0
    Protected p.i = nfClipDepth - 1
    Protected r1.f = nfMax(dx, nfClipStack(p)\X), t1.f = nfMax(Y, nfClipStack(p)\Y)
    Protected r2.f = nfMin(dx + W, nfClipStack(p)\X + nfClipStack(p)\W)
    Protected b2.f = nfMin(Y + H, nfClipStack(p)\Y + nfClipStack(p)\H)
    cx = r1 : cy = t1 : cw = nfMax(r2 - r1, 0.0) : ch = nfMax(b2 - t1, 0.0)
  EndIf

  Protected useSt.b = nfStencilReady()

  nfClipStack(nfClipDepth)\X = cx
  nfClipStack(nfClipDepth)\Y = cy
  nfClipStack(nfClipDepth)\W = cw
  nfClipStack(nfClipDepth)\H = ch
  nfClipStack(nfClipDepth)\R = rad
  nfClipStack(nfClipDepth)\OwnX = X : nfClipStack(nfClipDepth)\OwnY = Y
  nfClipStack(nfClipDepth)\OwnW = W : nfClipStack(nfClipDepth)\OwnH = H : nfClipStack(nfClipDepth)\OwnR = rad
  nfClipStack(nfClipDepth)\UsedStencil = useSt
  nfClipDepth + 1

  nfScissorPush(X, Y, W, H)

  If useSt
    nfStencilShape(nfClipDepth - 1, #True)
    nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
               5, W * 0.5, H * 0.5, rad, rad, rad, rad,
               1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    nfStencilInside(nfClipDepth)
  EndIf
EndProcedure

Procedure NeonF_ClipRoundEnd()
  If nfClipDepth <= 0 : ProcedureReturn : EndIf
  Protected top.i = nfClipDepth - 1
  Protected useSt.b = nfClipStack(top)\UsedStencil
  ; the very shape that was raised is lowered: another one would leave its corners raised
  Protected ox.f = nfClipStack(top)\OwnX, oy.f = nfClipStack(top)\OwnY
  Protected ow.f = nfClipStack(top)\OwnW, oh.f = nfClipStack(top)\OwnH
  Protected orad.f = nfClipStack(top)\OwnR

  If useSt
    nfStencilShape(nfClipDepth, #False)
    nfDrawQuad(ox - 1.0, oy - 1.0, ow + 2.0, oh + 2.0, ox + ow * 0.5, oy + oh * 0.5,
               5, ow * 0.5, oh * 0.5, orad, orad, orad, orad,
               1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
  EndIf

  nfClipDepth - 1
  nfScissorPop()
  If useSt : nfStencilInside(nfClipDepth) : EndIf
EndProcedure

; Private helper for circular/rounded textured draws (NeonF_Avatar).

; Private helper for smooth GPU HSV picker quads (Mode 7).
Procedure nfDrawHsvQuad(X.f, Y.f, W.f, H.f, Radius.f, Hue.f, SubMode.f, R.f = 1.0, G.f = 1.0, B.f = 1.0)
  If W <= 0.0 Or H <= 0.0 : ProcedureReturn : EndIf
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
             7, W * 0.5, H * 0.5, rad, rad, rad, rad, R, G, B, 1.0, 0.0, 0.0, 0.0, 0.0, Hue, SubMode, 0.0, 0.0)
EndProcedure

; Private helper for animated shimmer skeleton quad (Mode 8).
Procedure nfDrawShimmerQuad(X.f, Y.f, W.f, H.f, Radius.f, Phase.f, R1.f, G1.f, B1.f, R2.f, G2.f, B2.f)
  If W <= 0.0 Or H <= 0.0 : ProcedureReturn : EndIf
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,
             8, W * 0.5, H * 0.5, rad, rad, rad, rad, R1, G1, B1, 1.0, R2, G2, B2, 1.0, Phase, 0.0, 0.0, 0.0)
EndProcedure

; Private helper for frosted-glass backdrop blur (Mode 9, zero FBO rebinding).

; Private helper for exact horizontal/vertical framebuffer mirror blit (Mode 10).

; Draw a crisp scalable SDF vector icon centered at (CX, CY).
Procedure nfIconDraw(Icon.i, CX.f, CY.f, Size.f, R.f, G.f, B.f, A.f = 1.0)
  If Icon = #NEONF_ICON_NONE Or Size <= 0.0 : ProcedureReturn : EndIf
  Protected s.f = Size * 0.5
  Protected th.f = nfMax(Size * 0.13, 1.5)
  Select Icon
    Case #NEONF_ICON_PLUS
      NeonF_Segment(CX - s * 0.72, CY, CX + s * 0.72, CY, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.72, CX, CY + s * 0.72, th, R, G, B, A)
    Case #NEONF_ICON_CLOSE
      NeonF_Segment(CX - s * 0.58, CY - s * 0.58, CX + s * 0.58, CY + s * 0.58, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.58, CY - s * 0.58, CX - s * 0.58, CY + s * 0.58, th, R, G, B, A)
    Case #NEONF_ICON_CHECK
      NeonF_Segment(CX - s * 0.65, CY + s * 0.04, CX - s * 0.14, CY + s * 0.55, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.14, CY + s * 0.55, CX + s * 0.72, CY - s * 0.48, th, R, G, B, A)
    Case #NEONF_ICON_PLAY
      NeonF_Segment(CX - s * 0.42, CY - s * 0.62, CX - s * 0.42, CY + s * 0.62, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.42, CY - s * 0.62, CX + s * 0.62, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.42, CY + s * 0.62, CX + s * 0.62, CY, th, R, G, B, A)
    Case #NEONF_ICON_EDIT
      NeonF_Segment(CX - s * 0.55, CY + s * 0.55, CX + s * 0.52, CY - s * 0.52, th * 1.15, R, G, B, A)
      NeonF_Segment(CX - s * 0.65, CY + s * 0.65, CX - s * 0.22, CY + s * 0.55, th * 0.9, R, G, B, A)
    Case #NEONF_ICON_SEARCH
      NeonF_Ring(CX - s * 0.15, CY - s * 0.15, s * 0.55, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.24, CY + s * 0.24, CX + s * 0.70, CY + s * 0.70, th * 1.1, R, G, B, A)
    Case #NEONF_ICON_MENU
      NeonF_Segment(CX - s * 0.68, CY - s * 0.48, CX + s * 0.68, CY - s * 0.48, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.68, CY, CX + s * 0.68, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.68, CY + s * 0.48, CX + s * 0.68, CY + s * 0.48, th, R, G, B, A)
    Case #NEONF_ICON_SETTINGS
      NeonF_Ring(CX, CY, s * 0.56, th, R, G, B, A)
      NeonF_Circle(CX, CY, s * 0.18, R, G, B, A)
    Case #NEONF_ICON_CHEVRON_DOWN
      NeonF_Segment(CX - s * 0.55, CY - s * 0.22, CX, CY + s * 0.30, th, R, G, B, A)
      NeonF_Segment(CX, CY + s * 0.30, CX + s * 0.55, CY - s * 0.22, th, R, G, B, A)
    Case #NEONF_ICON_CHEVRON_UP
      NeonF_Segment(CX - s * 0.55, CY + s * 0.22, CX, CY - s * 0.30, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.30, CX + s * 0.55, CY + s * 0.22, th, R, G, B, A)
    Case #NEONF_ICON_CHEVRON_LEFT
      NeonF_Segment(CX + s * 0.22, CY - s * 0.55, CX - s * 0.30, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.30, CY, CX + s * 0.22, CY + s * 0.55, th, R, G, B, A)
    Case #NEONF_ICON_CHEVRON_RIGHT
      NeonF_Segment(CX - s * 0.22, CY - s * 0.55, CX + s * 0.30, CY, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.30, CY, CX - s * 0.22, CY + s * 0.55, th, R, G, B, A)
    Case #NEONF_ICON_BACK
      NeonF_Segment(CX - s * 0.62, CY, CX + s * 0.68, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.10, CY - s * 0.54, CX - s * 0.65, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.10, CY + s * 0.54, CX - s * 0.65, CY, th, R, G, B, A)
    Case #NEONF_ICON_FORWARD
      NeonF_Segment(CX - s * 0.68, CY, CX + s * 0.62, CY, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.10, CY - s * 0.54, CX + s * 0.65, CY, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.10, CY + s * 0.54, CX + s * 0.65, CY, th, R, G, B, A)
    Case #NEONF_ICON_HOME
      NeonF_Segment(CX - s * 0.72, CY - s * 0.05, CX, CY - s * 0.68, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.68, CX + s * 0.72, CY - s * 0.05, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.50, CY - s * 0.18, CX - s * 0.50, CY + s * 0.65, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.50, CY - s * 0.18, CX + s * 0.50, CY + s * 0.65, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.50, CY + s * 0.65, CX + s * 0.50, CY + s * 0.65, th, R, G, B, A)
    Case #NEONF_ICON_FOLDER
      NeonF_RoundBorder(CX - s * 0.72, CY - s * 0.44, s * 1.44, s * 1.04, s * 0.18, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.62, CY - s * 0.52, CX - s * 0.12, CY - s * 0.52, th, R, G, B, A)
    Case #NEONF_ICON_FILE
      NeonF_RoundBorder(CX - s * 0.54, CY - s * 0.72, s * 1.08, s * 1.44, s * 0.16, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.28, CY - s * 0.16, CX + s * 0.28, CY - s * 0.16, th * 0.85, R, G, B, A)
      NeonF_Segment(CX - s * 0.28, CY + s * 0.22, CX + s * 0.28, CY + s * 0.22, th * 0.85, R, G, B, A)
    Case #NEONF_ICON_SAVE
      NeonF_RoundBorder(CX - s * 0.66, CY - s * 0.66, s * 1.32, s * 1.32, s * 0.18, th, R, G, B, A)
      NeonF_RoundBorder(CX - s * 0.36, CY - s * 0.66, s * 0.72, s * 0.46, s * 0.08, th * 0.85, R, G, B, A)
      NeonF_RoundBorder(CX - s * 0.38, CY + s * 0.08, s * 0.76, s * 0.58, s * 0.10, th * 0.85, R, G, B, A)
    Case #NEONF_ICON_TRASH
      NeonF_Segment(CX - s * 0.64, CY - s * 0.46, CX + s * 0.64, CY - s * 0.46, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.24, CY - s * 0.68, CX + s * 0.24, CY - s * 0.68, th, R, G, B, A)
      NeonF_RoundBorder(CX - s * 0.48, CY - s * 0.46, s * 0.96, s * 1.14, s * 0.16, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.16, CY - s * 0.18, CX - s * 0.16, CY + s * 0.42, th * 0.85, R, G, B, A)
      NeonF_Segment(CX + s * 0.16, CY - s * 0.18, CX + s * 0.16, CY + s * 0.42, th * 0.85, R, G, B, A)
    Case #NEONF_ICON_STAR
      Protected stI.i, a1.f, a2.f, rOut.f = s * 0.76, rIn.f = s * 0.34
      For stI = 0 To 4
        a1 = -#PI * 0.5 + stI * (2.0 * #PI / 5.0)
        a2 = a1 + (#PI / 5.0)
        NeonF_Segment(CX + Cos(a1) * rOut, CY + Sin(a1) * rOut, CX + Cos(a2) * rIn, CY + Sin(a2) * rIn, th * 0.9, R, G, B, A)
        NeonF_Segment(CX + Cos(a2) * rIn, CY + Sin(a2) * rIn, CX + Cos(a2 + #PI / 5.0) * rOut, CY + Sin(a2 + #PI / 5.0) * rOut, th * 0.9, R, G, B, A)
      Next
    Case #NEONF_ICON_HEART
      NeonF_Circle(CX - s * 0.30, CY - s * 0.18, s * 0.32, R, G, B, A)
      NeonF_Circle(CX + s * 0.30, CY - s * 0.18, s * 0.32, R, G, B, A)
      NeonF_Segment(CX - s * 0.52, CY - s * 0.02, CX, CY + s * 0.62, s * 0.36, R, G, B, A)
      NeonF_Segment(CX + s * 0.52, CY - s * 0.02, CX, CY + s * 0.62, s * 0.36, R, G, B, A)
    Case #NEONF_ICON_REFRESH
      NeonF_Arc(CX, CY, s * 0.68, th, -0.35, 4.85, R, G, B, A)
      NeonF_Segment(CX + s * 0.42, CY - s * 0.64, CX + s * 0.64, CY - s * 0.24, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.22, CY - s * 0.26, CX + s * 0.64, CY - s * 0.24, th, R, G, B, A)
    Case #NEONF_ICON_INFO
      NeonF_Ring(CX, CY, s * 0.74, th, R, G, B, A)
      NeonF_Circle(CX, CY - s * 0.30, th * 0.55, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.02, CX, CY + s * 0.38, th, R, G, B, A)
    Case #NEONF_ICON_WARNING
      NeonF_Segment(CX, CY - s * 0.68, CX - s * 0.70, CY + s * 0.58, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.68, CX + s * 0.70, CY + s * 0.58, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.70, CY + s * 0.58, CX + s * 0.70, CY + s * 0.58, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.22, CX, CY + s * 0.14, th, R, G, B, A)
      NeonF_Circle(CX, CY + s * 0.36, th * 0.55, R, G, B, A)
    Case #NEONF_ICON_LOCK
      NeonF_Arc(CX, CY - s * 0.22, s * 0.38, th, #PI, #PI, R, G, B, A)
      NeonF_RoundBorder(CX - s * 0.54, CY - s * 0.14, s * 1.08, s * 0.84, s * 0.18, th, R, G, B, A)
      NeonF_Circle(CX, CY + s * 0.28, th * 0.65, R, G, B, A)
    Case #NEONF_ICON_EYE
      NeonF_Arc(CX, CY + s * 0.38, s * 0.86, th, -#PI * 0.78, #PI * 0.56, R, G, B, A)
      NeonF_Arc(CX, CY - s * 0.38, s * 0.86, th, #PI * 0.22, #PI * 0.56, R, G, B, A)
      NeonF_Circle(CX, CY, s * 0.24, R, G, B, A)
    Case #NEONF_ICON_VOLUME
      NeonF_RoundRect(CX - s * 0.66, CY - s * 0.24, s * 0.36, s * 0.48, s * 0.08, R, G, B, A)
      NeonF_Segment(CX - s * 0.32, CY - s * 0.20, CX + s * 0.06, CY - s * 0.54, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.32, CY + s * 0.20, CX + s * 0.06, CY + s * 0.54, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.06, CY - s * 0.54, CX + s * 0.06, CY + s * 0.54, th, R, G, B, A)
      NeonF_Arc(CX + s * 0.12, CY, s * 0.52, th * 0.9, -0.75, 1.5, R, G, B, A)
    Case #NEONF_ICON_DOWNLOAD
      NeonF_Segment(CX, CY - s * 0.64, CX, CY + s * 0.24, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.38, CY - s * 0.08, CX, CY + s * 0.30, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.38, CY - s * 0.08, CX, CY + s * 0.30, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.60, CY + s * 0.60, CX + s * 0.60, CY + s * 0.60, th, R, G, B, A)
    Case #NEONF_ICON_UPLOAD
      NeonF_Segment(CX, CY + s * 0.28, CX, CY - s * 0.58, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.38, CY - s * 0.22, CX, CY - s * 0.62, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.38, CY - s * 0.22, CX, CY - s * 0.62, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.60, CY + s * 0.60, CX + s * 0.60, CY + s * 0.60, th, R, G, B, A)
    Case #NEONF_ICON_MORE_VERT
      NeonF_Circle(CX, CY - s * 0.48, th * 0.7, R, G, B, A)
      NeonF_Circle(CX, CY, th * 0.7, R, G, B, A)
      NeonF_Circle(CX, CY + s * 0.48, th * 0.7, R, G, B, A)
    Case #NEONF_ICON_MINUS
      NeonF_Segment(CX - s * 0.64, CY, CX + s * 0.64, CY, th, R, G, B, A)
    Case #NEONF_ICON_COPY
      NeonF_RoundBorder(CX - s * 0.26, CY - s * 0.30, s * 0.92, s * 1.02, s * 0.16, th * 0.95, R, G, B, A)
      NeonF_Segment(CX - s * 0.60, CY + s * 0.34, CX - s * 0.60, CY - s * 0.60, th * 0.95, R, G, B, A)
      NeonF_Segment(CX - s * 0.60, CY - s * 0.60, CX + s * 0.28, CY - s * 0.60, th * 0.95, R, G, B, A)
    Case #NEONF_ICON_PAUSE
      NeonF_RoundRect(CX - s * 0.44, CY - s * 0.58, s * 0.30, s * 1.16, s * 0.10, R, G, B, A)
      NeonF_RoundRect(CX + s * 0.14, CY - s * 0.58, s * 0.30, s * 1.16, s * 0.10, R, G, B, A)
    Case #NEONF_ICON_POWER
      NeonF_Arc(CX, CY + s * 0.06, s * 0.66, th, -#PI * 0.22, #PI * 1.44, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.72, CX, CY - s * 0.08, th, R, G, B, A)
    Case #NEONF_ICON_SHIELD
      NeonF_Segment(CX, CY - s * 0.72, CX - s * 0.60, CY - s * 0.44, th, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.72, CX + s * 0.60, CY - s * 0.44, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.60, CY - s * 0.44, CX - s * 0.54, CY + s * 0.14, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.60, CY - s * 0.44, CX + s * 0.54, CY + s * 0.14, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.54, CY + s * 0.14, CX, CY + s * 0.72, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.54, CY + s * 0.14, CX, CY + s * 0.72, th, R, G, B, A)
    Case #NEONF_ICON_LIST
      NeonF_Circle(CX - s * 0.56, CY - s * 0.46, th * 0.62, R, G, B, A)
      NeonF_Circle(CX - s * 0.56, CY, th * 0.62, R, G, B, A)
      NeonF_Circle(CX - s * 0.56, CY + s * 0.46, th * 0.62, R, G, B, A)
      NeonF_Segment(CX - s * 0.22, CY - s * 0.46, CX + s * 0.66, CY - s * 0.46, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.22, CY, CX + s * 0.66, CY, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.22, CY + s * 0.46, CX + s * 0.66, CY + s * 0.46, th, R, G, B, A)
    Case #NEONF_ICON_GLOBE
      NeonF_Ring(CX, CY, s * 0.72, th * 0.95, R, G, B, A)
      NeonF_Segment(CX - s * 0.68, CY, CX + s * 0.68, CY, th * 0.85, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.68, CX, CY + s * 0.68, th * 0.85, R, G, B, A)
      NeonF_Arc(CX + s * 0.36, CY, s * 0.74, th * 0.80, #PI * 0.72, #PI * 0.56, R, G, B, A)
      NeonF_Arc(CX - s * 0.36, CY, s * 0.74, th * 0.80, -#PI * 0.28, #PI * 0.56, R, G, B, A)
    Case #NEONF_ICON_PALETTE
      NeonF_Arc(CX, CY, s * 0.72, th, #PI * 0.22, #PI * 1.62, R, G, B, A)
      NeonF_Segment(CX + s * 0.54, CY + s * 0.46, CX + s * 0.24, CY + s * 0.22, th * 0.9, R, G, B, A)
      NeonF_Segment(CX + s * 0.24, CY + s * 0.22, CX + s * 0.66, CY - s * 0.08, th * 0.9, R, G, B, A)
      NeonF_Circle(CX - s * 0.30, CY - s * 0.20, th * 0.65, R, G, B, A)
      NeonF_Circle(CX, CY - s * 0.36, th * 0.65, R, G, B, A)
      NeonF_Circle(CX + s * 0.28, CY - s * 0.22, th * 0.65, R, G, B, A)
      NeonF_Circle(CX - s * 0.26, CY + s * 0.16, th * 0.65, R, G, B, A)
    Case #NEONF_ICON_WIFI
      NeonF_Arc(CX, CY + s * 0.46, s * 0.96, th * 0.95, -#PI * 0.76, #PI * 0.52, R, G, B, A)
      NeonF_Arc(CX, CY + s * 0.46, s * 0.64, th * 0.95, -#PI * 0.74, #PI * 0.48, R, G, B, A)
      NeonF_Arc(CX, CY + s * 0.46, s * 0.34, th * 0.95, -#PI * 0.72, #PI * 0.44, R, G, B, A)
      NeonF_Circle(CX, CY + s * 0.52, th * 0.65, R, G, B, A)
    Case #NEONF_ICON_TUNE
      NeonF_Segment(CX - s * 0.68, CY - s * 0.44, CX + s * 0.68, CY - s * 0.44, th * 0.85, R, G, B, A)
      NeonF_Segment(CX - s * 0.68, CY, CX + s * 0.68, CY, th * 0.85, R, G, B, A)
      NeonF_Segment(CX - s * 0.68, CY + s * 0.44, CX + s * 0.68, CY + s * 0.44, th * 0.85, R, G, B, A)
      NeonF_Circle(CX - s * 0.24, CY - s * 0.44, th * 0.95, R, G, B, A)
      NeonF_Circle(CX + s * 0.26, CY, th * 0.95, R, G, B, A)
      NeonF_Circle(CX - s * 0.14, CY + s * 0.44, th * 0.95, R, G, B, A)
    Case #NEONF_ICON_BELL
      NeonF_Arc(CX, CY - s * 0.08, s * 0.48, th, #PI, #PI, R, G, B, A)
      NeonF_Segment(CX - s * 0.48, CY - s * 0.08, CX - s * 0.56, CY + s * 0.34, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.48, CY - s * 0.08, CX + s * 0.56, CY + s * 0.34, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.66, CY + s * 0.36, CX + s * 0.66, CY + s * 0.36, th, R, G, B, A)
      NeonF_Circle(CX, CY + s * 0.62, th * 0.68, R, G, B, A)
      NeonF_Segment(CX, CY - s * 0.70, CX, CY - s * 0.56, th, R, G, B, A)
    Case #NEONF_ICON_EXPAND
      NeonF_Segment(CX - s * 0.62, CY - s * 0.62, CX - s * 0.16, CY - s * 0.62, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.62, CY - s * 0.62, CX - s * 0.62, CY - s * 0.16, th, R, G, B, A)
      NeonF_Segment(CX - s * 0.58, CY - s * 0.58, CX - s * 0.14, CY - s * 0.14, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.62, CY + s * 0.62, CX + s * 0.16, CY + s * 0.62, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.62, CY + s * 0.62, CX + s * 0.62, CY + s * 0.16, th, R, G, B, A)
      NeonF_Segment(CX + s * 0.58, CY + s * 0.58, CX + s * 0.14, CY + s * 0.14, th, R, G, B, A)
  EndSelect
EndProcedure

Procedure NeonF_Icon(Icon.i, CX.f, CY.f, Size.f, R.f, G.f, B.f, A.f = 1.0)
  Protected keep.b = Neon_MirrorX
  Select Icon
    Case #NEONF_ICON_CHEVRON_LEFT, #NEONF_ICON_CHEVRON_RIGHT, #NEONF_ICON_BACK, #NEONF_ICON_FORWARD : keep = #False      ; they turn round
  EndSelect
  If keep : nbKeepBegin(CX, 0.0) : EndIf
  nfIconDraw(Icon, CX, CY, Size, R, G, B, A)
  If keep : nbKeepEnd() : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; THE ANIMATION CLOCK (the waiting bar, the waiting ring, the shimmer)
; ----------------------------------------------------------------------------
; nfClock is the seconds those widgets have been drawn for. It is a double, and no widget takes it as it is:
; each asks where the clock stands within its own cycle (nfClockCycle, nfClockAngle), which is worked out in
; double and narrowed only then.
;
; It was a single, multiplied by a speed where it was used, and a single has 24 bits. At sixty frames a
; second a frame's time was added some percent too long or too short from the fifth hour on; past 262144
; seconds (73 hours) it was added as 0.03125, and everything ran at nearly twice its speed; past 524288
; seconds (6 days) adding it changed nothing, and the animations stood still. The ring's angle, the clock
; times 3.8, kept growing as well, and moved in steps of a sixteenth of a radian by the third day. A double
; has 53 bits: the same loss is thousands of years away, and what a widget is handed is never more than one
; cycle.
Procedure nfTickClock()
  If Not nfClockTicked
    nfClock + nfClamp(Neon_DeltaTime, 0.0, 0.05)
    nfClockTicked = #True
  EndIf
EndProcedure

; Where the clock stands within one cycle of an animation that repeats PerSecond times a second: 0 up to 1.
Procedure.f nfClockCycle(PerSecond.d)
  Protected turns.d = nfClock * PerSecond
  Protected whole.q = turns          ; the nearest whole number with one compiler, cut off with another: within one either way
  Protected part.f
  turns - whole
  If turns < 0.0 : turns + 1.0 : EndIf
  part = turns
  If part >= 1.0 : part = 0.0 : EndIf   ; the single nearest to a fraction just under one is one: the cycle begins again there
  ProcedureReturn part
EndProcedure

; The angle an animation that turns RadiansPerSecond has reached: 0 up to 2 pi.
Procedure.f nfClockAngle(RadiansPerSecond.d)
  ProcedureReturn nfClockCycle(RadiansPerSecond / 6.283185307179586) * 6.2831853
EndProcedure

; ----------------------------------------------------------------------------
; RIPPLE / INK-WELL SYSTEM (Frame-rate independent)
; ----------------------------------------------------------------------------

Procedure NeonF_RippleTrigger(Key.s, OriginX.f, OriginY.f, MaxRadius.f)
  Protected i.i, slot.i = -1, oldest.f = -1.0
  For i = 0 To 15
    If Not nfRipples(i)\Active : slot = i : Break : EndIf
    If nfRipples(i)\Key = Key : slot = i : Break : EndIf
    If nfRipples(i)\Age > oldest : oldest = nfRipples(i)\Age : slot = i : EndIf
  Next
  If slot < 0 : slot = 0 : EndIf
  nfRipples(slot)\Key = Key
  nfRipples(slot)\Active = #True
  nfRipples(slot)\OriginX = OriginX
  nfRipples(slot)\OriginY = OriginY
  nfRipples(slot)\MaxRadius = nfMax(MaxRadius, 12.0)
  nfRipples(slot)\Age = 0.0
  nfRipples(slot)\Duration = 0.42
  Neon_AnimationActive = #True
EndProcedure

Procedure NeonF_RippleDraw(Key.s, X.f, Y.f, W.f, H.f, Radius.f, R.f, G.f, B.f, MaxAlpha.f = 0.22)
  Protected i.i, dt.f = nfClamp(Neon_DeltaTime, 0.0, 0.05)
  Protected rad.f = nfClamp(Radius, 0.0, nfMin(W, H) * 0.5)
  Protected cx.f = X + W * 0.5, cy.f = Y + H * 0.5
  For i = 0 To 15
    If nfRipples(i)\Active And nfRipples(i)\Key = Key
      nfRipples(i)\Age + dt
      Protected t.f = nfRipples(i)\Age / nfRipples(i)\Duration
      If t >= 1.0
        nfRipples(i)\Active = #False
      Else
        Neon_AnimationActive = #True
        ; Fast ease-out expansion, smooth fade-out
        Protected ease.f = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t)
        Protected curR.f = nfRipples(i)\MaxRadius * ease
        Protected alpha.f = MaxAlpha * (1.0 - t) * (1.0 - t * 0.35)
        Protected ox.f = nfRipples(i)\OriginX - cx
        Protected oy.f = nfRipples(i)\OriginY - cy
        nfLogAdd(#NEONF_LOG_RIPPLE, X, Y, W, H, curR, ox, oy, t, R, G, B, alpha)
        nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, cx, cy,
                   3, W * 0.5, H * 0.5, rad, rad, rad, rad,
                   R, G, B, alpha, 0.0, 0.0, 0.0, 0.0, ox, oy, curR, Neon_S(6.0))
      EndIf
    EndIf
  Next
EndProcedure

; ----------------------------------------------------------------------------
; OVERLAY BLOCKING (Dropdown popups & modal dialogs)
; ----------------------------------------------------------------------------
Procedure.b NeonF_OverlayBlocksMouse()
  If nfPageHold : ProcedureReturn #True : EndIf
  If Neon_MenuBlocksMouse() : ProcedureReturn #True : EndIf
  If nfDialogOpen : ProcedureReturn #False : EndIf  ; inside active modal dialog, widgets are interactive
  If nfDialogBlockLast Or nfDropBlockLast Or nfNavBlocksMouse() Or nfProBlocksMouse() : ProcedureReturn #True : EndIf
  ProcedureReturn #False
EndProcedure

; A place inside such a part as the rest of the canvas counts it
Procedure.f nfOutside(X.f, W.f)
  If Neon_MirrorX And nbKeepOn : ProcedureReturn Util_BaseWidth - nbX(X, W) - W : EndIf
  ProcedureReturn X
EndProcedure

; Is the pointer there, and is that place shown: a clip hides what is outside it from the pointer too.
Procedure.b nfInClip()
  Protected p.i
  If nfScissorDepth <= 0 : ProcedureReturn #True : EndIf
  p = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
  Protected mx.f = nbX(Neon_MX, 0.0)
  ProcedureReturn Bool(mx >= nfScissorStack(p)\X And mx < nfScissorStack(p)\X + nfScissorStack(p)\W And
                       Neon_MY >= nfScissorStack(p)\Y And Neon_MY < nfScissorStack(p)\Y + nfScissorStack(p)\H)
EndProcedure

Procedure.b nfHit(x.f, y.f, w.f, h.f)
  ProcedureReturn Bool(Neon_Hit(x, y, w, h) And nfInClip())
EndProcedure

Procedure.b nfCanHit(x.f, y.f, w.f, h.f)
  If NeonF_OverlayBlocksMouse() : ProcedureReturn #False : EndIf
  ProcedureReturn nfHit(x, y, w, h)
EndProcedure

; A hot zone of a widget: the part of it the clip in force shows. What is hidden is remembered for the keyboard.
Procedure nfHide(x.f, y.f, w.f, h.f, ID.i, Partial.b)
  Protected *HPtr.nfHiddenZone, *V.nfViewFrame
  If nfViewDepth <= 0 Or nfViewDepth > 8 Or nfHiddenCount > 255 : ProcedureReturn : EndIf
  *V = @nfViewStack(nfViewDepth - 1)
  *HPtr = @nfHidden(nfHiddenCount) : nfHiddenCount + 1
  *HPtr\ID = ID : *HPtr\Before = Neon_HotCount : *HPtr\Partial = Partial
  *HPtr\X = x : *HPtr\Y = y : *HPtr\W = w : *HPtr\H = h
  *HPtr\Key = *V\Key : *HPtr\Kind = *V\Kind : *HPtr\ViewY = *V\Y : *HPtr\ViewH = *V\H : *HPtr\Off = *V\Off : *HPtr\MaxOff = *V\MaxOff
  *HPtr\Top = 0
EndProcedure

; The row before or after the visible ones of a list, table or tree.
Procedure nfHideRow(x.f, y.f, w.f, h.f, ID.i, Key.s, *Top.Integer, NewTop.i)
  Protected *HPtr.nfHiddenZone
  If nfHiddenCount > 255 Or Not *Top : ProcedureReturn : EndIf
  *HPtr = @nfHidden(nfHiddenCount) : nfHiddenCount + 1
  *HPtr\ID = ID : *HPtr\Before = Neon_HotCount : *HPtr\Partial = #False
  *HPtr\X = x : *HPtr\Y = y : *HPtr\W = w : *HPtr\H = h
  *HPtr\Key = Key : *HPtr\Kind = 1 : *HPtr\Top = *Top : *HPtr\NewTop = NewTop
EndProcedure

Procedure nfZone(x.f, y.f, w.f, h.f, ID.i)
  Protected p.i, x1.f, y1.f, x2.f, y2.f, dx.f = nbX(x, w)
  x = nfOutside(x, w)
  If nfScissorDepth <= 0 : Neon_HotZone(x, y, w, h, ID) : ProcedureReturn : EndIf
  p = nfScissorDepth - 1 : If p > 31 : p = 31 : EndIf
  x1 = nfMax(dx, nfScissorStack(p)\X) : x2 = nfMin(dx + w, nfScissorStack(p)\X + nfScissorStack(p)\W)
  y1 = nfMax(y, nfScissorStack(p)\Y) : y2 = nfMin(y + h, nfScissorStack(p)\Y + nfScissorStack(p)\H)
  If x2 - x1 < 1.0 Or y2 - y1 < 1.0
    nfHide(x, y, w, h, ID, #False)
  Else
    w = x2 - x1 : If Neon_MirrorX : x1 = Util_BaseWidth - x2 : EndIf
    Neon_HotZone(x1, y1, w, y2 - y1, ID)
    If y2 - y1 < h - 1.0 : nfHide(x, y, w, h, ID, #True) : EndIf
  EndIf
EndProcedure

; ----------------------------------------------------------------------------
; WHO SCROLLS, AND HOW FAR
; ----------------------------------------------------------------------------
; Every view that can scroll says so when it ends, and the innermost ends first.
Procedure nfScrollSeen(Key.s, x.f, y.f, w.f, h.f, Can.b)
  If nfScrollNow = "" And Can And nfCanHit(x, y, w, h) : nfScrollNow = Key : EndIf
EndProcedure

Procedure.b nfScrollMine(Key.s)
  ProcedureReturn Bool(nfScrollPrev = "" Or nfScrollPrev = Key)
EndProcedure

; Pixels a finger, or the glide after it, moves this view by: down is positive.
Procedure.f nfGlideTake(Key.s)
  Protected d.f
  If Not nfGlideOn : ProcedureReturn 0.0 : EndIf
  If nfGlideKey = "" And nfScrollPrev = Key : nfGlideKey = Key : EndIf
  If nfGlideKey <> Key : ProcedureReturn 0.0 : EndIf
  d = nfGlideDY : nfGlideDY = 0.0
  ProcedureReturn d
EndProcedure

; The same in whole rows, up the list; what is left over waits.
Procedure.i nfGlideRows(Key.s, RowH.f)
  Protected d.f = nfGlideTake(Key), rows.i
  If d = 0.0 Or RowH <= 0.0 : ProcedureReturn 0 : EndIf
  d + nfGlideRest(Key)
  rows = Int(d / RowH)
  nfGlideRest(Key) = d - rows * RowH
  ProcedureReturn -rows
EndProcedure

; Where the first row is drawn while Top moves from one row to another. A dragged scroll bar is followed at once.
Procedure.f nfSmoothTop(Key.s, Top.i)
  Protected id.s = "nftop:" + Key
  If FindMapElement(Neon_Animation(), id)
    If nfDragScrollID Or Abs(Neon_Animation() - Top) < 0.01
      Neon_Animation() = Top
    ElseIf Neon_Animation() < Top - 12 : Neon_Animation() = Top - 12
    ElseIf Neon_Animation() > Top + 12 : Neon_Animation() = Top + 12
    EndIf
  EndIf
  ProcedureReturn Neon_Animate(id, Top, 24.0, Top)
EndProcedure
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterAccess.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterEdit.pbi"

; ----------------------------------------------------------------------------
; SURFACES, DIVIDERS & BADGES
; ----------------------------------------------------------------------------
Procedure NeonF_Card(X.f, Y.f, W.f, H.f, Title.s = "", Style.i = #NEONF_CARD_ELEVATED, Elevation.f = 2.0, Radius.f = -1.0)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius
  If rad < 0.0 : rad = Neon_S(*T\RadiusLarge) : EndIf
  Protected bgR.f, bgG.f, bgB.f

  Select Style
    Case #NEONF_CARD_FILLED
      bgR = *T\SurfaceHighR : bgG = *T\SurfaceHighG : bgB = *T\SurfaceHighB
    Case #NEONF_CARD_OUTLINED
      bgR = *T\SurfaceR : bgG = *T\SurfaceG : bgB = *T\SurfaceB
    Default ; #NEONF_CARD_ELEVATED
      bgR = *T\SurfaceLowR : bgG = *T\SurfaceLowG : bgB = *T\SurfaceLowB
      If Elevation > 0.0 : NeonF_Shadow(X, Y, W, H, rad, Elevation) : EndIf
  EndSelect

  NeonF_RoundRect(X, Y, W, H, rad, bgR, bgG, bgB, 1.0)
  If Style = #NEONF_CARD_OUTLINED
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.2), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 1.0)
  ElseIf Style = #NEONF_CARD_ELEVATED And *T\IsDark
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.35)
  EndIf

  If Title <> ""
    Protected *f.GLFont = *Neon_FontBold : If Not *f : *f = *Neon_FontUI : EndIf
    Protected pad.f = Neon_S(16.0)
    Protected lh.f = Neon_S(18.0) : If *f : lh = *f\LineHeight : EndIf
    Protected fit.s = Neon_FitText(*f, Title, W - pad * 2.0)
    Neon_Text(*f, X + pad, Y + Neon_S(12.0), fit, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    NeonF_RoundRect(X + pad, Y + Neon_S(18.0) + lh, W - pad * 2.0, Neon_S(1.0), Neon_S(0.5),
                    *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.55)
  EndIf
EndProcedure

Procedure NeonF_Divider(X.f, Y.f, Length.f, Vertical.b = #False)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected th.f = Neon_S(1.0)
  If Vertical
    NeonF_RoundRect(X, Y, th, Length, th * 0.5, *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.7)
  Else
    NeonF_RoundRect(X, Y, Length, th, th * 0.5, *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.7)
  EndIf
EndProcedure

Procedure NeonF_Badge(X.f, Y.f, Text.s, Style.i = #NEONF_BADGE_PRIMARY)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected bgR.f, bgG.f, bgB.f, fgR.f, fgG.f, fgB.f
  Select Style
    Case #NEONF_BADGE_TONAL
      bgR = *T\SecondaryContR : bgG = *T\SecondaryContG : bgB = *T\SecondaryContB
      fgR = *T\OnSecondaryContR : fgG = *T\OnSecondaryContG : fgB = *T\OnSecondaryContB
    Case #NEONF_BADGE_SUCCESS
      bgR = *T\SuccessR : bgG = *T\SuccessG : bgB = *T\SuccessB
      fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
    Case #NEONF_BADGE_WARNING
      bgR = *T\WarningR : bgG = *T\WarningG : bgB = *T\WarningB
      fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
    Case #NEONF_BADGE_ERROR
      bgR = *T\ErrorR : bgG = *T\ErrorG : bgB = *T\ErrorB
      fgR = *T\OnErrorR : fgG = *T\OnErrorG : fgB = *T\OnErrorB
    Default
      bgR = *T\PrimaryR : bgG = *T\PrimaryG : bgB = *T\PrimaryB
      fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
  EndSelect

  If Text = ""
    NeonF_Circle(X + Neon_S(4.0), Y + Neon_S(4.0), Neon_S(4.0), bgR, bgG, bgB, 1.0)
    ProcedureReturn
  EndIf
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected tw.f = Neon_S(16.0), lh.f = Neon_S(14.0)
  If *f : tw = Neon_TextWidth(*f, Text) : lh = *f\LineHeight : EndIf
  Protected h.f = nfMax(lh + Neon_S(6.0), Neon_S(20.0))
  Protected w.f = nfMax(tw + Neon_S(14.0), h)
  NeonF_RoundRect(X, Y, w, h, h * 0.5, bgR, bgG, bgB, 1.0)
  Neon_TextCentre(*f, X, w, Y + (h - lh) * 0.5, Text, fgR, fgG, fgB)
EndProcedure

; ----------------------------------------------------------------------------
; BUTTONS, FAB & ICON BUTTON
; ----------------------------------------------------------------------------
Procedure.b NeonF_Button(X.f, Y.f, W.f, H.f, Label.s, Style.i = #NEONF_BTN_FILLED, Enabled.b = #True, Radius.f = -1.0, Icon.i = #NEONF_ICON_NONE)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Radius
  If rad < 0.0 : rad = H * 0.5 : EndIf  ; Material 3 full pill by default

  Protected hotKey.i = Neon_HotKey(20, X, Y)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, W, H))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, W, H, hotKey)
  EndIf

  nfSay(#NEONF_ROLE_BUTTON, Label, X, Y, W, H, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED))
  If Label = "" : nfSayIcon(Icon) : EndIf
  Protected keyStr.s = "nfbtn:" + Str(hotKey)
  Protected hover.f = Neon_Animate(keyStr, Bool(over), 18.0, 0.0)
  Protected pressed.b = Bool(over And Neon_MouseDown)
  Protected clicked.b = Bool(over And Neon_MouseClicked)

  If clicked
    NeonF_RippleTrigger(keyStr, Neon_MX, Neon_MY, Sqr(W * W + H * H) * 0.85)
  EndIf

  Protected bgR.f, bgG.f, bgB.f, bgA.f = 1.0
  Protected fgR.f, fgG.f, fgB.f, fgA.f = 1.0
  Protected stR.f, stG.f, stB.f
  Protected elev.f = 0.0

  Select Style
    Case #NEONF_BTN_TONAL
      bgR = *T\SecondaryContR : bgG = *T\SecondaryContG : bgB = *T\SecondaryContB
      fgR = *T\OnSecondaryContR : fgG = *T\OnSecondaryContG : fgB = *T\OnSecondaryContB
      stR = fgR : stG = fgG : stB = fgB
      elev = hover * 0.8
    Case #NEONF_BTN_OUTLINED
      bgA = 0.0
      fgR = *T\PrimaryR : fgG = *T\PrimaryG : fgB = *T\PrimaryB
      stR = fgR : stG = fgG : stB = fgB
    Case #NEONF_BTN_TEXT
      bgA = 0.0
      fgR = *T\PrimaryR : fgG = *T\PrimaryG : fgB = *T\PrimaryB
      stR = fgR : stG = fgG : stB = fgB
    Case #NEONF_BTN_ELEVATED
      bgR = *T\SurfaceLowR : bgG = *T\SurfaceLowG : bgB = *T\SurfaceLowB
      fgR = *T\PrimaryR : fgG = *T\PrimaryG : fgB = *T\PrimaryB
      stR = fgR : stG = fgG : stB = fgB
      elev = 1.4 + hover * 1.0
      If pressed : elev = 0.8 : EndIf
    Case #NEONF_BTN_DANGER
      bgR = *T\ErrorR : bgG = *T\ErrorG : bgB = *T\ErrorB
      fgR = *T\OnErrorR : fgG = *T\OnErrorG : fgB = *T\OnErrorB
      stR = fgR : stG = fgG : stB = fgB
      elev = hover * 1.2
      If pressed : elev = 0.4 : EndIf
    Default ; #NEONF_BTN_FILLED
      bgR = *T\PrimaryR : bgG = *T\PrimaryG : bgB = *T\PrimaryB
      fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
      stR = fgR : stG = fgG : stB = fgB
      elev = hover * 1.2
      If pressed : elev = 0.4 : EndIf
  EndSelect

  If Not Enabled
    elev = 0.0
    If bgA > 0.0
      bgR = *T\OnSurfaceR : bgG = *T\OnSurfaceG : bgB = *T\OnSurfaceB : bgA = 0.12
    EndIf
    fgR = *T\OnSurfaceR : fgG = *T\OnSurfaceG : fgB = *T\OnSurfaceB : fgA = 0.38
  EndIf

  If elev > 0.05 : NeonF_Shadow(X, Y, W, H, rad, elev) : EndIf
  If bgA > 0.0 : NeonF_RoundRect(X, Y, W, H, rad, bgR, bgG, bgB, bgA) : EndIf

  ; Material state layer (hover + press tint)
  Protected stateA.f = hover * 0.10
  If pressed : stateA = 0.16 : EndIf
  If Enabled And stateA > 0.005
    NeonF_RoundRect(X, Y, W, H, rad, stR, stG, stB, stateA)
  EndIf

  NeonF_RippleDraw(keyStr, X, Y, W, H, rad, stR, stG, stB, 0.24)

  If Style = #NEONF_BTN_OUTLINED
    Protected brA.f = 1.0 : If Not Enabled : brA = 0.28 : EndIf
    Protected brR.f = *T\OutlineR, brG.f = *T\OutlineG, brB.f = *T\OutlineB
    If hover > 0.05 And Enabled
      brR = nfLerp(brR, *T\PrimaryR, hover * 0.6)
      brG = nfLerp(brG, *T\PrimaryG, hover * 0.6)
      brB = nfLerp(brB, *T\PrimaryB, hover * 0.6)
    EndIf
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.3), brR, brG, brB, brA)
  EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  If Icon <> #NEONF_ICON_NONE
    Protected icoS.f = nfMin(H * 0.46, Neon_S(18.0))
    If Label = ""
      NeonF_Icon(Icon, X + W * 0.5, Y + H * 0.5, icoS, fgR, fgG, fgB, fgA)
    Else
      Protected gap.f = Neon_S(7.0)
      Protected fitIco.s = Neon_FitText(*f, Label, nfMax(W - Neon_S(20.0) - icoS - gap, Neon_S(8.0)))
      Protected twIco.f = 0.0 : If *f : twIco = Neon_TextWidth(*f, fitIco) : EndIf
      Protected grpW.f = icoS + gap + twIco
      Protected gx.f = X + (W - grpW) * 0.5
      NeonF_Icon(Icon, gx + icoS * 0.5, Y + H * 0.5, icoS, fgR, fgG, fgB, fgA)
      Neon_Text(*f, gx + icoS + gap, Y + (H - lh) * 0.5, fitIco, fgR, fgG, fgB, fgA)
    EndIf
  Else
    Protected fit.s = Neon_FitText(*f, Label, W - Neon_S(16.0))
    Neon_TextCentre(*f, X, W, Y + (H - lh) * 0.5, fit, fgR, fgG, fgB, fgA)
  EndIf
  ProcedureReturn clicked
EndProcedure

; Material 3 Floating Action Button (squircle, or extended pill with label).
Procedure.b NeonF_FAB(X.f, Y.f, Size.f, Icon.i, Label.s = "", Enabled.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontUI
  Protected w.f = Size, h.f = Size
  Protected rad.f = Neon_S(*T\RadiusLarge)
  If Label <> ""
    Protected tw.f = Neon_S(48.0) : If *f : tw = Neon_TextWidth(*f, Label) : EndIf
    w = Size + tw + Neon_S(16.0)
  EndIf

  Protected hotKey.i = Neon_HotKey(21, X, Y)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, w, h))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, w, h, hotKey)
  EndIf
  nfSay(#NEONF_ROLE_BUTTON, Label, X, Y, w, h, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED))
  If Label = "" : nfSayIcon(Icon) : EndIf
  Protected keyStr.s = "nffab:" + Str(hotKey)
  Protected hover.f = Neon_Animate(keyStr, Bool(over), 18.0, 0.0)
  Protected clicked.b = Bool(over And Neon_MouseClicked)
  If clicked
    NeonF_RippleTrigger(keyStr, Neon_MX, Neon_MY, Sqr(w * w + h * h) * 0.85)
  EndIf

  Protected elev.f = 3.0 + hover * 1.0
  If Not Enabled : elev = 0.0 : EndIf
  If elev > 0.0 : NeonF_Shadow(X, Y, w, h, rad, elev) : EndIf

  Protected bgR.f = *T\PrimaryContR, bgG.f = *T\PrimaryContG, bgB.f = *T\PrimaryContB, bgA.f = 1.0
  Protected fgR.f = *T\OnPrimaryContR, fgG.f = *T\OnPrimaryContG, fgB.f = *T\OnPrimaryContB, fgA.f = 1.0
  If Not Enabled
    bgR = *T\OnSurfaceR : bgG = *T\OnSurfaceG : bgB = *T\OnSurfaceB : bgA = 0.12
    fgR = *T\OnSurfaceR : fgG = *T\OnSurfaceG : fgB = *T\OnSurfaceB : fgA = 0.38
  EndIf

  NeonF_RoundRect(X, Y, w, h, rad, bgR, bgG, bgB, bgA)
  If Enabled And hover > 0.005
    NeonF_RoundRect(X, Y, w, h, rad, fgR, fgG, fgB, hover * 0.10)
  EndIf
  NeonF_RippleDraw(keyStr, X, Y, w, h, rad, fgR, fgG, fgB, 0.25)

  Protected iconCX.f = X + h * 0.5
  If Label <> "" : iconCX = X + Neon_S(24.0) : EndIf
  NeonF_Icon(Icon, iconCX, Y + h * 0.5, Size * 0.42, fgR, fgG, fgB, fgA)
  If Label <> ""
    Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
    Neon_Text(*f, iconCX + Size * 0.34, Y + (h - lh) * 0.5, Label, fgR, fgG, fgB, fgA)
  EndIf
  ProcedureReturn clicked
EndProcedure

; Circular Material 3 icon button.
Procedure.b NeonF_IconButton(X.f, Y.f, Size.f, Icon.i, Selected.b = #False, Style.i = #NEONF_BTN_TEXT, Enabled.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = Size * 0.5
  Protected hotKey.i = Neon_HotKey(22, X, Y)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, Size, Size))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, Size, Size, hotKey)
  EndIf
  nfSay(#NEONF_ROLE_BUTTON, "", X, Y, Size, Size, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(Selected, #NEONF_IS_SELECTED))
  nfSayIcon(Icon)
  Protected keyStr.s = "nfib:" + Str(hotKey)
  Protected hover.f = Neon_Animate(keyStr, Bool(over), 18.0, 0.0)
  Protected clicked.b = Bool(over And Neon_MouseClicked)
  If clicked
    NeonF_RippleTrigger(keyStr, X + rad, Y + rad, Size * 0.65)
  EndIf

  Protected bgR.f, bgG.f, bgB.f, bgA.f = 0.0
  Protected fgR.f = *T\OnSurfaceVarR, fgG.f = *T\OnSurfaceVarG, fgB.f = *T\OnSurfaceVarB, fgA.f = 1.0
  If Style = #NEONF_BTN_FILLED
    bgA = 1.0
    If Selected
      bgR = *T\PrimaryR : bgG = *T\PrimaryG : bgB = *T\PrimaryB
      fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
    Else
      bgR = *T\SurfaceHighestR : bgG = *T\SurfaceHighestG : bgB = *T\SurfaceHighestB
      fgR = *T\PrimaryR : fgG = *T\PrimaryG : fgB = *T\PrimaryB
    EndIf
  ElseIf Style = #NEONF_BTN_TONAL
    bgA = 1.0
    bgR = *T\SecondaryContR : bgG = *T\SecondaryContG : bgB = *T\SecondaryContB
    fgR = *T\OnSecondaryContR : fgG = *T\OnSecondaryContG : fgB = *T\OnSecondaryContB
  ElseIf Style = #NEONF_BTN_DANGER
    bgA = 1.0
    bgR = *T\ErrorR : bgG = *T\ErrorG : bgB = *T\ErrorB
    fgR = *T\OnErrorR : fgG = *T\OnErrorG : fgB = *T\OnErrorB
  ElseIf Selected
    fgR = *T\PrimaryR : fgG = *T\PrimaryG : fgB = *T\PrimaryB
  EndIf

  If Not Enabled : fgA = 0.38 : If bgA > 0.0 : bgA = 0.12 : EndIf : EndIf
  If bgA > 0.0 : NeonF_Circle(X + rad, Y + rad, rad, bgR, bgG, bgB, bgA) : EndIf
  If Enabled And hover > 0.005
    NeonF_Circle(X + rad, Y + rad, rad, fgR, fgG, fgB, hover * 0.12)
  EndIf
  NeonF_RippleDraw(keyStr, X, Y, Size, Size, rad, fgR, fgG, fgB, 0.24)
  If Style = #NEONF_BTN_OUTLINED
    NeonF_Ring(X + rad, Y + rad, rad, Neon_S(1.3), *T\OutlineR, *T\OutlineG, *T\OutlineB, fgA)
  EndIf
  NeonF_Icon(Icon, X + rad, Y + rad, Size * 0.46, fgR, fgG, fgB, fgA)
  ProcedureReturn clicked
EndProcedure

; ----------------------------------------------------------------------------
; SELECTION CONTROLS: SWITCH, CHECKBOX, RADIO
; ----------------------------------------------------------------------------

; Material 3 pill toggle switch with sliding thumb and checkmark.
Procedure.b NeonF_Switch(ID.i, X.f, Y.f, *State.Integer, Label.s = "", Enabled.b = #True)
  If Not *State : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected trackW.f = Neon_S(52.0), trackH.f = Neon_S(32.0)
  Protected hitW.f = trackW
  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  If Label <> "" And *f : hitW + Neon_S(12.0) + Neon_TextWidth(*f, Label) : EndIf

  Protected hotKey.i = Neon_HotKey(23, ID, 0)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, hitW, trackH))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, hitW, trackH, hotKey)
  EndIf

  Protected changed.b = #False
  If over And Neon_MouseClicked
    If *State\i : *State\i = 0 : Else : *State\i = 1 : EndIf
    changed = #True
  EndIf

  Protected isOn.f = Bool(*State\i <> 0)
  nfSay(#NEONF_ROLE_CHECK, Label, X, Y, hitW, trackH, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(isOn, #NEONF_IS_CHECKED))
  Protected anim.f = Neon_Animate("nfsw:" + Str(ID), isOn, 20.0, isOn)
  Protected hover.f = Neon_Animate("nfswh:" + Str(ID), Bool(over), 18.0, 0.0)

  ; Track
  Protected trR.f = nfLerp(*T\SurfaceHighestR, *T\PrimaryR, anim)
  Protected trG.f = nfLerp(*T\SurfaceHighestG, *T\PrimaryG, anim)
  Protected trB.f = nfLerp(*T\SurfaceHighestB, *T\PrimaryB, anim)
  Protected trA.f = 1.0 : If Not Enabled : trA = 0.32 : EndIf
  NeonF_RoundRect(X, Y, trackW, trackH, trackH * 0.5, trR, trG, trB, trA)
  If anim < 0.99
    NeonF_RoundBorder(X, Y, trackW, trackH, trackH * 0.5, Neon_S(1.8),
                      *T\OutlineR, *T\OutlineG, *T\OutlineB, (1.0 - anim) * trA)
  EndIf

  ; Thumb grows smoothly from 16 px (off) to 24 px (on)
  Protected offCX.f = X + trackH * 0.5
  Protected onCX.f  = X + trackW - trackH * 0.5
  Protected thumbCX.f = nfLerp(offCX, onCX, anim)
  Protected thumbCY.f = Y + trackH * 0.5
  Protected thumbR.f  = Neon_S(nfLerp(8.0, 12.0, anim))
  If over And Neon_MouseDown : thumbR = Neon_S(13.5) : EndIf

  If Enabled And hover > 0.01
    NeonF_Circle(thumbCX, thumbCY, Neon_S(20.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, hover * 0.14)
  EndIf

  Protected thR.f = nfLerp(*T\OutlineR, *T\OnPrimaryR, anim)
  Protected thG.f = nfLerp(*T\OutlineG, *T\OnPrimaryG, anim)
  Protected thB.f = nfLerp(*T\OutlineB, *T\OnPrimaryB, anim)
  NeonF_Circle(thumbCX, thumbCY, thumbR, thR, thG, thB, trA)

  If anim > 0.35
    NeonF_Icon(#NEONF_ICON_CHECK, thumbCX, thumbCY, thumbR * 1.15,
               *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, nfClamp((anim - 0.35) / 0.65, 0.0, 1.0) * trA)
  EndIf

  If Label <> ""
    Protected fgA.f = 1.0 : If Not Enabled : fgA = 0.38 : EndIf
    Neon_Text(*f, X + trackW + Neon_S(12.0), Y + (trackH - lh) * 0.5, Label,
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, fgA)
  EndIf
  ProcedureReturn changed
EndProcedure

; Material 3 rounded checkbox with vector checkmark and hover halo.
Procedure.b NeonF_Checkbox(ID.i, X.f, Y.f, *State.Integer, Label.s = "", Enabled.b = #True)
  If Not *State : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected boxS.f = Neon_S(20.0), rowH.f = Neon_S(28.0)
  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected hitW.f = rowH
  If Label <> "" And *f : hitW + Neon_S(8.0) + Neon_TextWidth(*f, Label) : EndIf

  Protected hotKey.i = Neon_HotKey(24, ID, 0)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, hitW, rowH))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, hitW, rowH, hotKey)
  EndIf

  Protected changed.b = #False
  If over And Neon_MouseClicked
    If *State\i : *State\i = 0 : Else : *State\i = 1 : EndIf
    changed = #True
  EndIf

  Protected isOn.f = Bool(*State\i <> 0)
  nfSay(#NEONF_ROLE_CHECK, Label, X, Y, hitW, rowH, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(isOn, #NEONF_IS_CHECKED))
  Protected anim.f = Neon_Animate("nfcb:" + Str(ID), isOn, 22.0, isOn)
  Protected hover.f = Neon_Animate("nfcbh:" + Str(ID), Bool(over), 18.0, 0.0)
  Protected bx.f = X + (rowH - boxS) * 0.5, by.f = Y + (rowH - boxS) * 0.5
  Protected cx.f = X + rowH * 0.5, cy.f = Y + rowH * 0.5
  Protected rad.f = Neon_S(4.5)
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  If Enabled And hover > 0.01
    NeonF_Circle(cx, cy, Neon_S(18.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, hover * 0.14)
  EndIf
  If anim > 0.01
    NeonF_RoundRect(bx, by, boxS, boxS, rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, anim * alpha)
  EndIf
  If anim < 0.99
    NeonF_RoundBorder(bx, by, boxS, boxS, rad, Neon_S(1.8),
                      *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, (1.0 - anim) * alpha)
  EndIf
  If anim > 0.20
    NeonF_Icon(#NEONF_ICON_CHECK, cx, cy, boxS * 0.78,
               *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB, nfClamp((anim - 0.2) / 0.8, 0.0, 1.0) * alpha)
  EndIf

  If Label <> ""
    Neon_Text(*f, X + rowH + Neon_S(8.0), Y + (rowH - lh) * 0.5, Label,
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
  EndIf
  ProcedureReturn changed
EndProcedure

; Material 3 circular radio button with animated inner dot.
Procedure.b NeonF_Radio(ID.i, X.f, Y.f, Value.i, *Selected.Integer, Label.s = "", Enabled.b = #True)
  If Not *Selected : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rowH.f = Neon_S(28.0), outerR.f = Neon_S(10.0)
  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected hitW.f = rowH
  If Label <> "" And *f : hitW + Neon_S(8.0) + Neon_TextWidth(*f, Label) : EndIf

  Protected hotKey.i = Neon_HotKey(25, ID, Value)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, hitW, rowH))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, hitW, rowH, hotKey)
  EndIf

  Protected changed.b = #False
  If over And Neon_MouseClicked And *Selected\i <> Value
    *Selected\i = Value
    changed = #True
  EndIf

  Protected isOn.f = Bool(*Selected\i = Value)
  nfSay(#NEONF_ROLE_RADIO, Label, X, Y, hitW, rowH, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(isOn, #NEONF_IS_SELECTED))
  Protected anim.f = Neon_Animate("nfrad:" + Str(hotKey), isOn, 22.0, isOn)
  Protected hover.f = Neon_Animate("nfradh:" + Str(hotKey), Bool(over), 18.0, 0.0)
  Protected cx.f = X + rowH * 0.5, cy.f = Y + rowH * 0.5
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  If Enabled And hover > 0.01
    NeonF_Circle(cx, cy, Neon_S(18.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, hover * 0.14)
  EndIf

  Protected rr.f = nfLerp(*T\OnSurfaceVarR, *T\PrimaryR, anim)
  Protected rg.f = nfLerp(*T\OnSurfaceVarG, *T\PrimaryG, anim)
  Protected rb.f = nfLerp(*T\OnSurfaceVarB, *T\PrimaryB, anim)
  NeonF_Ring(cx, cy, outerR, Neon_S(2.0), rr, rg, rb, alpha)
  If anim > 0.02
    NeonF_Circle(cx, cy, outerR * 0.52 * anim, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  EndIf

  If Label <> ""
    Neon_Text(*f, X + rowH + Neon_S(8.0), Y + (rowH - lh) * 0.5, Label,
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
  EndIf
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; SLIDER (Smooth drag, pill track, circular thumb + halo, pad/wheel nudge)
; ----------------------------------------------------------------------------
Procedure.b NeonF_Slider(ID.i, X.f, Y.f, W.f, H.f, *Value.Float, MinVal.f = 0.0, MaxVal.f = 1.0, Label.s = "", ShowValue.b = #True, Enabled.b = #True)
  If Not *Value Or MaxVal <= MinVal : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Protected labelH.f = 0.0
  If Label <> "" Or ShowValue : labelH = lh + Neon_S(6.0) : EndIf

  Protected trackY.f = Y + labelH + (H - labelH) * 0.5
  Protected thumbR.f = Neon_S(9.0)
  Protected padX.f = thumbR
  Protected spanW.f = nfMax(W - padX * 2.0, 1.0)

  Protected hotKey.i = Neon_HotKey(26, ID, 0)
  Protected over.b = Bool(Enabled And nfCanHit(X, Y + labelH, W, nfMax(H - labelH, Neon_S(24.0))))
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y + labelH, W, nfMax(H - labelH, Neon_S(24.0)), hotKey)
  EndIf

  Protected changed.b = #False
  Protected norm.f = nfClamp((*Value\f - MinVal) / (MaxVal - MinVal), 0.0, 1.0)

  Protected asked.f
  If Enabled And nfAskedNum(hotKey, @asked)
    *Value\f = nfClamp(asked, MinVal, MaxVal) : norm = (*Value\f - MinVal) / (MaxVal - MinVal) : changed = #True
  EndIf
  If Enabled
    If over And Neon_MouseClicked
      nfDragSliderID = ID
    EndIf
    If Not Neon_MouseDown And nfDragSliderID = ID
      nfDragSliderID = 0
    EndIf
    If nfDragSliderID = ID And Neon_MouseDown
      Protected want.f = nfClamp((Neon_MX - (X + padX)) / spanW, 0.0, 1.0)
      Protected newVal.f = MinVal + want * (MaxVal - MinVal)
      If Abs(newVal - *Value\f) > 0.0001
        *Value\f = newVal : norm = want : changed = #True
      EndIf
    ElseIf over And Neon_Wheel <> 0
      norm = nfClamp(norm + Neon_Wheel * 0.05, 0.0, 1.0)
      *Value\f = MinVal + norm * (MaxVal - MinVal)
      Neon_Wheel = 0 : changed = #True
    ElseIf over And Neon_NavOn And (Neon_KeyCode = #PB_Shortcut_Left Or Neon_KeyCode = #PB_Shortcut_Right)
      Protected stepDir.f = 0.05 : If Neon_KeyCode = #PB_Shortcut_Left : stepDir = -0.05 : EndIf
      norm = nfClamp(norm + stepDir, 0.0, 1.0)
      *Value\f = MinVal + norm * (MaxVal - MinVal)
      Neon_KeyCode = 0 : changed = #True
    EndIf
  ElseIf nfDragSliderID = ID
    nfDragSliderID = 0
  EndIf
  nfSay(#NEONF_ROLE_SLIDER, Label, X, Y, W, H, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED))
  nfSayRange(*Value\f, MinVal, MaxVal, (MaxVal - MinVal) * 0.05)

  Protected dragging.b = Bool(nfDragSliderID = ID)
  Protected hover.f = Neon_Animate("nfslh:" + Str(ID), Bool(over Or dragging), 18.0, 0.0)
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  ; Label & numeric readout
  If Label <> ""
    Neon_Text(*f, X, Y, Label, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)
  EndIf
  If ShowValue
    Protected vTxt.s
    If MaxVal - MinVal >= 10.0 : vTxt = StrF(*Value\f, 0) : Else : vTxt = StrF(*Value\f, 2) : EndIf
    Neon_TextRight(*f, X + W, Y, vTxt, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  EndIf

  ; Inactive track + active fill
  Protected trackH.f = Neon_S(6.0)
  Protected activeW.f = spanW * norm
  NeonF_RoundRect(X + padX, trackY - trackH * 0.5, spanW, trackH, trackH * 0.5,
                  *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, alpha)
  If activeW > 0.5
    NeonF_RoundRect(X + padX, trackY - trackH * 0.5, activeW, trackH, trackH * 0.5,
                    *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  EndIf

  ; Circular thumb + halo + shadow
  Protected thumbCX.f = X + padX + activeW
  If Enabled And hover > 0.01
    Protected haloR.f = Neon_S(18.0) : If dragging : haloR = Neon_S(21.0) : EndIf
    NeonF_Circle(thumbCX, trackY, haloR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, hover * 0.18)
  EndIf
  If Enabled
    NeonF_Shadow(thumbCX - thumbR, trackY - thumbR, thumbR * 2.0, thumbR * 2.0, thumbR, 1.4)
  EndIf
  NeonF_Circle(thumbCX, trackY, thumbR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
  NeonF_Circle(thumbCX, trackY, thumbR * 0.42, *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB, alpha)

  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; CHIPS & SEGMENTED BUTTONS
; ----------------------------------------------------------------------------
Procedure.b NeonF_Chip(ID.i, X.f, Y.f, Label.s, Selected.b = #False, Closable.b = #False, *Closed.Integer = 0, Enabled.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0), tw.f = Neon_S(40.0)
  If *f : lh = *f\LineHeight : tw = Neon_TextWidth(*f, Label) : EndIf

  Protected h.f = Neon_S(32.0)
  Protected rad.f = Neon_S(*T\RadiusSmall)
  Protected padL.f = Neon_S(14.0), padR.f = Neon_S(14.0)
  If Selected : padL = Neon_S(28.0) : EndIf
  If Closable : padR = Neon_S(28.0) : EndIf
  Protected w.f = padL + tw + padR

  If *Closed : *Closed\i = #False : EndIf
  Protected closeX.f = X + w - Neon_S(22.0), closeS.f = Neon_S(18.0), closeY.f = Y + (h - closeS) * 0.5
  Protected overClose.b = Bool(Closable And Enabled And nfCanHit(closeX, closeY, closeS, closeS))
  Protected over.b = Bool(Enabled And nfCanHit(X, Y, w, h) And Not overClose)

  Protected hotKey.i = Neon_HotKey(27, ID, 0)
  If Enabled And Not NeonF_OverlayBlocksMouse()
    nfZone(X, Y, w, h, hotKey)
    If Closable : nfZone(closeX, closeY, closeS, closeS, Neon_HotKey(28, ID, 1)) : EndIf
  EndIf

  nfSay(#NEONF_ROLE_CHECK, Label, X, Y, w, h, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(Selected, #NEONF_IS_CHECKED))
  If Closable : nfSay(#NEONF_ROLE_BUTTON, NeonF_WordRemove + " " + Label, closeX, closeY, closeS, closeS, Neon_HotKey(28, ID, 1), nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED)) : EndIf
  Protected keyStr.s = "nfch:" + Str(ID)
  Protected hover.f = Neon_Animate(keyStr, Bool(over), 18.0, 0.0)
  Protected clicked.b = Bool(over And Neon_MouseClicked)
  If clicked
    NeonF_RippleTrigger(keyStr, Neon_MX, Neon_MY, w * 0.8)
  EndIf
  If overClose And Neon_MouseClicked And *Closed
    *Closed\i = #True
  EndIf

  Protected fgR.f = *T\OnSurfaceVarR, fgG.f = *T\OnSurfaceVarG, fgB.f = *T\OnSurfaceVarB, alpha.f = 1.0
  If Not Enabled : alpha = 0.38 : EndIf

  If Selected
    NeonF_RoundRect(X, Y, w, h, rad, *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, alpha)
    fgR = *T\OnSecondaryContR : fgG = *T\OnSecondaryContG : fgB = *T\OnSecondaryContB
  Else
    NeonF_RoundRect(X, Y, w, h, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)
    NeonF_RoundBorder(X, Y, w, h, rad, Neon_S(1.1), *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.85 * alpha)
  EndIf
  If Enabled And hover > 0.005
    NeonF_RoundRect(X, Y, w, h, rad, fgR, fgG, fgB, hover * 0.10)
  EndIf
  NeonF_RippleDraw(keyStr, X, Y, w, h, rad, fgR, fgG, fgB, 0.22)

  If Selected
    NeonF_Icon(#NEONF_ICON_CHECK, X + Neon_S(14.0), Y + h * 0.5, Neon_S(13.0), fgR, fgG, fgB, alpha)
  EndIf
  Neon_Text(*f, X + padL, Y + (h - lh) * 0.5, Label, fgR, fgG, fgB, alpha)
  If Closable
    If overClose
      NeonF_Circle(closeX + closeS * 0.5, closeY + closeS * 0.5, closeS * 0.5, fgR, fgG, fgB, 0.18)
    EndIf
    NeonF_Icon(#NEONF_ICON_CLOSE, closeX + closeS * 0.5, closeY + closeS * 0.5, Neon_S(10.0), fgR, fgG, fgB, alpha)
  EndIf
  ProcedureReturn clicked
EndProcedure

; Material 3 segmented button bar ("Opt1|Opt2|Opt3"), returns active index.
Procedure.i NeonF_Segmented(ID.i, X.f, Y.f, W.f, H.f, Options.s, Selected.i, Enabled.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Options, "|") + 1
  If count < 1 : ProcedureReturn Selected : EndIf
  If Selected < 0 : Selected = 0 : ElseIf Selected >= count : Selected = count - 1 : EndIf

  Protected rad.f = H * 0.5
  Protected segW.f = W / count
  Protected result.i = Selected
  Protected i.i, sx.f, lbl.s, over.b, hotKey.i
  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  ; Outer pill background
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)

  ; Sliding animated pill highlight
  Protected targetX.f = X + Selected * segW
  Protected indX.f = Neon_Animate("nfsegx:" + Str(ID), targetX, 20.0, targetX)
  Protected rTL.f = 0.0, rBL.f = 0.0, rTR.f = 0.0, rBR.f = 0.0
  Protected normPos.f = (indX - X) / nfMax(W - segW, 1.0)
  If count = 1
    rTL = rad : rBL = rad : rTR = rad : rBR = rad
  Else
    rTL = rad * nfClamp(1.0 - normPos * (count - 1), 0.0, 1.0)
    rBL = rTL
    rTR = rad * nfClamp(1.0 - (1.0 - normPos) * (count - 1), 0.0, 1.0)
    rBR = rTR
  EndIf
  NeonF_RoundRect4(indX + Neon_S(1.0), Y + Neon_S(1.0), segW - Neon_S(2.0), H - Neon_S(2.0),
                   rTL, rTR, rBR, rBL, *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, alpha)

  ; Segments, hover layers, dividers, labels
  For i = 0 To count - 1
    sx = X + i * segW
    lbl = StringField(Options, i + 1, "|")
    hotKey = Neon_HotKey(29, ID, i)
    over = Bool(Enabled And nfCanHit(sx, Y, segW, H))
    If Enabled And Not NeonF_OverlayBlocksMouse()
      nfZone(sx, Y, segW, H, hotKey)
    EndIf
    If over And Neon_MouseClicked : result = i : EndIf
    nfSay(#NEONF_ROLE_TAB, lbl, sx, Y, segW, H, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(Bool(i = Selected), #NEONF_IS_SELECTED)) : nfSayPlace(i + 1, count)

    Protected hv.f = Neon_Animate("nfsegh:" + Str(hotKey), Bool(over), 18.0, 0.0)
    If Enabled And hv > 0.005 And i <> Selected
      NeonF_RoundRect4(sx, Y, segW, H, Bool(i = 0) * rad, Bool(i = count - 1) * rad,
                       Bool(i = count - 1) * rad, Bool(i = 0) * rad,
                       *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.08)
    EndIf

    If i > 0
      NeonF_RoundRect(sx, Y + Neon_S(1.0), Neon_S(1.0), H - Neon_S(2.0), 0.0,
                      *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.55 * alpha)
    EndIf

    Protected fr.f = *T\OnSurfaceR, fg.f = *T\OnSurfaceG, fb.f = *T\OnSurfaceB
    Protected textX.f = sx, textW.f = segW
    If i = Selected
      fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB
      Protected fitCheck.s = Neon_FitText(*f, lbl, segW - Neon_S(28.0))
      Protected tw.f = 0.0 : If *f : tw = Neon_TextWidth(*f, fitCheck) : EndIf
      Protected totalW.f = tw + Neon_S(16.0)
      Protected startX.f = sx + (segW - totalW) * 0.5
      NeonF_Icon(#NEONF_ICON_CHECK, startX + Neon_S(5.0), Y + H * 0.5, Neon_S(11.0), fr, fg, fb, alpha)
      Neon_Text(*f, startX + Neon_S(15.0), Y + (H - lh) * 0.5, fitCheck, fr, fg, fb, alpha)
    Else
      Protected fit.s = Neon_FitText(*f, lbl, segW - Neon_S(12.0))
      Neon_TextCentre(*f, textX, textW, Y + (H - lh) * 0.5, fit, fr, fg, fb, alpha)
    EndIf
  Next

  ; Outer crisp pill outline
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.2), *T\OutlineR, *T\OutlineG, *T\OutlineB, alpha)
  ProcedureReturn result
EndProcedure

; ----------------------------------------------------------------------------
; PROGRESS INDICATORS (Linear & Circular, Determinate & Indeterminate)
; ----------------------------------------------------------------------------
Procedure NeonF_LinearProgress(X.f, Y.f, W.f, H.f, Value.f = -1.0)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If H <= 0.0 : H = Neon_S(6.0) : EndIf
  Protected rad.f = H * 0.5
  nfSay(#NEONF_ROLE_PROGRESS, "", X, Y, W, H, 0, #NEONF_IS_READONLY)
  If Value >= 0.0 : nfSayRange(Round(nfClamp(Value, 0.0, 1.0) * 100.0, #PB_Round_Nearest), 0.0, 100.0, 1.0) : EndIf
  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 1.0)
  If Value >= 0.0
    Protected v.f = nfClamp(Value, 0.0, 1.0)
    If v > 0.001
      NeonF_RoundRect(X, Y, nfMax(W * v, H), H, rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
    EndIf
  Else
    nfTickClock()
    Neon_AnimationActive = #True
    Protected cyc.f = nfClockCycle(0.72)
    Protected head.f = nfClamp(cyc * 1.45, 0.0, 1.0)
    Protected tail.f = nfClamp((cyc - 0.30) * 1.45, 0.0, 1.0)
    head = head * head * (3.0 - 2.0 * head)
    tail = tail * tail * (3.0 - 2.0 * tail)
    Protected barX.f = X + tail * W
    Protected barW.f = (head - tail) * W
    If barW > 1.0
      NeonF_RoundRect(barX, Y, barW, H, rad, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
    EndIf
  EndIf
EndProcedure

Procedure NeonF_CircularProgress(CX.f, CY.f, Radius.f, Value.f = -1.0, Thickness.f = 0.0)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If Thickness <= 0.0 : Thickness = nfMax(Radius * 0.22, Neon_S(3.0)) : EndIf
  nfSay(#NEONF_ROLE_PROGRESS, "", CX - Radius, CY - Radius, Radius * 2.0, Radius * 2.0, 0, #NEONF_IS_READONLY)
  If Value >= 0.0 : nfSayRange(Round(nfClamp(Value, 0.0, 1.0) * 100.0, #PB_Round_Nearest), 0.0, 100.0, 1.0) : EndIf
  NeonF_Ring(CX, CY, Radius, Thickness, *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 0.75)
  If Value >= 0.0
    Protected v.f = nfClamp(Value, 0.0, 1.0)
    If v > 0.002
      NeonF_Arc(CX, CY, Radius, Thickness, -#PI * 0.5, v * 2.0 * #PI, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
    EndIf
  Else
    nfTickClock()
    Neon_AnimationActive = #True
    Protected spin.f = nfClockAngle(3.8)
    Protected breath.f = 0.5 + 0.5 * Sin(nfClockAngle(2.6))
    Protected sweep.f = 0.65 + breath * 3.6
    NeonF_Arc(CX, CY, Radius, Thickness, spin, sweep, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  EndIf
EndProcedure

; ----------------------------------------------------------------------------
; MATERIAL 3 TEXT FIELD (Outlined & Filled, full editing parity)
; ----------------------------------------------------------------------------
Procedure.b NeonF_TextField(ID.i, X.f, Y.f, W.f, H.f, *Text.String, Label.s = "", Placeholder.s = "", Style.i = #NEONF_FIELD_OUTLINED, *CaretPos.Integer = 0, Enabled.b = #True, ObscureText.b = #False)
  If Not *Text : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf

  Protected key.s = Str(ID), mask.s = ""
  Protected *S.nfEditState = nfEditFor(ID, *Text, *CaretPos)
  Protected blocked.b = nfEditBlocked(ID)
  Protected over.b = Bool(Enabled And Not blocked And nfHit(X, Y, W, H))
  Protected zone.i = Neon_HotKey(9, ID, 0)       ; tag 9: Neon_ChromeBeginNav turns ACTIVATE into Return on it
  If Enabled And Not blocked : nfZone(X, Y, W, H, zone) : EndIf

  If ObscureText
    mask = Chr($2022)
    If *f : If GLFontGlyphState(*f, $2022) <> #GLF_RESIDENT : mask = "*" : EndIf : EndIf
  EndIf

  Protected padX.f = Neon_S(14.0)
  Protected room.f = nfMax(W - padX * 2.0 - Neon_S(2.0), 1.0)
  nbKeepBegin(X, W)
  Protected submitted.b = nfEditLine(ID, *S, *Text, *CaretPos, *f, X + padX, room, mask, over, over, zone, Enabled)
  nbKeepEnd()
  Protected focused.b = nfEdFocused
  nfSayInput(Label, Placeholder, X, Y, W, H, zone, *Text\s, Enabled, blocked, ObscureText)
  If Not blocked And Not ObscureText : nfSayCaret(ID, *S\Caret, *S\Anchor) : EndIf

  ; Draw field surface & focus ring
  Protected focAnim.f = Neon_Animate("nftff:" + key, Bool(focused), 18.0, Bool(focused))
  Protected hovAnim.f = Neon_Animate("nftfh:" + key, Bool(over), 18.0, 0.0)
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf
  Protected rad.f = Neon_S(*T\RadiusMedium)

  If Style = #NEONF_FIELD_FILLED
    NeonF_RoundRect4(X, Y, W, H, rad, rad, Neon_S(2.0), Neon_S(2.0),
                     *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, alpha)
    If Enabled And hovAnim > 0.01 And Not focused
      NeonF_RoundRect4(X, Y, W, H, rad, rad, Neon_S(2.0), Neon_S(2.0),
                       *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hovAnim * 0.06)
    EndIf
    Protected barH.f = Neon_S(nfLerp(1.2, 2.4, focAnim))
    Protected barR.f = nfLerp(*T\OnSurfaceVarR, *T\PrimaryR, focAnim)
    Protected barG.f = nfLerp(*T\OnSurfaceVarG, *T\PrimaryG, focAnim)
    Protected barB.f = nfLerp(*T\OnSurfaceVarB, *T\PrimaryB, focAnim)
    NeonF_RoundRect(X, Y + H - barH, W, barH, barH * 0.5, barR, barG, barB, alpha)
  Else
    NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)
    If focAnim > 0.01
      NeonF_RoundBorder(X - Neon_S(1.5), Y - Neon_S(1.5), W + Neon_S(3.0), H + Neon_S(3.0),
                        rad + Neon_S(1.5), Neon_S(3.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, focAnim * 0.22)
    EndIf
    Protected brW.f = Neon_S(nfLerp(1.2, 2.0, focAnim))
    Protected brR.f = nfLerp(*T\OutlineR, *T\PrimaryR, focAnim)
    Protected brG.f = nfLerp(*T\OutlineG, *T\PrimaryG, focAnim)
    Protected brB.f = nfLerp(*T\OutlineB, *T\PrimaryB, focAnim)
    If hovAnim > 0.01 And focAnim < 0.5
      brR = nfLerp(brR, *T\OnSurfaceR, hovAnim * 0.35)
      brG = nfLerp(brG, *T\OnSurfaceG, hovAnim * 0.35)
      brB = nfLerp(brB, *T\OnSurfaceB, hovAnim * 0.35)
    EndIf
    NeonF_RoundBorder(X, Y, W, H, rad, brW, brR, brG, brB, alpha)
  EndIf

  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(12.0) : If *fs : slh = *fs\LineHeight : EndIf
  Protected ty.f = Y + (H - lh) * 0.5

  If Label <> ""
    Protected lr.f = nfLerp(*T\OnSurfaceVarR, *T\PrimaryR, focAnim)
    Protected lg.f = nfLerp(*T\OnSurfaceVarG, *T\PrimaryG, focAnim)
    Protected lb.f = nfLerp(*T\OnSurfaceVarB, *T\PrimaryB, focAnim)
    If Style = #NEONF_FIELD_FILLED And H >= Neon_S(46.0)
      Neon_Text(*fs, X + padX, Y + Neon_S(5.0), Label, lr, lg, lb, alpha)
      ty = Y + Neon_S(7.0) + slh
    Else
      Protected lw.f = 0.0 : If *fs : lw = Neon_TextWidth(*fs, Label) : EndIf
      NeonF_RoundRect(X + padX - Neon_S(4.0), Y - slh * 0.55, lw + Neon_S(8.0), slh + Neon_S(2.0), Neon_S(3.0),
                      *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
      Neon_Text(*fs, X + padX, Y - slh * 0.5, Label, lr, lg, lb, alpha)
    EndIf
  EndIf

  nfScissorPush(X + Neon_S(3.0), Y + Neon_S(2.0), W - Neon_S(6.0), H - Neon_S(4.0))
  nbKeepBegin(X, W) : nfEditLineDraw(*S, *f, X + padX, ty, lh, alpha, Placeholder, 0.65 * alpha) : nbKeepEnd()
  nfScissorPop()
  ProcedureReturn submitted
EndProcedure

; ----------------------------------------------------------------------------
; TAB BAR (Sliding pill or Material 3 rounded underline)
; ----------------------------------------------------------------------------
Procedure.i NeonF_TabBar(ID.i, X.f, Y.f, W.f, H.f, Labels.s, Active.i, Style.i = #NEONF_TABS_PILL)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Labels, "|") + 1
  If count < 1 : ProcedureReturn Active : EndIf
  If Active < 0 : Active = 0 : ElseIf Active >= count : Active = count - 1 : EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected tabW.f = W / count
  Protected result.i = Active
  Protected i.i, tx.f, lbl.s, over.b, hotKey.i

  If Style = #NEONF_TABS_PILL
    Protected pad.f = Neon_S(4.0)
    NeonF_RoundRect(X, Y, W, H, H * 0.5, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
    Protected targetX.f = X + pad + Active * ((W - pad * 2.0) / count)
    Protected pillW.f = (W - pad * 2.0) / count
    Protected pillH.f = H - pad * 2.0
    Protected animX.f = Neon_Animate("nftabx:" + Str(ID), targetX, 22.0, targetX)
    NeonF_Shadow(animX, Y + pad, pillW, pillH, pillH * 0.5, 1.0)
    NeonF_RoundRect(animX, Y + pad, pillW, pillH, pillH * 0.5,
                    *T\PrimaryContR, *T\PrimaryContG, *T\PrimaryContB, 1.0)
  Else
    NeonF_RoundRect(X, Y + H - Neon_S(1.0), W, Neon_S(1.0), 0.0,
                    *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.8)
    Protected indTarget.f = X + Active * tabW + tabW * 0.18
    Protected indW.f = tabW * 0.64
    Protected indAnim.f = Neon_Animate("nftabx:" + Str(ID), indTarget, 22.0, indTarget)
    NeonF_RoundRect4(indAnim, Y + H - Neon_S(3.2), indW, Neon_S(3.2),
                     Neon_S(2.0), Neon_S(2.0), 0.0, 0.0, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  EndIf

  For i = 0 To count - 1
    tx = X + i * tabW
    lbl = StringField(Labels, i + 1, "|")
    hotKey = Neon_HotKey(30, ID, i)
    over = nfCanHit(tx, Y, tabW, H)
    If Not NeonF_OverlayBlocksMouse() : nfZone(tx, Y, tabW, H, hotKey) : EndIf
    If over And Neon_MouseClicked : result = i : EndIf
    nfSay(#NEONF_ROLE_TAB, lbl, tx, Y, tabW, H, hotKey, nfSayIf(Bool(i = Active), #NEONF_IS_SELECTED)) : nfSayPlace(i + 1, count)

    Protected hv.f = Neon_Animate("nftabh:" + Str(hotKey), Bool(over), 18.0, 0.0)
    If hv > 0.005 And i <> Active
      Protected hr.f = Neon_S(*T\RadiusSmall) : If Style = #NEONF_TABS_PILL : hr = H * 0.5 : EndIf
      NeonF_RoundRect(tx + Neon_S(2.0), Y + Neon_S(2.0), tabW - Neon_S(4.0), H - Neon_S(4.0), hr,
                      *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.07)
    EndIf

    Protected fr.f = *T\OnSurfaceVarR, fg.f = *T\OnSurfaceVarG, fb.f = *T\OnSurfaceVarB
    If i = Active
      If Style = #NEONF_TABS_PILL
        fr = *T\OnPrimaryContR : fg = *T\OnPrimaryContG : fb = *T\OnPrimaryContB
      Else
        fr = *T\PrimaryR : fg = *T\PrimaryG : fb = *T\PrimaryB
      EndIf
    EndIf
    Protected fit.s = Neon_FitText(*f, lbl, tabW - Neon_S(14.0))
    Neon_TextCentre(*f, tx, tabW, Y + (H - lh) * 0.5, fit, fr, fg, fb)
  Next
  ProcedureReturn result
EndProcedure

; ----------------------------------------------------------------------------
; SCROLLBARS (Sleek pill thumbs)
; ----------------------------------------------------------------------------
Procedure.b NeonF_ScrollBarV(ID.i, X.f, Y.f, W.f, H.f, Total.i, Visible.i, *Top.Integer)
  If Not *Top : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected changed.b = #False

  NeonF_RoundRect(X + W * 0.25, Y, W * 0.5, H, W * 0.25,
                  *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 0.35)
  If Total <= Visible Or Total <= 0
    *Top\i = 0
    If nfDragScrollID = ID : nfDragScrollID = 0 : EndIf
    ProcedureReturn #False
  EndIf

  Protected maxTop.i = Total - Visible
  If *Top\i > maxTop : *Top\i = maxTop : changed = #True : EndIf
  If *Top\i < 0 : *Top\i = 0 : changed = #True : EndIf

  Protected thumbH.f = nfMax(H * (Visible / Total), Neon_S(22.0))
  Protected travel.f = H - thumbH
  Protected thumbY.f = Y + travel * (*Top\i / maxTop)

  Protected over.b = nfCanHit(X, Y, W, H)
  Protected onThumb.b = nfCanHit(X, thumbY, W, thumbH)
  If Not NeonF_OverlayBlocksMouse()
    nfZone(X, thumbY, W, thumbH, Neon_HotKey(31, ID, 0))
  EndIf

  If Neon_MouseClicked And over
    If onThumb
      nfDragScrollID = ID : nfDragScrollGrab = Neon_MY - thumbY
    Else
      If Neon_MY < thumbY : *Top\i - Visible : Else : *Top\i + Visible : EndIf
      changed = #True
    EndIf
  EndIf
  If Neon_NavPage <> 0 And over
    Protected pFrom.i = *Top\i
    *Top\i + Neon_NavPage * Visible : Neon_NavPage = 0
    If *Top\i > maxTop : *Top\i = maxTop : EndIf
    If *Top\i < 0 : *Top\i = 0 : EndIf
    If *Top\i <> pFrom : changed = #True : EndIf
  EndIf
  If Not Neon_MouseDown And nfDragScrollID = ID : nfDragScrollID = 0 : EndIf
  If nfDragScrollID = ID And Neon_MouseDown And travel > 0.0
    Protected want.f = (Neon_MY - nfDragScrollGrab - Y) / travel
    Protected newTop.i = Round(want * maxTop, #PB_Round_Nearest)
    If newTop <> *Top\i : *Top\i = newTop : changed = #True : EndIf
  EndIf

  If *Top\i > maxTop : *Top\i = maxTop : EndIf
  If *Top\i < 0 : *Top\i = 0 : EndIf
  thumbY = Y + travel * (*Top\i / maxTop)

  Protected active.f = Neon_Animate("nfsbv:" + Str(ID), Bool(onThumb Or nfDragScrollID = ID), 18.0, 0.0)
  Protected tw.f = nfLerp(W * 0.50, W * 0.82, active)
  Protected tr.f = nfLerp(*T\OutlineR, *T\PrimaryR, active)
  Protected tg.f = nfLerp(*T\OutlineG, *T\PrimaryG, active)
  Protected tb.f = nfLerp(*T\OutlineB, *T\PrimaryB, active)
  NeonF_RoundRect(X + (W - tw) * 0.5, thumbY, tw, thumbH, tw * 0.5, tr, tg, tb, nfLerp(0.65, 0.95, active))
  ProcedureReturn changed
EndProcedure

Procedure.b NeonF_ScrollBarH(ID.i, X.f, Y.f, W.f, H.f, Total.i, Visible.i, *Left.Integer)
  If Not *Left : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected changed.b = #False

  NeonF_RoundRect(X, Y + H * 0.25, W, H * 0.5, H * 0.25,
                  *T\SurfaceHighestR, *T\SurfaceHighestG, *T\SurfaceHighestB, 0.35)
  If Total <= Visible Or Total <= 0
    *Left\i = 0
    If nfDragScrollID = ID : nfDragScrollID = 0 : EndIf
    ProcedureReturn #False
  EndIf

  Protected maxLeft.i = Total - Visible
  If *Left\i > maxLeft : *Left\i = maxLeft : changed = #True : EndIf
  If *Left\i < 0 : *Left\i = 0 : changed = #True : EndIf

  Protected thumbW.f = nfMax(W * (Visible / Total), Neon_S(22.0))
  Protected travel.f = W - thumbW
  Protected thumbX.f = X + travel * (*Left\i / maxLeft)

  Protected over.b = nfCanHit(X, Y, W, H)
  Protected onThumb.b = nfCanHit(thumbX, Y, thumbW, H)
  If Not NeonF_OverlayBlocksMouse()
    nfZone(thumbX, Y, thumbW, H, Neon_HotKey(32, ID, 0))
  EndIf

  If Neon_MouseClicked And over
    If onThumb
      nfDragScrollID = ID : nfDragScrollGrab = Neon_MX - thumbX
    Else
      If Neon_MX < thumbX : *Left\i - Visible : Else : *Left\i + Visible : EndIf
      changed = #True
    EndIf
  EndIf
  If Not Neon_MouseDown And nfDragScrollID = ID : nfDragScrollID = 0 : EndIf
  If nfDragScrollID = ID And Neon_MouseDown And travel > 0.0
    Protected want.f = (Neon_MX - nfDragScrollGrab - X) / travel
    Protected newLeft.i = Round(want * maxLeft, #PB_Round_Nearest)
    If newLeft <> *Left\i : *Left\i = newLeft : changed = #True : EndIf
  EndIf

  If *Left\i > maxLeft : *Left\i = maxLeft : EndIf
  If *Left\i < 0 : *Left\i = 0 : EndIf
  thumbX = X + travel * (*Left\i / maxLeft)

  Protected active.f = Neon_Animate("nfsbh:" + Str(ID), Bool(onThumb Or nfDragScrollID = ID), 18.0, 0.0)
  Protected th.f = nfLerp(H * 0.50, H * 0.82, active)
  Protected tr.f = nfLerp(*T\OutlineR, *T\PrimaryR, active)
  Protected tg.f = nfLerp(*T\OutlineG, *T\PrimaryG, active)
  Protected tb.f = nfLerp(*T\OutlineB, *T\PrimaryB, active)
  NeonF_RoundRect(thumbX, Y + (H - th) * 0.5, thumbW, th, th * 0.5, tr, tg, tb, nfLerp(0.65, 0.95, active))
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; ROUNDED LIST PANE
; ----------------------------------------------------------------------------
Procedure NeonF_ListBegin(ID.i, X.f, Y.f, W.f, H.f, RowH.f, *Top.Integer, CardStyle.i = #NEONF_CARD_FILLED)
  nfEnsureTheme()
  nfListID = ID
  nfListX = X : nfListY = Y : nfListW = W : nfListH = H
  nfListRowH = nfMax(RowH, Neon_S(24.0))
  nfListRow = 0
  *nfListTopPtr = *Top
  nfListInside = #True

  Protected pad.f = Neon_S(6.0)
  Protected innerH.f = nfMax(H - pad * 2.0, 1.0)
  Protected visible.i = nfMax(Int(innerH / nfListRowH), 1)
  Protected total.i = nfListCount(Str(ID))
  Protected maxTop.i = total - visible
  If maxTop < 0 : maxTop = 0 : EndIf

  Protected key.s = "list" + Str(ID)
  If Neon_Wheel <> 0 And nfScrollMine(key) And nfCanHit(X, Y, W, H)
    *Top\i - Neon_Wheel * 3
    Neon_Wheel = 0
  EndIf
  *Top\i + nfGlideRows(key, nfListRowH)
  nfListLazy = -1 : nfListGiven = -1 : nfListWant = *Top\i
  If Neon_NavPage <> 0 And nfCanHit(X, Y, W, H)
    *Top\i + Neon_NavPage * visible
    Neon_NavPage = 0
  EndIf
  If *Top\i > maxTop : *Top\i = maxTop : EndIf
  If *Top\i < 0 : *Top\i = 0 : EndIf
  nfListTop = nfSmoothTop(key, *Top\i)

  NeonF_Card(X, Y, W, H, "", CardStyle, 1.5, Neon_S(NeonF_Theme\RadiusMedium))
  nfSayBegin(#NEONF_ROLE_LIST, "", X, Y, W, H)
  nfScissorPush(X + pad, Y + pad, W - Neon_S(14.0) - pad, innerH)
EndProcedure

Procedure.b NeonF_ListItem(Label.s, Subtitle.s = "", Selected.b = #False, Badge.s = "")
  If Not nfListInside : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected idx.i = nfListRow
  nfListRow + 1

  Protected pad.f = Neon_S(6.0)
  Protected innerY.f = nfListY + pad
  Protected innerH.f = nfListH - pad * 2.0
  Protected rowY.f = innerY + (idx - nfListTop) * nfListRowH
  Protected visRows.i = nfMax(Int(innerH / nfListRowH), 1), firstRow.i = *nfListTopPtr\i
  If nfAccOn And idx >= firstRow - 1 And idx <= firstRow + visRows
    nfSay(#NEONF_ROLE_LISTITEM, nfSayJoin(Label, Subtitle, Badge), nfListX + pad, rowY, nfListW - pad * 2.0 - Neon_S(12.0), nfListRowH, Neon_HotKey(33, nfListID, idx),
          nfSayIf(Selected, #NEONF_IS_SELECTED))
    If nfListLazy >= 0 : nfSayPlace(idx + 1, nfListLazy) : Else : nfSayPlace(idx + 1, nfListCount(Str(nfListID))) : EndIf
  EndIf
  If nfListLazy < 0 And (idx = firstRow - 1 Or idx = firstRow + visRows)
    nfHideRow(nfListX + pad, rowY, nfListW - pad * 2.0 - Neon_S(12.0), nfListRowH, Neon_HotKey(33, nfListID, idx),
              "list" + Str(nfListID), *nfListTopPtr, firstRow + Bool(idx > firstRow) * 2 - 1)
  EndIf
  If rowY + nfListRowH <= innerY Or rowY >= innerY + innerH
    ProcedureReturn #False
  EndIf

  Protected rowX.f = nfListX + pad
  Protected rowW.f = nfListW - pad * 2.0 - Neon_S(12.0)
  Protected over.b = Bool(nfCanHit(rowX, rowY, rowW, nfListRowH) And
                          Neon_MY >= innerY And Neon_MY < innerY + innerH)
  Protected rowKey.i = Neon_HotKey(33, nfListID, idx)
  Protected hover.f = Neon_Animate("nfli:" + Str(rowKey), Bool(over), 20.0, 0.0)
  If idx >= firstRow And idx < firstRow + visRows And Not NeonF_OverlayBlocksMouse()
    nfZone(rowX, rowY, rowW, nfListRowH, rowKey)
  EndIf

  Protected rad.f = Neon_S(*T\RadiusSmall)
  If Selected
    NeonF_RoundRect(rowX, rowY + Neon_S(1.0), rowW, nfListRowH - Neon_S(2.0), rad,
                    *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)
  ElseIf hover > 0.005
    NeonF_RoundRect(rowX, rowY + Neon_S(1.0), rowW, nfListRowH - Neon_S(2.0), rad,
                    *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hover * 0.08)
  EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(12.0) : If *fs : slh = *fs\LineHeight : EndIf

  Protected tr.f = *T\OnSurfaceR, tg.f = *T\OnSurfaceG, tb.f = *T\OnSurfaceB
  If Selected : tr = *T\OnSecondaryContR : tg = *T\OnSecondaryContG : tb = *T\OnSecondaryContB : EndIf

  Protected badgeReserve.f = 0.0
  If Badge <> ""
    Protected bw.f = Neon_S(20.0)
    If *fs : bw = nfMax(Neon_TextWidth(*fs, Badge) + Neon_S(14.0), Neon_S(20.0)) : EndIf
    badgeReserve = bw + Neon_S(10.0)
    Protected bh.f = nfMax(slh + Neon_S(6.0), Neon_S(20.0))
    NeonF_Badge(rowX + rowW - bw - Neon_S(8.0), rowY + (nfListRowH - bh) * 0.5, Badge, #NEONF_BADGE_TONAL)
  EndIf

  Protected lx.f = rowX + Neon_S(10.0)
  Protected availW.f = nfMax(rowW - Neon_S(20.0) - badgeReserve, Neon_S(16.0))
  If Subtitle <> "" And nfListRowH >= lh + slh + Neon_S(6.0)
    Protected topY.f = rowY + (nfListRowH - (lh + slh + Neon_S(2.0))) * 0.5
    Neon_Text(*f, lx, topY, Neon_FitText(*f, Label, availW), tr, tg, tb)
    Neon_Text(*fs, lx, topY + lh + Neon_S(2.0), Neon_FitText(*fs, Subtitle, availW),
              *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Else
    Neon_Text(*f, lx, rowY + (nfListRowH - lh) * 0.5, Neon_FitText(*f, Label, availW), tr, tg, tb)
  EndIf

  ProcedureReturn Bool(over And Neon_MouseClicked)
EndProcedure

Procedure NeonF_ListEnd()
  If Not nfListInside : ProcedureReturn : EndIf
  nfScissorPop()
  nfSayEnd()
  If nfListLazy >= 0 : nfListRow = nfListLazy : nfListLazy = -1 : EndIf
  nfListCount(Str(nfListID)) = nfListRow
  Protected pad.f = Neon_S(6.0)
  Protected visible.i = nfMax(Int((nfListH - pad * 2.0) / nfListRowH), 1)
  NeonF_ScrollBarV(nfListID + 800000, nfListX + nfListW - Neon_S(12.0), nfListY + pad,
                   Neon_S(10.0), nfListH - pad * 2.0, nfListRow, visible, *nfListTopPtr)
  nfScrollSeen("list" + Str(nfListID), nfListX, nfListY, nfListW, nfListH, Bool(nfListRow > visible))
  nfListInside = #False
EndProcedure

; A list too long to walk through: say how many rows there are, then ask which ones to draw.
;   NeonF_ListBegin(...) : NeonF_ListRows(Count)
;   While NeonF_ListNext(@Row) : NeonF_ListItem(Name(Row)) : Wend
;   NeonF_ListEnd()
Procedure NeonF_ListRows(Count.i)
  If Not nfListInside Or Not *nfListTopPtr : ProcedureReturn : EndIf
  Protected vis.i = nfMax(Int((nfListH - Neon_S(12.0)) / nfListRowH), 1), maxTop.i = Count - vis
  If Count < 0 : Count = 0 : EndIf
  If maxTop < 0 : maxTop = 0 : EndIf
  nfListLazy = Count : nfListGiven = -1
  *nfListTopPtr\i = nfListWant                       ; ListBegin knew only the last frame's length
  If *nfListTopPtr\i > maxTop : *nfListTopPtr\i = maxTop : EndIf
  If *nfListTopPtr\i < 0 : *nfListTopPtr\i = 0 : EndIf
  If nfListCount(Str(nfListID)) = 0 : Neon_Animation("nftop:list" + Str(nfListID)) = *nfListTopPtr\i : EndIf      ; new: it starts there
  nfListTop = nfSmoothTop("list" + Str(nfListID), *nfListTopPtr\i)
EndProcedure

Procedure.b NeonF_ListNext(*Row.Integer)
  If Not nfListInside Or nfListLazy < 0 Or Not *Row : ProcedureReturn #False : EndIf
  Protected pad.f = Neon_S(6.0), innerY.f = nfListY + pad, innerH.f = nfListH - pad * 2.0
  Protected rowX.f = nfListX + pad, rowW.f = nfListW - pad * 2.0 - Neon_S(12.0), key.s = "list" + Str(nfListID)
  Protected first.i = *nfListTopPtr\i, vis.i = nfMax(Int(innerH / nfListRowH), 1)
  If nfListGiven < 0
    nfListRow = Int(nfListTop) : If nfListRow < 0 : nfListRow = 0 : EndIf
    If first > 0
      nfHideRow(rowX, innerY - nfListRowH, rowW, nfListRowH, Neon_HotKey(33, nfListID, first - 1), key, *nfListTopPtr, first - 1)
    EndIf
  ElseIf nfListRow = nfListGiven
    nfListRow + 1                                    ; the program drew the row itself
  EndIf
  NeonF_RowY = innerY + (nfListRow - nfListTop) * nfListRowH
  If nfListRow >= nfListLazy Or NeonF_RowY >= innerY + innerH
    If first + vis < nfListLazy
      nfHideRow(rowX, innerY + vis * nfListRowH, rowW, nfListRowH, Neon_HotKey(33, nfListID, first + vis), key, *nfListTopPtr, first + 1)
    EndIf
    ProcedureReturn #False
  EndIf
  nfListGiven = nfListRow : *Row\i = nfListRow
  NeonF_RowX = rowX : NeonF_RowW = rowW : NeonF_RowH = nfListRowH
  ProcedureReturn #True
EndProcedure

; ----------------------------------------------------------------------------
; DROPDOWN MENU (Elevated rounded popup rendered in NeonF_OverlayEnd)
; ----------------------------------------------------------------------------
Procedure.b NeonF_Dropdown(ID.i, X.f, Y.f, W.f, H.f, Options.s, *Selected.Integer, Label.s = "", Enabled.b = #True)
  If Not *Selected : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Options, "|") + 1
  If count < 1 : ProcedureReturn #False : EndIf
  If *Selected\i < 0 : *Selected\i = 0 : ElseIf *Selected\i >= count : *Selected\i = count - 1 : EndIf

  Protected isOpen.b = Bool(nfDrop\Open And nfDrop\ID = ID)
  Protected over.b = Bool(Enabled And (nfHit(X, Y, W, H) And (Not NeonF_OverlayBlocksMouse() Or isOpen)))
  Protected hotKey.i = Neon_HotKey(34, ID, 0)
  If Enabled And (Not NeonF_OverlayBlocksMouse() Or isOpen)
    nfZone(X, Y, W, H, hotKey)
  EndIf

  If over And Neon_MouseClicked
    If isOpen
      nfDrop\Open = #False
    Else
      nfDrop\Open = #True : nfDrop\ID = ID : nfDrop\Scroll = 0
      nfDrop\Hi = -1 : If Neon_NavOn : nfDrop\Hi = *Selected\i : EndIf      ; opened by a key or a pad: start at the choice
      nfDrop\PtrX = Neon_MX : nfDrop\PtrY = Neon_MY : nfDrop\Shown = #False
    EndIf
    isOpen = Bool(nfDrop\Open And nfDrop\ID = ID)
  EndIf

  nfSay(#NEONF_ROLE_COMBO, Label, X, Y, W, H, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | #NEONF_IS_READONLY | #NEONF_IS_EXPANDABLE | nfSayIf(isOpen, #NEONF_IS_EXPANDED),
        StringField(Options, *Selected\i + 1, "|"), isOpen)

  ; Keep geometry fresh while open so NeonF_OverlayEnd draws the popup in the right place
  If isOpen
    nfDrop\Seen = #True
    nfDrop\X = X : nfDrop\Y = Y : nfDrop\W = W : nfDrop\H = H
    nfDrop\Options = Options : nfDrop\Selected = *Selected
  EndIf

  Protected changed.b = #False
  If nfDrop\Changed And nfDrop\ChangedID = ID
    changed = #True : nfDrop\Changed = #False : nfDrop\ChangedID = 0
  EndIf

  Protected hov.f = Neon_Animate("nfddh:" + Str(ID), Bool(over Or isOpen), 18.0, 0.0)
  Protected openA.f = Neon_Animate("nfddo:" + Str(ID), Bool(isOpen), 20.0, Bool(isOpen))
  Protected rad.f = Neon_S(*T\RadiusMedium)
  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf

  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, alpha)
  Protected brR.f = nfLerp(*T\OutlineR, *T\PrimaryR, openA)
  Protected brG.f = nfLerp(*T\OutlineG, *T\PrimaryG, openA)
  Protected brB.f = nfLerp(*T\OutlineB, *T\PrimaryB, openA)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(nfLerp(1.2, 2.0, openA)), brR, brG, brB, alpha)
  If Enabled And hov > 0.01 And Not isOpen
    NeonF_RoundRect(X, Y, W, H, rad, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hov * 0.06)
  EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(12.0) : If *fs : slh = *fs\LineHeight : EndIf

  If Label <> ""
    Protected lw.f = 0.0 : If *fs : lw = Neon_TextWidth(*fs, Label) : EndIf
    NeonF_RoundRect(X + Neon_S(10.0), Y - slh * 0.55, lw + Neon_S(8.0), slh + Neon_S(2.0), Neon_S(3.0),
                    *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    Neon_Text(*fs, X + Neon_S(14.0), Y - slh * 0.5, Label,
              nfLerp(*T\OnSurfaceVarR, *T\PrimaryR, openA),
              nfLerp(*T\OnSurfaceVarG, *T\PrimaryG, openA),
              nfLerp(*T\OnSurfaceVarB, *T\PrimaryB, openA), alpha)
  EndIf

  Protected curText.s = StringField(Options, *Selected\i + 1, "|")
  Protected fit.s = Neon_FitText(*f, curText, W - Neon_S(40.0))
  Neon_Text(*f, X + Neon_S(14.0), Y + (H - lh) * 0.5, fit, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)

  Protected icon.i = #NEONF_ICON_CHEVRON_DOWN : If isOpen : icon = #NEONF_ICON_CHEVRON_UP : EndIf
  NeonF_Icon(icon, X + W - Neon_S(18.0), Y + H * 0.5, Neon_S(12.0),
             *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
  ProcedureReturn changed
EndProcedure

; ----------------------------------------------------------------------------
; MODAL DIALOG (Scrim + ExtraLarge-radius elevated card)
; ----------------------------------------------------------------------------
Procedure.b NeonF_DialogBegin(ID.i, Title.s, W.f = -1.0, H.f = -1.0, Subtitle.s = "")
  nfEnsureTheme()
  If W < 0.0 : W = Neon_S(420.0) : EndIf
  If H < 0.0 : H = Neon_S(240.0) : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected openAnim.f = Neon_Animate("nfdlg:" + Str(ID), 1.0, 18.0, 0.0)
  Protected scale.f = nfLerp(0.94, 1.0, openAnim)
  Protected dw.f = W * scale, dh.f = H * scale
  Protected dx.f = (Util_BaseWidth - dw) * 0.5
  Protected dy.f = (Util_BaseHeight - dh) * 0.5
  Protected rad.f = Neon_S(*T\RadiusExtraLarge)

  nfDialogOpen = #True
  nfDialogBlock = #True
  nfDialogID = ID
  NeonF_DialogX = dx : NeonF_DialogY = dy : NeonF_DialogW = dw : NeonF_DialogH = dh

  ; Dimmed scrim covering the entire canvas
  NeonF_RoundRect(0.0, 0.0, Util_BaseWidth, Util_BaseHeight, 0.0, 0.0, 0.0, 0.0, *T\ScrimAlpha * openAnim)
  NeonF_Shadow(dx, dy, dw, dh, rad, 5.0 * openAnim)
  NeonF_RoundRect(dx, dy, dw, dh, rad, *T\SurfaceHighR, *T\SurfaceHighG, *T\SurfaceHighB, openAnim)
  NeonF_RoundBorder(dx, dy, dw, dh, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5 * openAnim)

  nfAccNextHelp = Subtitle : nfSayBegin(#NEONF_ROLE_DIALOG, Title, dx, dy, dw, dh, #True)
  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected pad.f = Neon_S(24.0)
  Protected lh.f = Neon_S(18.0) : If *fb : lh = *fb\LineHeight : EndIf
  Neon_Text(*fb, dx + pad, dy + Neon_S(20.0), Neon_FitText(*fb, Title, dw - pad * 2.0),
            *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, openAnim)
  If Subtitle <> ""
    Neon_Text(*fs, dx + pad, dy + Neon_S(24.0) + lh, Neon_FitText(*fs, Subtitle, dw - pad * 2.0),
              *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, openAnim)
  EndIf
  ProcedureReturn #True
EndProcedure

Procedure NeonF_DialogEnd()
  If nfDialogOpen : nfSayEnd() : EndIf
  nfDialogOpen = #False
EndProcedure

; ----------------------------------------------------------------------------
; DEFERRED OVERLAY FLUSH (Call once near end of frame before Neon_ChromeEndFrame)
; ----------------------------------------------------------------------------
Procedure nfDropFlush()
  Protected *T.NeonFTheme = @NeonF_Theme
  nfDropBlockLast = #False
  If nfDrop\Open And Not nfDrop\Seen : nfDrop\Open = #False : nfDrop\Selected = 0 : EndIf      ; its widget is gone
  nfDrop\Seen = #False
  If nfDrop\Open
    Protected count.i = CountString(nfDrop\Options, "|") + 1
    Protected rowH.f = Neon_S(34.0)
    Protected pad.f = Neon_S(6.0)
    Protected maxVis.i = 7
    Protected vis.i = count : If vis > maxVis : vis = maxVis : EndIf
    Protected popH.f = vis * rowH + pad * 2.0
    Protected popX.f = nfDrop\X
    Protected popY.f = nfDrop\Y + nfDrop\H + Neon_S(4.0)
    If popY + popH > Util_BaseHeight - Neon_S(8.0)
      popY = nfDrop\Y - popH - Neon_S(4.0)
      If popY < Neon_S(4.0) : popY = Neon_S(4.0) : EndIf
    EndIf
    Protected popW.f = nfDrop\W
    Protected rad.f = Neon_S(*T\RadiusMedium)

    ; Up, Down, Home and End move the mark, Return or Space takes it, Escape closes.
    Protected take.b = #False, was.i = nfDrop\Hi
    If nfDrop\Hi >= count : nfDrop\Hi = count - 1 : EndIf
    Select Neon_KeyCode
      Case #PB_Shortcut_Escape
        nfDrop\Open = #False : Neon_KeyCode = 0
        ProcedureReturn
      Case #PB_Shortcut_Down
        If nfDrop\Hi < 0 And nfDrop\Selected : nfDrop\Hi = nfDrop\Selected\i : ElseIf nfDrop\Hi < count - 1 : nfDrop\Hi + 1 : EndIf
        Neon_KeyCode = 0
      Case #PB_Shortcut_Up
        If nfDrop\Hi < 0 And nfDrop\Selected : nfDrop\Hi = nfDrop\Selected\i : ElseIf nfDrop\Hi > 0 : nfDrop\Hi - 1 : EndIf
        Neon_KeyCode = 0
      Case #PB_Shortcut_Home : nfDrop\Hi = 0 : Neon_KeyCode = 0
      Case #PB_Shortcut_End  : nfDrop\Hi = count - 1 : Neon_KeyCode = 0
      Case #PB_Shortcut_Return, #PB_Shortcut_Space
        If nfDrop\Hi >= 0 : take = #True : Neon_KeyCode = 0 : Neon_KeyChar = 0 : EndIf
    EndSelect
    If nfDrop\Hi >= 0 And (nfDrop\Hi <> was Or nfDrop\Shown = #False)
      If nfDrop\Hi < nfDrop\Scroll : nfDrop\Scroll = nfDrop\Hi : EndIf
      If nfDrop\Hi >= nfDrop\Scroll + vis : nfDrop\Scroll = nfDrop\Hi - vis + 1 : EndIf
    EndIf
    nfDrop\Shown = #True

    Protected overPop.b = Neon_Hit(popX, popY, popW, popH)
    Protected overTrigger.b = Neon_Hit(nfDrop\X, nfDrop\Y, nfDrop\W, nfDrop\H)
    If Neon_MouseClicked And Not overPop And Not overTrigger
      nfDrop\Open = #False
      ProcedureReturn
    EndIf

    nfDropBlockLast = #True

    ; Wheel scroll when options exceed maxVis
    Protected maxScroll.i = count - vis : If maxScroll < 0 : maxScroll = 0 : EndIf
    If Neon_Wheel <> 0 And overPop And maxScroll > 0
      nfDrop\Scroll - Neon_Wheel
      If nfDrop\Scroll < 0 : nfDrop\Scroll = 0 : EndIf
      If nfDrop\Scroll > maxScroll : nfDrop\Scroll = maxScroll : EndIf
      Neon_Wheel = 0
    EndIf

    NeonF_Shadow(popX, popY, popW, popH, rad, 4.0)
    NeonF_RoundRect(popX, popY, popW, popH, rad, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
    NeonF_RoundBorder(popX, popY, popW, popH, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.7)

    Protected moved.b = Bool(Abs(Neon_MX - nfDrop\PtrX) > 0.5 Or Abs(Neon_MY - nfDrop\PtrY) > 0.5)
    nfDrop\PtrX = Neon_MX : nfDrop\PtrY = Neon_MY

    Protected *f.GLFont = *Neon_FontUI
    Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
    Protected i.i, ry.f, opt.s, overRow.b, isSel.b
    nfSayBegin(#NEONF_ROLE_LIST, "", popX, popY, popW, popH, #True)
    For i = 0 To vis - 1
      Protected idx.i = nfDrop\Scroll + i
      If idx >= count : Break : EndIf
      ry = popY + pad + i * rowH
      opt = StringField(nfDrop\Options, idx + 1, "|")
      overRow = Neon_Hit(popX + pad, ry, popW - pad * 2.0, rowH)
      If overRow And moved : nfDrop\Hi = idx : EndIf
      isSel = Bool(nfDrop\Selected And nfDrop\Selected\i = idx)
      nfZone(popX + pad, ry, popW - pad * 2.0, rowH, Neon_HotKey(35, nfDrop\ID, idx))
      nfSay(#NEONF_ROLE_LISTITEM, opt, popX + pad, ry, popW - pad * 2.0, rowH, Neon_HotKey(35, nfDrop\ID, idx), nfSayIf(isSel, #NEONF_IS_SELECTED), "", #True)
      nfSayPlace(idx + 1, count)
      If nfDrop\Hi = idx And Not overRow : nfAccMarked(opt) : EndIf

      If isSel
        NeonF_RoundRect(popX + pad, ry + Neon_S(1.0), popW - pad * 2.0, rowH - Neon_S(2.0), Neon_S(*T\RadiusSmall),
                        *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)
      EndIf
      If nfDrop\Hi = idx
        NeonF_RoundRect(popX + pad, ry + Neon_S(1.0), popW - pad * 2.0, rowH - Neon_S(2.0), Neon_S(*T\RadiusSmall),
                        *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.10)
      EndIf

      Protected fr.f = *T\OnSurfaceR, fg.f = *T\OnSurfaceG, fb.f = *T\OnSurfaceB
      If isSel : fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB : EndIf
      Neon_Text(*f, popX + pad + Neon_S(10.0), ry + (rowH - lh) * 0.5,
                Neon_FitText(*f, opt, popW - pad * 2.0 - Neon_S(32.0)), fr, fg, fb)
      If isSel
        NeonF_Icon(#NEONF_ICON_CHECK, popX + popW - pad - Neon_S(14.0), ry + rowH * 0.5, Neon_S(12.0), fr, fg, fb)
      EndIf

      If ((overRow And Neon_MouseClicked) Or (take And nfDrop\Hi = idx)) And nfDrop\Selected
        If nfDrop\Selected\i <> idx
          nfDrop\Selected\i = idx
          nfDrop\Changed = #True
          nfDrop\ChangedID = nfDrop\ID
          Neon_AnimationActive = #True
        EndIf
        nfDrop\Open = #False
      EndIf
    Next
    nfSayEnd()
  EndIf
EndProcedure

Procedure NeonF_OverlayEnd()
  nfEnsureTheme()
  If nfScissorDepth > 0 : nfScissorDepth = 0 : Neon_ScissorClear() : EndIf   ; a clip begun and never ended goes with its frame
  nfPageHold = #False : nfViewDepth = 0 : nfAccDepth = 0
  While nbKeepDepth > 0 : nbKeepEnd() : Wend
  nfClockTicked = #False
  nfDialogBlockLast = nfDialogBlock
  nfDialogBlock = #False
  nfDropFlush()
  nfOverlayFlushNav()
  nfOverlayFlushPro()
  nfViewFlush()
  nfHostFlush()
  nfAccBuild()
  nfFrameEndExtra()
  nfNavWant = #False : NeonF_KeyShift = #False : NeonF_RightClicked = #False
  nfScrollPrev = nfScrollNow : nfScrollNow = ""
  Protected i.i
  For i = 0 To nfHiddenCount - 1 : nahCopy_nfHiddenZone(@nfHidden(i), @nfHiddenPrev(i)) : Next
  nfHiddenPrevCount = nfHiddenCount : nfHiddenCount = 0
  nfFrameNo + 1
EndProcedure

; Auto-include navigation, overlay, picker, data, layout and pro sub-modules
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterNav.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterExtra.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterPro.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterHost.pbi"
XIncludeFile "Anvil/Graphics/Engine/GlUIFlutterView.pbi"
