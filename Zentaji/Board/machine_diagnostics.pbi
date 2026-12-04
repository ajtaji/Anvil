XIncludeFile "Anvil/Core/screen_args.pbi"
; Inspect the fitted device or the ROM descriptor that contains the first
; address. Refuse a span crossing its end before the first register read.
Procedure.i ZentajiMmioRange(a.i,bytes.i)
 Protected table.i=PeekQ(zenMemoryContext+#ZEN_BOOT_TABLE)
 Protected total.i=PeekL(table+12),entries.i=PeekL(table+16),i.i,p.i,base.i,span.i
 If total<64 Or total>65536 Or entries<1 Or entries>(total-64)/64 : ProcedureReturn 0 : EndIf
 If a>=table And a<table+total : ProcedureReturn Bool(bytes<=table+total-a) : EndIf
 For i=0 To entries-1
  p=table+64+i*64 : base=PeekQ(p+8) : span=PeekQ(p+16)
  ; RAM also appears in the device table, with a nonnegative base.
  If base<0 And span=65536 And a>=base And a<base+span
   ProcedureReturn Bool(bytes<=base+span-a)
  EndIf
 Next
 ProcedureReturn 0
EndProcedure

Procedure ZentajiCmdMmio()
 Protected a.i=ParseHex(),n.i=1,i.i
 If gParseOk=0 Or (a&7)<>0
  PrintN("!! mmio needs an eight-byte-aligned hexadecimal device address.") : ProcedureReturn
 EndIf
 SkipSpace()
 If gLine[gPos]<>0
  n=ParseHex() : SkipSpace()
  If gParseOk=0 Or n<1 Or n>64 Or gLine[gPos]<>0
   PrintN("!! mmio takes a hexadecimal count from 1 through 40 (64 registers).") : ProcedureReturn
  EndIf
 EndIf
 If ZentajiMmioRange(a,n*8)=0
  PrintN("!! the requested range is outside a fitted device or its ROM descriptor.") : ProcedureReturn
 EndIf
 For i=0 To n-1
  If OutBreak()<>0 : Break : EndIf
  PutHex16(a) : Print(": ") : PutHex16(PeekQ(a)) : PrintNl() : a=a+8
 Next
EndProcedure

Procedure ZentajiCmdBaud()
 Protected old.q=PeekQ(#ZEN_CONSOLE+$60),rate.i,started.q
 SkipSpace()
 If gLine[gPos]=0
  Print("UART0 baud: ") : PrintDec(old) : PrintN(" (0 selects unpaced TX).") : ProcedureReturn
 EndIf
 rate=ParseDec() : SkipSpace()
 If gParseOk=0 Or gLine[gPos]<>0 Or rate<0 Or (rate<>0 And rate<1200) Or rate>TickHz()
  PrintN("!! baud takes 0 for unpaced TX or a rate from 1200 through the machine timebase.") : ProcedureReturn
 EndIf
 If rate=old : PrintN("UART0 is already at that rate.") : ProcedureReturn : EndIf
 PrintN("Changing UART0 baud. Press Enter on UART0 within eight seconds to keep it.")
 If ZentajiConsoleDrain()=0 Or UartInit(rate)=0
  PrintN("!! UART0 could not switch baud.") : ProcedureReturn
 EndIf
 started=Ticks()
 While Ticks()-started<TickHz()*8
  If UartReadReady()<>0
   If UartRead()=13 : Print("UART0 baud kept: ") : PrintDec(rate) : PrintNl() : ProcedureReturn : EndIf
  EndIf
  If HwPromptIdleReady()=0 : Break : EndIf
  HwPromptIdleWait()
 Wend
 If UartInit(old)=0 : PrintN("!! UART0 could not restore its previous rate.") : ProcedureReturn : EndIf
 Print("UART0 baud restored: ") : PrintDec(old) : PrintNl()
EndProcedure

Procedure.i zdRotationApply(deg.i)
 If ScrRotOk(deg)=0 Or zngUp=0 : ProcedureReturn 0 : EndIf
 If deg=znsRotation : ProcedureReturn 1 : EndIf
 If zngLineHeight>ScrLogicalH(deg,znsWidth,znsHeight)-#ZNG_CONSOLE_TOP-8 : ProcedureReturn 0 : EndIf
 If zngDrainFrame()<>1 : ProcedureReturn 0 : EndIf
 If znsBindOrientation(znsFramebuffer,znsWidth,znsHeight,znsImagePitch,deg)<>1 : ProcedureReturn 0 : EndIf
 znsRotation=deg : ziDisplayRotation=deg
 zngBanner\width=nvcLogicalW : zngBanner\height=nvcLogicalH
 ZentajiForgeCanvasLayout()
 zngGlintDirty=1 : zngClockDirty=1
 ProcedureReturn 1
EndProcedure

Procedure zdRotationCommand()
 Protected deg.i,old.i=znsRotation
 If zngUp=0 : PrintN("!! no active graphical console.") : ProcedureReturn : EndIf
 If gLine[gPos]<>0
  deg=ParseDec() : SkipSpace()
  If gParseOk=0 Or gLine[gPos]<>0 Or ScrRotOk(deg)=0
   PrintN("!! use screen rotate 0, 90, 180 or 270.") : ProcedureReturn
  EndIf
  If zdRotationApply(deg)<>1 : PrintN("!! cannot rotate this display.") : ProcedureReturn : EndIf
  PmfPutDec(deg,@gNumBuf[0])
  If SettingsSet(ScrRotKey(),@gNumBuf[0])=0 : zdRotationApply(old) : SettingsSayWhyNot() : ProcedureReturn : EndIf
  If SettingsSave()=0 : PrintN("!! rotation applied in memory. Use settings save when the medium is writable.") : EndIf
 EndIf
 Print("Screen rotation ") : PrintDec(znsRotation)
 Print("  logical=") : PrintDec(nvcLogicalW) : Print("x") : PrintDec(nvcLogicalH)
 Print("  physical=") : PrintDec(znsWidth) : Print("x") : PrintDec(znsHeight) : PrintNl()
EndProcedure

Procedure zdScaleReport()
 Print("Screen scale ") : PrintDec(zngScale)
 If SettingsHas(ScrScaleKey())=0 : Print(" (auto)") : EndIf
 Print("  TrueType pixels=") : PrintDec(zngFont\pixelHeight*zngScale)
 Print("  line height=") : PrintDec(zngLineHeight)
 Print("  grid=") : PrintDec(ConGridCols()) : Print("x") : PrintDec(ConGridRows()) : PrintNl()
EndProcedure

Procedure zdScaleBoot()
 Protected stored.i=PmfDecOf(SettingsGet(ScrScaleKey()),#SCR_SCALE_UNSET)
 If zngUp=0 : ProcedureReturn : EndIf
 ; The host window supplies its drawable pixels, with no physical diagonal.
 zngScale=ScrScalePick(stored,1)
 If zngFontLineHeight*zngScale>nvcLogicalH-#ZNG_CONSOLE_TOP-8 : zngScale=1 : EndIf
 ZentajiForgeCanvasLayout()
EndProcedure

Procedure zdScaleCommand()
 Protected scale.i,automatic.i
 If zngUp=0 : PrintN("!! no active graphical console.") : ProcedureReturn : EndIf
 If gLine[gPos]=0 : zdScaleReport() : ProcedureReturn : EndIf
 gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt : SkipSpace()
 automatic=Bool(WordIs("auto") Or WordIs("computed") Or WordIs("default"))
 If gLine[gPos]<>0 : PrintN("!! screen scale takes one value.") : ProcedureReturn : EndIf
 If automatic : scale=1
 Else
  gPos=gWordAt : scale=ParseDec() : SkipSpace()
  If gParseOk=0 Or gLine[gPos]<>0 Or ScrScaleOk(scale)=0
   PrintN("!! use screen scale 1 through 8, or auto.") : ProcedureReturn
  EndIf
 EndIf
 If zngFontLineHeight*scale>nvcLogicalH-#ZNG_CONSOLE_TOP-8 : PrintN("!! one scaled line cannot fit this window.") : ProcedureReturn : EndIf
 If zngDrainFrame()<>1 : PrintN("!! screen scale could not retire the current frame.") : ProcedureReturn : EndIf
 If automatic : SettingsRemove(ScrScaleKey())
 Else
  PmfPutDec(scale,@gNumBuf[0])
  If SettingsSet(ScrScaleKey(),@gNumBuf[0])=0 : SettingsSayWhyNot() : ProcedureReturn : EndIf
 EndIf
 zngScale=scale : ZentajiForgeCanvasLayout()
 If SettingsSave()=0 : PrintN("!! scale applied in memory. Use settings save when the medium is writable.") : EndIf
 zdScaleReport()
EndProcedure

Procedure ZentajiCmdScreen()
 Protected index.i
 SkipSpace() : gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt : SkipSpace()
 If WordIs("rotate") : zdRotationCommand() : ProcedureReturn : EndIf
 If ScrKeyboardWord() : ZkbCommand() : ProcedureReturn : EndIf
 If WordIs("scale") Or WordIs("size") Or WordIs("font") : zdScaleCommand() : ProcedureReturn : EndIf
 If WordIs("edid") : ZentajiScreenIdentification() : ProcedureReturn : EndIf
 If WordIs("on")<>0 And gLine[gPos]<>0
  gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt : SkipSpace()
  If WordIs("host") Or WordIs("window")
   If gLine[gPos]<>0 : PrintN("!! screen on takes one display selector.") : ProcedureReturn : EndIf
  Else
   gPos=gWordAt
   If ScrConnectorIndex(0)<0
    PrintN("!! Zentaji has one host-window display, index 0. Use screen displays.")
    ProcedureReturn
   EndIf
  EndIf
  If zngUp=0 : PrintN("!! this configuration has no active graphical console.") : ProcedureReturn : EndIf
  ZentajiScreenSet(1) : ProcedureReturn
 EndIf
 If gLine[gPos]<>0 : PrintN("!! this screen operation takes no further arguments.") : ProcedureReturn : EndIf
 If WordIs("timing")<>0 Or WordIs("times")<>0 Or WordIs("boot")<>0
  If MonTrailValid(0)=0
   PrintN("!! no current boot timing record is available.")
  Else
   PrintN("Boot milestones in milliseconds since the ROM handoff was accepted:")
   MonTrailSay(0,0)
  EndIf
  ProcedureReturn
 EndIf
 If WordIs("displays")<>0
  ZentajiListDisplays()
  ProcedureReturn
 EndIf
 If zngUp=0 : PrintN("!! this configuration has no active graphical console.") : ProcedureReturn : EndIf
 If gWordLen=0 And zngBlanked<>0 : ZentajiScreenSet(1) : ProcedureReturn : EndIf
 If gWordLen=0 Or WordIs("status")<>0
  If zngBlanked<>0 : Print("Screen off: ") : Else : Print("Screen on: ") : EndIf
  PrintDec(zgdWidth) : Print("x") : PrintDec(zgdHeight) : PrintN(" native Vulkan") : ProcedureReturn
 EndIf
 If gLine[gWordAt]=36 Or (gLine[gWordAt]>=48 And gLine[gWordAt]<=57)
  gPos=gWordAt : index=ParseDec() : SkipSpace()
  If gParseOk=0 Or gLine[gPos]<>0 : PrintN("!! Invalid screen power value.") : ProcedureReturn : EndIf
  ZentajiScreenSet(Bool(index<>0))
 ElseIf WordIs("off")<>0
  ZentajiScreenSet(0)
 ElseIf WordIs("on")<>0 Or WordIs("vulkan")<>0 Or WordIs("gpu")<>0 Or WordIs("neon")<>0
  ZentajiScreenSet(1)
 Else
  If WordIs("dma") Or WordIs("cpu") Or WordIs("text") Or WordIs("v3d")
   PrintN("!! This console uses native Vulkan. The requested Pi renderer is unavailable on Zentaji.")
  Else
   PrintN("Use screen status, displays, edid [0], timing, keyboard (keys/kb), rotate, scale, on [0|window], or off.")
  EndIf
 EndIf
EndProcedure

Procedure ZentajiScreenSet(on.i)
 If on<>0
  If zngBlanked<>0
   zngBlanked=0 : zngPresented=0 : ConGridMarkAll()
   If ZentajiNeonConsolePump()<>1 : PrintN("!! the native display resize could not complete.") : ProcedureReturn : EndIf
   If NeonVkChromeFramePending()=0 And zngPresented=0 : zngPaint() : EndIf
   If zngDrainFrame()<>1 Or zgdEnabled=0
    PrintN("!! the native display could not present the console.") : ProcedureReturn
   EndIf
  EndIf
  PrintN("Screen on.")
 Else
  If zngBlanked=0
   If zngDrainFrame()<>1 Or ZentajiGraphicsDisplayBlank()<>1
    PrintN("!! the native display could not be blanked.") : ProcedureReturn
   EndIf
   zngBlanked=1 : zngPresented=0
  EndIf
  PrintN("Screen off.")
 EndIf
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_stats_report.pbi"

Procedure zngTakeFrameTotals(kind.i,*sample.ZentajiFrameTotals)
 *sample\count=zngStats[kind]\count : zngStats[kind]\count=0
 *sample\build=zngStats[kind]\build : zngStats[kind]\build=0
 *sample\draw=zngStats[kind]\draw : zngStats[kind]\draw=0
 *sample\present=zngStats[kind]\present : zngStats[kind]\present=0
EndProcedure

Procedure ZentajiCmdVkStat()
 Protected banner.ZentajiFrameTotals,partial.ZentajiFrameTotals,whole.ZentajiFrameTotals
 Protected now.i,hz.i,span.i,hits.i,misses.i
 SkipSpace()
 If gLine[gPos]<>0 : PrintN("!! vkstat takes no arguments.") : ProcedureReturn : EndIf
 If avkZenUp=0
  PrintN("The monitor has no active Vulkan queue.") : ProcedureReturn
 EndIf
 ; Snapshot before printing. Output can dirty the next console frame.
 now=Ticks() : hz=TickHz() : span=now-zngStatsSince : zngStatsSince=now
 zngTakeFrameTotals(#ZNG_FRAME_BANNER,@banner)
 zngTakeFrameTotals(#ZNG_FRAME_PARTIAL,@partial)
 zngTakeFrameTotals(#ZNG_FRAME_FULL,@whole)
 hits=nvcTTLCHits : misses=nvcTTLCMisses : nvcTTLCHits=0 : nvcTTLCMisses=0
 Print("Native Vulkan queue sequence: ") : PrintDec(avkZenQueue\sequence)
 Print(", error: ") : PrintDec(avkZenQueue\error) : Print(", lost: ") : PrintDec(avkZenQueue\lost) : PrintNl()
 Print("Display: ") : PrintDec(zgdWidth) : Print("x") : PrintDec(zgdHeight)
 Print(", buffers: ") : PrintDec(zgdBuffers) : PrintNl()
 Print("Completed presents: ") : PrintDec(zgdSequence)
 Print(", pending: ") : PrintDec(zgdPending) : Print(", displayed buffer: ") : PrintDec(zgdShown) : PrintNl()
 Print("Console fault: ") : PrintDec(zngFault) : Print(", last draw wait: ") : PrintDec(zngLastDrawWait)
 Print(", draw pending: ") : PrintDec(NeonVkChromeFramePending()) : PrintNl()
 If zngFault<>0 : Print("Retained Chrome diagnostic: ") : PrintDec(nvcError) : PrintNl() : EndIf
 AnvilVkResidentEndReport(hz)
 Print("Completed console frames this interval: ") : PrintDec(banner\count+partial\count+whole\count)
 Print(", elapsed guest ticks: ") : PrintDec(span) : PrintNl()
 avcStatLine("banner only: ",banner\count,banner\build,banner\draw,banner\present,hz)
 avcStatLine("partial update: ",partial\count,partial\build,partial\draw,partial\present,hz)
 avcStatLine("whole frame: ",whole\count,whole\build,whole\draw,whole\present,hz)
 Print("  text layouts reused ") : PrintDec(hits) : Print(", shaped afresh ") : PrintDec(misses) : PrintNl()
EndProcedure
