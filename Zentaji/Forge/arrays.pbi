#ZF_ARRAY_MARK=123
#ZF_ARRAY_MAX=16
#ZF_GLOBAL_MAX=64
#ZF_STORAGE_MAX=#ZF_ARRAY_MAX+#ZF_GLOBAL_MAX
#ZF_BLEUI=$91
#ZF_INDEX_ERROR=-7

Structure ZfStorage
 nameStart.i
 nameBytes.i
 count.i
 initial.q
 offset.i
 shift.i
 loadOp.i
 record.i
 uses.i
EndStructure
Global Dim zfStorage.ZfStorage[#ZF_STORAGE_MAX]
Global zfStorageCount.i,zfArrayCount.i,zfStorageBytes.i

Procedure.i ZfFindStorage(start.i,bytes.i)
 Protected i.i
 For i=0 To zfStorageCount-1
  If zfStorage[i]\nameBytes=bytes
   If ZfSameName(start,zfStorage[i]\nameStart,bytes)<>0 : ProcedureReturn i : EndIf
  EndIf
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfFindArray(start.i,bytes.i)
 Protected index.i=ZfFindStorage(start,bytes)
 If index>=0
  If zfStorage[index]\count>0 : ProcedureReturn index : EndIf
 EndIf
 ProcedureReturn -1
EndProcedure

Procedure ZfRegisterStorage(start.i,bytes.i,offset.i,count.i,shift.i,loadOp.i,initial.q,record.i=0)
 Protected *slot.ZfStorage=@zfStorage[zfStorageCount]
 *slot\nameStart=start : *slot\nameBytes=bytes : *slot\count=count
 *slot\offset=offset : *slot\shift=shift : *slot\loadOp=loadOp
 *slot\initial=initial : *slot\record=record : *slot\uses=0
 zfStorageCount=zfStorageCount+1
EndProcedure

Procedure.i ZfReadArrayDeclaration()
 Protected start.i,n.i,count.q,type.ZfDataType,offset.i,available.i
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 Or ZfTake(46)=0 : ProcedureReturn ZfFail("expected Global Dim name.type[count]") : EndIf
 If ZfReadType(@type)=0 : ProcedureReturn 0 : EndIf
 If ZfTake(91)=0 : ProcedureReturn ZfFail("expected [count] after array type") : EndIf
 If ZfFindStorage(start,n)>=0 : ProcedureReturn ZfFail("global name is already declared") : EndIf
 If zfArrayCount>=#ZF_ARRAY_MAX : ProcedureReturn ZfFail("at most 16 global arrays are supported") : EndIf
 offset=(zfStorageBytes+type\alignment-1)&-type\alignment
 available=(#ZF_STORAGE_BYTES-offset)/type\width
 If ZfExpression(0,93,0,0,0,0,@count)=0 : ProcedureReturn 0 : EndIf
 If count<=0 Or ZfTake(93)=0 Or ZfLineDone()=0
  ProcedureReturn ZfFail("array count must be a positive integer constant")
 EndIf
 If count>available : ProcedureReturn ZfFail("global storage exceeds 1 MiB") : EndIf
 ZfRegisterStorage(start,n,offset,count,type\shift,type\loadOp,0,type\record)
 zfArrayCount=zfArrayCount+1 : zfStorageBytes=offset+count*type\width
 ProcedureReturn 1
EndProcedure

Procedure.i ZfIndexBounds(count.i,reg.i)
 Protected valid.i=zfUsed
 ; The immediate is sign-extended before the unsigned comparison.
 ; Use r12 for the exact positive bound when it will not fit.
 If count<=32768
  If ZfEmit(#ZF_BLEUI|(reg<<8)|((count-1)<<16))=0 : ProcedureReturn 0 : EndIf
 Else
  If ZfEmit(#ZF_LI|(12<<8)|(count<<32))=0 : ProcedureReturn 0 : EndIf
  valid=zfUsed
  If ZfEmit(#ZF_BLTU|(reg<<8)|(12<<16))=0 : ProcedureReturn 0 : EndIf
 EndIf
 If ZfEmit(#ZF_LI|(1<<8)|((#ZF_INDEX_ERROR&$FFFFFFFF)<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmitReturn(1)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(valid,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfArrayBounds(array.i,reg.i)
 ProcedureReturn ZfIndexBounds(zfStorage[array]\count,reg)
EndProcedure

Procedure.i ZfStorageAddress(array.i,reg.i)
 zfStorage[array]\uses=ZfEmitPending(#ZF_LAPC|(reg<<8),zfStorage[array]\uses)
 ProcedureReturn Bool(zfStorage[array]\uses<>0)
EndProcedure

Procedure.i ZfStorageAccess(array.i,write.i,reg.i,index.i)
 Protected *descriptor.ZfStorage=@zfStorage[array],op.i=*descriptor\loadOp
 If ZfStorageAddress(array,12)=0 : ProcedureReturn 0 : EndIf
 If write<>0 : op=#ZF_ST8+*descriptor\shift : EndIf
 ProcedureReturn ZfEmit(op|(reg<<8)|(12<<16)|(index<<24)|(*descriptor\shift<<32))
EndProcedure

; The saved-program entry may move the linked image one word forward.
; The data and all instructions keep their relative byte distances.
Procedure.i ZfLinkStorage()
 Protected slot.i,link.i,offset.i,target.i,bytes.i=(zfStorageBytes+7)&-8,word.q
 If bytes>zfCapacity-zfUsed : ProcedureReturn ZfFail("generated code and global storage are too large") : EndIf
 For offset=0 To bytes-8 Step 8 : PokeQ(zfCode+zfUsed+offset,0) : Next
 For slot=0 To zfStorageCount-1
  target=zfUsed+zfStorage[slot]\offset
  If zfStorage[slot]\count=0 And zfStorage[slot]\record=0 : PokeQ(zfCode+target,zfStorage[slot]\initial) : EndIf
  link=zfStorage[slot]\uses
  While link<>0
   offset=link-8 : word=PeekQ(zfCode+offset)
   link=word>>32
   PokeQ(zfCode+offset,(word&$FFFFFFFF)|((target-offset)<<32))
  Wend
 Next
 zfUsed=zfUsed+bytes
 ProcedureReturn 1
EndProcedure
