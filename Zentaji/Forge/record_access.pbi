; Record indexing uses existing native expression registers. Register
; 12 holds short-lived constants, never an address across an expression.
#ZF_MEMBER_MARK=118

Procedure.i ZfAddImmediate(address.i,bytes.i)
 If bytes=0 : ProcedureReturn 1 : EndIf
 If ZfEmit(#ZF_LI|(12<<8)|(bytes<<32))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,address,address,12)
EndProcedure

Procedure.i ZfScaleIndex(index.i,width.i)
 If width=1 : ProcedureReturn 1 : EndIf
 If ZfEmit(#ZF_LI|(12<<8)|(width<<32))=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_MUL,index,index,12)
EndProcedure

Procedure.i ZfRecordElement(array.i,index.i)
 Protected record.i=zfStorage[array]\record
 If ZfArrayBounds(array,index)=0 Or ZfScaleIndex(index,zfRecords[record]\width)=0 : ProcedureReturn 0 : EndIf
 If ZfStorageAddress(array,12)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,index,index,12)
EndProcedure

Procedure.i ZfNextMember(record.i,address.i)
 Protected start.i,bytes.i,member.i
 If ZfTake(92)=0
  ZfFail("expected a record member")
  ProcedureReturn -1
 EndIf
 ZfSpace()
 start=zfPos : bytes=ZfName() : member=ZfFindMember(record,start,bytes)
 If bytes=0 Or member<0
  ZfFail("unknown structure member")
  ProcedureReturn -1
 EndIf
 If ZfAddImmediate(address,zfMembers[member]\offset)=0 : ProcedureReturn -1 : EndIf
 ProcedureReturn member
EndProcedure

Procedure.i ZfIndexMember(member.i,address.i,index.i)
 Protected *field.ZfMember=@zfMembers[member]
 If ZfIndexBounds(*field\count,index)=0 Or ZfScaleIndex(index,*field\width)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfAlu(#ZF_ADD,address,address,index)
EndProcedure

; Returns 2 when the iterative parser needs to read a member subscript.
Procedure.i ZfMemberRead(record.i,address.i,leaf.i=-1)
 Protected member.i=leaf,index.i,*field.ZfMember
 While record>0
  member=ZfNextMember(record,address)
  If member<0 : ProcedureReturn 0 : EndIf
  *field=@zfMembers[member]
  If *field\count>0
   If ZfTake(91)=0 : ProcedureReturn ZfFail("expected [index] for the array member") : EndIf
   index=zfOps
   If ZfPush(#ZF_MEMBER_MARK)=0 : ProcedureReturn 0 : EndIf
   zfArguments[index]\target=member : zfArguments[index]\base=address-#ZF_TEMP_FIRST
   ProcedureReturn 2
  EndIf
  record=*field\record
 Wend
 *field=@zfMembers[member]
 ProcedureReturn ZfEmit(*field\loadOp|(address<<8)|(address<<16))
EndProcedure

Procedure.i ZfMemberAssignment(record.i)
 Protected address.i=#ZF_TEMP_FIRST,index.i=#ZF_TEMP_FIRST+1,member.i,*field.ZfMember
 While record>0
  member=ZfNextMember(record,address)
  If member<0 : ProcedureReturn 0 : EndIf
  *field=@zfMembers[member]
  If *field\count>0
   If ZfTake(91)=0 : ProcedureReturn ZfFail("expected [index] for the array member") : EndIf
   If ZfExpression(index,93,0,1)=0 : ProcedureReturn 0 : EndIf
   If ZfTake(93)=0 : ProcedureReturn ZfFail("expected ] after member index") : EndIf
   If ZfIndexMember(member,address,index)=0 : ProcedureReturn 0 : EndIf
  EndIf
  record=*field\record
 Wend
 If ZfTake(61)=0 : ProcedureReturn ZfFail("expected = after structure member") : EndIf
 If ZfExpression(index,0,0,1)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfEmit((#ZF_ST8+*field\shift)|(index<<8)|(address<<16))
EndProcedure

; The separator is known to be a closing bracket. Consume it before
; looking for further fields or starting a nested field subscript.
Procedure.i ZfFinishSubscript(marker.i)
 Protected arg.i=zfOps-1,target.i=zfArguments[arg]\target
 Protected rd.i=#ZF_TEMP_FIRST+zfArguments[arg]\base,record.i,leaf.i=-1
 zfOps=arg
 zfPos=zfPos+1
 zfTruthValues[rd-#ZF_TEMP_FIRST]=0
 If marker=#ZF_ARRAY_MARK
  record=zfStorage[target]\record
  If record=0
   If ZfArrayBounds(target,rd)=0 : ProcedureReturn 0 : EndIf
   ProcedureReturn ZfStorageAccess(target,0,rd,rd)
  EndIf
  If ZfRecordElement(target,rd)=0 : ProcedureReturn 0 : EndIf
 Else
  If ZfIndexMember(target,rd,rd+1)=0 : ProcedureReturn 0 : EndIf
  zfValues=zfValues-1
  record=zfMembers[target]\record : leaf=target
 EndIf
 ProcedureReturn ZfMemberRead(record,rd,leaf)
EndProcedure
