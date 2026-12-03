; A scalar uses the same layout and PC-relative reference chain as an array.
; Its descriptor has count zero because scalar access takes no subscript.
Procedure.i ZfFindScalar(start.i,bytes.i)
 Protected index.i=ZfFindStorage(start,bytes)
 If index>=0
  If zfStorage[index]\count=0 And zfStorage[index]\record=0 : ProcedureReturn index : EndIf
 EndIf
 ProcedureReturn -1
EndProcedure

Procedure.i ZfReadGlobal()
 Protected start.i,bytes.i,offset.i,value.q,type.ZfDataType
 ZfSpace()
 If ZfKeyword("dim")<>0 : ProcedureReturn ZfReadArrayDeclaration() : EndIf
 Repeat
  ZfSpace()
  start=zfPos : bytes=ZfName()
  If bytes=0 Or ZfTake(46)=0 : ProcedureReturn ZfFail("expected Global name.type") : EndIf
  If ZfReadType(@type)=0 : ProcedureReturn 0 : EndIf
  If type\record=0 And type\width<>8 : ProcedureReturn ZfFail("scalar globals require .i or .q") : EndIf
  If ZfFindStorage(start,bytes)>=0 : ProcedureReturn ZfFail("global name is already declared") : EndIf
  If zfStorageCount-zfArrayCount>=#ZF_GLOBAL_MAX : ProcedureReturn ZfFail("at most 64 scalar globals are supported") : EndIf
  value=0
  If ZfTake(61)<>0
   If type\record<>0 : ProcedureReturn ZfFail("global structures start zeroed") : EndIf
   If ZfExpression(0,44,0,0,0,0,@value)=0 : ProcedureReturn 0 : EndIf
  EndIf
  offset=(zfStorageBytes+type\alignment-1)&-type\alignment
  If offset>#ZF_STORAGE_BYTES-type\width : ProcedureReturn ZfFail("global storage exceeds 1 MiB") : EndIf
  ZfRegisterStorage(start,bytes,offset,0,type\shift,type\loadOp,value,type\record)
  zfStorageBytes=offset+type\width
  If ZfTake(44)=0 : Break : EndIf
 ForEver
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected comma or end of Global declaration") : EndIf
 ProcedureReturn 1
EndProcedure
