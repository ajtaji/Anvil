#ZF_PROCEDURES=128
#ZF_REACH_WORDS=(#ZF_PROCEDURES+63)/64
#ZF_CALL_EDGES=#ZF_PROCEDURES*#ZF_PROCEDURES
#ZF_CALL_BUDGET=640 ; 10 KiB in aligned 16-byte frames
#ZF_PARAMETERS=15
#ZF_CALL_MARK=124

Structure ZfProcedure
 nameStart.i
 nameBytes.i
 arguments.i
 required.i
 entry.i
 calls.i
 line.i
 lineStart.i
 reaches.q[#ZF_REACH_WORDS]
 defaults.q[#ZF_PARAMETERS]
EndStructure

Structure ZfArgumentList
 target.i
 base.i
 completed.i
EndStructure

Global Dim zfProcedures.ZfProcedure[#ZF_PROCEDURES]
Global Dim zfArguments.ZfArgumentList[#ZF_OPERATORS]
Global Dim zfCallFrames.a[#ZF_CALL_EDGES]
Global Dim zfFramePeak.i[#ZF_PROCEDURES]
Global Dim zfFramePending.u[#ZF_PROCEDURES]
Global Dim zfFrameReady.u[#ZF_PROCEDURES]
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
 Protected n.i,start.i,entry.i,index.i,isMain.i,i.i,required.i=-1,value.q
 Protected *p.ZfProcedure
 If ZfKeyword("procedure")=0 Or ZfIntType()=0
  ProcedureReturn ZfFail("expected Procedure.i or Procedure.q Name(...)")
 EndIf
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 Or ZfTake(40)=0 : ProcedureReturn ZfFail("expected procedure name and parameter list") : EndIf
 index=ZfFindProcedure(start,n)
 isMain=ZfNameIs(start,n,"main")
 If record<>0
  If index>=0 Or ZfFindStorage(start,n)>=0 : ProcedureReturn ZfFail("procedure is already defined") : EndIf
  If ZfNameIs(start,n,"inkey")<>0 Or ZfNameIs(start,n,"delay")<>0 Or ZfDrawingName(start,n)<>0
   ProcedureReturn ZfFail("this procedure name is reserved")
  EndIf
  If zfProcedureCount>=#ZF_PROCEDURES : ProcedureReturn ZfFail("at most 128 procedures are supported") : EndIf
  index=zfProcedureCount
 ElseIf index<0
  ProcedureReturn ZfFail("unknown procedure header")
 EndIf
 *p=@zfProcedures[index]
 zfVariableCount=0
 If ZfTake(41)=0
  Repeat
   ZfSpace()
   entry=zfPos : i=ZfName()
   If i=0 : ProcedureReturn ZfFail("expected parameter name") : EndIf
   If ZfFind(entry,i)<>0 Or ZfFindArray(entry,i)>=0 : ProcedureReturn ZfFail("parameter is already declared") : EndIf
   If ZfIntType()=0 : ProcedureReturn ZfFail("parameters require .i or .q") : EndIf
   If zfVariableCount>=#ZF_PARAMETERS : ProcedureReturn ZfFail("at most 15 parameters are supported") : EndIf
   If ZfTake(61)<>0
    If required<0 : required=zfVariableCount : EndIf
    If ZfExpression(0,44,0,0,0,0,@value,41)=0 : ProcedureReturn 0 : EndIf
    If record<>0 : *p\defaults[zfVariableCount]=value : EndIf
   ElseIf required>=0
    ProcedureReturn ZfFail("parameters after a default must also have defaults")
   EndIf
   zfVariables[zfVariableCount]\start=entry : zfVariables[zfVariableCount]\length=i
   zfVariableCount=zfVariableCount+1
   If ZfTake(41)<>0 : Break : EndIf
   If ZfTake(44)=0 : ProcedureReturn ZfFail("expected comma or end of parameter list") : EndIf
  ForEver
 EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of procedure header") : EndIf
 If isMain<>0 And zfVariableCount<>0 : ProcedureReturn ZfFail("Main takes no parameters") : EndIf
 If record<>0
  If required<0 : required=zfVariableCount : EndIf
  *p\nameStart=start : *p\nameBytes=n : *p\line=zfLine : *p\lineStart=zfLineStart
  *p\arguments=zfVariableCount : *p\required=required : *p\entry=-1 : *p\calls=0
  For i=0 To #ZF_REACH_WORDS-1 : *p\reaches[i]=0 : Next
  For i=0 To #ZF_PROCEDURES-1 : zfCallFrames[index*#ZF_PROCEDURES+i]=0 : Next
  zfProcedureCount=zfProcedureCount+1
  If isMain<>0 : zfMainProc=index : EndIf
 Else
  zfCurrentProc=index : *p\entry=zfUsed
  For i=0 To zfVariableCount-1
   If ZfAlu(#ZF_ADD,16+i,1+i,0)=0 : ProcedureReturn 0 : EndIf
  Next
 EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfScanProcedures(bytes.i)
 Protected cursor.i,nextLine.i,first.i=zfPos,line.i=zfLine,inRecord.i
 While zfPos<bytes
  nextLine=ZfNextLine(bytes,1)
  ZfSpace() : cursor=zfPos
  If inRecord<>0
   If ZfKeyword("endstructure")<>0 : inRecord=0 : EndIf
  ElseIf ZfKeyword("structure")<>0
   inRecord=1
  ElseIf ZfKeyword("procedure")<>0 And ZfTake(46)<>0
   zfPos=cursor
   If ZfReadSignature(1)=0 : ProcedureReturn 0 : EndIf
  EndIf
  ZfAdvanceStatement(nextLine,bytes)
 Wend
 If zfMainProc<0 : ProcedureReturn ZfFail("program must define an integer Main()") : EndIf
 zfPos=first : zfLine=line : zfLineStart=first
 ProcedureReturn 1
EndProcedure

; The graph contains transitive reachability after every accepted edge.
; A new edge extends the caller and every procedure that reaches it.
Procedure.i ZfRecordCall(target.i,frame.i)
 Protected caller.i=zfCurrentProc,callerWord.i=caller>>6,targetWord.i=target>>6
 Protected callerBit.q=1<<(caller&63),targetBit.q=1<<(target&63)
 Protected edge.i=caller*#ZF_PROCEDURES+target,i.i,word.i
 Protected *callee.ZfProcedure=@zfProcedures[target]
 If target=caller Or (*callee\reaches[callerWord]&callerBit)<>0
  ProcedureReturn ZfFail("recursive procedure calls are not supported")
 EndIf
 If frame>zfCallFrames[edge] : zfCallFrames[edge]=frame : EndIf
 If (zfProcedures[caller]\reaches[targetWord]&targetBit)<>0 : ProcedureReturn 1 : EndIf
 For i=0 To zfProcedureCount-1
  If i=caller Or (zfProcedures[i]\reaches[callerWord]&callerBit)<>0
   For word=0 To #ZF_REACH_WORDS-1
    zfProcedures[i]\reaches[word]=zfProcedures[i]\reaches[word]|*callee\reaches[word]
   Next
   zfProcedures[i]\reaches[targetWord]=zfProcedures[i]\reaches[targetWord]|targetBit
  EndIf
 Next
 ProcedureReturn 1
EndProcedure

; Resolve procedures from their leaves back to their callers. Edge weights
; include only generated save frames; the stack budget also reserves room
; for the runtime and monitor calls.
Procedure.i ZfCheckStack()
 Protected caller.i,target.i,edge.i,frame.i,peak.i,head.i,tail.i,pending.i
 For caller=0 To zfProcedureCount-1
  pending=0 : zfFramePeak[caller]=0
  edge=caller*#ZF_PROCEDURES
  For target=0 To zfProcedureCount-1
   If zfCallFrames[edge+target]<>0 : pending=pending+1 : EndIf
  Next
  zfFramePending[caller]=pending
  If pending=0 : zfFrameReady[tail]=caller : tail=tail+1 : EndIf
 Next
 While head<tail
  target=zfFrameReady[head] : head=head+1
  For caller=0 To zfProcedureCount-1
   frame=zfCallFrames[caller*#ZF_PROCEDURES+target]
   If frame=0 : Continue : EndIf
   peak=frame+zfFramePeak[target]
   If peak>#ZF_CALL_BUDGET
    zfLine=zfProcedures[caller]\line : zfLineStart=zfProcedures[caller]\lineStart
    zfPos=zfProcedures[caller]\nameStart
    ProcedureReturn ZfFail("procedure call chain exceeds the 10 KiB frame budget")
   EndIf
   If peak>zfFramePeak[caller] : zfFramePeak[caller]=peak : EndIf
   pending=zfFramePending[caller]-1 : zfFramePending[caller]=pending
   If pending=0 : zfFrameReady[tail]=caller : tail=tail+1 : EndIf
  Next
 Wend
 If head<>zfProcedureCount : ProcedureReturn ZfFail("recursive procedure calls are not supported") : EndIf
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
 Protected keepControl.i=Bool(zfLoopDepth<>0 Or zfSelectDepth<>0),frame.i
 Protected *callee.ZfProcedure=@zfProcedures[target]
 If target=zfMainProc : ProcedureReturn ZfFail("Main is the program entry and cannot be called") : EndIf
 If arguments<*callee\required Or arguments>*callee\arguments : ProcedureReturn ZfFail("wrong argument count for procedure") : EndIf
 If base=0 Or lastLive<lastLocal : lastLive=lastLocal : EndIf
 lastLive=lastLive|1
 frame=(lastLive-#ZF_LINK_SAVE+1)/2+keepControl*(#ZF_BLOCK_MAX/2)
 If ZfRecordCall(target,frame)=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 If ZfRegisterFrame(#ZF_LINK_SAVE,lastLive,0)=0 : ProcedureReturn 0 : EndIf
 If keepControl<>0
  If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,0)=0 : ProcedureReturn 0 : EndIf
 EndIf
 For i=0 To arguments-1
  If ZfAlu(#ZF_ADD,1+i,#ZF_TEMP_FIRST+base+i,0)=0 : ProcedureReturn 0 : EndIf
 Next
 ; Omitted values go straight to their argument registers after the live
 ; caller state has been saved, including r14 when it carries an argument.
 For i=arguments To *callee\arguments-1
  If ZfEmit(#ZF_LIQ|((1+i)<<8))=0 Or ZfEmit(*callee\defaults[i])=0 : ProcedureReturn 0 : EndIf
 Next
 *callee\calls=ZfEmitPending(#ZF_CALL|(254<<8),*callee\calls)
 If *callee\calls=0 : ProcedureReturn 0 : EndIf
 If keepControl<>0
  If ZfRegisterFrame(#ZF_LOOP_COUNTER,#ZF_LOOP_COUNTER+#ZF_BLOCK_MAX-1,1)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfRegisterFrame(#ZF_LINK_SAVE,lastLive,1)=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_BEQ|(2<<8)|(2<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_JR|(254<<8))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,#ZF_TEMP_FIRST+base,1,0)
EndProcedure
