#ZF_PROCEDURES=16
#ZF_PARAMETERS=8
#ZF_CALL_MARK=124

Structure ZfProcedure
 nameStart.i
 nameBytes.i
 arguments.i
 entry.i
 calls.i
 reaches.i
EndStructure

Structure ZfArgumentList
 target.i
 base.i
 completed.i
EndStructure

Global Dim zfProcedures.ZfProcedure[#ZF_PROCEDURES]
Global Dim zfArguments.ZfArgumentList[#ZF_OPERATORS]
Global zfProcedureCount.i,zfMainProc.i,zfCurrentProc.i

Procedure.i ZfFindProcedure(start.i,bytes.i)
 Protected i.i
 For i=0 To zfProcedureCount-1
  If zfProcedures[i]\nameBytes=bytes
   If ZfSameName(start,zfProcedures[i]\nameStart,bytes)<>0 : ProcedureReturn i : EndIf
  EndIf
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfReadSignature(record.i)
 Protected n.i,start.i,entry.i,index.i,isMain.i,i.i
 If ZfKeyword("procedure")=0 Or ZfTake(46)=0 Or ZfTake(113)=0
  ProcedureReturn ZfFail("expected Procedure.q Name(...)")
 EndIf
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 Or ZfTake(40)=0 : ProcedureReturn ZfFail("expected procedure name and parameter list") : EndIf
 index=ZfFindProcedure(start,n)
 isMain=ZfNameIs(start,n,"main")
 If record<>0
  If index>=0 Or ZfFindArray(start,n)>=0 : ProcedureReturn ZfFail("procedure is already defined") : EndIf
  If ZfNameIs(start,n,"inkey")<>0 Or ZfNameIs(start,n,"delay")<>0 Or ZfDrawingName(start,n)<>0
   ProcedureReturn ZfFail("this procedure name is reserved")
  EndIf
  If zfProcedureCount>=#ZF_PROCEDURES : ProcedureReturn ZfFail("at most 16 procedures are supported") : EndIf
  index=zfProcedureCount
 EndIf
 zfVariableCount=0
 If ZfTake(41)=0
  Repeat
   ZfSpace()
   entry=zfPos : i=ZfName()
   If i=0 : ProcedureReturn ZfFail("expected parameter name") : EndIf
   If ZfFind(entry,i)<>0 Or ZfFindArray(entry,i)>=0 : ProcedureReturn ZfFail("parameter is already declared") : EndIf
   If ZfTake(46)=0 Or ZfTake(113)=0 : ProcedureReturn ZfFail("parameters require .q") : EndIf
   If zfVariableCount>=#ZF_PARAMETERS : ProcedureReturn ZfFail("at most eight parameters are supported") : EndIf
   zfVariables[zfVariableCount]\start=entry : zfVariables[zfVariableCount]\length=i
   zfVariableCount=zfVariableCount+1
   If ZfTake(41)<>0 : Break : EndIf
   If ZfTake(44)=0 : ProcedureReturn ZfFail("expected comma or end of parameter list") : EndIf
  ForEver
 EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of procedure header") : EndIf
 If isMain<>0 And zfVariableCount<>0 : ProcedureReturn ZfFail("Main takes no parameters") : EndIf
 If record<>0
  zfProcedures[index]\nameStart=start : zfProcedures[index]\nameBytes=n
  zfProcedures[index]\arguments=zfVariableCount : zfProcedures[index]\entry=-1
  zfProcedures[index]\calls=0 : zfProcedures[index]\reaches=0
  zfProcedureCount=zfProcedureCount+1
  If isMain<>0 : zfMainProc=index : EndIf
 Else
  If index<0 : ProcedureReturn ZfFail("unknown procedure header") : EndIf
  zfCurrentProc=index : zfProcedures[index]\entry=zfUsed
  For i=0 To zfVariableCount-1
   If ZfAlu(#ZF_ADD,16+i,1+i,0)=0 : ProcedureReturn 0 : EndIf
  Next
 EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfScanProcedures(bytes.i)
 Protected cursor.i,nextLine.i,first.i=zfPos,line.i=zfLine
 While zfPos<bytes
  nextLine=ZfNextLine(bytes)
  ZfSpace() : cursor=zfPos
  If ZfKeyword("procedure")<>0 And ZfTake(46)<>0
   zfPos=cursor
   If ZfReadSignature(1)=0 : ProcedureReturn 0 : EndIf
  EndIf
  zfPos=nextLine : zfLine=zfLine+1
 Wend
 If zfMainProc<0 : ProcedureReturn ZfFail("program must define Procedure.q Main()") : EndIf
 zfPos=first : zfLine=line : zfLineStart=first
 ProcedureReturn 1
EndProcedure

; The graph contains transitive reachability after every accepted edge.
; A new edge extends the caller and every procedure that reaches it.
Procedure.i ZfRecordCall(target.i)
 Protected callerBit.i=1<<zfCurrentProc,targetBit.i=1<<target,reach.i,i.i
 If target=zfCurrentProc Or (zfProcedures[target]\reaches&callerBit)<>0
  ProcedureReturn ZfFail("recursive procedure calls are not supported")
 EndIf
 If (zfProcedures[zfCurrentProc]\reaches&targetBit)<>0 : ProcedureReturn 1 : EndIf
 reach=targetBit|zfProcedures[target]\reaches
 zfProcedures[zfCurrentProc]\reaches=zfProcedures[zfCurrentProc]\reaches|reach
 For i=0 To zfProcedureCount-1
  If (zfProcedures[i]\reaches&callerBit)<>0 : zfProcedures[i]\reaches=zfProcedures[i]\reaches|reach : EndIf
 Next
 ProcedureReturn 1
EndProcedure

Procedure.i ZfRegisterFrame(first.i,last.i,loadFrame.i)
 If loadFrame<>0
  ProcedureReturn ZfEmit(#ZF_LDM|(first<<8)|(255<<16)|(last<<24)|(1<<32))
 EndIf
 ProcedureReturn ZfEmit(#ZF_STM|(first<<8)|(255<<16)|(last<<24)|(2<<32))
EndProcedure

Procedure.i ZfEmitReturn(interrupted.i)
 ; A negative ordinary result remains valid. r2 carries only unwind state.
 If zfCurrentProc<>zfMainProc
  If ZfAlu(#ZF_ADD,2,interrupted,0)=0 : ProcedureReturn 0 : EndIf
 EndIf
 ProcedureReturn ZfEmit(#ZF_JR|(254<<8))
EndProcedure

Procedure.i ZfInvoke(target.i,base.i,arguments.i)
 Protected i.i,lastLocal.i=15+zfVariableCount,lastLive.i=#ZF_TEMP_FIRST+base-1
 Protected keepControl.i=Bool(zfLoopDepth<>0 Or zfSelectDepth<>0)
 If target=zfMainProc : ProcedureReturn ZfFail("Main is the program entry and cannot be called") : EndIf
 If arguments<>zfProcedures[target]\arguments : ProcedureReturn ZfFail("wrong argument count for procedure") : EndIf
 If ZfRecordCall(target)=0 : ProcedureReturn 0 : EndIf
 If base=0 Or lastLive<lastLocal : lastLive=lastLocal : EndIf
 lastLive=lastLive|1
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(#ZF_LINK_SAVE,lastLive,0)=0 : ProcedureReturn 0 : EndIf
 If keepControl<>0
  If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,0)=0 : ProcedureReturn 0 : EndIf
 EndIf
 For i=0 To arguments-1
  If ZfAlu(#ZF_ADD,1+i,#ZF_TEMP_FIRST+base+i,0)=0 : ProcedureReturn 0 : EndIf
 Next
 zfProcedures[target]\calls=ZfEmitPending(#ZF_CALL|(254<<8),zfProcedures[target]\calls)
 If zfProcedures[target]\calls=0 : ProcedureReturn 0 : EndIf
 If keepControl<>0
  If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,1)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfRegisterFrame(#ZF_LINK_SAVE,lastLive,1)=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_BEQ|(2<<8)|(2<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_JR|(254<<8))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,#ZF_TEMP_FIRST+base,1,0)
EndProcedure
