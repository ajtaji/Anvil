#ZF_ARRAY_MARK=123
#ZF_ARRAY_MAX=16
#ZF_ARRAY_WORDS=4096
#ZF_INDEX_ERROR=-7

Structure ZfArray
 nameStart.i
 nameBytes.i
 count.i
 uses.i
EndStructure
Global Dim zfArrays.ZfArray[#ZF_ARRAY_MAX]
Global zfArrayCount.i,zfArrayWords.i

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
 Protected start.i,n.i,count.i,digit.i
 ZfSpace()
 If ZfKeyword("dim")=0 : ProcedureReturn ZfFail("expected Global Dim name.q[count]") : EndIf
 ZfSpace()
 start=zfPos : n=ZfName()
 If n=0 Or ZfTake(46)=0 Or ZfTake(113)=0 Or ZfTake(91)=0
  ProcedureReturn ZfFail("expected Global Dim name.q[count]")
 EndIf
 If ZfFindArray(start,n)>=0 : ProcedureReturn ZfFail("array is already declared") : EndIf
 If zfArrayCount>=#ZF_ARRAY_MAX : ProcedureReturn ZfFail("at most 16 global arrays are supported") : EndIf
 ZfSpace()
 digit=ZfByte()-48
 While digit>=0 And digit<=9
  count=count*10+digit
  If count>#ZF_ARRAY_WORDS-zfArrayWords : ProcedureReturn ZfFail("global arrays exceed 4096 quad elements") : EndIf
  zfPos=zfPos+1 : digit=ZfByte()-48
 Wend
 If count=0 Or ZfTake(93)=0 Or ZfLineDone()=0
  ProcedureReturn ZfFail("array count must be a positive decimal literal")
 EndIf
 zfArrays[zfArrayCount]\nameStart=start : zfArrays[zfArrayCount]\nameBytes=n
 zfArrays[zfArrayCount]\count=count : zfArrays[zfArrayCount]\uses=0
 zfArrayCount=zfArrayCount+1 : zfArrayWords=zfArrayWords+count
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
 ; Negative quad indices compare above every positive array size.
 If ZfEmit(#ZF_BLTUI|(reg<<8)|(zfArrays[array]\count<<16))=0 : ProcedureReturn 0 : EndIf
 If ZfEmit(#ZF_LI|(1<<8)|((#ZF_INDEX_ERROR&$FFFFFFFF)<<32))=0 : ProcedureReturn 0 : EndIf
 If ZfEmitReturn(1)=0 : ProcedureReturn 0 : EndIf
 ZfPatchBranch(valid,zfUsed)
 ProcedureReturn 1
EndProcedure

Procedure.i ZfArrayAccess(array.i,op.i,reg.i,index.i)
 zfArrays[array]\uses=ZfEmitPending(#ZF_LAPC|(12<<8),zfArrays[array]\uses)
 If zfArrays[array]\uses=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ZfEmit(op|(reg<<8)|(12<<16)|(index<<24)|(3<<32))
EndProcedure

; The saved-program entry may move the linked image one word forward.
; The data and all instructions keep their relative byte distances.
Procedure.i ZfLinkArrays()
 Protected array.i,link.i,offset.i,bytes.i,word.q
 If zfArrayWords*8>zfCapacity-zfUsed : ProcedureReturn ZfFail("generated code and arrays are too large") : EndIf
 For array=0 To zfArrayCount-1
  link=zfArrays[array]\uses
  While link<>0
   offset=link-8 : word=PeekQ(zfCode+offset)
   link=word>>32
   PokeQ(zfCode+offset,(word&$FFFFFFFF)|((zfUsed-offset)<<32))
  Wend
  bytes=zfArrays[array]\count*8
  For offset=0 To bytes-8 Step 8 : PokeQ(zfCode+zfUsed+offset,0) : Next
  zfUsed=zfUsed+bytes
 Next
 ProcedureReturn 1
EndProcedure

