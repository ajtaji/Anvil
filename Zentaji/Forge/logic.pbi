; The branch slot belongs to the pending logical operator. Its left
; value is normalized before the branch, so a skipped expression has
; the same 0/1 result as an evaluated expression.
Global Dim zfLogicSkip.i[#ZF_OPERATORS]
Global zfTruthMode.i,zfBoolDepth.i

Procedure.i ZfTruth(reg.i,source.i,negate.i=0)
 zfTruthValues[reg-#ZF_TEMP_FIRST]=1
 If zfConstantMode<>0
  zfConstValues[reg-#ZF_TEMP_FIRST]=Bool((zfConstValues[source-#ZF_TEMP_FIRST]=0) = (negate<>0))
  ProcedureReturn 1
 EndIf
 ProcedureReturn ZfEmit(#ZF_CMP|(reg<<8)|(source<<16)|(Bool(negate=0)<<32))
EndProcedure

Procedure.i ZfLogicOperand(reg.i)
 If zfTruthMode<>0 Or zfBoolDepth<>0 Or zfTruthValues[reg-#ZF_TEMP_FIRST]<>0
  ProcedureReturn 1
 EndIf
 ProcedureReturn ZfFail("use Bool() to combine numeric values with And, Or, or XOr")
EndProcedure

Procedure.i ZfOpenLogic(op.i,index.i)
 Protected reg.i=#ZF_TEMP_FIRST+zfValues-1,branch.i
 If zfConstantMode<>0 : ProcedureReturn 1 : EndIf
 If op<>#ZF_LOG_AND And op<>#ZF_LOG_OR : ProcedureReturn 1 : EndIf
 If ZfLogicOperand(reg)=0 Or ZfTruth(reg,reg)=0 : ProcedureReturn 0 : EndIf
 zfLogicSkip[index]=zfUsed
 branch=#ZF_BEQ+Bool(op=#ZF_LOG_OR)
 ProcedureReturn ZfEmit(branch|(reg<<8))
EndProcedure

Procedure.i ZfReduceLogic(op.i,left.i,right.i)
 If ZfLogicOperand(right)=0 : ProcedureReturn 0 : EndIf
 If op=#ZF_LOG_XOR
  If ZfLogicOperand(left)=0 Or ZfTruth(left,left)=0 Or ZfTruth(right,right)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn ZfAlu(#ZF_XOR,left,left,right)
 EndIf
 If ZfTruth(left,right)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(zfLogicSkip[zfOps],zfUsed)
 ProcedureReturn 1
EndProcedure
