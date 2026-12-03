Procedure.i ZfTruth(reg.i,source.i,negate.i=0)
 zfTruthValues[reg-#ZF_TEMP_FIRST]=1
 If zfConstantMode<>0
  zfConstValues[reg-#ZF_TEMP_FIRST]=Bool((zfConstValues[source-#ZF_TEMP_FIRST]=0) = (negate<>0))
  ProcedureReturn 1
 EndIf
 ProcedureReturn ZfEmit(#ZF_CMP|(reg<<8)|(source<<16)|(Bool(negate=0)<<32))
EndProcedure
