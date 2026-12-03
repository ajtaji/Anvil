; Bounded PureMetal-to-Zentaji compiler. The caller supplies guest-owned source
; and output spans. Each accepted expression emits scalar CPU instructions.
XIncludeFile "Zentaji/Forge/inkey.pbi"
#ZF_SOURCE_BYTES=262144
#ZF_CODE_BYTES=2097152
#ZF_STORAGE_BYTES=1048576
#ZF_VARIABLES=32
#ZF_TEMP_FIRST=48
#ZF_TEMPS=32
#ZF_OPERATORS=64
#ZF_BLOCK_MAX=16
#ZF_LOOP_COUNTER=80

XIncludeFile "Zentaji/Forge/opcodes.pbi"
#ZF_LINK_SAVE=14

; A comparison token is 128 plus its native CMP condition.
#ZF_COMPARE=128
#ZF_LOG_AND=113
#ZF_LOG_OR=114
#ZF_LOG_XOR=115
#ZF_LOG_NOT=116
#ZF_BOOL_MARK=117
#ZF_BIT_OR=119
#ZF_SHIFT_LEFT=120
#ZF_SHIFT_RIGHT=121
#ZF_COMPLEMENT=125
#ZF_NEGATE=126

Global Dim zfOperators.a[#ZF_OPERATORS]
Global Dim zfTruthValues.a[#ZF_TEMPS]
Global zfSource.i,zfPos.i,zfEnd.i,zfLine.i,zfLineStart.i
Global zfCode.i,zfCapacity.i,zfUsed.i,zfValues.i,zfOps.i
Global zfError.i,zfKeyCallSite.i,zfLoopDepth.i,zfSelectDepth.i

Procedure.i ZfFail(*reason)
 zfError=*reason
 ProcedureReturn 0
EndProcedure

XIncludeFile "Zentaji/Forge/lexical.pbi"

Procedure.i ZfByte()
 If zfPos>=zfEnd : ProcedureReturn 0 : EndIf
 ProcedureReturn PeekA(zfSource+zfPos)
EndProcedure

Procedure ZfSpace()
 Protected c.i
 While zfPos<zfEnd
  c=ZfByte()
  If c<>32 And c<>9 : Break : EndIf
  zfPos=zfPos+1
 Wend
EndProcedure

Procedure.i ZfName()
 Protected start.i=zfPos,c.i=ZfLower(ZfByte())
 If (c<97 Or c>122) And c<>95 : ProcedureReturn 0 : EndIf
 While ZfNameByte(ZfByte())<>0 : zfPos=zfPos+1 : Wend
 ProcedureReturn zfPos-start
EndProcedure

Procedure.i ZfKeyword(*word)
 Protected i.i,c.i
 While PeekA(*word+i)<>0
  If zfPos+i>=zfEnd : ProcedureReturn 0 : EndIf
  c=ZfLower(PeekA(zfSource+zfPos+i))
  If c<>PeekA(*word+i) : ProcedureReturn 0 : EndIf
  i=i+1
 Wend
 If zfPos+i<zfEnd
  If ZfNameByte(PeekA(zfSource+zfPos+i))<>0 : ProcedureReturn 0 : EndIf
 EndIf
 zfPos=zfPos+i
 ProcedureReturn 1
EndProcedure

Procedure.i ZfTake(c.i)
 ZfSpace()
 If ZfLower(ZfByte())<>c : ProcedureReturn 0 : EndIf
 zfPos=zfPos+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfIntType()
 Protected c.i
 If ZfTake(46)=0 : ProcedureReturn 0 : EndIf
 ZfSpace()
 c=ZfLower(ZfByte())
 If c<>105 And c<>113 : ProcedureReturn 0 : EndIf
 zfPos=zfPos+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfLineDone()
 ZfSpace()
 ProcedureReturn Bool(zfPos=zfEnd Or ZfByte()=59)
EndProcedure

; Source expansion uses physical lines. The compiler also stops at an
; unquoted colon, keeping the physical line origin for diagnostics.
Procedure.i ZfNextLine(bytes.i,statement.i=0)
 Protected nextLine.i,c.i,quoted.i
 If statement=0 : zfLineStart=zfPos : EndIf
 zfEnd=zfPos
 While zfEnd<bytes
  c=PeekA(zfSource+zfEnd)
  If c=10 Or c=13 : Break : EndIf
  If statement<>0
   If c=34
    quoted=1-quoted
   ElseIf quoted=0
    If c=58 : Break : EndIf
    If c=59 : statement=0 : EndIf
   EndIf
  EndIf
  zfEnd=zfEnd+1
 Wend
 nextLine=zfEnd+1
 If nextLine<bytes And PeekA(zfSource+zfEnd)=13 And PeekA(zfSource+nextLine)=10 : nextLine=nextLine+1 : EndIf
 ProcedureReturn nextLine
EndProcedure

Procedure ZfAdvanceStatement(nextLine.i,bytes.i)
 If zfEnd>=bytes Or PeekA(zfSource+zfEnd)<>58
  zfLine=zfLine+1
  zfLineStart=nextLine
 EndIf
 zfPos=nextLine
EndProcedure

Procedure.i ZfSameName(first.i,second.i,bytes.i)
 Protected i.i
 For i=0 To bytes-1
  If ZfLower(PeekA(zfSource+first+i))<>ZfLower(PeekA(zfSource+second+i)) : ProcedureReturn 0 : EndIf
 Next
 ProcedureReturn 1
EndProcedure

Procedure.i ZfNameIs(start.i,bytes.i,*word)
 Protected i.i
 For i=0 To bytes-1
  If ZfLower(PeekA(zfSource+start+i))<>PeekA(*word+i) : ProcedureReturn 0 : EndIf
 Next
 ProcedureReturn Bool(PeekA(*word+bytes)=0)
EndProcedure

XIncludeFile "Zentaji/Forge/variables.pbi"

Procedure.i ZfEmit(word.q)
 If zfUsed>zfCapacity-8 : ProcedureReturn ZfFail("generated code is too large") : EndIf
 PokeQ(zfCode+zfUsed,word)
 zfUsed=zfUsed+8
 ProcedureReturn 1
EndProcedure

XIncludeFile "Zentaji/Forge/alu.pbi"

; Pending branches use a biased byte offset, with zero marking the end
; of a chain. Before relocation the high word holds the preceding site.
Procedure.i ZfEmitPending(word.q,link.i)
 Protected offset.i=zfUsed
 If ZfEmit(word|(link<<32))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn offset+8
EndProcedure

Procedure ZfPatchBranch(offset.i,target.i)
 Protected word.q=PeekQ(zfCode+offset)&$FFFFFFFF
 PokeQ(zfCode+offset,word|(((target-offset)/8)<<32))
EndProcedure

Procedure ZfPatchChain(link.i,target.i)
 Protected offset.i
 While link<>0
  offset=link-8
  link=PeekQ(zfCode+offset)>>32
  ZfPatchBranch(offset,target)
 Wend
EndProcedure

XIncludeFile "Zentaji/Forge/constants.pbi"
XIncludeFile "Zentaji/Forge/records.pbi"
XIncludeFile "Zentaji/Forge/arrays.pbi"
XIncludeFile "Zentaji/Forge/globals.pbi"
XIncludeFile "Zentaji/Forge/procedures.pbi"
XIncludeFile "Zentaji/Forge/record_access.pbi"
XIncludeFile "Zentaji/Forge/logic.pbi"
XIncludeFile "Zentaji/Forge/file_calls.pbi"
XIncludeFile "Zentaji/Forge/graphics_calls.pbi"

Procedure.i ZfEmitKeyPoll(destination.i)
 If ZfAlu(#ZF_ADD,#ZF_LINK_SAVE,254,0)=0 : ProcedureReturn 0 : EndIf
 zfKeyCallSite=ZfEmitPending(#ZF_CALL|(254<<8),zfKeyCallSite)
 If zfKeyCallSite=0 : ProcedureReturn 0 : EndIf
 If ZfAlu(#ZF_ADD,254,#ZF_LINK_SAVE,0)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,destination,1,0)
EndProcedure

Procedure.i ZfCopyRoutine(begin.i,finish.i,link.i)
 Protected bytes.i=finish-begin,routine.i=zfUsed,offset.i
 If bytes<=0 Or (bytes&7)<>0 : ProcedureReturn ZfFail("invalid generated runtime routine") : EndIf
 If bytes>zfCapacity-zfUsed : ProcedureReturn ZfFail("generated code is too large") : EndIf
 For offset=0 To bytes-8 Step 8
  PokeQ(zfCode+routine+offset,PeekQ(begin+offset))
 Next
 zfUsed=zfUsed+bytes
 ZfPatchChain(link,routine)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfNumber(rd.i)
 Protected base.i=10,c.i,digit.i,start.i,value.q
 Select ZfByte()
  Case 36 : base=16 : zfPos=zfPos+1
  Case 37 : base=2 : zfPos=zfPos+1
 EndSelect
 start=zfPos
 While zfPos<zfEnd
  c=ZfLower(ZfByte())
  digit=c-48
  If c>=97 And c<=102 : digit=c-87 : EndIf
  If (c<48 Or c>57) And (c<97 Or c>102) : Break : EndIf
  If digit>=base : Break : EndIf
  If base=16
   If zfPos-start>=16 : ProcedureReturn ZfFail("hex literal exceeds 64 bits") : EndIf
   value=(value<<4)|digit
  ElseIf base=2
   If zfPos-start>=64 : ProcedureReturn ZfFail("binary literal exceeds 64 bits") : EndIf
   value=(value<<1)|digit
  Else
   If value>($7FFFFFFFFFFFFFFF-digit)/10
    ; The one extra magnitude is legal when consumed by unary minus.
    If value=922337203685477580 And digit=8 And zfOps>0
     If zfOperators[zfOps-1]=#ZF_NEGATE
      value=$8000000000000000
      zfPos=zfPos+1
      Break
     EndIf
    EndIf
    ProcedureReturn ZfFail("decimal literal exceeds signed 64-bit range")
   EndIf
   value=value*10+digit
  EndIf
  zfPos=zfPos+1
 Wend
 If zfPos=start : ProcedureReturn ZfFail("expected digits") : EndIf
 If ZfNameByte(ZfByte())<>0 : ProcedureReturn ZfFail("invalid integer literal") : EndIf
 ProcedureReturn ZfLiteral(rd,value)
EndProcedure

; Match the PureMetal arithmetic and bitwise precedence. Stack markers
; have precedence zero and protect the operands of an enclosing expression.
Procedure.i ZfPrecedence(c.i)
 Select c
  Case #ZF_NEGATE,#ZF_COMPLEMENT,#ZF_LOG_NOT : ProcedureReturn 6
  Case 33,37,38,42,47,#ZF_BIT_OR : ProcedureReturn 5
  Case 43,45 : ProcedureReturn 4
  Case #ZF_SHIFT_LEFT,#ZF_SHIFT_RIGHT : ProcedureReturn 3
  Case #ZF_COMPARE To #ZF_COMPARE+7 : ProcedureReturn 2
  Case #ZF_LOG_AND,#ZF_LOG_OR,#ZF_LOG_XOR : ProcedureReturn 1
 EndSelect
 ProcedureReturn 0
EndProcedure

Procedure.i ZfReadOperator()
 Protected c.i=ZfByte(),nextByte.i,result.i
 If ZfKeyword("and")<>0 : ProcedureReturn #ZF_LOG_AND : EndIf
 If ZfKeyword("or")<>0 : ProcedureReturn #ZF_LOG_OR : EndIf
 If ZfKeyword("xor")<>0 : ProcedureReturn #ZF_LOG_XOR : EndIf
 Select c
  Case 33,37,38,42,43,45,47 : result=c
  Case 124 : result=#ZF_BIT_OR
  Case 61 : result=#ZF_COMPARE
  Case 60
   zfPos=zfPos+1 : nextByte=ZfByte()
   Select nextByte
    Case 60 : result=#ZF_SHIFT_LEFT
    Case 61 : result=#ZF_COMPARE+7
    Case 62 : result=#ZF_COMPARE+1
    Default : ProcedureReturn #ZF_COMPARE+2
   EndSelect
  Case 62
   zfPos=zfPos+1 : nextByte=ZfByte()
   Select nextByte
    Case 62 : result=#ZF_SHIFT_RIGHT
    Case 61 : result=#ZF_COMPARE+3
    Default : ProcedureReturn #ZF_COMPARE+6
   EndSelect
  Default : ProcedureReturn 0
 EndSelect
 zfPos=zfPos+1
 ProcedureReturn result
EndProcedure

Procedure.i ZfPush(c.i)
 If zfOps>=#ZF_OPERATORS : ProcedureReturn ZfFail("expression nesting is too deep") : EndIf
 zfOperators[zfOps]=c
 zfOps=zfOps+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfReduce()
 Protected c.i,op.i,left.i,right.i
 zfOps=zfOps-1 : c=zfOperators[zfOps]
 If c=#ZF_NEGATE Or c=#ZF_COMPLEMENT Or c=#ZF_LOG_NOT
  right=#ZF_TEMP_FIRST+zfValues-1
  If c=#ZF_LOG_NOT : ProcedureReturn ZfTruth(right,right,1) : EndIf
  zfTruthValues[right-#ZF_TEMP_FIRST]=0
  If zfConstantMode<>0
   If c=#ZF_NEGATE
    zfConstValues[right-#ZF_TEMP_FIRST]=-zfConstValues[right-#ZF_TEMP_FIRST]
   Else
    zfConstValues[right-#ZF_TEMP_FIRST]=~zfConstValues[right-#ZF_TEMP_FIRST]
   EndIf
   ProcedureReturn 1
  EndIf
  If c=#ZF_NEGATE : ProcedureReturn ZfAlu(#ZF_SUB,right,0,right) : EndIf
  ProcedureReturn ZfAlu(#ZF_XNOR,right,0,right)
 EndIf
 If c=#ZF_ARRAY_MARK Or c=#ZF_MEMBER_MARK : ProcedureReturn ZfFail("missing closing array bracket") : EndIf
 If c=40 Or c=#ZF_CALL_MARK Or c=#ZF_FILE_MARK Or c=#ZF_BOOL_MARK : ProcedureReturn ZfFail("missing closing parenthesis") : EndIf
 right=#ZF_TEMP_FIRST+zfValues-1 : left=right-1
 zfValues=zfValues-1
 If zfConstantMode<>0 : ProcedureReturn ZfFoldBinary(c,left-#ZF_TEMP_FIRST,right-#ZF_TEMP_FIRST) : EndIf
 If c>=#ZF_LOG_AND And c<=#ZF_LOG_XOR : ProcedureReturn ZfReduceLogic(c,left,right) : EndIf
 zfTruthValues[left-#ZF_TEMP_FIRST]=Bool(c>=#ZF_COMPARE)
 If c>=#ZF_COMPARE
  ProcedureReturn ZfEmit(#ZF_CMP|(left<<8)|(left<<16)|(right<<24)|((c-#ZF_COMPARE)<<32))
 EndIf
 Select c
  Case 43 : op=#ZF_ADD
  Case 45 : op=#ZF_SUB
  Case 42 : op=#ZF_MUL
  Case 47 : op=#ZF_DIVS
  Case 37 : ProcedureReturn ZfEmit(#ZF_DIVS|(left<<16)|(right<<24)|(left<<32))
  Case 38 : op=#ZF_AND
  Case #ZF_BIT_OR : op=#ZF_OR
  Case 33 : op=#ZF_XOR
  Case #ZF_SHIFT_LEFT : op=#ZF_SHL
  Case #ZF_SHIFT_RIGHT : op=#ZF_SAR
 EndSelect
 ProcedureReturn ZfAlu(op,left,left,right)
EndProcedure

Procedure.i ZfArgumentBoundary(separator.i)
 Protected index.i=zfOps-1,*args.ZfArgumentList,n.i,expected.i
 *args=@zfArguments[index]
 n=*args\completed+1
 If separator=44
  If *args\target>=#ZF_DRAW_TARGET
   expected=ZfDrawArity(*args\target-#ZF_DRAW_TARGET)
  Else
   expected=zfProcedures[*args\target]\arguments
  EndIf
  If n>=expected : ProcedureReturn ZfFail("too many call arguments") : EndIf
  *args\completed=n
  ProcedureReturn 1
 EndIf
 If ZfInvoke(*args\target,*args\base,n)=0 : ProcedureReturn 0 : EndIf
 zfTruthValues[*args\base]=0
 zfValues=*args\base+1
 zfOps=zfOps-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfOpenBool()
 If ZfPush(#ZF_BOOL_MARK)=0 : ProcedureReturn 0 : EndIf
 zfBoolDepth=zfBoolDepth+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfExpression(destination.i,stopAt.i=0,drawing.i=0,kept.i=0,stopWord.i=0,condition.i=0,constant.i=0,stopAlso.i=0)
 Protected need.i=1,c.i,rd.i,start.i,n.i,reg.i,target.i,index.i,marker.i,fileKind.i,selected.i,record.i
 zfValues=kept : zfOps=0 : zfBoolDepth=0 : zfTruthMode=condition
 zfConstantMode=Bool(constant<>0)
 If drawing<>0
  If ZfTake(41)<>0 : ProcedureReturn ZfEmitDraw(drawing,0) : EndIf
  If ZfPush(#ZF_CALL_MARK)=0 : ProcedureReturn 0 : EndIf
  zfArguments[0]\target=#ZF_DRAW_TARGET+drawing
  zfArguments[0]\base=0 : zfArguments[0]\completed=0
 EndIf
 While ZfLineDone()=0
  c=ZfByte()
  If need<>0
   If c=40 Or c=45 Or c=126
    If c=45 : c=#ZF_NEGATE : ElseIf c=126 : c=#ZF_COMPLEMENT : EndIf
    If ZfPush(c)=0 : ProcedureReturn 0 : EndIf
    zfPos=zfPos+1
   ElseIf c=43
    zfPos=zfPos+1
   Else
    start=zfPos
    If ZfKeyword("not")<>0
     If ZfFind(start,3)=0 And ZfFindStorage(start,3)<0 And ZfFindProcedure(start,3)<0
      If ZfPush(#ZF_LOG_NOT)=0 : ProcedureReturn 0 : EndIf
      Continue
     EndIf
     zfPos=start
    EndIf
    If zfValues>=#ZF_TEMPS : ProcedureReturn ZfFail("too many pending expression values") : EndIf
    rd=#ZF_TEMP_FIRST+zfValues : zfTruthValues[zfValues]=0
    If ZfSizeIsOperand()<>0
     If ZfSizeOperand(rd)=0 : ProcedureReturn 0 : EndIf
    ElseIf c=36 Or c=37 Or (c>=48 And c<=57)
     If ZfNumber(rd)=0 : ProcedureReturn 0 : EndIf
    ElseIf c=35
     If ZfConstantOperand(rd)=0 : ProcedureReturn 0 : EndIf
    ElseIf zfConstantMode<>0
     n=ZfName()
     If ZfNameIs(start,n,"bool")=0 Or ZfTake(40)=0
      ProcedureReturn ZfFail("integer constant requires literals or defined constants")
     EndIf
     If ZfOpenBool()=0 : ProcedureReturn 0 : EndIf
     Continue
    Else
     start=zfPos
     If ZfKeyword("inkey")<>0 And ZfTake(40)<>0
      If ZfTake(41)=0 : ProcedureReturn ZfFail("Inkey() takes no arguments") : EndIf
      If ZfEmitKeyPoll(rd)=0 : ProcedureReturn 0 : EndIf
     Else
      zfPos=start : n=ZfName()
      If n=0 : ProcedureReturn ZfFail("expected an integer, variable, or parenthesis") : EndIf
      If ZfTake(91)<>0
       target=ZfFindArray(start,n)
       If target<0 : ProcedureReturn ZfFail("unknown array") : EndIf
       index=zfOps
       If ZfPush(#ZF_ARRAY_MARK)=0 : ProcedureReturn 0 : EndIf
       zfArguments[index]\target=target : zfArguments[index]\base=zfValues
       Continue
      ElseIf ZfTake(40)<>0
       target=ZfFindProcedure(start,n)
       If target<0
        If ZfNameIs(start,n,"bool")<>0
         If ZfOpenBool()=0 : ProcedureReturn 0 : EndIf
         Continue
        EndIf
        fileKind=ZfFileName(start,n)
        If fileKind=0 : ProcedureReturn ZfFail("unknown procedure") : EndIf
        index=zfOps
        If ZfPush(#ZF_FILE_MARK)=0 : ProcedureReturn 0 : EndIf
        If ZfFilePrefix(index,fileKind)=0 : ProcedureReturn 0 : EndIf
        If fileKind<>#ZFF_SIZE : Continue : EndIf
        If ZfEmitFile(index)=0 : ProcedureReturn 0 : EndIf
        zfOps=zfOps-1
       ElseIf ZfTake(41)<>0
        If ZfInvoke(target,zfValues,0)=0 : ProcedureReturn 0 : EndIf
       Else
        index=zfOps
        If ZfPush(#ZF_CALL_MARK)=0 : ProcedureReturn 0 : EndIf
        zfArguments[index]\target=target : zfArguments[index]\base=zfValues
        zfArguments[index]\completed=0
        Continue
       EndIf
      Else
       reg=ZfFind(start,n)
       If reg<>0
        If ZfAlu(#ZF_ADD,rd,reg,0)=0 : ProcedureReturn 0 : EndIf
       Else
        target=ZfFindStorage(start,n)
        If target<0 : ProcedureReturn ZfFail("unknown variable") : EndIf
        If zfStorage[target]\count<>0 : ProcedureReturn ZfFail("array requires a subscript") : EndIf
        record=zfStorage[target]\record
        If record=0
         If ZfStorageAccess(target,0,rd,0)=0 : ProcedureReturn 0 : EndIf
        Else
         If ZfStorageAddress(target,rd)=0 : ProcedureReturn 0 : EndIf
         selected=ZfMemberRead(record,rd)
         If selected=0 : ProcedureReturn 0 : EndIf
         If selected=2
          zfValues=zfValues+1
          Continue
         EndIf
        EndIf
       EndIf
      EndIf
     EndIf
    EndIf
    zfValues=zfValues+1 : need=0
   EndIf
  ElseIf c=41 Or c=44 Or c=93
   While zfOps>0
    marker=zfOperators[zfOps-1]
    If marker=40 Or marker=#ZF_CALL_MARK Or marker=#ZF_ARRAY_MARK Or marker=#ZF_MEMBER_MARK Or marker=#ZF_FILE_MARK Or marker=#ZF_BOOL_MARK : Break : EndIf
    If ZfReduce()=0 : ProcedureReturn 0 : EndIf
   Wend
   If zfOps=0
    If c=stopAt Or c=stopAlso : Break : EndIf
    ProcedureReturn ZfFail("unexpected expression delimiter")
   EndIf
   If marker=#ZF_ARRAY_MARK Or marker=#ZF_MEMBER_MARK
    If c<>93 : ProcedureReturn ZfFail("expected closing array bracket") : EndIf
    selected=ZfFinishSubscript(marker)
    If selected=0 : ProcedureReturn 0 : EndIf
    need=Bool(selected=2)
    Continue
   ElseIf c=93
    ProcedureReturn ZfFail("unexpected closing array bracket")
   ElseIf marker=#ZF_BOOL_MARK
    If c<>41 : ProcedureReturn ZfFail("Bool() takes one expression") : EndIf
    rd=#ZF_TEMP_FIRST+zfValues-1
    If ZfTruth(rd,rd)=0 : ProcedureReturn 0 : EndIf
    zfBoolDepth=zfBoolDepth-1 : zfOps=zfOps-1
   ElseIf marker=#ZF_FILE_MARK
    If ZfFileBoundary(c)=0 : ProcedureReturn 0 : EndIf
    need=Bool(c=44)
   ElseIf marker=#ZF_CALL_MARK
    If c=41 And zfArguments[zfOps-1]\target>=#ZF_DRAW_TARGET
     zfPos=zfPos+1
     ProcedureReturn ZfEmitDraw(drawing,zfArguments[zfOps-1]\completed+1)
    EndIf
    If ZfArgumentBoundary(c)=0 : ProcedureReturn 0 : EndIf
    need=Bool(c=44)
   Else
    If c=44 : ProcedureReturn ZfFail("commas separate procedure arguments") : EndIf
    zfOps=zfOps-1
   EndIf
   zfPos=zfPos+1
  Else
   If stopWord<>0
    start=zfPos
    If ZfKeyword(stopWord)<>0 : zfPos=start : Break : EndIf
   EndIf
   c=ZfReadOperator()
   If c=0 : ProcedureReturn ZfFail("expected arithmetic, comparison, or end of expression") : EndIf
   While zfOps>0
    If ZfPrecedence(zfOperators[zfOps-1])<ZfPrecedence(c) : Break : EndIf
    If ZfReduce()=0 : ProcedureReturn 0 : EndIf
   Wend
   index=zfOps
   If ZfPush(c)=0 Or ZfOpenLogic(c,index)=0 : ProcedureReturn 0 : EndIf
   need=1
  EndIf
 Wend
 If need<>0 : ProcedureReturn ZfFail("expression ends before an operand") : EndIf
 While zfOps>0
  If ZfReduce()=0 : ProcedureReturn 0 : EndIf
 Wend
 If constant<>0
  PokeQ(constant,zfConstValues[0])
  ProcedureReturn 1
 EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,destination,#ZF_TEMP_FIRST+kept,0)
EndProcedure

Procedure.i ZfArrayAssignment(array.i)
 Protected record.i=zfStorage[array]\record
 If ZfExpression(#ZF_TEMP_FIRST,93)=0 : ProcedureReturn 0 : EndIf
 If ZfTake(93)=0 : ProcedureReturn ZfFail("expected ] after array index") : EndIf
 If record<>0
  If ZfRecordElement(array,#ZF_TEMP_FIRST)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn ZfMemberAssignment(record)
 EndIf
 If ZfTake(61)=0 : ProcedureReturn ZfFail("expected = after array index") : EndIf
 If ZfArrayBounds(array,#ZF_TEMP_FIRST)=0 : ProcedureReturn 0 : EndIf
 ; Keep the computed index live while calls evaluate the right-hand side.
 If ZfExpression(#ZF_TEMP_FIRST+1,0,0,1)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfStorageAccess(array,1,#ZF_TEMP_FIRST+1,#ZF_TEMP_FIRST)
EndProcedure

Procedure.i ZfDeclareLocal()
 Protected start.i,n.i,reg.i
 Repeat
  ZfSpace()
  start=zfPos : n=ZfName()
  If n=0 Or ZfIntType()=0 : ProcedureReturn ZfFail("expected Protected name.i or name.q") : EndIf
  If ZfFind(start,n)<>0 Or ZfFindArray(start,n)>=0 : ProcedureReturn ZfFail("variable is already declared") : EndIf
  If zfVariableCount>=#ZF_VARIABLES : ProcedureReturn ZfFail("too many local variables") : EndIf
  reg=16+zfVariableCount
  If ZfTake(61)<>0
   If ZfExpression(reg,44)=0 : ProcedureReturn 0 : EndIf
  Else
   If ZfAlu(#ZF_ADD,reg,0,0)=0 : ProcedureReturn 0 : EndIf
  EndIf
  zfVariables[zfVariableCount]\start=start : zfVariables[zfVariableCount]\length=n
  zfVariableCount=zfVariableCount+1
  If ZfTake(44)=0 : Break : EndIf
 ForEver
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected comma or end of Protected declaration") : EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZfAssignment()
 Protected start.i,n.i,reg.i,slot.i
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 : ProcedureReturn ZfFail("expected a variable name") : EndIf
 reg=ZfFind(start,n)
 If ZfTake(61)=0 : ProcedureReturn ZfFail("expected =") : EndIf
 If reg<>0 : ProcedureReturn ZfExpression(reg) : EndIf
 slot=ZfFindScalar(start,n)
 If slot<0 : ProcedureReturn ZfFail("assignment requires a declared variable") : EndIf
 If ZfExpression(#ZF_TEMP_FIRST)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfStorageAccess(slot,1,#ZF_TEMP_FIRST,0)
EndProcedure

XIncludeFile "Zentaji/Forge/control.pbi"

; Prefer a named assignment when a local overlaps a block keyword.
Procedure.i ZfBodyStatement()
 Protected start.i=zfPos,assignment.i,drawing.i,n.i,array.i,record.i
 n=ZfName()
 If n<>0
  assignment=ZfTake(61)
  If assignment=0 And ZfTake(91)<>0
   array=ZfFindArray(start,n)
   If array<0 : ProcedureReturn ZfFail("unknown array") : EndIf
   ProcedureReturn ZfArrayAssignment(array)
  EndIf
  If assignment=0 And ZfByte()=92
   array=ZfFindStorage(start,n)
   If array<0 Or ZfFind(start,n)<>0 : ProcedureReturn ZfFail("expected a global structure") : EndIf
   record=zfStorage[array]\record
   If record=0 Or zfStorage[array]\count<>0 : ProcedureReturn ZfFail("expected a scalar structure") : EndIf
   If ZfStorageAddress(array,#ZF_TEMP_FIRST)=0 : ProcedureReturn 0 : EndIf
   ProcedureReturn ZfMemberAssignment(record)
  EndIf
 EndIf
 zfPos=start
 If assignment<>0 : ProcedureReturn ZfAssignment() : EndIf
 drawing=ZfDrawAtLine()
 If drawing<>0
  ZfName() : ZfTake(40)
  ProcedureReturn ZfExpression(1,0,drawing)
 EndIf
 ProcedureReturn ZfControlStatement()
EndProcedure

; Collect file-scope declarations in flattened source order. Procedure
; bodies are left for the signature and code passes.
Procedure.i ZfScanGlobals(bytes.i)
 Protected nextLine.i,inProcedure.i,inRecord.i
 While zfPos<bytes
  nextLine=ZfNextLine(bytes,1)
  If ZfLineDone()=0
   If inProcedure<>0
    If ZfKeyword("endprocedure")<>0 And ZfLineDone()<>0 : inProcedure=0 : EndIf
   ElseIf inRecord<>0
    If ZfKeyword("endstructure")<>0
     If ZfCloseRecord()=0 : ProcedureReturn 0 : EndIf
     inRecord=0
    ElseIf ZfRecordMember()=0
     ProcedureReturn 0
    EndIf
   ElseIf ZfKeyword("structure")<>0
    If ZfOpenRecord()=0 : ProcedureReturn 0 : EndIf
    inRecord=1
   ElseIf ZfByte()=35
    If ZfReadConstantDefinition()=0 : ProcedureReturn 0 : EndIf
   ElseIf ZfKeyword("global")<>0
    If ZfReadGlobal()=0 : ProcedureReturn 0 : EndIf
   ElseIf ZfKeyword("procedure")<>0 And ZfTake(46)<>0
    inProcedure=1
   EndIf
  EndIf
  ZfAdvanceStatement(nextLine,bytes)
 Wend
 If inRecord<>0 : ProcedureReturn ZfFail("Structure requires EndStructure") : EndIf
 zfPos=0 : zfLine=1 : zfLineStart=0
 ProcedureReturn 1
EndProcedure

; The entry is a returning integer Main(). RUN binds local services
; directly. Saved programs resolve their services through the PMF ABI.
Procedure.i ZfCompile(source.i,bytes.i,code.i,capacity.i,immediate.i,service.i=0,delayService.i=0,drawService.i=0,fileService.i=0)
 Protected nextLine.i,phase.i,savedLoop.i,savedDelay.i,savedDraw.i,savedFile.i,entry.i,i.i,clause.i,inRecord.i
 zfSource=source : zfCode=code : zfCapacity=capacity : zfUsed=0
 zfPos=0 : zfEnd=bytes : zfLine=1 : zfLineStart=0 : zfVariableCount=0 : zfError=0
 zfKeyCallSite=0 : zfLoopCallSite=0 : zfDelayCallSite=0 : zfBlockDepth=0
 zfLoopDepth=0 : zfSelectDepth=0 : zfProcedureCount=0 : zfMainProc=-1 : zfCurrentProc=-1
 zfDrawCallSite=0 : zfFileCallSite=0 : zfArrayCount=0 : zfStorageCount=0 : zfStorageBytes=0
 zfConstantCount=0 : zfRecordCount=0 : zfMemberCount=0
 If source=0 Or bytes<1 Or bytes>#ZF_SOURCE_BYTES Or code=0 Or capacity<8 Or (code&7)<>0
  ProcedureReturn ZfFail("invalid compiler input or output span")
 EndIf
 If immediate<>0
  If ZfExpression(1)=0 : ProcedureReturn 0 : EndIf
  If ZfEmitReturn(0)=0 : ProcedureReturn 0 : EndIf
 Else
  If ZfScanGlobals(bytes)=0 : ProcedureReturn 0 : EndIf
  If ZfScanProcedures(bytes)=0 : ProcedureReturn 0 : EndIf
  If zfMainProc<>0
   If ZfEmit(#ZF_JMP)=0 : ProcedureReturn 0 : EndIf
  EndIf
  While zfPos<bytes
   nextLine=ZfNextLine(bytes,1)
   If ZfLineDone()=0
    Select phase
     Case 0
      If inRecord<>0
       If ZfKeyword("endstructure")<>0 : inRecord=0 : EndIf
      ElseIf ZfKeyword("structure")<>0
       inRecord=1
      ElseIf ZfByte()<>35 And ZfKeyword("global")=0
       If ZfReadSignature(0)=0 : ProcedureReturn 0 : EndIf
       phase=1
      EndIf
     Case 1
      If ZfSelectAwaitsArm()<>0
       clause=ZfSelectClause()
       If clause<0 : ProcedureReturn ZfFail("expected Case, Default, or EndSelect") : EndIf
       If clause=0 : ProcedureReturn 0 : EndIf
      ElseIf ZfKeyword("procedurereturn")<>0
       If ZfExpression(1)=0 : ProcedureReturn 0 : EndIf
       If zfBlockDepth=0
        phase=2
       ElseIf ZfEmitReturn(0)=0
        ProcedureReturn 0
       EndIf
      ElseIf ZfKeyword("protected")<>0
       If zfBlockDepth<>0 : ProcedureReturn ZfFail("Protected requires the outer procedure body") : EndIf
       If ZfDeclareLocal()=0 : ProcedureReturn 0 : EndIf
      Else
       If ZfBodyStatement()=0 : ProcedureReturn 0 : EndIf
      EndIf
     Case 2
      If ZfKeyword("endprocedure")=0 Or ZfLineDone()=0 : ProcedureReturn ZfFail("expected EndProcedure after ProcedureReturn") : EndIf
      If ZfEmitReturn(0)=0 : ProcedureReturn 0 : EndIf
      phase=0
    EndSelect
   EndIf
   ZfAdvanceStatement(nextLine,bytes)
  Wend
  zfLineStart=zfPos
  If zfBlockDepth<>0 : ProcedureReturn ZfFail("program ends with an open control block") : EndIf
  If phase<>0 : ProcedureReturn ZfFail("procedure requires ProcedureReturn and EndProcedure") : EndIf
  If ZfCheckStack()=0 : ProcedureReturn 0 : EndIf
  For i=0 To zfProcedureCount-1
   If zfProcedures[i]\entry<0 : ProcedureReturn ZfFail("procedure has no body") : EndIf
   ZfPatchChain(zfProcedures[i]\calls,zfProcedures[i]\entry)
  Next
  If zfMainProc<>0 : ZfPatchBranch(0,zfProcedures[zfMainProc]\entry) : EndIf
 EndIf
 If zfKeyCallSite<>0
  If ZfCopyRoutine(ZfKeyTemplate(0),ZfKeyTemplate(1),zfKeyCallSite)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If zfLoopCallSite<>0 And service<>0
  If ZfAppendResidentService(service,zfLoopCallSite)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If zfDelayCallSite<>0 And delayService<>0
  If ZfAppendResidentService(delayService,zfDelayCallSite)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If service=0 : savedLoop=zfLoopCallSite : EndIf
 If delayService=0 : savedDelay=zfDelayCallSite : EndIf
 If savedLoop<>0 Or savedDelay<>0
  If ZfAppendSavedRuntime(savedLoop,savedDelay)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfLinkStorage()=0 : ProcedureReturn 0 : EndIf
 If zfDrawCallSite<>0
  savedDraw=128*Bool(drawService=0)
  If ZfAppendResidentService(drawService,zfDrawCallSite,savedDraw)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If zfFileCallSite<>0
  savedFile=130*Bool(fileService=0)
  If ZfAppendResidentService(fileService,zfFileCallSite,savedFile,1)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If savedDraw<>0 Or savedFile<>0
  entry=zfUsed
  If ZfAppendProgramEntry(zfProcedures[zfMainProc]\entry,savedDraw,savedFile)=0 : ProcedureReturn 0 : EndIf
  If zfMainProc=0
   ; Main occupies byte zero. Move the linked program one word forward
   ; to make room for the entry jump. Relative offsets stay valid.
   If zfUsed>zfCapacity-8 : ProcedureReturn ZfFail("generated code is too large") : EndIf
   i=zfUsed
   While i>0
    PokeQ(zfCode+i,PeekQ(zfCode+i-8))
    i=i-8
   Wend
   PokeQ(zfCode,#ZF_JMP)
   zfUsed=zfUsed+8 : entry=entry+8
  EndIf
  ZfPatchBranch(0,entry)
 EndIf
 ProcedureReturn zfUsed
EndProcedure
