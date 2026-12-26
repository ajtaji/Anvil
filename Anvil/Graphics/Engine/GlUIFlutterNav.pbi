; SPDX-License-Identifier: MIT
; GlUIFlutterNav.pbi of the Neon Arcade Display Engine, commit c7fc953b2c, brought over by
; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
; ============================================================================
; GlUIFlutterNav.pbi - Navigation, Feedback & Overlay Widgets for GlUIFlutter
; ============================================================================
; Automatically included by GlUIFlutter.pbi. Do not include standalone.
; Provides:
;   NeonF_AppBar, NeonF_NavRail, NeonF_NavBar, NeonF_DrawerBegin/Section/Item/End,
;   NeonF_PopupOpen/Begin/Item/Separator/End/Close/IsOpen, NeonF_SearchBar,
;   NeonF_Stepper, NeonF_SnackBarShow/Action, NeonF_Tooltip,
;   NeonF_BottomSheetBegin/End, NeonF_Banner.
; ============================================================================

; --- Private state for navigation, overlays, snackbar & tooltips ---
Structure nfSnackState Align #PB_Structure_AlignC
  Active.b
  Message.s
  ActionLabel.s
  Style.i
  Age.f
  Duration.f
  ActionFired.b
EndStructure

Structure nfTooltipState Align #PB_Structure_AlignC
  Pending.b
  X.f : Y.f
  Text.s
  HoverKey.s
  HoverTime.f
EndStructure

Structure nfPopupState Align #PB_Structure_AlignC
  Open.b
  ID.i
  X.f : Y.f : W.f
  CursorY.f
  Inside.b
  MeasuredH.f
  OpenedThisFrame.b
  BlockLast.b
  Seen.b
  Missed.i           ; frames in a row its NeonF_PopupBegin was not called in
EndStructure

Global nfSnack.nfSnackState
Global nfTip.nfTooltipState
Global nfPop.nfPopupState

Global nfDrawerOpen.b = #False
Global nfDrawerBlock.b = #False
Global nfDrawerBlockLast.b = #False
Global nfDrawerJustOpened.b = #False
Global nfDrawerX.f, nfDrawerY.f, nfDrawerW.f, nfDrawerCursorY.f
Global *nfDrawerOpenPtr.Integer = 0
Global NewMap nfDrawerPrevOpen.i()

Global nfSheetOpen.b = #False
Global nfSheetBlock.b = #False
Global nfSheetBlockLast.b = #False
Global *nfSheetOpenPtr.Integer = 0
Global NewMap nfSheetPrevOpen.i()

Procedure.b nfNavBlocksMouse()
  If nfDrawerOpen Or nfSheetOpen Or nfPop\Inside : ProcedureReturn #False : EndIf
  If nfDrawerBlockLast Or nfSheetBlockLast Or nfPop\BlockLast Or nfSearchPop\BlockLast
    ProcedureReturn #True
  EndIf
  ProcedureReturn #False
EndProcedure

Procedure nfResetNav()
  nfSnack\Active = #False : nfSnack\ActionFired = #False
  nfTip\Pending = #False : nfTip\HoverKey = "" : nfTip\HoverTime = 0.0
  nfPop\Open = #False : nfPop\ID = 0 : nfPop\Inside = #False : nfPop\BlockLast = #False : nfPop\MeasuredH = 0.0
  nfSuggestReset(@nfSearchPop)
  nfDrawerOpen = #False : nfDrawerBlock = #False : nfDrawerBlockLast = #False : nfDrawerJustOpened = #False : *nfDrawerOpenPtr = 0
  ClearMap(nfDrawerPrevOpen())
  nfSheetOpen = #False : nfSheetBlock = #False : nfSheetBlockLast = #False : *nfSheetOpenPtr = 0
  ClearMap(nfSheetPrevOpen())
EndProcedure

