EnableFloatingPoint
XIncludeFile "Zentaji/Board/console.pbi"
XIncludeFile "Zentaji/Forge/file_abi.pbi"
XIncludeFile "Anvil/Hal/hal.pbi"
XIncludeFile "Anvil/Core/format.pbi"
XIncludeFile "Zentaji/Board/memory.pbi"
XIncludeFile "Anvil/Core/memrange.pbi"
XIncludeFile "Zentaji/Board/prompt_idle.pbi"
XIncludeFile "Zentaji/Board/graphics_queue.pbi"
XIncludeFile "Anvil/Graphics/neon_frontend.pbi"
XIncludeFile "Anvil/Graphics/neon_lifecycle_absent.pbi"
XIncludeFile "Anvil/Graphics/neon_colour.pbi"
XIncludeFile "Anvil/Graphics/neon_atlas_raster.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_api.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv_fixtures.pbi"
XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_backend.pbi"
#ANVIL_VULKAN_BACKEND=3
XIncludeFile "Anvil/Graphics/Vulkan/vk_backend_select.pbi"
XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_present.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_chrome.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_lifecycle.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_port.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_font_port.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_sprite_port.pbi"
; Existing immutable data asset only; no Pi 4 hardware module is included.
XIncludeFile "RaspberryPi4/Monitor/anvil_boot_ttf.pi4"

XIncludeFile "Zentaji/Board/neon_surface.pbi"
XIncludeFile "Zentaji/Board/neon_resize.pbi"
XIncludeFile "Anvil/Graphics/anvil_logo.pbi"
XIncludeFile "Anvil/Core/build_identity.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_banner.pbi"
XIncludeFile "Anvil/Graphics/banner_glint.pbi"
XIncludeFile "Anvil/Core/font_cmd.pbi"
XIncludeFile "Anvil/Core/font_boot_embedded.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_resident_state.pbi"

#ZNG_FORGE_PAYLOAD=3
XIncludeFile "Anvil/Core/screen_scale.pbi"
Global zngScale.i=1,zngFontLineHeight.i
Global zngUp.i,zngFault.i,zngLineHeight.i,zngSuspended.i
Global zngFont.NeonVkPortFontRef
Global Dim zngPrintable.a[96]
#ZNG_CONSOLE_TOP=128
Global zngBanner.NeonVkBannerArgs
Global zngBlanked.i
; A live GPU can still be compiling its first pipeline when UART is ready.
#ZNG_FIRST_FRAME_STALL_US=30000000
; Accumulate completed resident console frames. GPU and display times include
; the interval until the guest observes the completion. No timer-driven redraw.
#ZNG_FRAME_BANNER=1
#ZNG_FRAME_PARTIAL=2
#ZNG_FRAME_FULL=3
Structure ZentajiFrameTotals
 count.i
 build.i
 draw.i
 present.i
