; Structures and members retain source spans and their final byte layout.
#ZF_RECORD_LIMIT=32
#ZF_MEMBER_LIMIT=256

Structure ZfDataType
 width.i
 alignment.i
 shift.i
 loadOp.i
 record.i
EndStructure

Structure ZfRecord
 start.i
 nameBytes.i
 first.i
 members.i
 width.i
 alignment.i
 natural.i
EndStructure

Structure ZfMember
 start.i
 nameBytes.i
 offset.i
 count.i
 width.i
 shift.i
 loadOp.i
 record.i
EndStructure

Global Dim zfRecords.ZfRecord[#ZF_RECORD_LIMIT+1]
Global Dim zfMembers.ZfMember[#ZF_MEMBER_LIMIT]
Global zfRecordCount.i,zfMemberCount.i

Procedure.i ZfFindRecord(start.i,bytes.i)
 Protected i.i
 For i=1 To zfRecordCount
  If zfRecords[i]\nameBytes=bytes And ZfSameName(start,zfRecords[i]\start,bytes)<>0 : ProcedureReturn i : EndIf
 Next
 ProcedureReturn 0
EndProcedure

Procedure.i ZfFindMember(record.i,start.i,bytes.i)
 Protected i.i,*r.ZfRecord=@zfRecords[record]
 For i=*r\first To *r\first+*r\members-1
  If zfMembers[i]\nameBytes=bytes And ZfSameName(start,zfMembers[i]\start,bytes)<>0 : ProcedureReturn i : EndIf
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfReadType(*type.ZfDataType)
 Protected start.i,bytes.i
 ZfSpace()
 start=zfPos : bytes=ZfName()
 *type\record=0 : *type\shift=0 : *type\loadOp=0
 If bytes=1
  Select ZfLower(PeekA(zfSource+start))
   Case 97 : *type\loadOp=#ZF_LD8U
   Case 98,99 : *type\loadOp=#ZF_LD8S
   Case 119 : *type\loadOp=#ZF_LD16S : *type\shift=1
   Case 117 : *type\loadOp=#ZF_LD16U : *type\shift=1
   Case 108 : *type\loadOp=#ZF_LD32S : *type\shift=2
   Case 105,113 : *type\loadOp=#ZF_LD64 : *type\shift=3
  EndSelect
  If *type\loadOp<>0
   *type\width=1<<*type\shift : *type\alignment=*type\width
   ProcedureReturn 1
  EndIf
 EndIf
 *type\record=ZfFindRecord(start,bytes)
 If *type\record=0 : ProcedureReturn ZfFail("expected an integer type or an earlier structure") : EndIf
 *type\width=zfRecords[*type\record]\width
 *type\alignment=zfRecords[*type\record]\alignment
 ProcedureReturn 1
EndProcedure

Procedure.i ZfOpenRecord()
 Protected start.i,bytes.i,index.i=zfRecordCount+1,natural.i,*r.ZfRecord
 ZfSpace()
 start=zfPos : bytes=ZfName()
 If bytes=0 : ProcedureReturn ZfFail("expected a structure name") : EndIf
 If bytes=1
  Select ZfLower(PeekA(zfSource+start))
   Case 97,98,99,105,108,113,117,119 : ProcedureReturn ZfFail("structure name matches an integer suffix")
  EndSelect
 EndIf
 If ZfFindRecord(start,bytes)<>0 : ProcedureReturn ZfFail("structure is already declared") : EndIf
 If index>#ZF_RECORD_LIMIT : ProcedureReturn ZfFail("at most 32 structures are supported") : EndIf
 ZfSpace()
 If ZfKeyword("align")<>0
  If ZfTake(35)=0 Or ZfKeyword("pb_structure_alignc")=0
   ProcedureReturn ZfFail("expected Align #PB_Structure_AlignC")
  EndIf
  natural=1
 EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of Structure header") : EndIf
 *r=@zfRecords[index]
 *r\start=start : *r\nameBytes=bytes : *r\first=zfMemberCount : *r\members=0
 *r\width=0 : *r\alignment=1 : *r\natural=natural
 ProcedureReturn 1
EndProcedure

Procedure.i ZfRecordMember()
 Protected index.i=zfRecordCount+1,*r.ZfRecord=@zfRecords[index],*field.ZfMember
 Protected start.i,bytes.i,type.ZfDataType,count.q,elements.i=1,alignment.i=1,offset.i
 start=zfPos : bytes=ZfName()
 If bytes=0 Or ZfTake(46)=0 : ProcedureReturn ZfFail("expected member.type in Structure") : EndIf
 If ZfFindMember(index,start,bytes)>=0 : ProcedureReturn ZfFail("structure member is already declared") : EndIf
 If zfMemberCount>=#ZF_MEMBER_LIMIT : ProcedureReturn ZfFail("at most 256 structure members are supported") : EndIf
 If ZfReadType(@type)=0 : ProcedureReturn 0 : EndIf
 If ZfTake(91)<>0
  If ZfExpression(0,93,0,0,0,0,@count)=0 : ProcedureReturn 0 : EndIf
  If count<1 Or ZfTake(93)=0 : ProcedureReturn ZfFail("expected positive member count and ]") : EndIf
  elements=count
 EndIf
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of structure member declaration") : EndIf
 If *r\natural<>0 : alignment=type\alignment : EndIf
 offset=(*r\width+alignment-1)&-alignment
 If elements>(#ZF_STORAGE_BYTES-offset)/type\width : ProcedureReturn ZfFail("structure exceeds 1 MiB") : EndIf
 *field=@zfMembers[zfMemberCount]
 *field\start=start : *field\nameBytes=bytes : *field\offset=offset : *field\count=count
 *field\width=type\width : *field\shift=type\shift : *field\loadOp=type\loadOp : *field\record=type\record
 *r\width=offset+elements*type\width
 If alignment>*r\alignment : *r\alignment=alignment : EndIf
 *r\members=*r\members+1 : zfMemberCount=zfMemberCount+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfCloseRecord()
 Protected *r.ZfRecord=@zfRecords[zfRecordCount+1]
 If ZfLineDone()=0 : ProcedureReturn ZfFail("expected end of EndStructure line") : EndIf
 If *r\members=0 : ProcedureReturn ZfFail("Structure requires a member") : EndIf
 *r\width=(*r\width+*r\alignment-1)&-*r\alignment
 zfRecordCount=zfRecordCount+1
 ProcedureReturn 1
EndProcedure

Procedure.i ZfSizeIsOperand()
 Protected start.i=zfPos
 If ZfKeyword("sizeof")<>0 And ZfTake(40)<>0 : ProcedureReturn 1 : EndIf
 zfPos=start
 ProcedureReturn 0
EndProcedure

Procedure.i ZfSizeOperand(rd.i)
 Protected type.ZfDataType
 If ZfReadType(@type)=0 : ProcedureReturn 0 : EndIf
 If ZfTake(41)=0 : ProcedureReturn ZfFail("SizeOf() takes one declared type") : EndIf
 ProcedureReturn ZfLiteral(rd,type\width)
EndProcedure
