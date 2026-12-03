; Built-in editor and compiler shell. Anvil supplies input, files and verified
; payload entry. The generated program executes through Zentaji's CPU.
XIncludeFile "Zentaji/Forge/compiler.pbi"

Global Dim zfProgram.a[#ZF_SOURCE_BYTES]
Global Dim zfIncoming.a[#ZF_SOURCE_BYTES]
Global Dim zfImage.q[(#ZF_CODE_BYTES+#PMF_HDR_LEN_V2)/8]
Global zfProgramBytes.i
Global zfPollLast.q,zfPollInterval.q,zfDelayFailure.i,zfDrawFailure.i
XIncludeFile "Zentaji/Forge/file_service.pbi"

Procedure ZfDiagnostic()
 Print("!! Forge line ") : PrintDec(zfLine)
 Print(", column ") : PrintDec(zfPos-zfLineStart+1)
 Print(": ") : UartWriteStr(zfError) : PrintNl()
EndProcedure

Procedure.i ZfContainer(source.i,n.i)
 Protected header.i=@zfImage[0],code.i,bytes.i,load.i,stack.i,i.i,flags.i
 code=header+#PMF_HDR_LEN_V2
 bytes=ZfCompile(source,n,code,#ZF_CODE_BYTES,0)
 If bytes=0 : ZfDiagnostic() : ProcedureReturn 0 : EndIf
 load=HwStageAddr()
 stack=((load+bytes+15)&-16)+HwPmfInitialStackBytes()
 If load=0 Or InPayload(load,stack-1)=0
  PrintN("!! Forge needs a payload window for the code and the initial stack.")
  ProcedureReturn 0
 EndIf
 For i=0 To #PMF_HDR_LEN_V2-8 Step 8 : PokeQ(header+i,0) : Next
 PokeQ(header+#PMF_OFF_MAGIC,$00544F4F42464D50)
 PokeL(header+#PMF_OFF_VERSION,#PMF_VERSION_V2)
 PokeL(header+#PMF_OFF_HDRLEN,#PMF_HDR_LEN_V2)
 PokeQ(header+#PMF_OFF_LOAD,load) : PokeQ(header+#PMF_OFF_ENTRY,load)
 PokeQ(header+#PMF_OFF_IMGLEN,bytes) : PokeQ(header+#PMF_OFF_BSSBASE,load+bytes)
 flags=#PMF_FLAG_RETURNS
 If zfDrawCallSite<>0 Or zfFileCallSite<>0 : flags=flags|#PMF_FLAG_WANTS_SERVICES : EndIf
 PokeL(header+#PMF_OFF_FLAGS,flags)
 PokeL(header+#PMF_OFF_ARCH,#PMF_ARCH_ZENTAJI) : PokeL(header+#PMF_OFF_TARGET,#PMF_TARGET_ZENTAJI)
 PokeQ(header+#PMF_OFF_STACK,stack)
 Sha256Of(code,bytes,header+#PMF_OFF_SHA)
 ProcedureReturn #PMF_HDR_LEN_V2+bytes
EndProcedure

Procedure.i ZfPollResident()
 Protected now.q
 If ZfRuntimeTemplate(2,0)<>0
  gAbort=1
  ProcedureReturn 1
 EndIf
 now=Ticks()
 If now-zfPollLast<zfPollInterval : ProcedureReturn 0 : EndIf
 zfPollLast=now
 If OutBreakCtrlC()<>0 : ProcedureReturn 1 : EndIf
 ScreenServiceTick()
 ProcedureReturn 0
EndProcedure

Procedure.i ZfDelayResident(milliseconds.q)
 Protected hz.q,period.q,start.q,elapsed.q,slice.q,sliceLimit.q
 If milliseconds=0 : ProcedureReturn 0 : EndIf
 If milliseconds<0 Or milliseconds>86400000
  zfDelayFailure=1
  ProcedureReturn -2
 EndIf
 hz=TickHz()
 If hz<1000 Or hz>1000000000
  zfDelayFailure=2
  ProcedureReturn -2
 EndIf
 period=(hz*milliseconds+999)/1000 : start=Ticks() : sliceLimit=hz/500
 Repeat
  If ZfPollResident()<>0 : ProcedureReturn -1 : EndIf
  HwPromptBoardService()
  elapsed=Ticks()-start
  If elapsed>=period : ProcedureReturn 0 : EndIf
  slice=period-elapsed
  If slice>sliceLimit : slice=sliceLimit : EndIf
  If HwPromptIdleReady()<>0
   If ZfRuntimeTemplate(4,slice)=0 : Continue : EndIf
  EndIf
  zfDelayFailure=2
  ProcedureReturn -2
 ForEver
EndProcedure

Procedure ZfDrawReport(result.i)
 Select result
  Case #ZFG_BAD : PrintN("!! Invalid Forge drawing arguments. Use help for syntax and canvas for the drawing area.")
  Case #ZFG_UNAVAILABLE : PrintN("!! The native Forge canvas is unavailable.")
  Case #ZFG_FULL : PrintN("!! The Forge canvas holds 128 shapes. Clear it or fill the whole canvas.")
  Case #ZFG_NO_SPRITE : PrintN("!! Load a PNG into that Forge sprite slot first.")
 EndSelect
EndProcedure

Procedure.i ZfDrawProgram(kind.i,x.i,y.i,a.i,b.i,c.i)
 zfDrawFailure=ZentajiForgeDrawProgram(kind,x,y,a,b,c)
 ProcedureReturn zfDrawFailure
EndProcedure

; Enter only this compiler-owned buffer. Polling programs temporarily
; take the same input ownership as ordinary saved PMF payloads.
Procedure ZfRun(source.i,n.i,immediate.i)
 Protected code.i=@zfImage[0]+#PMF_HDR_LEN_V2,value.q,keyboard.i
 If ZfCompile(source,n,code,#ZF_CODE_BYTES,immediate,@ZfPollResident,@ZfDelayResident,@ZfDrawProgram,@ZfProgramFile)=0
  ZfDiagnostic()
  ProcedureReturn
 EndIf
 keyboard=Bool(zfKeyCallSite<>0 Or zfLoopCallSite<>0 Or zfDelayCallSite<>0)
 zfDelayFailure=0 : zfDrawFailure=0
 If zfLoopCallSite<>0 Or zfDelayCallSite<>0
  zfPollInterval=TickHz()/100
  zfPollLast=Ticks()-zfPollInterval
 EndIf
 If keyboard<>0
  If ZentajiInputPayload(1,0)=0
   PrintN("!! Forge cannot borrow the native keyboard.")
   ProcedureReturn
  EndIf
 EndIf
 ZentajiCodeSync()
 value=CallFunctionFast(code)
 If keyboard<>0
  If ZentajiInputPayload(0,0)=0
   ZentajiPayloadRecoveryFailed($5B06,"Forge input return failed (0x5B06): native input ownership changed.")
  EndIf
  ZentajiInputPromptResume()
 EndIf
 If (zfLoopCallSite<>0 Or zfDelayCallSite<>0) And OutBroke()<>0
  PrintN("Forge run cancelled.")
 ElseIf zfDelayFailure=1
  PrintN("!! Forge Delay expects 0 to 86400000 milliseconds.")
 ElseIf zfDelayFailure=2
  PrintN("!! Forge Delay could not take the native timer.")
 ElseIf zfDrawFailure<>0
  ZfDrawReport(zfDrawFailure)
 Else
  Print("Forge result ") : PrintDec(value) : PrintNl()
 EndIf
EndProcedure

Procedure ZfStorageError()
 Print("!! Forge storage: ") : UartWriteStr(HwFileErrorText()) : PrintNl()
EndProcedure

Procedure.i ZfPath()
 Protected n.i=ParseStoragePath()
 SkipSpace()
 If n<1 Or gLine[gPos]<>0
  PrintN("!! Forge expects one storage path. Quote paths containing spaces.")
  ProcedureReturn 0
 EndIf
 ProcedureReturn n
EndProcedure

Procedure.i ZfReadSource(path.i)
 Protected bytes.i,got.i,i.i,c.i
 If HwFileOpen(path)=0 : ZfStorageError() : ProcedureReturn -1 : EndIf
 bytes=HwFileSize()
 If bytes<0 Or bytes>#ZF_SOURCE_BYTES
  HwFileClose()
  PrintN("!! Forge source exceeds 8192 bytes.")
  ProcedureReturn -1
 EndIf
 If bytes>0 : got=HwFileReadAt(0,@zfIncoming[0],bytes) : EndIf
 If got<>bytes
  ZfStorageError() : HwFileClose() : ProcedureReturn -1
 EndIf
 HwFileClose()
 For i=0 To bytes-1
  c=zfIncoming[i]
  If (c<32 And c<>9 And c<>10 And c<>13) Or c>126
   PrintN("!! Forge source must use ASCII text.")
   ProcedureReturn -1
  EndIf
 Next
 ProcedureReturn bytes
EndProcedure

Procedure ZfLoad()
 Protected bytes.i=ZfReadSource(@gName[0]),i.i
 If bytes<0 : ProcedureReturn : EndIf
 For i=0 To bytes-1 : zfProgram[i]=zfIncoming[i] : Next
 zfProgramBytes=bytes
 Print("Forge loaded ") : PrintDec(bytes) : PrintN(" bytes")
EndProcedure

Procedure.i ZfPmfPath(bytes.i)
 If bytes>=5
  If gName[bytes-4]=46 And ZfLower(gName[bytes-3])=112 And ZfLower(gName[bytes-2])=109 And ZfLower(gName[bytes-1])=102
   ProcedureReturn 1
  EndIf
 EndIf
 PrintN("!! Forge output requires a .pmf path.")
 ProcedureReturn 0
EndProcedure

Procedure ZfWriteProgram(source.i,bytes.i)
 Protected n.i=ZfContainer(source,bytes)
 If n=0 : ProcedureReturn : EndIf
 If HwFileWriteAll(@gName[0],@zfImage[0],n)=0
  ZfStorageError()
 Else
  Print("Forge wrote ") : PrintDec(n) : PrintN(" bytes")
 EndIf
EndProcedure

Procedure ZfBuild()
 Protected sourceBytes.i=ParseStoragePath(),outBytes.i,i.i
 If sourceBytes>0
  For i=0 To sourceBytes : gName2[i]=gName[i] : Next
  outBytes=ParseStoragePath()
 EndIf
 SkipSpace()
 If sourceBytes<1 Or outBytes<1 Or gLine[gPos]<>0
  PrintN("!! Forge build expects a source path and a .pmf output path.")
  ProcedureReturn
 EndIf
 If ZfPmfPath(outBytes)=0 : ProcedureReturn : EndIf
 If HwStorageUp()=0 : ProcedureReturn : EndIf
 sourceBytes=ZfReadSource(@gName2[0])
 If sourceBytes>=0 : ZfWriteProgram(@zfIncoming[0],sourceBytes) : EndIf
EndProcedure

Procedure ZfList()
 Protected i.i,c.i
 While i<zfProgramBytes
  c=zfProgram[i]
  If c=13 Or c=10
   PrintNl()
   If c=13 And i+1<zfProgramBytes And zfProgram[i+1]=10 : i=i+1 : EndIf
  Else
   UartWrite(c)
  EndIf
  i=i+1
 Wend
 If i>0 And zfProgram[i-1]<>10 And zfProgram[i-1]<>13 : PrintNl() : EndIf
EndProcedure

Procedure ZfAppend(start.i)
 Protected n.i=gLineLen-start,i.i,separator.i,last.i
 If zfProgramBytes>0
  last=zfProgram[zfProgramBytes-1]
  separator=Bool(last<>10 And last<>13)
 EndIf
 If n<0 Or n+separator>=#ZF_SOURCE_BYTES-zfProgramBytes
  PrintN("!! Forge editor is full.")
  ProcedureReturn
 EndIf
 If separator<>0
  zfProgram[zfProgramBytes]=10
  zfProgramBytes=zfProgramBytes+1
 EndIf
 For i=0 To n-1 : zfProgram[zfProgramBytes+i]=gLine[start+i]&255 : Next
 zfProgram[zfProgramBytes+n]=10
 zfProgramBytes=zfProgramBytes+n+1
EndProcedure

Procedure ZfHelp()
 PrintN("Forge for Zentaji")
 PrintN("  print <integer expression>      compile and run an immediate expression")
 PrintN("  Inkey() in expressions          poll the native keyboard without waiting")
 PrintN("  add <source>                    append a line to the program")
 PrintN("  list | new | run                view, clear or run the current program")
 PrintN("  load <path> | save <path>        read or write PureMetal source")
 PrintN("  compile <path.pmf>              build the current editor program")
 PrintN("  build <source> <output.pmf>     compile a file without changing the editor")
 CompilerIf Defined(ANVIL_ZENTAJI_FORGE_SOUND,#PB_Constant)
 PrintN("  sound [<Hz> <ms> | off]         play, stop or check a tone")
 PrintN("  play <Hz> <ms> [<Hz> <ms> ...]  play notes and rests, use 0 Hz for a rest")
 CompilerEndIf
 CompilerIf Defined(ANVIL_ZENTAJI_FORGE_DRAW,#PB_Constant)
 PrintN("  canvas [on | off | clear]       use the 320x180 drawing area")
 PrintN("  color <r> <g> <b>               set the drawing color")
 PrintN("  plot <x> <y>                    draw a point")
 PrintN("  line <x1> <y1> <x2> <y2>        draw a line")
 PrintN("  circle <x> <y> <radius>         draw a circle outline")
 PrintN("  fill <x> <y> <width> <height>   fill a rectangle")
 PrintN("  sprite load <slot> <path>       load PNG into slot 1 through 4")
 PrintN("  sprite <slot> <x> <y> [w h]     draw a loaded image")
 PrintN("  sprite unload <slot>            release an unused image")
 CompilerEndIf
 PrintN("  exit                            return to Anvil")
 PrintN("Enter source lines directly at forge>. Procedure.q Main() is the entry.")
 PrintN("Declare helpers with Procedure.q Name(arg.q) and finish with EndProcedure.")
 PrintN("Use Protected name.q = expression, assignments and ProcedureReturn.")
 PrintN("Blocks: If/ElseIf/Else/EndIf, While/Wend, Repeat/Until/ForEver.")
 PrintN("Break and Continue affect the innermost loop.")
 PrintN("Global Dim name.type[count] gives shared indexed storage. Use name[index].")
 PrintN("Array types: .a, .b, .c, .w, .u, .l, .i, .q. Use .a for raw bytes.")
 PrintN("FileSize(path), FileRead(path,buffer,offset,count), FileWrite(path,buffer,count).")
 PrintN("Delay(milliseconds) sleeps on the native timer. Ctrl+C cancels a loop or delay.")
 PrintN("In a program use Color(...), Plot(...), Line(...), Circle(...), Fill(...),")
 PrintN("Sprite(...), CanvasClear() and Present() to draw on the Forge canvas.")
EndProcedure

CompilerIf Defined(ANVIL_ZENTAJI_FORGE_SOUND,#PB_Constant)
Global Dim zfPlayNotes.ZentajiSoundNote[#ZEN_TONE_MAX_NOTES]

Procedure.i ZfReadNote(*note.ZentajiSoundNote)
 *note\frequency=ParseDec()
 If gParseOk=0 Or (gLine[gPos]<>32 And gLine[gPos]<>9) : ProcedureReturn 0 : EndIf
 *note\milliseconds=ParseDec()
 If gParseOk=0 Or (gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9) : ProcedureReturn 0 : EndIf
 SkipSpace()
 ProcedureReturn 1
EndProcedure

Procedure.i ZfSoundReply(result.i)
 Select result
  Case #ZEN_TONE_OK : PrintN("Forge sound playing")
  Case #ZEN_TONE_BUSY : PrintN("!! The sound device is already in use.")
  Case #ZEN_TONE_NO_DEVICE : PrintN("!! No supported Zentaji sound device is available.")
  Case #ZEN_TONE_REFUSED : PrintN("!! The sound device refused the playback ring.")
  Default : ProcedureReturn 0
 EndSelect
 ProcedureReturn 1
EndProcedure

Procedure ZfSound()
 Protected start.i=gPos,note.ZentajiSoundNote
 If gLine[gPos]=0
  ZentajiSoundPump()
  If ZentajiSoundOwned()<>0 : PrintN("Forge sound playing")
  Else : PrintN("Forge sound idle")
  EndIf
  ProcedureReturn
 EndIf
 gWordAt=gPos
 While gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9 : gPos=gPos+1 : Wend
 gWordLen=gPos-gWordAt
 SkipSpace()
 If WordIs("off")<>0 And gLine[gPos]=0
  If ZentajiSoundStop()<>0 : PrintN("Forge sound idle")
  Else : PrintN("!! Forge lost the sound device. Its current owner was left alone.")
  EndIf
  ProcedureReturn
 EndIf
 gPos=start
 If ZfReadNote(@note)<>0 And gLine[gPos]=0
  If ZfSoundReply(ZentajiSoundStart(note\frequency,note\milliseconds))<>0 : ProcedureReturn : EndIf
 EndIf
 PrintN("!! Forge sound expects 20 to 8000 Hz below half the device rate and 1 to 500 ms, or off.")
EndProcedure

Procedure ZfPlay()
 Protected count.i,valid.i=1
 While gLine[gPos]<>0 And count<#ZEN_TONE_MAX_NOTES
  If ZfReadNote(@zfPlayNotes[count])=0 : valid=0 : Break : EndIf
  count=count+1
 Wend
 If valid<>0 And count>0 And gLine[gPos]=0
  If ZfSoundReply(ZentajiSoundPlay(@zfPlayNotes[0],count))<>0 : ProcedureReturn : EndIf
 EndIf
 PrintN("!! Forge play expects up to 16 Hz and ms pairs, lasting at most 4000 ms total.")
 PrintN("   Use 20 to 8000 Hz below half the device rate, or 0 for a rest, and 1 to 500 ms per pair.")
EndProcedure
CompilerEndIf

CompilerIf Defined(ANVIL_ZENTAJI_FORGE_DRAW,#PB_Constant)
Declare ZfSprite()

Procedure ZfCanvas()
 If zngUp=0 Or zngFault<>0
  PrintN("!! Forge drawing needs the native Vulkan console.")
  ProcedureReturn
 EndIf
 gWordAt=gPos
 While gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9 : gPos=gPos+1 : Wend
 gWordLen=gPos-gWordAt
 SkipSpace()
 If gLine[gPos]<>0
  PrintN("!! Forge canvas expects on, off or clear.")
 ElseIf gWordLen=0
  If ZentajiForgeCanvasTop()<znsHeight : PrintN("Forge canvas 320x180")
  Else : PrintN("Forge canvas hidden")
  EndIf
 ElseIf WordIs("on")<>0
  ZentajiForgeCanvasShow(1)
 ElseIf WordIs("off")<>0
  ZentajiForgeCanvasShow(0)
 ElseIf WordIs("clear")<>0
  ZentajiForgeCanvasClear()
 Else
  PrintN("!! Forge canvas expects on, off or clear.")
 EndIf
EndProcedure

Procedure.i ZfDrawRead(kind.i,*values)
 Protected n.i=ZfDrawArity(kind),i.i,value.i
 For i=0 To n-1
  value=ParseDec()
  If gParseOk=0 Or value<0 : ProcedureReturn 0 : EndIf
  If i<n-1 And gLine[gPos]<>32 And gLine[gPos]<>9 : ProcedureReturn 0 : EndIf
  PokeI(*values+8*i,value)
 Next
 SkipSpace()
 ProcedureReturn Bool(gLine[gPos]=0)
EndProcedure

Procedure ZfDraw(kind.i)
 Dim values.i[4]
 values[2]=0 : values[3]=0
 If ZfDrawRead(kind,@values[0])=0
  ZfDrawReport(#ZFG_BAD)
 Else
  ZfDrawReport(ZentajiForgeCanvasDraw(kind,values[0],values[1],values[2],values[3]))
 EndIf
EndProcedure
CompilerEndIf

Procedure.i ZfCommand(interactive.i)
 Protected start.i,pathBytes.i
 If gLineCtrlC<>0 : ProcedureReturn 1 : EndIf
 If gLineTrunc<>0 : PrintN("!! Forge input line was truncated.") : ProcedureReturn 1 : EndIf
 SkipSpace() : start=gPos
 While gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9 : gPos=gPos+1 : Wend
 gWordAt=start : gWordLen=gPos-start
 SkipSpace()
 If gWordLen=0 : ProcedureReturn 1 : EndIf
 If interactive<>0 And gLine[gPos]=61 : ZfAppend(0) : ProcedureReturn 1 : EndIf
 CompilerIf Defined(ANVIL_ZENTAJI_FORGE_SOUND,#PB_Constant)
 If WordIs("sound")<>0 : ZfSound() : ProcedureReturn 1 : EndIf
 If WordIs("play")<>0 : ZfPlay() : ProcedureReturn 1 : EndIf
 CompilerEndIf
 CompilerIf Defined(ANVIL_ZENTAJI_FORGE_DRAW,#PB_Constant)
 If WordIs("canvas")<>0 : ZfCanvas() : ProcedureReturn 1 : EndIf
 If WordIs("color")<>0 Or WordIs("colour")<>0 : ZfDraw(#ZFG_COLOR) : ProcedureReturn 1 : EndIf
 If WordIs("plot")<>0 : ZfDraw(#ZFG_PLOT) : ProcedureReturn 1 : EndIf
 If WordIs("line")<>0 : ZfDraw(#ZFG_LINE) : ProcedureReturn 1 : EndIf
 If WordIs("circle")<>0 : ZfDraw(#ZFG_CIRCLE) : ProcedureReturn 1 : EndIf
 If WordIs("fill")<>0 : ZfDraw(#ZFG_FILL) : ProcedureReturn 1 : EndIf
 If WordIs("sprite")<>0 : ZfSprite() : ProcedureReturn 1 : EndIf
 CompilerEndIf
 If WordIs("print")<>0
  ZfRun(@gLine[0]+gPos,gLineLen-gPos,1)
 ElseIf WordIs("add")<>0
  ZfAppend(gPos)
 ElseIf WordIs("load")<>0
  If ZfPath()<>0 And HwStorageUp()<>0 : ZfLoad() : EndIf
 ElseIf WordIs("save")<>0
  If ZfPath()<>0 And HwStorageUp()<>0
   If HwFileWriteAll(@gName[0],@zfProgram[0],zfProgramBytes)=0 : ZfStorageError()
   Else : PrintN("Forge source saved") : EndIf
  EndIf
 ElseIf WordIs("compile")<>0
  pathBytes=ZfPath()
  If pathBytes>0
   If ZfPmfPath(pathBytes)<>0 And HwStorageUp()<>0 : ZfWriteProgram(@zfProgram[0],zfProgramBytes) : EndIf
  EndIf
 ElseIf WordIs("build")<>0
  ZfBuild()
 ElseIf WordIs("list")<>0 Or WordIs("new")<>0 Or WordIs("run")<>0 Or WordIs("exit")<>0 Or WordIs("help")<>0
  If gLine[gPos]<>0
   PrintN("!! This Forge command takes no arguments.")
  ElseIf WordIs("list")<>0
   ZfList()
  ElseIf WordIs("new")<>0
   zfProgramBytes=0
  ElseIf WordIs("run")<>0
   ZfRun(@zfProgram[0],zfProgramBytes,0)
  ElseIf WordIs("exit")<>0
   ProcedureReturn 0
  Else
   ZfHelp()
  EndIf
 ElseIf interactive<>0
  ZfAppend(0)
 Else
  PrintN("!! Unknown Forge command. Type forge help.")
 EndIf
 ProcedureReturn 1
EndProcedure

Procedure CmdZentajiForge()
 SkipSpace()
 If gLine[gPos]<>0
  ZfCommand(0)
  ProcedureReturn
 EndIf
 PrintN("Zentaji PureMetal Forge. Type help for commands.")
 Repeat
  UartScreenStyle(#UART_SCREEN_STYLE_PROMPT)
  Print("forge> ")
  UartScreenStyle(#UART_SCREEN_STYLE_NORMAL)
  UartDrain()
  ReadLine()
  gPos=0
  OutBreakArm()
 Until ZfCommand(1)=0
EndProcedure