EndStructure
Global Dim zngStats.ZentajiFrameTotals[4]
Global zngStatsSince.i,zngFrameKind.i,zngBuildStart.i,zngSubmitStart.i,zngPresentStart.i
Global zngLastDrawWait.i,zngFirstFrameComplete.i
Global zngFrameBands.q=-1 ; the display bands this frame changes, -1 = the whole picture
Global zngPresented.i,zngPainting.i,zngCursorRow.i=-1,zngCursorPen.i
Global zngClockSecond.i=-2,zngClockDirty.i
Global zngGlintPhase.i=-1,zngGlintTime.q,zngGlintDirty.i
Global Dim zngClockText.a[128]
Global Dim zngClear.l[4]
Global Dim zngAtlas.a[#NEON_ATLAS_MAXBYTES]
Global Dim zngUV.a[4096]
Global Dim zngBitmap.a[95*16]
Global Dim zngRow.a[514]
Global Dim zngRun.a[514]
Global Dim zngPair.a[3]

; The shared grid wraps with the same pair positioning used by Neon text.
; No separate terminal model or rasterizer lives in this board adapter.
Procedure.i zngMeasureAdvance(previous.i,current.i)
 Protected single.i,total.i
 zngPair[0]=current : zngPair[1]=0
 single=NeonVkChromeMeasureWidthControls(zngFont\face,@zngPair[0],0,1)
 If previous<32 : ProcedureReturn single : EndIf
 zngPair[0]=previous
 total=NeonVkChromeMeasureWidthControls(zngFont\face,@zngPair[0],0,1)
 zngPair[1]=current : zngPair[2]=0
 ProcedureReturn NeonVkChromeMeasureWidthControls(zngFont\face,@zngPair[0],0,1)-total
EndProcedure

; The console asks this for every character it is given, and a measurement lays the text out three times. Each pair
; of printable characters is measured once for the face and size in use. An entry is twice the advance plus one, so
; zero means not measured yet.
Global Dim zngAdvances.l[9216] ; 96*96: the character before (row 0: none), this character
Global zngAdvanceSlot.i=-1,zngAdvanceGeneration.i,zngAdvancePixels.i
Procedure.i ScreenProportionalAdvance(previous.i,current.i)
 Protected at.i,known.i,advance.i
 If current<32 Or current>126 : ProcedureReturn 0 : EndIf
 If previous<32 Or previous>126 : previous=31 : EndIf
 If zngAdvanceSlot<>zngFont\slot Or zngAdvanceGeneration<>zngFont\generation Or zngAdvancePixels<>zngFont\pixelHeight
  For at=0 To 9215 : zngAdvances[at]=0 : Next
  zngAdvanceSlot=zngFont\slot : zngAdvanceGeneration=zngFont\generation : zngAdvancePixels=zngFont\pixelHeight
 EndIf
 at=(previous-31)*96+current-31
 known=zngAdvances[at]
 If known<>0 : ProcedureReturn (known-1)/2 : EndIf
 advance=zngMeasureAdvance(previous,current)
 ; Another face may be selected at this moment: that answer is not the console's.
 If AnvilTrueTypeSlotSelected()=zngFont\slot And AnvilTrueTypeSlotGeneration(zngFont\slot)=zngFont\generation And NeonVkChromeFontPixelHeight(zngFont\face)=zngFont\pixelHeight And AnvilTrueTypeSlotParserBound()<>0
  zngAdvances[at]=advance*2+1
 EndIf
 ProcedureReturn advance
EndProcedure
XIncludeFile "Anvil/Core/console_grid.pbi"
XIncludeFile "Zentaji/Board/forge_canvas.pbi"
XIncludeFile "Zentaji/Board/touch_keyboard.pbi"
Global Dim zngRows.a[#CON_MAXROWS]

; Where the run that begins at col starts: a line's width is the sum of its characters' advances, the same sum the
; grid wraps by.
Procedure.i zngRunX(row.i,col.i)
 Protected i.i,x.i,cell.i,previous.i
 If col=0 : ProcedureReturn 0 : EndIf
 For i=0 To col
  cell=ConGridCell(row,i) : x=x+ScreenProportionalAdvance(previous,cell) : previous=cell
 Next
 ProcedureReturn x-ScreenProportionalAdvance(0,cell)
EndProcedure
; The caption owner guarantees at most127 bytes. Keep a stable copy through
; preparation/submission: nested idle services must not change warmed text.
; A second transition asks the shared pump for work without marking text rows.
Procedure.i zngClockPoll()
 Protected seconds.i,*text,i.i,changed.i,length.i
 If zngPainting<>0 : ProcedureReturn 1 : EndIf
 seconds=WallClockNow()
 If seconds=zngClockSecond : ProcedureReturn 1 : EndIf
 *text=WallClockCaption()
 While length<128 And PeekA(*text+length)<>0 : length=length+1 : Wend
 If length>=128 : ProcedureReturn 0 : EndIf
 For i=0 To length
  If zngClockText[i]<>PeekA(*text+i) : changed=1 : EndIf
 Next
 For i=0 To length : zngClockText[i]=PeekA(*text+i) : Next
 zngClockSecond=seconds
 If changed<>0 : zngClockDirty=1 : gConDirty=1 : EndIf
 ProcedureReturn 1
EndProcedure

; The same service-driven eight-step glint used by the Pi4 banner. No
; private animation loop: the ordinary timer/WFI prompt pump advances it.
Procedure zngGlintPoll()
 Protected now.q
 If zngPainting<>0 : ProcedureReturn : EndIf
 now=HwMicros()
 If zngGlintPhase>=0 And now>=zngGlintTime And now-zngGlintTime<#BANNER_ANIM_MS*1000 : ProcedureReturn : EndIf
 zngGlintPhase=zngGlintPhase+1
 If zngGlintPhase>=#BANNER_ANIM_PHASES : zngGlintPhase=0 : EndIf
 zngGlintTime=now : zngGlintDirty=1 : gConDirty=1
 zngBanner\glintActive=1
 zngBanner\glintX=BannerGlintX(zngGlintPhase) : zngBanner\glintY=BannerGlintY(zngGlintPhase)
EndProcedure
; Use Anvil's existing banner composition and immutable logo, not an app UI.
; Warm all title/caption glyphs while idle; drawing inside a frame never rasterizes.
Procedure.i zngBannerPrepare()
 zngBanner\width=nvcLogicalW : zngBanner\height=nvcLogicalH
 zngBanner\logoWidth=#ANVIL_PIC_W : zngBanner\logoHeight=#ANVIL_PIC_H
 zngBanner\platformText="bare-metal monitor   -   Zentaji   -   Zentaji64"
 zngBanner\buildText=AnvilBuildLabel(#ANVIL_BUILD,#ANVIL_BUILD_DATE,#ANVIL_BUILD_TIME)
 zngBanner\clockText=@zngClockText[0]
 If NeonVkChromeFontSelect(#ANVIL_TTS_BOOT_SLOT,AnvilTrueTypeSlotGeneration(#ANVIL_TTS_BOOT_SLOT),#NEON_FONT_SMALL,16)<>0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeFontHeightSet(#NEON_FONT_BOLD,48)<>0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeFontHeightSet(#NEON_FONT_SMALL,16)<>0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeWarmTrueTypeText(48,"PureMetal Forge")<0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeWarmTrueTypeText(16,zngBanner\platformText)<0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeWarmTrueTypeText(16,zngBanner\buildText)<0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeWarmTrueTypeText(16,zngBanner\clockText)<0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeWarmTrueTypeText(16,"A N V I L")<0 : ProcedureReturn 0 : EndIf
 ProcedureReturn 1
EndProcedure
; THE ROWS AS FEW DRAWS. Each draw is a round trip through the graphics queue, so a frame clears its rows with one
; draw and puts all text of one colour in one more, however many rows changed. That needs every letter to stay
; inside its row (the rows of one draw share a scissor) and the font's own size; another face or a scaled console
; is drawn row by row. All printable letters are made ready here, before the first of them is typed.
Global zngInkSlot.i=-1,zngInkGeneration.i,zngInkPixels.i,zngInkHeight.i,zngInkFits.i,zngAscent.i
Global Dim zngLayGlyph.i[514]
Global Dim zngLayX.i[514]
Global Dim zngLayY.i[514]
Global Dim zngLayAdvance.i[514]
Procedure.i zngInkCheck()
 Protected i.i,entry.i,units.i,top.i,glyph.i
 If zngInkSlot=zngFont\slot And zngInkGeneration=zngFont\generation And zngInkPixels=zngFont\pixelHeight And zngInkHeight=zngLineHeight : ProcedureReturn 1 : EndIf
 If NeonVkPortFontWarm(@zngFont,@zngPrintable[0])<>0 : ProcedureReturn 0 : EndIf
 units=AnvilTrueTypeUnitsPerEm() : If units<1 : ProcedureReturn 0 : EndIf
 zngAscent=(AnvilTrueTypeAscender()*zngFont\pixelHeight)/units : zngInkFits=1
 For i=0 To 94
  glyph=AnvilTrueTypeGlyphForCodepoint(32+i)
  entry=nvcTTCacheFind(zngFont\slot,zngFont\generation,zngFont\pixelHeight,glyph)
  If entry<0 : zngInkFits=0 : Break : EndIf
  top=zngAscent-nvcTTBearingY[entry]
  If nvcTTH[entry]>0 And (top<0 Or top+nvcTTH[entry]>zngLineHeight) : zngInkFits=0 : EndIf
 Next
 zngInkSlot=zngFont\slot : zngInkGeneration=zngFont\generation : zngInkPixels=zngFont\pixelHeight : zngInkHeight=zngLineHeight
 ProcedureReturn 1
EndProcedure

; 1 drawn, 0 refused. The caller has warmed the rows' text and selected the face.
Procedure.i zngPaintRows(full.i,letters.i)
 Protected rows.i=ConGridRows(),cols.i=ConGridCols(),row.i,first.i,col.i,count.i,ink.i,prompt.i,i.i
 Protected length.i,glyphs.i,lines.i,measured.i,x.i,baseline.i,colour.i
 If full=0
  NeonVkChromeScissorSet(0,#ZNG_CONSOLE_TOP,nvcLogicalW,rows*zngLineHeight)
  If NeonVkChromeBoxBatchBegin()<>0 : ProcedureReturn 0 : EndIf
  While row<rows
   first=row
   While row<rows
    If zngRows[row]=0 : Break : EndIf
    row=row+1
   Wend
   If row>first
    If NeonVkChromeBox(0,#ZNG_CONSOLE_TOP+first*zngLineHeight,nvcLogicalW,(row-first)*zngLineHeight,Neon_RGB(6,9,14))<>0 : ProcedureReturn 0 : EndIf
   Else
    row=row+1
   EndIf
  Wend
  If NeonVkChromeBoxBatchEnd()<>0 : ProcedureReturn 0 : EndIf
 EndIf
 If NeonVkChromeGridBatchBegin()<>0 Or NeonVkChromeGridBatchReserve(letters,2)<>0 : ProcedureReturn 0 : EndIf
 For prompt=0 To 1
  For row=0 To rows-1
   If zngRows[row]=0 : Continue : EndIf
   baseline=#ZNG_CONSOLE_TOP+row*zngLineHeight+zngAscent : col=0
   While col<cols
    ink=Bool(ConGridCellStyle(row,col)=#UART_SCREEN_STYLE_PROMPT)
    count=ConGridStyleRunText(row,col,@zngRun[0])
    If count<1 : ProcedureReturn 0 : EndIf
    If ink=prompt And zngRun[0]<>0
     length=0
     While zngRun[length]<>0 : length=length+1 : Wend
     If AnvilTrueTypeLayoutUtf8Controls(@zngRun[0],length,zngFont\pixelHeight,0,zngFont\pixelHeight+2,@zngLayGlyph[0],@zngLayX[0],@zngLayY[0],@zngLayAdvance[0],#ANVIL_TTL_ALIGN_LEFT,513,@glyphs,@lines,@measured,zngFont\fixedAdvanceQ16,zngFont\controlMode)=0 : ProcedureReturn 0 : EndIf
     ; The nearest whole pixel, as the port's snapped text.
     x=8*65536+zngRunX(row,col)+32768
     For i=0 To glyphs-1
      If NeonVkChromeGridGlyphAppendPositioned(zngLayGlyph[i],zngFont\pixelHeight,x+zngLayX[i],baseline,zngLayY[i])<>0 : ProcedureReturn 0 : EndIf
     Next
    EndIf
    col=col+count
   Wend
  Next
  colour=NeonVkPortColour(0.85,0.87,0.91,1.0)
  If prompt<>0 : colour=NeonVkPortColour(0.35,0.85,0.95,1.0) : EndIf
  If NeonVkChromeGridBatchFlush(colour)<>0 : ProcedureReturn 0 : EndIf
 Next
 If NeonVkChromeGridBatchEnd()<>0 : ProcedureReturn 0 : EndIf
 If full=0 : NeonVkChromeScissorClear() : EndIf
 ProcedureReturn 1
EndProcedure
; The first frame clears the attachment and draws the shared header. Later
; transactions LOAD that completed attachment, clear/repaint only dirty rows,
; and retain every other pixel. Cursor movement restores both its old and new
; rows so deleting text or moving over ink cannot leave a trail. The bundled
;16-pixel face fits the measured line box; each dirty row is restored in full.
; This is the same public Chrome transaction layer used by the Pi4 monitor.
;
; THE REFRESH RATE IS NOT THE CONSOLE'S CLOCK. A picture that has been copied to its plane waits there for the refresh
; by itself. A letter typed meanwhile is drawn at once; only its own copy has to wait until the plane before it is on
; the screen, so no key ever waits for two refreshes.
Global zngSent.i,zngSentAt.q,zngSentStart.i,zngSentKind.i,zngSentBuild.i,zngSentDraw.i
; 1 the last picture is on the screen (or there is none), 0 it waits for the refresh, -1 it was lost.
Procedure.i zngSettle()
 Protected rc.i,now.q
 If zngSent=0 : ProcedureReturn 1 : EndIf
 rc=ZentajiGraphicsDisplayLatched()
 If rc=0
  now=HwMicros()
  If now<zngSentAt Or now-zngSentAt>=250000 : rc=-1 : EndIf
 ElseIf rc=1
  zngSent=0
  zngPresented=1 : zngFirstFrameComplete=1
  If zngSentKind<>0
   zngStats[zngSentKind]\count=zngStats[zngSentKind]\count+1
   zngStats[zngSentKind]\build=zngStats[zngSentKind]\build+zngSentBuild
   zngStats[zngSentKind]\draw=zngStats[zngSentKind]\draw+zngSentDraw
   zngStats[zngSentKind]\present=zngStats[zngSentKind]\present+(Ticks()-zngSentStart)
  EndIf
 EndIf
 If rc<0 : zngFault=7 : EndIf
 ProcedureReturn rc
EndProcedure

; 1 the console may draw (or no frame), 0 still pending, -1 failed.
Procedure.i zngRetireFrame(waitForDraw.i=0)
 Protected rc.i,settled.i=zngSettle()
 If settled<0 : ProcedureReturn -1 : EndIf
 If znsPresentToken=0 And NeonVkChromeFramePending()=0 : ProcedureReturn 1 : EndIf
 zngPainting=1
 If znsPresentToken=0
  If settled=0 : zngPainting=0 : ProcedureReturn 0 : EndIf
  avkZenPollNoSleep=Bool(waitForDraw=0)
  rc=NeonVkChromeFinishWithin(0) : zngLastDrawWait=rc
  avkZenPollNoSleep=0
  If rc=#VK_TIMEOUT
   zngPainting=0 : ProcedureReturn 0
  EndIf
  If rc=#VK_SUCCESS : rc=NeonVkChromeAsync(0) : EndIf
  If rc<>#VK_SUCCESS
   zngFault=6 : zngPainting=0 : ProcedureReturn -1
  EndIf
  zngPresentStart=Ticks()
  If zngFrameBands<>-1 : ZentajiGraphicsDisplayChanged(zngFrameBands) : EndIf
  If ZentajiNeonSurfacePresentStart()<>1
   zngFault=7 : zngPainting=0 : ProcedureReturn -1
  EndIf
 EndIf
 zgdSourceOnly=1 : rc=ZentajiNeonSurfacePresentPoll() : zgdSourceOnly=0
 If rc>0
  zngSent=1 : zngSentAt=HwMicros() : zngSentStart=zngPresentStart : zngSentKind=zngFrameKind
  zngSentBuild=zngSubmitStart-zngBuildStart : zngSentDraw=zngPresentStart-zngSubmitStart
  zngFrameKind=0
 EndIf
 If rc<0 : zngFault=7 : EndIf
 zngPainting=0
 ProcedureReturn rc
EndProcedure

; The native backend retires a finite ordered draw list one draw at a time.
; A long list can exceed the ordinary fence timeout while making progress.
; During ownership handoff, give each successive draw the same stall budget.
; Backend polling sleeps on the board timer while a native draw is pending.
; A drained console is on the screen: whoever asks takes the display over, or
; reads the plane that is shown.
Procedure.i zngDrainShown()
 Protected rc.i
 Repeat
  rc=zngSettle()
  If rc<>0 : ProcedureReturn Bool(rc=1) : EndIf
  If HwPromptIdleReady()=0 : zngFault=6 : ProcedureReturn 0 : EndIf
  HwPromptIdleWait()
 ForEver
EndProcedure
Procedure.i zngDrainFrame()
 Protected draw.i=avkZenListIndex,result.i,polls.i
 Protected stalledSince.q=HwMicros(),now.q,stallLimit.q=#NEON_VK_CHROME_WAIT_NS/#ANVIL_VK_NS_PER_US
 If zngFirstFrameComplete=0 : stallLimit=#ZNG_FIRST_FRAME_STALL_US : EndIf
 If znsPresentToken=0 And NeonVkChromeFramePending()=0 : ProcedureReturn zngDrainShown() : EndIf
 For polls=1 To #ANVIL_VK_WAIT_MAX_POLLS
  If zngDrainShown()<>1 : ProcedureReturn 0 : EndIf
  result=zngRetireFrame(1)
  If result<0 : ProcedureReturn 0 : EndIf
  If result=1 : ProcedureReturn zngDrainShown() : EndIf
  If znsPresentToken<>0
   If HwPromptIdleReady()=0 : Break : EndIf
   HwPromptIdleWait()
   Continue
  EndIf
  now=HwMicros()
  If now<stalledSince : Break : EndIf
  If avkZenListIndex>draw
   draw=avkZenListIndex : stalledSince=now
  ElseIf now-stalledSince>=stallLimit
   Break
  EndIf
 Next
 zngFault=6
 ProcedureReturn 0
EndProcedure

Procedure zngPaint()
 Protected row.i,col.i,count.i,style.i,x.f,y.f,r.f,g.f,b.f,cursor.i,pen.i
 Protected started.i,kind.i,keyItems.i,bands.q,scrolled.i,letters.i
 Protected full.i,moved.i,rows.i,py.i,clock.i,glint.i,logoX.i,sourceX.i,sourceY.i,colour.i
 ; The first picture must be on the screen before a part of it can be drawn again.
 If zngPresented=0 And zngSent<>0 : ProcedureReturn : EndIf
 If zngUp=0 Or zngBlanked<>0 Or (zngSuspended<>0 And zngSuspended<>#ZNG_FORGE_PAYLOAD) Or zngFault<>0 Or zngPainting<>0 Or znsPresentToken<>0 Or NeonVkChromeFramePending()<>0 : ProcedureReturn : EndIf
 If zngClockPoll()<>1 : zngFault=10 : ProcedureReturn : EndIf
 zngGlintPoll()
 zngPainting=1 : started=Ticks()
 cursor=ConGridCurR()-ConViewTop() : pen=gConCurPen
 full=Bool(zngPresented=0 Or ConGridFullClear()<>0)
 moved=Bool(cursor<>zngCursorRow Or pen<>zngCursorPen)
 clock=zngClockDirty
 glint=zngGlintDirty
 ; The model moves its rows' marks along when it scrolls, for a renderer that moves the picture too. This one
 ; paints: after a scroll every row shows something else.
 scrolled=Bool(ConGridScrollN()>0)
 If zngInkCheck()<>1 : zngFault=1 : zngPainting=0 : ProcedureReturn : EndIf
 ; Warm every changed run before either frame transaction begins.
 For row=0 To ConGridRows()-1
  zngRows[row]=Bool(full<>0 Or scrolled<>0 Or ConGridRowDirty(row)<>0 Or (moved<>0 And (row=cursor Or row=zngCursorRow)))
  If zngRows[row]<>0
   rows=rows+1 : letters=letters+ConGridRowText(row,@zngRow[0])
   bands=bands|ZentajiGraphicsDisplayBands(#ZNG_CONSOLE_TOP+row*zngLineHeight,#ZNG_CONSOLE_TOP+(row+1)*zngLineHeight)
   If NeonVkPortFontWarm(@zngFont,@zngRow[0])<>0 : zngFault=1 : zngPainting=0 : ProcedureReturn : EndIf
  EndIf
 Next
 If full<>0
  If zngBannerPrepare()<>1 : zngFault=8 : zngPainting=0 : ProcedureReturn : EndIf
 ElseIf clock<>0
  If NeonVkChromeFontSelect(#ANVIL_TTS_BOOT_SLOT,AnvilTrueTypeSlotGeneration(#ANVIL_TTS_BOOT_SLOT),#NEON_FONT_SMALL,16)<>0 : zngFault=8 : zngPainting=0 : ProcedureReturn : EndIf
  If NeonVkChromeWarmTrueTypeText(16,@zngClockText[0])<0 : zngFault=8 : zngPainting=0 : ProcedureReturn : EndIf
 EndIf
 If full<>0
  kind=#ZNG_FRAME_FULL
 ElseIf rows<>0 Or ZentajiForgeCanvasPending()<>0 Or zkbDirty<>0
  kind=#ZNG_FRAME_PARTIAL
 ElseIf clock<>0 Or glint<>0
  kind=#ZNG_FRAME_BANNER
 Else
  ConGridClearDirty() : zngPainting=0 : ProcedureReturn
 EndIf
 keyItems=ZkbPrepare(full,rows)
 If keyItems<0 : zngFault=14 : zngPainting=0 : ProcedureReturn : EndIf
 ; A turned screen, the soft keyboard and the Forge canvas draw outside the rows and the banner parts below.
 If full<>0 Or znsRotation<>0 Or keyItems>0 Or ZentajiForgeCanvasPending()<>0 : bands=-1 : EndIf
 If NeonVkChromeAsync(1)<>#VK_SUCCESS : zngFault=2 : zngPainting=0 : ProcedureReturn : EndIf
 If full<>0
  If NeonVkChromeBegin(@zngClear[0])<>0 : zngFault=2 : zngPainting=0 : ProcedureReturn : EndIf
  If NeonVkBannerRender(@zngBanner)<>0 : zngFault=9 : zngPainting=0 : ProcedureReturn : EndIf
 Else
  If NeonVkChromeBeginLoad()<>0 : zngFault=2 : zngPainting=0 : ProcedureReturn : EndIf
  If glint<>0
   logoX=zngBanner\width-zngBanner\logoWidth-12
   If logoX<0 : logoX=0 : EndIf
   NeonVkChromeScissorSet(logoX-1,11,zngBanner\logoWidth+2,zngBanner\logoHeight+2)
   If NeonVkBannerGlintRender(@zngBanner,1)<>0 : zngFault=12 : zngPainting=0 : ProcedureReturn : EndIf
   bands=bands|ZentajiGraphicsDisplayBands(11,13+zngBanner\logoHeight)
   NeonVkChromeScissorClear()
  EndIf
  If clock<>0
   If NeonVkBannerClockRender(@zngBanner,1)<>0 : zngFault=9 : zngPainting=0 : ProcedureReturn : EndIf
   bands=bands|ZentajiGraphicsDisplayBands(zngBanner\clockRect\y,zngBanner\clockRect\y+zngBanner\clockRect\h)
  EndIf
 EndIf
 If nvpFontActivate(@zngFont)<>0 : zngFault=4 : zngPainting=0 : ProcedureReturn : EndIf
 If zngScale=1 And zngInkFits<>0 And letters*6<=#NEON_MAX_TVERTS
  If zngPaintRows(full,letters)<>1 : zngFault=4 : zngPainting=0 : ProcedureReturn : EndIf
 Else
  For row=0 To ConGridRows()-1
   If zngRows[row]<>0
    py=#ZNG_CONSOLE_TOP+row*zngLineHeight
    If full=0
     NeonVkChromeScissorSet(0,py,nvcLogicalW,zngLineHeight)
     If NeonVkChromeBox(0,py,nvcLogicalW,zngLineHeight,Neon_RGB(6,9,14))<>0 : zngFault=4 : zngPainting=0 : ProcedureReturn : EndIf
    EndIf
    col=0
    While col<ConGridCols()
     style=ConGridCellStyle(row,col) : count=ConGridStyleRunText(row,col,@zngRun[0])
     If count<1 : zngFault=3 : zngPainting=0 : ProcedureReturn : EndIf
     If zngRun[0]<>0
      sourceX=(8*65536)/zngScale+zngRunX(row,col) : sourceY=(py*65536)/zngScale
      r=0.85 : g=0.87 : b=0.91
      If style=#UART_SCREEN_STYLE_PROMPT : r=0.35 : g=0.85 : b=0.95 : EndIf
      colour=NeonVkPortColour(r,g,b,1.0)
      If NeonVkChromeTextMappedControls(zngFont\face,sourceX,sourceY,@zngRun[0],colour,1,1,zngScale,zngScale,0,0,65536,1,zngFont\fixedAdvanceQ16,zngFont\snapToPixel,zngFont\controlMode)<>0 : zngFault=4 : zngPainting=0 : ProcedureReturn : EndIf
     EndIf
     col=col+count
    Wend
   EndIf
  Next
 EndIf
 If cursor>=0 And cursor<ConGridRows()
  If zngRows[cursor]<>0
   If full=0 : NeonVkChromeScissorSet(0,#ZNG_CONSOLE_TOP+cursor*zngLineHeight,nvcLogicalW,zngLineHeight) : EndIf
   x=8.0+MathFFromInt(pen*zngScale)/65536.0 : y=MathFFromInt(#ZNG_CONSOLE_TOP+(cursor+1)*zngLineHeight-2)
   If NeonVkPortBox(x,y,2.0,1.0,0.35,0.85,0.95,1.0,1,1)<>0 : zngFault=5 : zngPainting=0 : ProcedureReturn : EndIf
  EndIf
 EndIf
 If full=0 : NeonVkChromeScissorClear() : EndIf
 If ZentajiForgeCanvasPaint(full)<>1 : zngFault=13 : zngPainting=0 : ProcedureReturn : EndIf
 If keyItems>0
  If nvpFontActivate(@zngFont)<>0 Or NeonVkKeyboardDraw(keyItems,1)<>0 : zngFault=14 : zngPainting=0 : ProcedureReturn : EndIf
 EndIf
 zngSubmitStart=Ticks()
 If NeonVkChromeEnd()<>0 : zngFault=6 : zngPainting=0 : ProcedureReturn : EndIf
 zkbDirty=0
 zngBuildStart=started : zngFrameKind=kind : zngFrameBands=bands
 zngCursorRow=cursor : zngCursorPen=pen : zngClockDirty=0 : zngGlintDirty=0
 ; Later UART output can dirty the grid while this frame owns the target.
 ConGridClearDirty()
 If ZentajiForgeCanvasPending()<>0 : gConDirty=1 : EndIf
 zngPainting=0
EndProcedure
; Preflight both the header and every printable console glyph while the renderer
; is idle. A refused size can never strand the prompt with a full atlas.
Procedure.i zngFontFits(slot.i,pixels.i)
 Protected candidate.NeonVkPortFontRef,priorSlot.i,priorHeight.i,rc.i,height.i
 If zngPainting=0 Or zngSuspended<>0 Or zngUp=0 : ProcedureReturn 0 : EndIf
 If slot=zngFont\slot And pixels=zngFont\pixelHeight And AnvilTrueTypeSlotGeneration(slot)=zngFont\generation : ProcedureReturn 1 : EndIf
 If NeonVkPortFontBind(@candidate,slot,#NEON_FONT_UI,pixels)<>0 : ProcedureReturn 0 : EndIf
 priorSlot=AnvilTrueTypeSlotSelected() : priorHeight=AnvilTrueTypePixelHeight()
 If NeonVkChromeTTCacheReset()<>0 : ProcedureReturn 0 : EndIf
 zngPresented=0
 If zngBannerPrepare()<>0
  If NeonVkChromeWarmTrueTypeText(16,@zngPrintable[0])>=0
   height=NeonVkPortFontLineHeight(@candidate)
   If height>0 And height*zngScale<=nvcLogicalH-#ZNG_CONSOLE_TOP-8
    rc=Bool(NeonVkPortFontWarm(@candidate,@zngPrintable[0])=0)
   EndIf
  EndIf
 EndIf
 If rc=0 : NeonVkChromeTTCacheReset() : EndIf
 If priorSlot>=0 : AnvilTrueTypeSlotSelect(priorSlot) : Else : AnvilTrueTypeSlotDeselect() : EndIf
 AnvilTrueTypeSetPixelHeight(priorHeight)
 ProcedureReturn rc
EndProcedure

; Shared font commands and banner drawing both use the shared font parser.
; Defer model draining while a command is selecting or unloading a face.
Procedure.i ZentajiConsoleFont(boot.i)
 Protected slot.i,pixels.i,height.i
 If zngUp=0
  If boot=0 : PrintN("TrueType font selection needs the native graphics console.") : EndIf
  ProcedureReturn 1
 EndIf
 If zngDrainFrame()<>1 : ProcedureReturn 0 : EndIf
 zngPainting=1 : UartMirrorSetDrain(0)
 If nvpFontActivate(@zngFont)<>0 : ProcedureReturn 0 : EndIf
 AnvilTrueTypeSetPixelHeight(zngFont\pixelHeight)
 If boot<>0 : AnvilFontSettingsBootApply() : Else : CmdFont() : EndIf
 pixels=AnvilTrueTypePixelHeight() : slot=AnvilTrueTypeSlotSelected()
 If slot<0
  slot=AnvilTrueTypeDefaultSlot()
  If AnvilTrueTypeSlotBytes(slot)=0 : slot=#ANVIL_TTS_BOOT_SLOT : EndIf
  If zngFontFits(slot,pixels)=0 : slot=#ANVIL_TTS_BOOT_SLOT : pixels=16 : EndIf
 EndIf
 If slot<>zngFont\slot Or pixels<>zngFont\pixelHeight Or AnvilTrueTypeSlotGeneration(slot)<>zngFont\generation
  If NeonVkPortFontBind(@zngFont,slot,#NEON_FONT_UI,pixels)<>0 : ProcedureReturn 0 : EndIf
  height=NeonVkPortFontLineHeight(@zngFont)
  If height<1 : ProcedureReturn 0 : EndIf
  zngFontLineHeight=height
  ZentajiForgeCanvasLayout()
 EndIf
 If nvpFontActivate(@zngFont)<>0 : ProcedureReturn 0 : EndIf
 AnvilTrueTypeSetPixelHeight(pixels)
 UartMirrorSetDrain(@ConMirrorDrain) : zngPainting=0 : ConMirrorDrain()
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiNeonConsoleStart()
 Protected cols.i,rows.i,i.i
 If zngUp<>0 Or zenMemoryGraphicsBase=0 : ProcedureReturn 0 : EndIf
 neon_texSrc=@zngAtlas[0] : neon_glyphUV=@zngUV[0]
 If NeonBitmapFontBind(@zngBitmap[0],8,16,32,126)<>1 : ProcedureReturn 0 : EndIf
 NeonFontDefaults()
 zngClear[0]=GraphicsF32ByteBits(6) : zngClear[1]=GraphicsF32ByteBits(9)
 zngClear[2]=GraphicsF32ByteBits(14) : zngClear[3]=GraphicsF32ByteBits(255)
 If AnvilFontBootEmbeddedInit()<>1 : ProcedureReturn 0 : EndIf
 If NeonVkPortFontBind(@zngFont,#ANVIL_TTS_BOOT_SLOT,#NEON_FONT_UI,16)<>0 : ProcedureReturn 0 : EndIf
 If NeonVkChromeLogoSource(?anvilPix,#ANVIL_PIC_W,#ANVIL_PIC_H)<>0 : ProcedureReturn 0 : EndIf
 If ZentajiNeonSurfaceStartCapacities(#NEON_VK_CHROME_MAX_QUADS,#CON_CELLS+1+#ZFG_VERTEX_QUADS)<>1 : ProcedureReturn 0 : EndIf
 zngFontLineHeight=NeonVkPortFontLineHeight(@zngFont) : zngLineHeight=zngFontLineHeight
 If zngLineHeight<1 : ProcedureReturn 0 : EndIf
 cols=(nvcLogicalW-16)/4 : rows=(nvcLogicalH-#ZNG_CONSOLE_TOP-8)/zngLineHeight
 If cols<1 Or rows<1 : ProcedureReturn 0 : EndIf
 If cols>#CON_MAXCOLS : cols=#CON_MAXCOLS : EndIf
 If rows>#CON_MAXROWS : rows=#CON_MAXROWS : EndIf
 ConGridInit(cols,rows) : ConGridProportionalSet(nvcLogicalW-16,1)
 ConSetRenderer(@zngPaint) : UartMirrorSetDrain(@ConMirrorDrain) : UartMirror(1)
 For i=0 To 94 : zngPrintable[i]=32+i : Next
 anvil_font_checkDisplay=@zngFontFits
 zngStatsSince=Ticks() : zngUp=1 : ProcedureReturn 1
EndProcedure
Procedure.i ZentajiNeonConsolePump()
 Protected resized.i,retired.i
 If zngUp=0 Or zngBlanked<>0 Or (zngSuspended<>0 And zngSuspended<>#ZNG_FORGE_PAYLOAD) : ProcedureReturn 1 : EndIf
 If zngPainting<>0 : ProcedureReturn 1 : EndIf
 If zngFault<>0 : ProcedureReturn 0 : EndIf
 retired=zngRetireFrame()
 If retired<=0 : ProcedureReturn Bool(retired=0) : EndIf
 resized=ZentajiNeonSurfaceResize()
 If resized=0 : zngFault=11 : ProcedureReturn 0 : EndIf
 If resized=2
  ZentajiForgeCanvasLayout()
  zngClockDirty=1
 EndIf
 If zngClockPoll()<>1 : zngFault=10 : ProcedureReturn 0 : EndIf
 zngGlintPoll()
 ScreenPump()
 ProcedureReturn Bool(zngFault=0 And znsState=2)
EndProcedure

; Retain CPU-side Vulkan objects in protected monitor RAM while giving the
; native queue/display and the retired channel back to a supervisor payload.
Procedure.i zngDmaDown()
 Protected n.i
 If avkZenDma\state<>1 Or ZentajiDmaOwned(@avkZenDma)<>1 : ProcedureReturn 0 : EndIf
 For n=0 To $20 Step 8 : PokeQ(#ZEN_DMA_CHANNEL+n,0) : Next
 avkZenDma\state=0 : zenDmaTransferOwner=0
 ProcedureReturn 1
EndProcedure
Procedure.i ZentajiNeonConsoleSuspend()
 If zngUp=0 : ProcedureReturn 1 : EndIf
 If zngSuspended<>0 Or zngPainting<>0 Or nvcInFrame<>0 : ProcedureReturn 0 : EndIf
 If zngDrainFrame()<>1 : ProcedureReturn 0 : EndIf
 If NeonVkChromePresentPending()<>0 : ProcedureReturn 0 : EndIf
 If ZentajiForgeSpritesDetach()<>1 : ProcedureReturn 0 : EndIf
 ; Service applications borrow this resident owner. Ordinary supervisor
 ; payloads receive released hardware, as before; they may own another driver.
 If GraphicsServiceState()=1
  If ZentajiGraphicsDisplayOwned()<>1 Or ZentajiDmaOwned(@avkZenDma)<>1 : ProcedureReturn 0 : EndIf
  zngPresented=0 : ConNoRenderer() : zngSuspended=2 : ProcedureReturn 1
 EndIf
 If vkDeviceWaitIdle(znsDev)<>0 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsDisplayRelease()<>1 : ProcedureReturn 0 : EndIf
 If zngDmaDown()<>1 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsRelease(@avkZenQueue)<>1 : ProcedureReturn 0 : EndIf
 zngPresented=0 : ConNoRenderer() : zngSuspended=1 : ziDisplayRotation=0 : ProcedureReturn 1
EndProcedure
Procedure.i ZentajiNeonConsoleResume()
 If zngUp=0 : ProcedureReturn 1 : EndIf
 If zngSuspended=2 Or zngSuspended=#ZNG_FORGE_PAYLOAD
  ; Shared PmfEnter also calls Leave after the board finishes returning.
  If zngSuspended=#ZNG_FORGE_PAYLOAD
   If zngDrainFrame()<>1 : ProcedureReturn 0 : EndIf
  EndIf
  If GraphicsServiceLeave()<>0 : ProcedureReturn 0 : EndIf
  If ZentajiGraphicsDisplayOwned()<>1 Or znsState<>2 : ProcedureReturn 0 : EndIf
  If zngSuspended=2
   If ZentajiForgeSpritesRestore()<>1 : ProcedureReturn 0 : EndIf
  EndIf
  If zngBlanked<>0
   If ZentajiGraphicsDisplayBlank()<>1 : ProcedureReturn 0 : EndIf
  EndIf
  ziDisplayRotation=znsRotation : zngSuspended=0 : ConSetRenderer(@zngPaint) : ConGridMarkAll()
  ProcedureReturn ZentajiNeonConsolePump()
 EndIf
 If zngSuspended<>1 Or PeekQ(#ZEN_GFX_DISPLAY+$50)<>znsWidth Or PeekQ(#ZEN_GFX_DISPLAY+$58)<>znsHeight : ProcedureReturn 0 : EndIf
 If AnvilVkZentajiQueueBind(zenMemoryGraphicsBase)<>1 : ProcedureReturn 0 : EndIf
 If ZentajiDmaBind(@avkZenDma,zenMemoryGraphicsBase,2048)<>1 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsDisplayManagedStart(zgdBase)<>1 : ProcedureReturn 0 : EndIf
 If ZentajiForgeSpritesRestore()<>1 : ProcedureReturn 0 : EndIf
 ziDisplayRotation=znsRotation : zngSuspended=0 : ConSetRenderer(@zngPaint) : ConGridMarkAll()
 ProcedureReturn ZentajiNeonConsolePump()
EndProcedure
Procedure.i ZentajiNeonConsoleReady()
 If zngUp=0 Or zngBlanked<>0 Or zngSuspended<>0 Or zngFault<>0 Or zngPainting<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(zngSent<>0 Or znsPresentToken<>0 Or NeonVkChromeFramePending()<>0 Or gConDirty<>0 Or UartMirrorCount()<>0)
EndProcedure

; The prompt checks input between bounded screen turns. Keep its event wait
; short while there are queued bytes or a native draw still in flight.
Procedure ZentajiNeonPromptIdleWait()
 Protected graphicsPending.i
 If ZentajiNeonConsoleReady()<>0
  If avkZenPending<>0 And avkZenQueue\state=3
   graphicsPending=ZentajiGraphicsOwned(@avkZenQueue)
  EndIf
  ZentajiPromptEventIdleWaitFor(2000,graphicsPending)
 Else
  ZentajiPromptEventIdleWait()
 EndIf
EndProcedure

Procedure.i ZentajiNeonConsoleService(operation.i)
 If operation=#APS_SCREEN_READY : ProcedureReturn ZentajiNeonConsoleReady() : EndIf
 If operation=#APS_SCREEN
  If ZentajiNeonConsolePump()<>1 : ZentajiPayloadRecoveryFailed($5C01,"Console graphics failed (0x5C01): display ownership or presentation was lost.") : EndIf
 Else
  CompilerIf Defined(ANVIL_ZENTAJI_NET, #PB_Constant)
  ProcedureReturn ZentajiNetworkService(operation)
  CompilerEndIf
 EndIf
 ProcedureReturn 0
EndProcedure
Procedure.i ZentajiNeonConsoleBind()
 If zngUp<>1 Or AnvilPromptServicesPresent()<>0 : ProcedureReturn 0 : EndIf
 If AnvilPromptServicesBind(@ZentajiNeonConsoleService)<>1 : ProcedureReturn 0 : EndIf
 If GraphicsServiceBind(@VulkanNeonServiceDispatch,@VulkanNeonServiceReset)<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZentajiPayloadGraphicsBind(@ZentajiNeonConsoleSuspend,@ZentajiNeonConsoleResume)
EndProcedure

; Hardware hooks for the existing shared resident Neon application service.
; The shared particle path prepares Q8 corners on the CPU and draws a sampled
; palette through Vulkan. It does not require the optional compute provider.
Procedure.i AvsSurfaceFlags()
 ProcedureReturn #NEON_SERVICE_VULKAN | #NEON_SERVICE_FONT_REFS | #NEON_SERVICE_SPRITES | #NEON_SERVICE_FONT_BYTES | #NEON_SERVICE_PARTICLES | #NEON_SERVICE_MAPPING | #NEON_SERVICE_FONT_SPACING | #NEON_SERVICE_FONT_SNAP | #NEON_SERVICE_FONT_CONTROLS | #NEON_SERVICE_FONT_DERIVE | #NEON_SERVICE_TARGETS | #NEON_SERVICE_TARGET_CONTINUATION | #NEON_SERVICE_TARGET_LOAD | #NEON_SERVICE_TARGET_RETRO | #NEON_SERVICE_FONT_CARETS | #NEON_SERVICE_ROLE_CARETS
EndProcedure
Procedure.i AvsSurfacePresentError() : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndProcedure
Procedure.i AvsSurfaceRetireReady()
 If ZentajiGraphicsDisplayOwned()<>1 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsOwned(@avkZenQueue)<>1 Or avkZenQueue\state<>1 : ProcedureReturn 0 : EndIf
 If ZentajiDmaOwned(@avkZenDma)<>1 Or avkZenDma\state<>1 : ProcedureReturn 0 : EndIf
 ProcedureReturn 1
EndProcedure
Procedure.i AvsSurfaceStart()
 If zngUp<>1 Or zngSuspended<>2 Or znsState<>2 Or ZentajiGraphicsDisplayOwned()<>1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
 avsLogicalW=nvcLogicalW : avsLogicalH=nvcLogicalH
 ProcedureReturn 0
EndProcedure
Procedure.i AvsSurfaceStop()
 zngPresented=0
 ProcedureReturn ZentajiNeonSurfaceChromeReset()
EndProcedure
Procedure.i AvsSurfacePresent()
 Protected started.i
 started=Ticks()
 If ZentajiNeonSurfacePresent()<>1 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
 CompilerIf Defined(ANVIL_ZENTAJI_KEPT_SHOT,#PB_Constant)
 If zkWatch<>0 : zkPresented=1 : EndIf
 CompilerEndIf
 avsCopyDmaTicks=0 : avsCopyCleanTicks=0 : avsCopyPublishTicks=Ticks()-started
 ProcedureReturn 0
EndProcedure
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_resident_service.pbi"

Procedure.i ZentajiForgeCanvasPresent()
 Protected pass.i
 If zngUp=0 Or zngFault<>0 Or zngBlanked<>0 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 If zfgVisible<>0 And ZentajiForgeCanvasTop()=nvcLogicalH : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 If zngDrainFrame()<>1 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 For pass=1 To #ZFG_LIMIT/#ZFG_PER_FRAME+1
  If ZentajiNeonConsolePump()<>1 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
  If zngDrainFrame()<>1 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
  If ZentajiForgeCanvasPending()=0
   CompilerIf Defined(ANVIL_ZENTAJI_KEPT_SHOT,#PB_Constant)
   ; A successful drain retires the hardware present. The handoff clears
   ; zngPresented, so a frame from the previous console cannot qualify.
   If zkWatch<>0 And zngSuspended=#ZNG_FORGE_PAYLOAD And zfgVisible<>0 And zngPresented<>0
    zkPresented=1
   EndIf
   CompilerEndIf
   ProcedureReturn 0
  EndIf
 Next
 ProcedureReturn #ZFG_UNAVAILABLE
EndProcedure

Procedure.i ZentajiForgeDrawProgram(kind.i,x.i,y.i,a.i,b.i,c.i)
 If kind=#ZFG_PRESENT : ProcedureReturn ZentajiForgeCanvasPresent() : EndIf
 ProcedureReturn ZentajiForgeCanvasDraw(kind,x,y,a,b,c)
EndProcedure

CompilerIf Defined(ANVIL_BOARD_SEAM_LOOKUP,#PB_Constant)
Procedure.i ZentajiForgeDrawPayload(kind.i,x.i,y.i,a.i,b.i,c.i)
 If svcPayloadScope<>1 Or GraphicsServiceState()<>1 Or ZenCpuCoreId()<>0 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 If zngSuspended<>#ZNG_FORGE_PAYLOAD
  If zngSuspended<>2 Or avsContext<>0 Or avsFrame<>0 Or AvsSurfaceRetireReady()<>1 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
  If ZentajiForgeSpritesRestore()<>1
   If ZentajiForgeSpritesDetach()<>1 : ZentajiPayloadRecoveryFailed($5C01,"Forge could not restore the retained sprites or release its attempted acquisition.") : EndIf
   ProcedureReturn #ZFG_UNAVAILABLE
  EndIf
  zngSuspended=#ZNG_FORGE_PAYLOAD
  zngPresented=0 : ConSetRenderer(@zngPaint) : ConGridMarkAll()
 EndIf
 ProcedureReturn ZentajiForgeDrawProgram(kind,x,y,a,b,c)
EndProcedure

Procedure.i HwBoardSeamFn(seam.i,index.i)
 If seam<>#ZFG_SEAM Or svcPayloadScope<>1 : ProcedureReturn 0 : EndIf
 If index=#ZFF_SLOT : ProcedureReturn @ZfFilePayload : EndIf
 If index=#ZFG_SEAM_SLOT And GraphicsServiceState()=1 And zngUp=1
  ProcedureReturn @ZentajiForgeDrawPayload
 EndIf
 ProcedureReturn 0
EndProcedure
CompilerEndIf

Procedure.i ZentajiNeonConsoleStop()
 If zngUp=0 : ProcedureReturn 1 : EndIf
 If zngSuspended<>0 Or zngPainting<>0 : ProcedureReturn 0 : EndIf
 If zngDrainFrame()<>1 : ProcedureReturn 0 : EndIf
 If ZentajiForgeSpritesDetach()<>1 : ProcedureReturn 0 : EndIf
 CompilerIf Defined(ANVIL_ZENTAJI_KEPT_SHOT,#PB_Constant)
 ZentajiKeptRelease()
 CompilerEndIf
 If ZentajiNeonSurfaceStop()<>1 : ProcedureReturn 0 : EndIf
 If zngDmaDown()<>1 Or ZentajiGraphicsRelease(@avkZenQueue)<>1 : ProcedureReturn 0 : EndIf
 ConNoRenderer() : UartMirrorSetDrain(0) : UartMirror(0)
 AnvilPromptServicesBind(0) : ZentajiPayloadGraphicsBind(0,0)
 ConGridStop() : zngUp=0 : ProcedureReturn 1
EndProcedure