; ----------------------------------------------------------------------------
; APP BAR
; ----------------------------------------------------------------------------
; Top Material 3 bar with optional leading icon button, title/subtitle, and
; up to three trailing icon actions. Returns 1..3 if an action button was
; clicked this frame (0 otherwise); *LeadClicked\i is set when leading clicked.
Procedure.i NeonF_AppBar(X.f, Y.f, W.f, H.f, Title.s, LeadIcon.i = #NEONF_ICON_NONE, *LeadClicked.Integer = 0, Subtitle.s = "", Action1.i = 0, Action2.i = 0, Action3.i = 0, CenterTitle.b = #False, Flat.b = #False)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If *LeadClicked : *LeadClicked\i = #False : EndIf

  If Flat
    NeonF_RoundRect(X, Y, W, H, 0.0, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    NeonF_RoundRect(X, Y + H - Neon_S(1.0), W, Neon_S(1.0), 0.0, *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.45)
  Else
    NeonF_Shadow(X, Y, W, H, Neon_S(14.0), 1.5)
    NeonF_RoundRect(X, Y, W, H, Neon_S(14.0), *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
    NeonF_RoundBorder(X, Y, W, H, Neon_S(14.0), Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.35)
  EndIf

  Protected btnS.f = nfMin(H - Neon_S(12.0), Neon_S(38.0))
  Protected btnY.f = Y + (H - btnS) * 0.5
  Protected leftX.f = X + Neon_S(12.0)

  If LeadIcon <> #NEONF_ICON_NONE
    If NeonF_IconButton(leftX, btnY, btnS, LeadIcon, #False, #NEONF_BTN_TEXT)
      If *LeadClicked : *LeadClicked\i = #True : EndIf
    EndIf
    leftX + btnS + Neon_S(10.0)
  Else
    leftX + Neon_S(8.0)
  EndIf

  Protected actionClicked.i = 0
  Protected rightX.f = X + W - Neon_S(10.0)
  If Action3 <> #NEONF_ICON_NONE
    rightX - btnS
    If NeonF_IconButton(rightX, btnY, btnS, Action3, #False, #NEONF_BTN_TEXT) : actionClicked = 3 : EndIf
    rightX - Neon_S(4.0)
  EndIf
  If Action2 <> #NEONF_ICON_NONE
    rightX - btnS
    If NeonF_IconButton(rightX, btnY, btnS, Action2, #False, #NEONF_BTN_TEXT) : actionClicked = 2 : EndIf
    rightX - Neon_S(4.0)
  EndIf
  If Action1 <> #NEONF_ICON_NONE
    rightX - btnS
    If NeonF_IconButton(rightX, btnY, btnS, Action1, #False, #NEONF_BTN_TEXT) : actionClicked = 1 : EndIf
    rightX - Neon_S(8.0)
  EndIf

  Protected availW.f = nfMax(rightX - leftX, Neon_S(24.0))
  Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(18.0) : If *fb : lh = *fb\LineHeight : EndIf
  Protected slh.f = Neon_S(13.0) : If *fs : slh = *fs\LineHeight : EndIf

  If CenterTitle
    Protected leftMargin.f = leftX - X
    Protected rightMargin.f = (X + W) - rightX
    Protected symMargin.f = nfMax(leftMargin, rightMargin)
    Protected cAvail.f = nfMax(W - symMargin * 2.0, Neon_S(24.0))
    If Subtitle <> "" And H >= lh + slh + Neon_S(10.0)
      Protected cty.f = Y + (H - (lh + slh + Neon_S(2.0))) * 0.5
      Neon_TextCentre(*fb, X, W, cty, Neon_FitText(*fb, Title, cAvail), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
      Neon_TextCentre(*fs, X, W, cty + lh + Neon_S(2.0), Neon_FitText(*fs, Subtitle, cAvail), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
    Else
      Neon_TextCentre(*fb, X, W, Y + (H - lh) * 0.5, Neon_FitText(*fb, Title, cAvail), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    EndIf
  ElseIf Subtitle <> "" And H >= lh + slh + Neon_S(10.0)
    Protected ty.f = Y + (H - (lh + slh + Neon_S(2.0))) * 0.5
    Neon_Text(*fb, leftX, ty, Neon_FitText(*fb, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    Neon_Text(*fs, leftX, ty + lh + Neon_S(2.0), Neon_FitText(*fs, Subtitle, availW), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  Else
    Neon_Text(*fb, leftX, Y + (H - lh) * 0.5, Neon_FitText(*fb, Title, availW), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf

  ProcedureReturn actionClicked
EndProcedure

; ----------------------------------------------------------------------------
; NAVIGATION RAIL (Vertical side bar for desktop apps)
; ----------------------------------------------------------------------------
; Labels and Icons are "|"-separated (Icons holds #NEONF_ICON_* numbers as text).
Procedure.i NeonF_NavRail(ID.i, X.f, Y.f, W.f, H.f, Labels.s, Icons.s, Selected.i, Extended.b = #False)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Labels, "|") + 1
  If count < 1 : ProcedureReturn Selected : EndIf
  If Selected < 0 : Selected = 0 : ElseIf Selected >= count : Selected = count - 1 : EndIf

  NeonF_RoundRect(X, Y, W, H, Neon_S(*T\RadiusLarge), *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, Neon_S(*T\RadiusLarge), Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.35)

  Protected itemH.f = Neon_S(58.0) : If Extended : itemH = Neon_S(44.0) : EndIf
  Protected startY.f = Y + Neon_S(12.0)
  Protected result.i = Selected
  Protected *f.GLFont = *Neon_FontSmall : If Extended And *Neon_FontUI : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf

  ; Animated active pill indicator
  Protected pillW.f = nfMin(W - Neon_S(16.0), Neon_S(56.0)), pillH.f = Neon_S(32.0)
  Protected pillX.f = X + (W - pillW) * 0.5
  Protected targetY.f = startY + Selected * itemH + Neon_S(2.0)
  If Extended
    pillW = W - Neon_S(16.0) : pillH = itemH - Neon_S(6.0)
    pillX = X + Neon_S(8.0) : targetY = startY + Selected * itemH + Neon_S(3.0)
  EndIf
  Protected animY.f = Neon_Animate("nfrail:" + Str(ID), targetY, 22.0, targetY)
  NeonF_RoundRect(pillX, animY, pillW, pillH, pillH * 0.5, *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)

  Protected i.i, iy.f, lbl.s, ico.i, over.b, hotKey.i, hv.f
  For i = 0 To count - 1
    iy = startY + i * itemH
    If iy + itemH > Y + H : Break : EndIf
    lbl = StringField(Labels, i + 1, "|")
    ico = Val(StringField(Icons, i + 1, "|"))
    hotKey = Neon_HotKey(40, ID, i)
    over = nfCanHit(X + Neon_S(4.0), iy, W - Neon_S(8.0), itemH)
    If Not NeonF_OverlayBlocksMouse() : nfZone(X + Neon_S(4.0), iy, W - Neon_S(8.0), itemH, hotKey) : EndIf
    If over And Neon_MouseClicked : result = i : EndIf
    nfSay(#NEONF_ROLE_TAB, lbl, X + Neon_S(4.0), iy, W - Neon_S(8.0), itemH, hotKey, nfSayIf(Bool(i = Selected), #NEONF_IS_SELECTED)) : nfSayPlace(i + 1, count)

    hv = Neon_Animate("nfrailh:" + Str(hotKey), Bool(over), 18.0, 0.0)
    If hv > 0.005 And i <> Selected
      If Extended
        NeonF_RoundRect(pillX, iy + Neon_S(3.0), pillW, pillH, pillH * 0.5, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.08)
      Else
        NeonF_RoundRect(pillX, iy + Neon_S(2.0), pillW, pillH, pillH * 0.5, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.08)
      EndIf
    EndIf

    Protected fr.f = *T\OnSurfaceVarR, fg.f = *T\OnSurfaceVarG, fb.f = *T\OnSurfaceVarB
    If i = Selected : fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB : EndIf

    If Extended
      NeonF_Icon(ico, pillX + Neon_S(22.0), iy + itemH * 0.5, Neon_S(18.0), fr, fg, fb)
      Neon_Text(*f, pillX + Neon_S(42.0), iy + (itemH - lh) * 0.5, Neon_FitText(*f, lbl, pillW - Neon_S(50.0)), fr, fg, fb)
    Else
      NeonF_Icon(ico, X + W * 0.5, iy + Neon_S(18.0), Neon_S(18.0), fr, fg, fb)
      Neon_TextCentre(*f, X + Neon_S(2.0), W - Neon_S(4.0), iy + Neon_S(37.0), Neon_FitText(*f, lbl, W - Neon_S(6.0)),
                      nfLerp(*T\OnSurfaceVarR, *T\OnSurfaceR, Bool(i = Selected)),
                      nfLerp(*T\OnSurfaceVarG, *T\OnSurfaceG, Bool(i = Selected)),
                      nfLerp(*T\OnSurfaceVarB, *T\OnSurfaceB, Bool(i = Selected)))
    EndIf
  Next
  ProcedureReturn result
EndProcedure

; ----------------------------------------------------------------------------
; NAVIGATION BAR (Bottom pill-indicator bar)
; ----------------------------------------------------------------------------
Procedure.i NeonF_NavBar(ID.i, X.f, Y.f, W.f, H.f, Labels.s, Icons.s, Selected.i)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Labels, "|") + 1
  If count < 1 : ProcedureReturn Selected : EndIf
  If Selected < 0 : Selected = 0 : ElseIf Selected >= count : Selected = count - 1 : EndIf

  NeonF_Shadow(X, Y, W, H, Neon_S(18.0), 2.0)
  NeonF_RoundRect(X, Y, W, H, Neon_S(18.0), *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
  NeonF_RoundBorder(X, Y, W, H, Neon_S(18.0), Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.35)

  Protected segW.f = W / count
  Protected pillW.f = nfMin(segW - Neon_S(16.0), Neon_S(62.0))
  Protected pillH.f = Neon_S(30.0)
  Protected pillY.f = Y + Neon_S(8.0)
  Protected targetX.f = X + Selected * segW + (segW - pillW) * 0.5
  Protected animX.f = Neon_Animate("nfnbar:" + Str(ID), targetX, 22.0, targetX)
  NeonF_RoundRect(animX, pillY, pillW, pillH, pillH * 0.5, *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)

  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected result.i = Selected, i.i, sx.f, lbl.s, ico.i, over.b, hotKey.i, hv.f

  For i = 0 To count - 1
    sx = X + i * segW
    lbl = StringField(Labels, i + 1, "|")
    ico = Val(StringField(Icons, i + 1, "|"))
    hotKey = Neon_HotKey(41, ID, i)
    over = nfCanHit(sx, Y, segW, H)
    If Not NeonF_OverlayBlocksMouse() : nfZone(sx, Y, segW, H, hotKey) : EndIf
    If over And Neon_MouseClicked : result = i : EndIf
    nfSay(#NEONF_ROLE_TAB, lbl, sx, Y, segW, H, hotKey, nfSayIf(Bool(i = Selected), #NEONF_IS_SELECTED)) : nfSayPlace(i + 1, count)

    hv = Neon_Animate("nfnbarh:" + Str(hotKey), Bool(over), 18.0, 0.0)
    If hv > 0.005 And i <> Selected
      NeonF_RoundRect(sx + (segW - pillW) * 0.5, pillY, pillW, pillH, pillH * 0.5,
                      *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.08)
    EndIf

    Protected fr.f = *T\OnSurfaceVarR, fg.f = *T\OnSurfaceVarG, fb.f = *T\OnSurfaceVarB
    If i = Selected : fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB : EndIf
    NeonF_Icon(ico, sx + segW * 0.5, pillY + pillH * 0.5, Neon_S(17.0), fr, fg, fb)
    Neon_TextCentre(*f, sx + Neon_S(4.0), segW - Neon_S(8.0), pillY + pillH + Neon_S(4.0),
                    Neon_FitText(*f, lbl, segW - Neon_S(8.0)),
                    nfLerp(*T\OnSurfaceVarR, *T\OnSurfaceR, Bool(i = Selected)),
                    nfLerp(*T\OnSurfaceVarG, *T\OnSurfaceG, Bool(i = Selected)),
                    nfLerp(*T\OnSurfaceVarB, *T\OnSurfaceB, Bool(i = Selected)))
  Next
  ProcedureReturn result
EndProcedure

; ----------------------------------------------------------------------------
; NAVIGATION DRAWER (Slide-in curved side drawer with scrim)
; ----------------------------------------------------------------------------
Procedure.b NeonF_DrawerBegin(ID.i, *Open.Integer, Width.f = -1.0, Header.s = "", Subtitle.s = "")
  If Not *Open : ProcedureReturn #False : EndIf
  If Width < 0.0 : Width = Neon_S(280.0) : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected key.s = Str(ID)
  Protected isOpenNow.b = Bool(*Open\i <> 0)
  Protected wasOpen.b = Bool(nfDrawerPrevOpen(key) <> 0)
  Protected justOpened.b = Bool(isOpenNow And Not wasOpen)
  nfDrawerPrevOpen(key) = isOpenNow

  Protected target.f = isOpenNow
  Protected slide.f = Neon_Animate("nfdrw:" + key, target, 18.0, target)
  If slide <= 0.01 And Not isOpenNow : ProcedureReturn #False : EndIf

  Protected dw.f = nfMin(Width, Util_BaseWidth * 0.85)
  Protected dx.f = -dw * (1.0 - slide)

  nfDrawerOpen = #True
  nfDrawerBlock = #True
  nfDrawerJustOpened = justOpened
  *nfDrawerOpenPtr = *Open
  nfDrawerX = dx : nfDrawerY = 0.0 : nfDrawerW = dw

  If isOpenNow And Not justOpened
    If Neon_KeyCode = #PB_Shortcut_Escape
      *Open\i = 0 : nfDrawerPrevOpen(key) = 0 : Neon_KeyCode = 0
    ElseIf Neon_MouseClicked And Neon_MX > dx + dw
      *Open\i = 0 : nfDrawerPrevOpen(key) = 0
    EndIf
  EndIf

  ; Scrim + right-rounded elevated panel
  NeonF_RoundRect(0.0, 0.0, Util_BaseWidth, Util_BaseHeight, 0.0, 0.0, 0.0, 0.0, *T\ScrimAlpha * slide)
  NeonF_Shadow(dx, 0.0, dw, Util_BaseHeight, Neon_S(20.0), 5.0 * slide)
  NeonF_RoundRect4(dx, 0.0, dw, Util_BaseHeight, 0.0, Neon_S(20.0), Neon_S(20.0), 0.0,
                   *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)

  nfAccNextHelp = Subtitle : nfSayBegin(#NEONF_ROLE_DIALOG, Header, dx, 0.0, dw, Util_BaseHeight, #True)
  nfDrawerCursorY = Neon_S(20.0)
  If Header <> ""
    Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
    Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
    Protected lh.f = Neon_S(18.0) : If *fb : lh = *fb\LineHeight : EndIf
    Neon_Text(*fb, dx + Neon_S(20.0), nfDrawerCursorY, Neon_FitText(*fb, Header, dw - Neon_S(40.0)),
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
    nfDrawerCursorY + lh + Neon_S(4.0)
    If Subtitle <> ""
      Protected slh.f = Neon_S(14.0) : If *fs : slh = *fs\LineHeight : EndIf
      Neon_Text(*fs, dx + Neon_S(20.0), nfDrawerCursorY, Neon_FitText(*fs, Subtitle, dw - Neon_S(40.0)),
                *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
      nfDrawerCursorY + slh + Neon_S(10.0)
    Else
      nfDrawerCursorY + Neon_S(8.0)
    EndIf
    NeonF_Divider(dx + Neon_S(16.0), nfDrawerCursorY, dw - Neon_S(32.0))
    nfDrawerCursorY + Neon_S(12.0)
  EndIf
  ProcedureReturn #True
EndProcedure

Procedure NeonF_DrawerSection(Title.s)
  If Not nfDrawerOpen : ProcedureReturn : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *Neon_FontUI : EndIf
  Protected slh.f = Neon_S(14.0) : If *fs : slh = *fs\LineHeight : EndIf
  nfDrawerCursorY + Neon_S(6.0)
  Neon_Text(*fs, nfDrawerX + Neon_S(22.0), nfDrawerCursorY,
            Neon_FitText(*fs, Title, nfDrawerW - Neon_S(40.0)),
            *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
  nfDrawerCursorY + slh + Neon_S(8.0)
EndProcedure

Procedure.b NeonF_DrawerItem(Label.s, Icon.i = 0, Selected.b = #False, Badge.s = "")
  If Not nfDrawerOpen : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected ix.f = nfDrawerX + Neon_S(12.0), iw.f = nfDrawerW - Neon_S(24.0), ih.f = Neon_S(44.0)
  Protected iy.f = nfDrawerCursorY
  nfDrawerCursorY + ih + Neon_S(4.0)

  Protected over.b = Neon_Hit(ix, iy, iw, ih)
  Protected hotKey.i = Neon_HotKey(42, iy, 0)
  nfZone(ix, iy, iw, ih, hotKey)
  nfSay(#NEONF_ROLE_LISTITEM, nfSayJoin(Label, Badge), ix, iy, iw, ih, hotKey, nfSayIf(Selected, #NEONF_IS_SELECTED))
  Protected hv.f = Neon_Animate("nfdrwi:" + Str(hotKey), Bool(over), 18.0, 0.0)

  If Selected
    NeonF_RoundRect(ix, iy, iw, ih, ih * 0.5, *T\SecondaryContR, *T\SecondaryContG, *T\SecondaryContB, 1.0)
  ElseIf hv > 0.005
    NeonF_RoundRect(ix, iy, iw, ih, ih * 0.5, *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, hv * 0.09)
  EndIf

  Protected fr.f = *T\OnSurfaceR, fg.f = *T\OnSurfaceG, fb.f = *T\OnSurfaceB
  If Selected : fr = *T\OnSecondaryContR : fg = *T\OnSecondaryContG : fb = *T\OnSecondaryContB : EndIf

  Protected tx.f = ix + Neon_S(16.0)
  If Icon <> #NEONF_ICON_NONE
    NeonF_Icon(Icon, ix + Neon_S(22.0), iy + ih * 0.5, Neon_S(18.0), fr, fg, fb)
    tx = ix + Neon_S(44.0)
  EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected badgeW.f = 0.0
  If Badge <> ""
    Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
    badgeW = Neon_S(26.0)
    If *fs : badgeW = nfMax(Neon_TextWidth(*fs, Badge) + Neon_S(14.0), Neon_S(22.0)) : EndIf
    NeonF_Badge(ix + iw - badgeW - Neon_S(10.0), iy + (ih - Neon_S(20.0)) * 0.5, Badge, #NEONF_BADGE_PRIMARY)
    badgeW + Neon_S(16.0)
  EndIf
  Neon_Text(*f, tx, iy + (ih - lh) * 0.5, Neon_FitText(*f, Label, iw - (tx - ix) - Neon_S(12.0) - badgeW), fr, fg, fb)
  ProcedureReturn Bool(over And Neon_MouseClicked And Not nfDrawerJustOpened)
EndProcedure

Procedure NeonF_DrawerEnd()
  If nfDrawerOpen : nfSayEnd() : EndIf
  nfDrawerOpen = #False
  nfDrawerJustOpened = #False
  *nfDrawerOpenPtr = 0
EndProcedure

; ----------------------------------------------------------------------------
; POPUP / CONTEXT MENU
; ----------------------------------------------------------------------------
Procedure NeonF_PopupOpen(ID.i, X.f, Y.f, Width.f = -1.0)
  If Width < 0.0 : Width = Neon_S(210.0) : EndIf
  nfPop\Open = #True : nfPop\Missed = 0 : nfPop\MeasuredH = 0.0
  nfPop\ID = ID
  nfPop\X = X : nfPop\Y = Y : nfPop\W = nfMax(Width, Neon_S(120.0))
  nfPop\OpenedThisFrame = #True
EndProcedure

Procedure NeonF_PopupClose()
  nfPop\Open = #False
  nfPop\Inside = #False
EndProcedure

Procedure.b NeonF_PopupIsOpen(ID.i = -1)
  If Not nfPop\Open : ProcedureReturn #False : EndIf
  If ID < 0 : ProcedureReturn #True : EndIf
  ProcedureReturn Bool(nfPop\ID = ID)
EndProcedure

Procedure.b NeonF_PopupBegin(ID.i)
  If Not nfPop\Open Or nfPop\ID <> ID : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  nfPop\Seen = #True
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected h.f = nfPop\MeasuredH
  If h < Neon_S(44.0) : h = Neon_S(120.0) : Neon_AnimationActive = #True : EndIf

  Protected px.f = nfPop\X, py.f = nfPop\Y, pw.f = nfPop\W
  If px + pw > Util_BaseWidth - Neon_S(8.0) : px = nfMax(Util_BaseWidth - pw - Neon_S(8.0), Neon_S(8.0)) : EndIf
  If py + h > Util_BaseHeight - Neon_S(8.0) : py = nfMax(Util_BaseHeight - h - Neon_S(8.0), Neon_S(8.0)) : EndIf
  nfPop\X = px : nfPop\Y = py

  If Neon_KeyCode = #PB_Shortcut_Escape
    nfPop\Open = #False : Neon_KeyCode = 0 : ProcedureReturn #False
  EndIf
  If Not nfPop\OpenedThisFrame And Neon_MouseClicked And Not Neon_Hit(px, py, pw, h)
    nfPop\Open = #False : ProcedureReturn #False
  EndIf
  nfPop\OpenedThisFrame = #False

  Protected rad.f = Neon_S(*T\RadiusMedium)
  NeonF_Shadow(px, py, pw, h, rad, 4.0)
  NeonF_RoundRect(px, py, pw, h, rad, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
  NeonF_RoundBorder(px, py, pw, h, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.7)

  nfPop\CursorY = py + Neon_S(6.0)
  nfPop\Inside = #True
  nfSayBegin(#NEONF_ROLE_MENU, "", px, py, pw, h, #True)
  ProcedureReturn #True
EndProcedure

Procedure.b NeonF_PopupItem(Label.s, Icon.i = 0, Shortcut.s = "", Checked.b = #False, Enabled.b = #True)
  If Not nfPop\Inside : ProcedureReturn #False : EndIf
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected pad.f = Neon_S(6.0), rowH.f = Neon_S(34.0)
  Protected rx.f = nfPop\X + pad, rw.f = nfPop\W - pad * 2.0, ry.f = nfPop\CursorY
  nfPop\CursorY + rowH

  Protected over.b = Bool(Enabled And Neon_Hit(rx, ry, rw, rowH))
  Protected hotKey.i = Neon_HotKey(43, nfPop\ID, ry)
  If Enabled : nfZone(rx, ry, rw, rowH, hotKey) : EndIf
  nfAccNextHelp = Shortcut
  nfSay(#NEONF_ROLE_MENUITEM, Label, rx, ry, rw, rowH, hotKey, nfSayIf(Bool(Not Enabled), #NEONF_IS_DISABLED) | nfSayIf(Checked, #NEONF_IS_CHECKED), "", #True)

  If over
    NeonF_RoundRect(rx, ry + Neon_S(1.0), rw, rowH - Neon_S(2.0), Neon_S(*T\RadiusSmall),
                    *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.10)
  EndIf

  Protected alpha.f = 1.0 : If Not Enabled : alpha = 0.38 : EndIf
  Protected tx.f = rx + Neon_S(10.0)
  If Icon <> #NEONF_ICON_NONE
    NeonF_Icon(Icon, rx + Neon_S(16.0), ry + rowH * 0.5, Neon_S(15.0),
               *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
    tx = rx + Neon_S(32.0)
  ElseIf Checked
    NeonF_Icon(#NEONF_ICON_CHECK, rx + Neon_S(16.0), ry + rowH * 0.5, Neon_S(13.0),
               *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, alpha)
    tx = rx + Neon_S(32.0)
  EndIf

  Protected *f.GLFont = *Neon_FontUI
  Protected *fs.GLFont = *Neon_FontSmall : If Not *fs : *fs = *f : EndIf
  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  Protected slh.f = Neon_S(13.0) : If *fs : slh = *fs\LineHeight : EndIf

  Protected scW.f = 0.0
  If Shortcut <> ""
    If *fs : scW = Neon_TextWidth(*fs, Shortcut) + Neon_S(12.0) : EndIf
    Neon_TextRight(*fs, rx + rw - Neon_S(8.0), ry + (rowH - slh) * 0.5, Shortcut,
                   *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB, alpha)
  EndIf

  Neon_Text(*f, tx, ry + (rowH - lh) * 0.5, Neon_FitText(*f, Label, rw - (tx - rx) - Neon_S(10.0) - scW),
            *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, alpha)

  If over And Neon_MouseClicked
    nfPop\Open = #False
    ProcedureReturn #True
  EndIf
  ProcedureReturn #False
EndProcedure

Procedure NeonF_PopupSeparator()
  If Not nfPop\Inside : ProcedureReturn : EndIf
  nfPop\CursorY + Neon_S(4.0)
  NeonF_Divider(nfPop\X + Neon_S(10.0), nfPop\CursorY, nfPop\W - Neon_S(20.0))
  nfPop\CursorY + Neon_S(5.0)
EndProcedure

Procedure NeonF_PopupEnd()
  If Not nfPop\Inside : ProcedureReturn : EndIf
  nfSayEnd()
  nfPop\MeasuredH = (nfPop\CursorY - nfPop\Y) + Neon_S(6.0)
  nfPop\Inside = #False
EndProcedure

; ----------------------------------------------------------------------------
; THE MENU OF A TEXT INPUT (right click: Cut, Copy, Paste, Select all)
; ----------------------------------------------------------------------------
; The words a program may put in its own language.
Global NeonF_WordCut.s = "Cut", NeonF_WordCopy.s = "Copy", NeonF_WordPaste.s = "Paste", NeonF_WordSelectAll.s = "Select all"

#nfEditMenuID = $7FFE0001
Global nfEditMenuFor.i, nfEditMenuText.b, nfEditMenuSel.b, nfEditMenuSecret.b, nfEditMenuFixed.b

Procedure nfEditMenuOpen(ID.i, HasText.b, HasSelection.b, Secret.b, ReadOnly.b)
  nfEditMenuFor = ID : nfEditMenuText = HasText : nfEditMenuSel = HasSelection : nfEditMenuSecret = Secret : nfEditMenuFixed = ReadOnly
  NeonF_PopupOpen(#nfEditMenuID, Neon_MX, Neon_MY, Neon_S(210.0))
EndProcedure

Procedure nfEditMenuDraw()
  Protected cmd.i = 0
  If Not nfPop\Open Or nfPop\ID <> #nfEditMenuID : ProcedureReturn : EndIf
  If NeonF_PopupBegin(#nfEditMenuID)
    If Not nfEditMenuFixed
      If NeonF_PopupItem(NeonF_WordCut, 0, "Ctrl+X", #False, Bool(nfEditMenuSel And Not nfEditMenuSecret)) : cmd = #PB_Shortcut_X : EndIf
    EndIf
    If NeonF_PopupItem(NeonF_WordCopy, #NEONF_ICON_COPY, "Ctrl+C", #False, Bool(nfEditMenuSel And Not nfEditMenuSecret)) : cmd = #PB_Shortcut_C : EndIf
    If Not nfEditMenuFixed
      If NeonF_PopupItem(NeonF_WordPaste, 0, "Ctrl+V") : cmd = #PB_Shortcut_V : EndIf
    EndIf
    NeonF_PopupSeparator()
    If NeonF_PopupItem(NeonF_WordSelectAll, 0, "Ctrl+A", #False, nfEditMenuText) : cmd = #PB_Shortcut_A : EndIf
    NeonF_PopupEnd()
  EndIf
  If cmd : nfEditCmd = cmd : nfEditCmdID = nfEditMenuFor : Neon_AnimationActive = #True : EndIf
EndProcedure

; ----------------------------------------------------------------------------
; SEARCH BAR (Material 3 pill search box with clear button & suggestions)
; ----------------------------------------------------------------------------
Procedure.b NeonF_SearchBar(ID.i, X.f, Y.f, W.f, H.f, *Query.String, Placeholder.s = "Search...", *CaretPos.Integer = 0, Suggestions.s = "")
  If Not *Query : ProcedureReturn #False : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected rad.f = H * 0.5
  Protected picked.b = nfSuggestKeys(@nfSearchPop, ID, 6)
  If nfSearchPop\Picked And nfSearchPop\ID = ID : nfSearchPop\Picked = #False : picked = #True : EndIf
  If picked
    If Neon_FocusID = ID : Neon_FocusID = 0 : EndIf
    If *CaretPos : *CaretPos\i = Len(*Query\s) : EndIf
  EndIf
  Protected blocked.b = nfEditBlocked(ID)

  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceHighR, *T\SurfaceHighG, *T\SurfaceHighB, 1.0)

  ; Leading search icon
  NeonF_Icon(#NEONF_ICON_SEARCH, X + Neon_S(20.0), Y + H * 0.5, Neon_S(16.0),
             *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)

  ; Optional trailing clear button: it works while the bar's own suggestions are open
  Protected clearReserve.f = Neon_S(14.0)
  Protected called.s = nfAccNextName : nfAccNextName = ""               ; the name given is the bar's, not its button's
  If *Query\s <> ""
    Protected clrS.f = nfMin(H - Neon_S(10.0), Neon_S(28.0)), blockWas.b = nfSearchPop\BlockLast
    clearReserve = clrS + Neon_S(14.0)
    If nfSearchPop\ID = ID : nfSearchPop\BlockLast = #False : EndIf
    nfAccNextName = NeonF_WordClear
    If NeonF_IconButton(X + W - clrS - Neon_S(8.0), Y + (H - clrS) * 0.5, clrS, #NEONF_ICON_CLOSE, #False, #NEONF_BTN_TEXT)
      *Query\s = ""
      If *CaretPos : *CaretPos\i = 0 : EndIf
    EndIf
    nfSearchPop\BlockLast = blockWas
  EndIf

  ; Inner interactive text area (seamless, no extra outline)
  Protected ix.f = X + Neon_S(34.0), iw.f = nfMax(W - Neon_S(34.0) - clearReserve, Neon_S(24.0))
  Protected zone.i = Neon_HotKey(9, ID, 0)
  If Not blocked : nfZone(ix, Y, iw, H, zone) : EndIf
  Protected *f.GLFont = *Neon_FontUI
  Protected *S.nfEditState = nfEditFor(ID, *Query, *CaretPos)
  Protected over.b = Bool(Not blocked And nfHit(ix, Y, iw, H)), inside.b = Neon_Hit(X, Y, W, H)
  nbKeepBegin(ix, iw)
  Protected submitted.b = nfEditLine(ID, *S, *Query, *CaretPos, *f, ix + Neon_S(4.0), nfMax(iw - Neon_S(8.0), 1.0), "",
                                     over, inside, zone, #True)
  nbKeepEnd()
  Protected focused.b = nfEdFocused
  nfAccNextName = called
  nfSayInput("", Placeholder, ix, Y, iw, H, zone, *Query\s, #True, blocked, #False)
  If Not blocked : nfSayCaret(ID, *S\Caret, *S\Anchor) : EndIf

  If focused
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.6), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
  Else
    NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)
  EndIf

  Protected lh.f = Neon_S(16.0) : If *f : lh = *f\LineHeight : EndIf
  nfScissorPush(ix, Y + Neon_S(2.0), iw, H - Neon_S(4.0))
  nbKeepBegin(ix, iw) : nfEditLineDraw(*S, *f, ix + Neon_S(4.0), Y + (H - lh) * 0.5, lh, 1.0, Placeholder, 0.7) : nbKeepEnd()
  nfScissorPop()

  ; The suggestions stay open while the bar has the keyboard; NeonF_OverlayEnd draws them
  If focused And Suggestions <> ""
    If nfSearchPop\ID <> ID : nfSuggestReset(@nfSearchPop) : nfSearchPop\ID = ID : EndIf
    If nfEdChanged : nfSearchPop\Shut = #False : nfSearchPop\Hi = -1 : nfSearchPop\Scroll = 0 : EndIf
    If submitted : nfSearchPop\Shut = #True : EndIf
    nfSearchPop\Open = Bool(Not nfSearchPop\Shut) : nfSearchPop\Seen = #True
    nfSearchPop\X = X : nfSearchPop\Y = Y : nfSearchPop\W = W : nfSearchPop\H = H
    nfSearchPop\Options = Suggestions
    nfSearchPop\Text = *Query
  ElseIf nfSearchPop\ID = ID
    nfSearchPop\Open = #False : nfSearchPop\Shut = #False : nfSearchPop\Hi = -1 : nfSearchPop\Scroll = 0
  EndIf
  ProcedureReturn Bool(submitted Or picked)
EndProcedure

; ----------------------------------------------------------------------------
; STEPPER (Multi-step progress bar)
; ----------------------------------------------------------------------------
Procedure.i NeonF_Stepper(ID.i, X.f, Y.f, W.f, H.f, Steps.s, ActiveStep.i, Clickable.b = #True)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected count.i = CountString(Steps, "|") + 1
  If count < 1 : ProcedureReturn ActiveStep : EndIf
  If ActiveStep < 0 : ActiveStep = 0 : ElseIf ActiveStep >= count : ActiveStep = count - 1 : EndIf

  Protected *f.GLFont = *Neon_FontSmall : If Not *f : *f = *Neon_FontUI : EndIf
  Protected lh.f = Neon_S(14.0) : If *f : lh = *f\LineHeight : EndIf
  Protected circR.f = Neon_S(14.0)
  Protected cy.f = Y + circR + Neon_S(4.0)
  Protected padX.f = nfMax(W / (count * 2.0), circR + Neon_S(10.0))
  Protected spanW.f = nfMax(W - padX * 2.0, 1.0)
  Protected result.i = ActiveStep
  Protected i.i, cx.f, nextCX.f, lbl.s, over.b, hotKey.i

  ; Connectors behind circles
  For i = 0 To count - 2
    cx = X + padX + (i * spanW) / nfMax(count - 1, 1)
    nextCX = X + padX + ((i + 1) * spanW) / nfMax(count - 1, 1)
    Protected lx1.f = cx + circR + Neon_S(6.0), lx2.f = nextCX - circR - Neon_S(6.0)
    If lx2 > lx1
      If i < ActiveStep
        NeonF_Segment(lx1, cy, lx2, cy, Neon_S(3.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
      Else
        NeonF_Segment(lx1, cy, lx2, cy, Neon_S(2.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.8)
      EndIf
    EndIf
  Next

  ; Step circles + labels
  For i = 0 To count - 1
    If count = 1 : cx = X + W * 0.5 : Else : cx = X + padX + (i * spanW) / (count - 1) : EndIf
    lbl = StringField(Steps, i + 1, "|")
    hotKey = Neon_HotKey(44, ID, i)
    over = Bool(Clickable And nfCanHit(cx - circR - Neon_S(12.0), Y, (circR + Neon_S(12.0)) * 2.0, H))
    If Clickable And Not NeonF_OverlayBlocksMouse()
      nfZone(cx - circR - Neon_S(12.0), Y, (circR + Neon_S(12.0)) * 2.0, H, hotKey)
    EndIf
    If over And Neon_MouseClicked : result = i : EndIf
    If i < ActiveStep : nfAccNextHelp = nfIconName(#NEONF_ICON_CHECK) : EndIf
    nfSay(#NEONF_ROLE_TAB, lbl, cx - circR - Neon_S(12.0), Y, (circR + Neon_S(12.0)) * 2.0, H, hotKey * Bool(Clickable), nfSayIf(Bool(i = ActiveStep), #NEONF_IS_SELECTED))
    nfSayPlace(i + 1, count)

    If i < ActiveStep
      NeonF_Circle(cx, cy, circR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
      NeonF_Icon(#NEONF_ICON_CHECK, cx, cy, circR * 1.1, *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB)
    ElseIf i = ActiveStep
      NeonF_Circle(cx, cy, circR + Neon_S(4.0), *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 0.22)
      NeonF_Circle(cx, cy, circR, *T\PrimaryR, *T\PrimaryG, *T\PrimaryB, 1.0)
      Neon_TextCentre(*f, cx - circR, circR * 2.0, cy - lh * 0.5, Str(i + 1), *T\OnPrimaryR, *T\OnPrimaryG, *T\OnPrimaryB)
    Else
      NeonF_Circle(cx, cy, circR, *T\SurfaceHighR, *T\SurfaceHighG, *T\SurfaceHighB, 1.0)
      NeonF_Ring(cx, cy, circR, Neon_S(1.4), *T\OutlineR, *T\OutlineG, *T\OutlineB, 1.0)
      Neon_TextCentre(*f, cx - circR, circR * 2.0, cy - lh * 0.5, Str(i + 1), *T\OnSurfaceVarR, *T\OnSurfaceVarG, *T\OnSurfaceVarB)
    EndIf

    Protected tr.f = *T\OnSurfaceVarR, tg.f = *T\OnSurfaceVarG, tb.f = *T\OnSurfaceVarB
    If i <= ActiveStep : tr = *T\OnSurfaceR : tg = *T\OnSurfaceG : tb = *T\OnSurfaceB : EndIf
    Protected maxLblW.f = W / count - Neon_S(8.0)
    Neon_TextCentre(*f, cx - maxLblW * 0.5, maxLblW, cy + circR + Neon_S(6.0), Neon_FitText(*f, lbl, maxLblW), tr, tg, tb)
  Next
  ProcedureReturn result
EndProcedure

; ----------------------------------------------------------------------------
; SNACKBAR / TOAST (Deferred floating notification with auto-dismiss)
; ----------------------------------------------------------------------------
Procedure NeonF_SnackBarShow(Message.s, ActionLabel.s = "", Duration.f = 3.5, Style.i = #NEONF_BADGE_PRIMARY)
  nfSnack\Active = #True
  nfSnack\Message = Message
  nfSnack\ActionLabel = ActionLabel
  nfSnack\Duration = nfMax(Duration, 0.4)
  nfSnack\Age = 0.0
  nfSnack\Style = Style
  nfSnack\ActionFired = #False
  nfAccAnnounce(nfSayJoin(Message, ActionLabel))
  Neon_AnimationActive = #True
EndProcedure

Procedure.b NeonF_SnackBarAction()
  If nfSnack\ActionFired
    nfSnack\ActionFired = #False
    ProcedureReturn #True
  EndIf
  ProcedureReturn #False
EndProcedure

; ----------------------------------------------------------------------------
; TOOLTIP (Hover dwell timer + deferred rounded popup)
; ----------------------------------------------------------------------------
Procedure NeonF_Tooltip(Key.s, X.f, Y.f, W.f, H.f, Text.s, DelaySec.f = 0.45)
  If Text = "" : ProcedureReturn : EndIf
  nfSayTip(X, Y, W, H, Text)
  If nfCanHit(X, Y, W, H)
    If nfTip\HoverKey <> Key
      nfTip\HoverKey = Key
      nfTip\HoverTime = nfClamp(Neon_DeltaTime, 0.0, 0.05)
    Else
      nfTip\HoverTime + nfClamp(Neon_DeltaTime, 0.0, 0.05)
    EndIf
    If nfTip\HoverTime >= DelaySec
      nfTip\Pending = #True
      nfTip\Text = Text
      nfTip\X = X + W * 0.5
      nfTip\Y = Y
    Else
      Neon_AnimationActive = #True
    EndIf
  ElseIf nfTip\HoverKey = Key
    nfTip\HoverKey = ""
    nfTip\HoverTime = 0.0
  EndIf
EndProcedure

; ----------------------------------------------------------------------------
; BOTTOM SHEET (Curved top-corner sliding sheet with drag handle pill)
; ----------------------------------------------------------------------------
Procedure.b NeonF_BottomSheetBegin(ID.i, *Open.Integer, Height.f = -1.0, Title.s = "", Modal.b = #True)
  If Not *Open : ProcedureReturn #False : EndIf
  If Height < 0.0 : Height = Neon_S(260.0) : EndIf
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected key.s = Str(ID)
  Protected isOpenNow.b = Bool(*Open\i <> 0)
  Protected wasOpen.b = Bool(nfSheetPrevOpen(key) <> 0)
  Protected justOpened.b = Bool(isOpenNow And Not wasOpen)
  nfSheetPrevOpen(key) = isOpenNow

  Protected target.f = isOpenNow
  Protected slide.f = Neon_Animate("nfsht:" + key, target, 18.0, target)
  If slide <= 0.01 And Not isOpenNow : ProcedureReturn #False : EndIf

  Protected sw.f = nfMin(Util_BaseWidth - Neon_S(48.0), Neon_S(680.0))
  Protected sh.f = nfMin(Height, Util_BaseHeight * 0.82)
  Protected sx.f = (Util_BaseWidth - sw) * 0.5
  Protected sy.f = Util_BaseHeight - sh * slide
  Protected rad.f = Neon_S(*T\RadiusExtraLarge)

  nfSheetOpen = #True
  If Modal : nfSheetBlock = #True : EndIf
  *nfSheetOpenPtr = *Open
  NeonF_SheetX = sx : NeonF_SheetY = sy : NeonF_SheetW = sw : NeonF_SheetH = sh

  If isOpenNow And Modal And Not justOpened
    If Neon_KeyCode = #PB_Shortcut_Escape
      *Open\i = 0 : nfSheetPrevOpen(key) = 0 : Neon_KeyCode = 0
    ElseIf Neon_MouseClicked And Not Neon_Hit(sx, sy, sw, sh)
      *Open\i = 0 : nfSheetPrevOpen(key) = 0
    EndIf
  EndIf

  If Modal
    NeonF_RoundRect(0.0, 0.0, Util_BaseWidth, Util_BaseHeight, 0.0, 0.0, 0.0, 0.0, *T\ScrimAlpha * slide)
  EndIf
  NeonF_Shadow(sx, sy, sw, sh, rad, 5.0 * slide)
  NeonF_RoundRect4(sx, sy, sw, sh, rad, rad, 0.0, 0.0, *T\SurfaceLowR, *T\SurfaceLowG, *T\SurfaceLowB, 1.0)
  NeonF_RoundBorder4(sx, sy, sw, sh, rad, rad, 0.0, 0.0, Neon_S(1.0), *T\OutlineVarR, *T\OutlineVarG, *T\OutlineVarB, 0.5)

  ; Material 3 drag handle pill
  Protected hw.f = Neon_S(36.0), hh.f = Neon_S(4.0)
  NeonF_RoundRect(sx + (sw - hw) * 0.5, sy + Neon_S(10.0), hw, hh, hh * 0.5,
                  *T\OutlineR, *T\OutlineG, *T\OutlineB, 0.65)

  nfSayBegin(#NEONF_ROLE_DIALOG, Title, sx, sy, sw, sh, Modal)
  If Title <> ""
    Protected *fb.GLFont = *Neon_FontBold : If Not *fb : *fb = *Neon_FontUI : EndIf
    Neon_Text(*fb, sx + Neon_S(24.0), sy + Neon_S(24.0), Neon_FitText(*fb, Title, sw - Neon_S(48.0)),
              *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  EndIf
  ProcedureReturn #True
EndProcedure

Procedure NeonF_BottomSheetEnd()
  If nfSheetOpen : nfSayEnd() : EndIf
  nfSheetOpen = #False
  *nfSheetOpenPtr = 0
EndProcedure

; ----------------------------------------------------------------------------
; BANNER (Inline curved info / warning / error / success strip)
; ----------------------------------------------------------------------------
Procedure.b NeonF_Banner(X.f, Y.f, W.f, H.f, Message.s, Style.i = #NEONF_BADGE_PRIMARY, ActionLabel.s = "", *Dismissed.Integer = 0)
  nfEnsureTheme()
  Protected *T.NeonFTheme = @NeonF_Theme
  If *Dismissed : *Dismissed\i = #False : EndIf
  Protected rad.f = Neon_S(*T\RadiusMedium)
  Protected acR.f = *T\PrimaryR, acG.f = *T\PrimaryG, acB.f = *T\PrimaryB
  Protected ico.i = #NEONF_ICON_INFO

  Select Style
    Case #NEONF_BADGE_SUCCESS
      acR = *T\SuccessR : acG = *T\SuccessG : acB = *T\SuccessB : ico = #NEONF_ICON_CHECK
    Case #NEONF_BADGE_WARNING
      acR = *T\WarningR : acG = *T\WarningG : acB = *T\WarningB : ico = #NEONF_ICON_WARNING
    Case #NEONF_BADGE_ERROR
      acR = *T\ErrorR : acG = *T\ErrorG : acB = *T\ErrorB : ico = #NEONF_ICON_WARNING
  EndSelect

  NeonF_RoundRect(X, Y, W, H, rad, *T\SurfaceContR, *T\SurfaceContG, *T\SurfaceContB, 1.0)
  NeonF_RoundRect(X, Y, W, H, rad, acR, acG, acB, 0.14)
  NeonF_RoundBorder(X, Y, W, H, rad, Neon_S(1.1), acR, acG, acB, 0.55)
  NeonF_Icon(ico, X + Neon_S(22.0), Y + H * 0.5, Neon_S(18.0), acR, acG, acB)

  Protected rightX.f = X + W - Neon_S(10.0)
  Protected actionHit.b = #False
  If *Dismissed
    Protected cs.f = Neon_S(28.0)
    rightX - cs
    If NeonF_IconButton(rightX, Y + (H - cs) * 0.5, cs, #NEONF_ICON_CLOSE, #False, #NEONF_BTN_TEXT)
      *Dismissed\i = #True
    EndIf
    rightX - Neon_S(6.0)
  EndIf
  If ActionLabel <> ""
    Protected *f.GLFont = *Neon_FontUI
    Protected aw.f = Neon_S(72.0) : If *f : aw = nfMax(Neon_TextWidth(*f, ActionLabel) + Neon_S(24.0), Neon_S(64.0)) : EndIf
    Protected ah.f = nfMin(H - Neon_S(10.0), Neon_S(32.0))
    rightX - aw
    If NeonF_Button(rightX, Y + (H - ah) * 0.5, aw, ah, ActionLabel, #NEONF_BTN_TEXT)
      actionHit = #True
    EndIf
    rightX - Neon_S(8.0)
  EndIf

  Protected *fu.GLFont = *Neon_FontUI
  Protected lh.f = Neon_S(16.0) : If *fu : lh = *fu\LineHeight : EndIf
  Protected tx.f = X + Neon_S(42.0)
  Neon_Text(*fu, tx, Y + (H - lh) * 0.5, Neon_FitText(*fu, Message, nfMax(rightX - tx, Neon_S(24.0))),
            *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB)
  ProcedureReturn actionHit
EndProcedure

; ----------------------------------------------------------------------------
; OVERLAY FLUSH HOOK (Called at end of NeonF_OverlayEnd)
; ----------------------------------------------------------------------------
Procedure nfOverlayFlushNav()
  Protected *T.NeonFTheme = @NeonF_Theme
  Protected dt.f = nfClamp(Neon_DeltaTime, 0.0, 0.05)

  nfDrawerBlockLast = nfDrawerBlock : nfDrawerBlock = #False
  nfSheetBlockLast  = nfSheetBlock  : nfSheetBlock  = #False
  nfEditMenuDraw()
  ; a menu whose NeonF_PopupBegin is no longer called would hold the pointer for good
  If nfPop\Seen : nfPop\Missed = 0 : Else : nfPop\Missed + 1 : EndIf
  nfPop\Seen = #False
  If nfPop\Open And nfPop\Missed >= 3 : nfPop\Open = #False : EndIf
  nfPop\BlockLast   = nfPop\Open

  ; 1. SearchBar suggestions popup
  nfSuggestFlush(@nfSearchPop, 56, 6)

  ; 2. SnackBar / Toast
  If nfSnack\Active
    nfSnack\Age + dt
    If nfSnack\Age >= nfSnack\Duration
      nfSnack\Active = #False
    Else
      Neon_AnimationActive = #True
      Protected fadeIn.f  = nfClamp(nfSnack\Age / 0.18, 0.0, 1.0)
      Protected fadeOut.f = nfClamp((nfSnack\Duration - nfSnack\Age) / 0.25, 0.0, 1.0)
      Protected visA.f    = nfMin(fadeIn, fadeOut)
      Protected *fsn.GLFont = *Neon_FontUI
      Protected slh.f = Neon_S(16.0) : If *fsn : slh = *fsn\LineHeight : EndIf
      Protected msgW.f = Neon_S(180.0) : If *fsn : msgW = Neon_TextWidth(*fsn, nfSnack\Message) : EndIf
      Protected actW.f = 0.0
      If nfSnack\ActionLabel <> ""
        actW = Neon_S(68.0) : If *fsn : actW = nfMax(Neon_TextWidth(*fsn, nfSnack\ActionLabel) + Neon_S(20.0), Neon_S(56.0)) : EndIf
      EndIf
      Protected snW.f = nfClamp(msgW + actW + Neon_S(44.0), Neon_S(220.0), Util_BaseWidth - Neon_S(48.0))
      Protected snH.f = Neon_S(46.0)
      Protected snX.f = (Util_BaseWidth - snW) * 0.5
      Protected snY.f = Util_BaseHeight - snH - Neon_S(22.0) + (1.0 - visA) * Neon_S(16.0)
      Protected snRad.f = Neon_S(*T\RadiusMedium)

      ; Inverse surface for crisp snackbar contrast
      Protected bgR.f = *T\OnSurfaceR, bgG.f = *T\OnSurfaceG, bgB.f = *T\OnSurfaceB
      Protected fgR.f = *T\SurfaceR, fgG.f = *T\SurfaceG, fgB.f = *T\SurfaceB
      If nfSnack\Style = #NEONF_BADGE_ERROR
        bgR = *T\ErrorR : bgG = *T\ErrorG : bgB = *T\ErrorB
        fgR = *T\OnErrorR : fgG = *T\OnErrorG : fgB = *T\OnErrorB
      ElseIf nfSnack\Style = #NEONF_BADGE_SUCCESS
        bgR = *T\SuccessR : bgG = *T\SuccessG : bgB = *T\SuccessB
        fgR = *T\OnPrimaryR : fgG = *T\OnPrimaryG : fgB = *T\OnPrimaryB
      EndIf

      NeonF_Shadow(snX, snY, snW, snH, snRad, 4.0 * visA)
      NeonF_RoundRect(snX, snY, snW, snH, snRad, bgR, bgG, bgB, 0.96 * visA)
      Neon_Text(*fsn, snX + Neon_S(16.0), snY + (snH - slh) * 0.5,
                Neon_FitText(*fsn, nfSnack\Message, snW - actW - Neon_S(32.0)), fgR, fgG, fgB, visA)

      nfSay(#NEONF_ROLE_TEXT, nfSnack\Message, snX, snY, snW, snH, 0, 0, "", #True)
      If nfSnack\ActionLabel <> ""
        Protected abX.f = snX + snW - actW - Neon_S(8.0), abY.f = snY + Neon_S(7.0), abH.f = snH - Neon_S(14.0)
        Protected abOver.b = Neon_Hit(abX, abY, actW, abH)
        nfZone(abX, abY, actW, abH, Neon_HotKey(58, 0, 0))
        nfSay(#NEONF_ROLE_BUTTON, nfSnack\ActionLabel, abX, abY, actW, abH, Neon_HotKey(58, 0, 0), 0, "", #True)
        If abOver
          NeonF_RoundRect(abX, abY, actW, abH, abH * 0.5, fgR, fgG, fgB, 0.16 * visA)
          If Neon_MouseClicked
            nfSnack\ActionFired = #True
            nfSnack\Active = #False
          EndIf
        EndIf
        ; the bar is light on a dark theme and dark on a light one: the action takes the accent that stands out from it
        Protected acR.f = *T\PrimaryContR, acG.f = *T\PrimaryContG, acB.f = *T\PrimaryContB
        If Abs(nfLuma(acR, acG, acB) - nfLuma(bgR, bgG, bgB)) < 0.40 : acR = fgR : acG = fgG : acB = fgB : EndIf
        Neon_TextCentre(*fsn, abX, actW, abY + (abH - slh) * 0.5, nfSnack\ActionLabel, acR, acG, acB, visA)
      EndIf
    EndIf
  EndIf

  ; 3. Deferred Tooltip (topmost)
  If nfTip\Pending
    Protected *ft.GLFont = *Neon_FontSmall : If Not *ft : *ft = *Neon_FontUI : EndIf
    Protected tlh.f = Neon_S(14.0), tw.f = Neon_S(60.0)
    If *ft : tlh = *ft\LineHeight : tw = Neon_TextWidth(*ft, nfTip\Text) : EndIf
    Protected tipW.f = tw + Neon_S(18.0), tipH.f = tlh + Neon_S(10.0)
    Protected tipX.f = nfClamp(nfTip\X - tipW * 0.5, Neon_S(6.0), Util_BaseWidth - tipW - Neon_S(6.0))
    Protected tipY.f = nfTip\Y - tipH - Neon_S(8.0)
    If tipY < Neon_S(6.0) : tipY = nfTip\Y + Neon_S(34.0) : EndIf
    NeonF_Shadow(tipX, tipY, tipW, tipH, Neon_S(6.0), 2.5)
    NeonF_RoundRect(tipX, tipY, tipW, tipH, Neon_S(6.0), *T\OnSurfaceR, *T\OnSurfaceG, *T\OnSurfaceB, 0.94)
    Neon_TextCentre(*ft, tipX, tipW, tipY + (tipH - tlh) * 0.5, nfTip\Text, *T\SurfaceR, *T\SurfaceG, *T\SurfaceB)
    nfTip\Pending = #False
  EndIf
EndProcedure
