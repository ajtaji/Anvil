; Source expansion belongs to the monitor owner. The parser and the file
; service are idle whenever this layer reads a dependency.
#ZF_EDITOR_BYTES=8192
#ZF_SOURCE_FILES=32
#ZF_SOURCE_DEPTH=8
#ZF_SOURCE_PATH_BYTES=1024
#ZF_SOURCE_RUNS=#ZF_SOURCE_FILES*2

Structure ZfSourceFile
 start.i
 bytes.i
 position.i
 line.i
 parent.i
 active.i
 path.a[#ZF_SOURCE_PATH_BYTES]
EndStructure

Structure ZfSourceRun
 expanded.i
 original.i
 file.i
EndStructure

Global Dim zfSources.ZfSourceFile[#ZF_SOURCE_FILES]
Global Dim zfSourceRuns.ZfSourceRun[#ZF_SOURCE_RUNS]
Global Dim zfEditorPath.a[#ZF_SOURCE_PATH_BYTES]
Global Dim zfSourceInputs.a[#ZF_SOURCE_BYTES]
Global Dim zfExpanded.a[#ZF_SOURCE_BYTES]
Global zfSourceCount.i,zfInputUsed.i,zfExpandedUsed.i,zfExpandedLine.i,zfSourceRunCount.i

Procedure ZfStorageError()
 Print("!! Forge storage: ") : UartWriteStr(HwFileErrorText()) : PrintNl()
EndProcedure

Procedure.i ZfReadSource(path.i,target.i,capacity.i)
 Protected bytes.i,got.i,i.i,c.i
 If HwFileOpen(path)=0 : ZfStorageError() : ProcedureReturn -1 : EndIf
 bytes=HwFileSize()
 If bytes<0 Or bytes>capacity
  HwFileClose()
  PrintN("!! Forge source exceeds the remaining source capacity.")
  ProcedureReturn -1
 EndIf
 If bytes>0 : got=HwFileReadAt(0,target,bytes) : EndIf
 If got<>bytes
  ZfStorageError() : HwFileClose() : ProcedureReturn -1
 EndIf
 HwFileClose()
 For i=0 To bytes-1
  c=PeekA(target+i)
  If (c<32 And c<>9 And c<>10 And c<>13) Or c>126
   PrintN("!! Forge source must use ASCII text.")
   ProcedureReturn -1
  EndIf
 Next
 ProcedureReturn bytes
EndProcedure

Procedure.i ZfPathSeparator(c.i)
 ProcedureReturn Bool(c=47 Or c=92)
EndProcedure

; Preserve spelling for file lookup. Canonical separators, dot components
; and the explicit partition make relative and rooted paths comparable.
Procedure.i ZfCanonicalSourcePath(parent.i,path.i,dst.i)
 Protected at.i,n.i=3,c.i,start.i,bytes.i,i.i,partition.i,rooted.i,base.i
 Dim resolved.a[#ZF_SOURCE_PATH_BYTES]
 rooted=ZfPathSeparator(PeekA(path))
 If DataPathIs(path)<>0
  If SettingsHas("data.path")<>0 : base=SettingsGet("data.path") : EndIf
  If DataPathJoin(base,path,@resolved[0],#ZF_SOURCE_PATH_BYTES)<1 : ProcedureReturn 0 : EndIf
  path=@resolved[0] : rooted=1
 EndIf
 If fs_SplitPath(path)=0 : ProcedureReturn 0 : EndIf
 at=fs_rest : partition=fs_pathPartition
 If PeekA(path+1)=58 And PeekA(path)>=49 And PeekA(path)<=48+#FS_MAX_PARTITION
  rooted=1
 ElseIf parent<>0 And PeekA(parent)<>0 And path<>@resolved[0]
  partition=PeekA(parent)-48
  If rooted=0
   i=3
   While PeekA(parent+i)<>0
    If PeekA(parent+i)=47 : n=i+1 : EndIf
    i=i+1
   Wend
   For i=3 To n-1 : PokeA(dst+i,PeekA(parent+i)) : Next
  EndIf
 EndIf
 PokeA(dst,48+partition) : PokeA(dst+1,58) : PokeA(dst+2,47)
 While PeekA(at)<>0
  start=at
  While PeekA(at)<>0 And ZfPathSeparator(PeekA(at))=0
   If PeekA(at)=58 : ProcedureReturn 0 : EndIf
   at=at+1
  Wend
  bytes=at-start
  If bytes=2 And PeekA(start)=46 And PeekA(start+1)=46
   If n=3 : ProcedureReturn 0 : EndIf
   n=n-1
   While n>3 And PeekA(dst+n-1)<>47 : n=n-1 : Wend
  ElseIf bytes<>1 Or PeekA(start)<>46
   If bytes>=#ZF_SOURCE_PATH_BYTES-n : ProcedureReturn 0 : EndIf
   For i=0 To bytes-1 : PokeA(dst+n+i,PeekA(start+i)) : Next
   n=n+bytes : PokeA(dst+n,47) : n=n+1
  EndIf
  While ZfPathSeparator(PeekA(at))<>0 : at=at+1 : Wend
 Wend
 If n=3 : ProcedureReturn 0 : EndIf
 PokeA(dst+n-1,0)
 ProcedureReturn 1
EndProcedure

Procedure ZfSourceLocation(file.i,line.i,column.i)
 Print("!! Forge line ") : PrintDec(line)
 Print(", column ") : PrintDec(column)
 If PeekA(@zfSources[file]\path[0])<>0
  Print(" in ") : UartWriteStr(@zfSources[file]\path[0])
 EndIf
EndProcedure

Procedure ZfDiagnostic()
 Protected i.i=zfSourceRunCount-1,line.i=zfLine,file.i
 While i>=0
  If zfSourceRuns[i]\expanded<=zfLine
   file=zfSourceRuns[i]\file
   line=zfSourceRuns[i]\original+zfLine-zfSourceRuns[i]\expanded
   Break
  EndIf
  i=i-1
 Wend
 If zfSourceRunCount=0
  Print("!! Forge line ") : PrintDec(line)
  Print(", column ") : PrintDec(zfPos-zfLineStart+1)
 Else
  ZfSourceLocation(file,line,zfPos-zfLineStart+1)
 EndIf
 Print(": ") : UartWriteStr(zfError) : PrintNl()
EndProcedure

Procedure.i ZfSourceFail(file.i,line.i,column.i,*reason)
 ZfSourceLocation(file,line,column)
 Print(": ") : UartWriteStr(*reason) : PrintNl()
 ProcedureReturn -1
EndProcedure

Procedure.i ZfMapSourceLine(file.i,line.i)
 Protected i.i=zfSourceRunCount-1
 If i>=0
  If zfSourceRuns[i]\file=file And zfSourceRuns[i]\original+zfExpandedLine-zfSourceRuns[i]\expanded=line
   ProcedureReturn 1
  EndIf
 EndIf
 If zfSourceRunCount=#ZF_SOURCE_RUNS : ProcedureReturn 0 : EndIf
 i=zfSourceRunCount : zfSourceRunCount=i+1
 zfSourceRuns[i]\expanded=zfExpandedLine : zfSourceRuns[i]\original=line : zfSourceRuns[i]\file=file
 ProcedureReturn 1
EndProcedure

Procedure.i ZfAppendSourceLine(file.i,line.i,source.i,bytes.i)
 Protected i.i
 If bytes>=#ZF_SOURCE_BYTES-zfExpandedUsed Or ZfMapSourceLine(file,line)=0
  ProcedureReturn ZfSourceFail(file,line,1,"expanded source exceeds its capacity")
 EndIf
 For i=0 To bytes-1 : zfExpanded[zfExpandedUsed+i]=PeekA(source+i) : Next
 zfExpandedUsed=zfExpandedUsed+bytes : zfExpanded[zfExpandedUsed]=10
 zfExpandedUsed=zfExpandedUsed+1 : zfExpandedLine=zfExpandedLine+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfSourcePathIndex(path.i)
 Protected i.i,j.i,a.i,b.i,other.i
 For i=0 To zfSourceCount-1
  other=@zfSources[i]\path[0] : j=0
  Repeat
   a=ZfLower(PeekA(path+j)) : b=ZfLower(PeekA(other+j))
   If a<>b : Break : EndIf
   If a=0 : ProcedureReturn i : EndIf
   j=j+1
  ForEver
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfOpenSource(file.i,parent.i)
 Protected *entry.ZfSourceFile=@zfSources[file]
 *entry\start=@zfSourceInputs[0]+zfInputUsed
 *entry\bytes=ZfReadSource(@*entry\path[0],*entry\start,#ZF_SOURCE_BYTES-zfInputUsed)
 If *entry\bytes<0 : ProcedureReturn 0 : EndIf
 zfInputUsed=zfInputUsed+*entry\bytes
 *entry\parent=parent : *entry\position=0 : *entry\line=1 : *entry\active=1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfReadIncludePath(path.i)
 Protected n.i
 If ZfTake(34)=0 : ProcedureReturn 0 : EndIf
 While ZfByte()<>34 And ZfByte()>=32 And n<#ZF_SOURCE_PATH_BYTES-1
  PokeA(path+n,ZfByte()) : n=n+1 : zfPos=zfPos+1
 Wend
 PokeA(path+n,0)
 If n=0 Or ZfByte()<>34 : ProcedureReturn 0 : EndIf
 zfPos=zfPos+1
 ProcedureReturn ZfLineDone()
EndProcedure

Procedure.i ZfExpandSources(editor.i,bytes.i,path.i)
 Protected *file.ZfSourceFile,current.i,line.i,column.i,child.i,depth.i=1,nextLine.i,i.i
 Dim literal.a[#ZF_SOURCE_PATH_BYTES]
 Dim resolved.a[#ZF_SOURCE_PATH_BYTES]
 zfSourceCount=1 : zfInputUsed=0 : zfExpandedUsed=0 : zfExpandedLine=1 : zfSourceRunCount=0
 zfSources[0]\path[0]=0
 If editor=0
  If ZfCanonicalSourcePath(0,path,@zfSources[0]\path[0])=0
   PrintN("!! Forge could not resolve the source path.") : ProcedureReturn -1
  EndIf
  If ZfOpenSource(0,-1)=0 : ProcedureReturn -1 : EndIf
 Else
  i=0
  While PeekA(path+i)<>0
   zfSources[0]\path[i]=PeekA(path+i) : i=i+1
  Wend
  zfSources[0]\path[i]=0
  zfSources[0]\start=editor : zfSources[0]\bytes=bytes : zfInputUsed=bytes
  zfSources[0]\parent=-1 : zfSources[0]\position=0 : zfSources[0]\line=1 : zfSources[0]\active=1
 EndIf
 Repeat
  *file=@zfSources[current]
  If *file\position>=*file\bytes
   *file\active=0
   If current=0
    If ZfMapSourceLine(0,*file\line)=0 : ProcedureReturn ZfSourceFail(0,*file\line,1,"source map is full") : EndIf
    ProcedureReturn zfExpandedUsed
   EndIf
   current=*file\parent : depth=depth-1
   Continue
  EndIf

  zfSource=*file\start : zfPos=*file\position
  line=*file\line : *file\line=line+1
  nextLine=ZfNextLine(*file\bytes) : *file\position=nextLine
  ZfSpace() : column=zfPos-zfLineStart+1
  If ZfKeyword("xincludefile")=0
   If ZfAppendSourceLine(current,line,zfSource+zfLineStart,zfEnd-zfLineStart)<0 : ProcedureReturn -1 : EndIf
   Continue
  EndIf
  If ZfReadIncludePath(@literal[0])=0 : ProcedureReturn ZfSourceFail(current,line,column,"expected one quoted XIncludeFile path") : EndIf
  If ZfCanonicalSourcePath(@*file\path[0],@literal[0],@resolved[0])=0
   ProcedureReturn ZfSourceFail(current,line,column,"could not resolve XIncludeFile path")
  EndIf
  If ZfAppendSourceLine(current,line,0,0)<0 : ProcedureReturn -1 : EndIf
  child=ZfSourcePathIndex(@resolved[0])
  If child>=0
   If zfSources[child]\active<>0 : ProcedureReturn ZfSourceFail(current,line,column,"cyclic XIncludeFile") : EndIf
   Continue
  EndIf
  If zfSourceCount=#ZF_SOURCE_FILES Or depth=#ZF_SOURCE_DEPTH
   ProcedureReturn ZfSourceFail(current,line,column,"XIncludeFile exceeds the source file or nesting limit")
  EndIf
  If HwStorageUp()=0 : ProcedureReturn ZfSourceFail(current,line,column,"XIncludeFile requires mounted storage") : EndIf
  child=zfSourceCount
  i=0
  While PeekA(@resolved[0]+i)<>0
   zfSources[child]\path[i]=PeekA(@resolved[0]+i) : i=i+1
  Wend
  zfSources[child]\path[i]=0
  If ZfOpenSource(child,current)=0
   ZfSourceLocation(current,line,column) : Print(": could not read XIncludeFile ")
   UartWriteStr(@resolved[0]) : PrintNl()
   ProcedureReturn -1
  EndIf
  zfSourceCount=zfSourceCount+1 : depth=depth+1 : current=child
 ForEver
EndProcedure
