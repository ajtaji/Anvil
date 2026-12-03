#ZF_ARRAY_MARK=123
#ZF_ARRAY_MAX=16
#ZF_ARRAY_BYTES=32768
#ZF_LD8U=$58
#ZF_LD8S=$59
#ZF_LD16U=$5A
#ZF_LD16S=$5B
#ZF_LD32S=$5D
#ZF_ST8=$60
#ZF_BLEUI=$91
#ZF_INDEX_ERROR=-7

Structure ZfArray
 nameStart.i
 nameBytes.i
 count.i
 offset.i
 shift.i
 loadOp.i
 uses.i
EndStructure
Global Dim zfArrays.ZfArray[#ZF_ARRAY_MAX]
Global zfArrayCount.i,zfArrayBytes.i

Procedure.i ZfFindArray(start.i,bytes.i)
 Protected i.i
 For i=0 To zfArrayCount-1
  If zfArrays[i]\nameBytes=bytes
   If ZfSameName(start,zfArrays[i]\nameStart,bytes)<>0 : ProcedureReturn i : EndIf
  EndIf
 Next
 ProcedureReturn -1
EndProcedure

Procedure.i ZfReadArrayDeclaration()
 Protected start.i,n.i,count.i,digit.i,shift.i,loadOp.i,width.i,offset.i,available.i
 Protected *array.ZfArray
 ZfSpace()
 If ZfKeyword("dim")=0 : ProcedureReturn ZfFail("expected Global Dim name.type[count]") : EndIf
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 Or ZfTake(46)=0 : ProcedureReturn ZfFail("expected Global Dim name.type[count]") : EndIf
 ZfSpace()
 Select ZfLower(ZfByte())
  Case 97 : loadOp=#ZF_LD8U
  Case 98,99 : loadOp=#ZF_LD8S
  Case 119 : loadOp=#ZF_LD16S : shift=1
  Case 117 : loadOp=#ZF_LD16U : shift=1
  Case 108 : loadOp=#ZF_LD32S : shift=2
  Case 105,113 : loadOp=#ZF_LD64 : shift=3
  Default : ProcedureReturn ZfFail("array type must be .a, .b, .c, .w, .u, .l, .i, or .q")
 EndSelect
 zfPos=zfPos+1
 If ZfTake(91)=0 : ProcedureReturn ZfFail("expected [count] after array type") : EndIf
 If ZfFindArray(start,n)>=0 : ProcedureReturn ZfFail("array is already declared") : EndIf
 If zfArrayCount>=#ZF_ARRAY_MAX : ProcedureReturn ZfFail("at most 16 global arrays are supported") : EndIf
 width=1<<shift
 offset=(zfArrayBytes+width-1)&-width
 available=(#ZF_ARRAY_BYTES-offset)/width
 ZfSpace()
 digit=ZfByte()-48
 While digit>=0 And digit<=9
  count=count*10+digit
  If count>available : ProcedureReturn ZfFail("global arrays exceed 32 KiB") : EndIf
  zfPos=zfPos+1 : digit=ZfByte()-48
 Wend
 If count=0 Or ZfTake(93)=0 Or ZfLineDone()=0
  ProcedureReturn ZfFail("array count must be a positive decimal literal")
 EndIf
 *array=@zfArrays[zfArrayCount]
 *array\nameStart=start : *array\nameBytes=n : *array\count=count
 *array\offset=offset : *array\shift=shift : *array\loadOp=loadOp : *array\uses=0
 zfArrayCount=zfArrayCount+1 : zfArrayBytes=offset+count*width
 ProcedureReturn 1
EndProcedure

Procedure.i ZfScanArrays(bytes.i)
 Protected nextLine.i
 While zfPos<bytes
  nextLine=ZfNextLine(bytes)
  If ZfLineDone()=0
   If ZfKeyword("global")=0
    zfPos=zfLineStart
    ProcedureReturn 1
   EndIf
   If ZfReadArrayDeclaration()=0 : ProcedureReturn 0 : EndIf
  EndIf
  zfPos=nextLine : zfLine=zfLine+1
 Wend
 ProcedureReturn 1
EndProcedure

Procedure.i ZfArrayBounds(array.i,reg.i)
 Protected valid.i=zfUsed
 ; The last index fits in the branch's signed immediate even for a
 ; full 32 KiB byte buffer. Negative indices compare above it as unsigned.
 If ZfEmit(#ZF_BLEUI|(reg<<8)|((zfArrays[array]\count-1)<<16))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI|(1<<8)|((#ZF_INDEX_ERROR&$FFFFFFFF)<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmitReturn(1)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(valid,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfArrayAddress(array.i,reg.i)
 zfArrays[array]\uses=ZfEmitPending(#ZF_LAPC|(reg<<8),zfArrays[array]\uses)
 ProcedureReturn Bool(zfArrays[array]\uses<>0)
EndProcedure

Procedure.i ZfArrayAccess(array.i,write.i,reg.i,index.i)
 Protected *descriptor.ZfArray=@zfArrays[array],op.i=*descriptor\loadOp
 If ZfArrayAddress(array,12)=0 : ProcedureReturn 0 : EndIf
 If write<>0 : op=#ZF_ST8+*descriptor\shift : EndIf
 ProcedureReturn ZfEmit(op|(reg<<8)|(12<<16)|(index<<24)|(*descriptor\shift<<32))
EndProcedure

; The saved-program entry may move the linked image one word forward.
; The data and all instructions keep their relative byte distances.
Procedure.i ZfLinkArrays()
 Protected array.i,link.i,offset.i,target.i,bytes.i=(zfArrayBytes+7)&-8,word.q
 If bytes>zfCapacity-zfUsed : ProcedureReturn ZfFail("generated code and arrays are too large") : EndIf
 For array=0 To zfArrayCount-1
  target=zfUsed+zfArrays[array]\offset
  link=zfArrays[array]\uses
  While link<>0
   offset=link-8 : word=PeekQ(zfCode+offset)
   link=word>>32
   PokeQ(zfCode+offset,(word&$FFFFFFFF)|((target-offset)<<32))
  Wend
 Next
 For offset=0 To bytes-8 Step 8 : PokeQ(zfCode+zfUsed+offset,0) : Next
 zfUsed=zfUsed+bytes
 ProcedureReturn 1
EndProcedure
