; Integer constants belong to the current flattened source. The evaluator
; shares the expression parser but uses a value stack instead of emitting.
#ZF_CONSTANTS=256

Structure ZfConstant
 nameStart.i
 nameBytes.i
 value.q
EndStructure

Global Dim zfConstants.ZfConstant[#ZF_CONSTANTS]
Global Dim zfConstValues.q[#ZF_TEMPS]
Global zfConstantCount.i,zfConstantMode.i

Procedure.i ZfFindConstant(start.i,bytes.i)
 Protected i.i
 For i=0 To zfConstantCount-1
  If zfConstants[i]\nameBytes=bytes And ZfSameName(start,zfConstants[i]\nameStart,bytes)<>0 : ProcedureReturn i : EndIf
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfLiteral(rd.i,value.q)
 zfTruthValues[rd-#ZF_TEMP_FIRST]=Bool(value=0 Or value=1)
 If zfConstantMode<>0
  zfConstValues[rd-#ZF_TEMP_FIRST]=value
  ProcedureReturn 1
 EndIf
 If ZfEmit(#ZF_LIQ|(rd<<8))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfEmit(value)
EndProcedure

Procedure.i ZfConstantOperand(rd.i)
 Protected start.i,bytes.i,index.i
 zfPos=zfPos+1
 start=zfPos : bytes=ZfName()
 If bytes=0 : ProcedureReturn ZfFail("expected a name after #") : EndIf
 index=ZfFindConstant(start,bytes)
 If index<0 : ProcedureReturn ZfFail("undefined integer constant") : EndIf
 If zfConstants[index]\nameStart>=start : ProcedureReturn ZfFail("integer constant must be declared above its use") : EndIf
 ProcedureReturn ZfLiteral(rd,zfConstants[index]\value)
EndProcedure

Procedure.i ZfFoldBinary(op.i,left.i,right.i)
 Protected a.q=zfConstValues[left],b.q=zfConstValues[right],value.q
 If op>=#ZF_LOG_AND And op<=#ZF_LOG_XOR
  If ZfLogicOperand(left+#ZF_TEMP_FIRST)=0 Or ZfLogicOperand(right+#ZF_TEMP_FIRST)=0 : ProcedureReturn 0 : EndIf
 EndIf
 If (op=47 Or op=37) And b=0 : ProcedureReturn ZfFail("integer constant divides or takes remainder by zero") : EndIf
 If (op=#ZF_SHIFT_LEFT Or op=#ZF_SHIFT_RIGHT) And (b<0 Or b>63)
  ProcedureReturn ZfFail("integer constant shift count is outside 0..63")
 EndIf
 Select op
  Case 43 : value=a+b
  Case 45 : value=a-b
  Case 42 : value=a*b
  Case 47 : value=a/b
  Case 37 : value=a%b
  Case 38 : value=a&b
  Case #ZF_BIT_OR : value=a|b
  Case 33 : value=a!b
  Case #ZF_SHIFT_LEFT : value=a<<b
  Case #ZF_SHIFT_RIGHT : value=a>>b
  Case #ZF_COMPARE   : value=Bool(a=b)
  Case #ZF_COMPARE+1 : value=Bool(a<>b)
  Case #ZF_COMPARE+2 : value=Bool(a<b)
  Case #ZF_COMPARE+3 : value=Bool(a>=b)
  Case #ZF_COMPARE+6 : value=Bool(a>b)
  Case #ZF_COMPARE+7 : value=Bool(a<=b)
  Case #ZF_LOG_AND : value=Bool(a<>0 And b<>0)
  Case #ZF_LOG_OR  : value=Bool(a<>0 Or b<>0)
  Case #ZF_LOG_XOR : value=Bool((a<>0) <> (b<>0))
  Default : ProcedureReturn ZfFail("invalid integer constant operator")
 EndSelect
 zfConstValues[left]=value
 zfTruthValues[left]=Bool(op>=#ZF_COMPARE Or (op>=#ZF_LOG_AND And op<=#ZF_LOG_XOR))
 ProcedureReturn 1
EndProcedure

Procedure.i ZfReadConstantDefinition()
 Protected start.i,bytes.i,index.i,value.q
 zfPos=zfPos+1
 start=zfPos : bytes=ZfName()
 If bytes=0 Or ZfTake(61)=0 : ProcedureReturn ZfFail("expected #Name = integer expression") : EndIf
 If ZfExpression(0,0,0,0,0,0,@value)=0 : ProcedureReturn 0 : EndIf
 index=ZfFindConstant(start,bytes)
 If index>=0
  If zfConstants[index]\value<>value : ProcedureReturn ZfFail("conflicting integer constant definition") : EndIf
  ProcedureReturn 1
 EndIf
 If zfConstantCount>=#ZF_CONSTANTS : ProcedureReturn ZfFail("at most 256 integer constants are supported") : EndIf
 zfConstants[zfConstantCount]\nameStart=start
 zfConstants[zfConstantCount]\nameBytes=bytes
 zfConstants[zfConstantCount]\value=value
 zfConstantCount=zfConstantCount+1
 ProcedureReturn 1
EndProcedure
