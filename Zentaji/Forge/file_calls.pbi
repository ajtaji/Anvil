XIncludeFile "Zentaji/Forge/file_abi.pbi"

#ZF_FILE_MARK=122
Global zfFileCallSite.i

Structure ZfFileArguments
 kind.i
 pathArray.i
 pathStart.i
 pathBytes.i
 buffer.i
EndStructure
Global Dim zfFiles.ZfFileArguments[#ZF_OPERATORS]

Procedure.i ZfFileName(start.i,bytes.i)
 If ZfNameIs(start,bytes,"filesize")<>0 : ProcedureReturn #ZFF_SIZE : EndIf
 If ZfNameIs(start,bytes,"fileread")<>0 : ProcedureReturn #ZFF_READ : EndIf
 If ZfNameIs(start,bytes,"filewrite")<>0 : ProcedureReturn #ZFF_WRITE : EndIf
 If ZfNameIs(start,bytes,"pmfwrite")<>0 : ProcedureReturn #ZFF_PMF_WRITE : EndIf
 ProcedureReturn 0
EndProcedure

Procedure.i ZfReadFileArray()
 Protected start.i,n.i,array.i
 ZfSpace()
 start=zfPos : n=ZfName()
 array=ZfFindArray(start,n)
 If n=0 Or array<0
  ZfFail("expected a declared .a array")
  ProcedureReturn -1
 EndIf
 If zfStorage[array]\loadOp<>#ZF_LD8U
  ZfFail("file paths and buffers use global .a arrays")
  ProcedureReturn -1
 EndIf
 ProcedureReturn array
EndProcedure

Procedure.i ZfFilePrefix(index.i,kind.i)
 Protected *file.ZfFileArguments=@zfFiles[index],n.i
 *file\kind=kind : *file\buffer=-1 : *file\pathArray=-1
 If ZfTake(34)<>0
  *file\pathStart=zfPos
  While ZfByte()<>34 And ZfByte()>=32 And n<#ZFF_PATH_BYTES
   zfPos=zfPos+1 : n=n+1
  Wend
  If n=0 Or n>=#ZFF_PATH_BYTES Or ZfByte()<>34 : ProcedureReturn ZfFail("expected a quoted file path of 1 to 255 bytes") : EndIf
  zfPos=zfPos+1
  *file\pathBytes=n+1
 Else
  *file\pathArray=ZfReadFileArray()
  If *file\pathArray<0 : ProcedureReturn 0 : EndIf
  *file\pathBytes=zfStorage[*file\pathArray]\count
  If *file\pathBytes>#ZFF_PATH_BYTES : *file\pathBytes=#ZFF_PATH_BYTES : EndIf
 EndIf
 zfArguments[index]\base=zfValues : zfArguments[index]\completed=0
 If kind=#ZFF_SIZE
  If ZfTake(41)=0 : ProcedureReturn ZfFail("FileSize takes one path") : EndIf
  ProcedureReturn 1
 EndIf
 If ZfTake(44)=0 : ProcedureReturn ZfFail("expected comma and file buffer") : EndIf
 *file\buffer=ZfReadFileArray()
 If *file\buffer<0 : ProcedureReturn 0 : EndIf
 If ZfTake(44)=0 : ProcedureReturn ZfFail("expected comma after file buffer") : EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfFilePath(*file.ZfFileArguments)
 Protected branch.i,at.i,offset.i
 If *file\pathArray>=0 : ProcedureReturn ZfStorageAddress(*file\pathArray,2) : EndIf
 branch=zfUsed
 If ZfEmit(#ZF_JMP)=0 : ProcedureReturn 0 : EndIf
 at=zfUsed
 For offset=0 To *file\pathBytes-1 Step 8
  If ZfEmit(0)=0 : ProcedureReturn 0 : EndIf
 Next
 For offset=0 To *file\pathBytes-2
  PokeA(zfCode+at+offset,PeekA(zfSource+*file\pathStart+offset))
 Next
 ZfPatchBranch(branch,zfUsed)
 ProcedureReturn ZfEmit(#ZF_LAPC|(2<<8)|(((at-zfUsed)&$FFFFFFFF)<<32))
EndProcedure

Procedure.i ZfEmitFile(index.i)
 Protected *file.ZfFileArguments=@zfFiles[index],rd.i=#ZF_TEMP_FIRST+zfArguments[index]\base
 If ZfFilePath(*file)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI|(3<<8)|(*file\pathBytes<<32))=0 : ProcedureReturn 0 : EndIf
 If *file\buffer>=0
  If ZfStorageAddress(*file\buffer,4)=0 : ProcedureReturn 0 : EndIf
  If ZfEmit(#ZF_LI|(5<<8)|(zfStorage[*file\buffer]\count<<32))=0 : ProcedureReturn 0 : EndIf
  If *file\kind=#ZFF_READ
   If ZfAlu(#ZF_ADD,6,rd,0)=0 Or ZfAlu(#ZF_ADD,7,rd+1,0)=0 : ProcedureReturn 0 : EndIf
  Else
   If ZfAlu(#ZF_ADD,6,0,0)=0 Or ZfAlu(#ZF_ADD,7,rd,0)=0 : ProcedureReturn 0 : EndIf
  EndIf
 EndIf
 If ZfEmit(#ZF_LI|(1<<8)|(*file\kind<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 zfFileCallSite=ZfEmitPending(#ZF_CALL|(254<<8),zfFileCallSite)
 If zfFileCallSite=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,rd,1,0)
EndProcedure

Procedure.i ZfFileBoundary(separator.i)
 Protected index.i=zfOps-1,expected.i=1+Bool(zfFiles[index]\kind=#ZFF_READ),n.i=zfArguments[index]\completed+1
 If separator=44
  If n>=expected : ProcedureReturn ZfFail("too many file arguments") : EndIf
  zfArguments[index]\completed=n
  ProcedureReturn 1
 EndIf
 If n<>expected : ProcedureReturn ZfFail("wrong argument count for file operation") : EndIf
 If ZfEmitFile(index)=0 : ProcedureReturn 0 : EndIf
 zfTruthValues[zfArguments[index]\base]=0
 zfValues=zfArguments[index]\base+1
 zfOps=zfOps-1
 ProcedureReturn 1
EndProcedure
