; A scalar uses the same layout and PC-relative reference chain as an array.
; Its descriptor has count zero because scalar access takes no subscript.
Procedure.i ZfFindScalar(start.i,bytes.i)
 Protected index.i=ZfFindStorage(start,bytes)
 If index>=0
  If zfStorage[index]\count=0 : ProcedureReturn index : EndIf
 EndIf
 ProcedureReturn -1
EndProcedure

Procedure.i ZfReadGlobal()
 Protected start.i,bytes.i,offset.i,value.q
 ZfSpace()
 If ZfKeyword("dim")<>0 : ProcedureReturn ZfReadArrayDeclaration() : EndIf
 Repeat
  ZfSpace()
  start=zfPos : bytes=ZfName()
  If bytes=0 Or ZfIntType()=0 : ProcedureReturn ZfFail("expected Global name.i or name.q") : EndIf
  If ZfFindStorage(start,bytes)>=0 : ProcedureReturn ZfFail("global name is already declared") : EndIf
  If zfStorageCount-zfArrayCount>=#ZF_GLOBAL_MAX : ProcedureReturn ZfFail("at most 64 scalar globals are supported") : EndIf
  value=0
  If ZfTake(61)<>0
   If ZfExpression(0,44,0,0,0,0,@value)=0 : ProcedureReturn 0 : EndIf
  EndIf
  offset=(zfStorageBytes+7)&-8
  If offset>#ZF_STORAGE_BYTES-8 : ProcedureReturn ZfFail("global storage exceeds 32 KiB") : EndIf
  ZfRegisterStorage(start,bytes,offset,0,3,#ZF_LD64,value)
  zfStorageBytes=offset+8
  If ZfTake(44)=0 : Break : EndIf
 ForEver
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected comma or end of Global declaration") : EndIf
 ProcedureReturn 1
EndProcedure
