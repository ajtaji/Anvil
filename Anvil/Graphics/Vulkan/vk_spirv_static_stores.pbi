; Compile straight-line, invocation-independent storage writes into typed IR.
; Function parameters refer to the caller's local storage. GPU addresses are
; resolved from the live descriptor at submission, never embedded in a shader.
Structure AvkStaticId Align #PB_Structure_AlignC
  definition.i
  owner.i
  type.i
  root.i
  component.i
  data.l[4]
  initialized.i
  signature.i
  body.i
  endPos.i
  visited.i
  active.i
EndStructure
Global Dim avkStatic.AvkStaticId[#ANVIL_SPV_MAX_ID]
Global avkStaticBudget.i

Procedure.i avkStaticDefine(id.i,bound.i,pos.i,fn.i,ty.i)
  If Not avkComputeId(id,bound) : ProcedureReturn 0 : EndIf
  If avkComputeSlot(id)\typeKind Or avkComputeSlot(id)\valueKind Or avkStatic[id]\definition : ProcedureReturn 0 : EndIf
  avkStatic[id]\definition=pos : avkStatic[id]\owner=fn : avkStatic[id]\type=ty
  ProcedureReturn 1
EndProcedure

; Index definitions before resolving forward calls. Each supported function
; has one basic block, zero to four pointer parameters and a void return.
Procedure.i avkStaticIndex(*code,words.i,pos.i,bound.i)
  Protected op.i,wc.i,a.i,b.i,ty.i,fn.i,sig.i,params.i,label.i,returned.i,k.i,first.i,localsDone.i
  While pos<words
    op=avkComputeWord(*code,pos) & $FFFF : wc=avkComputeWord(*code,pos)>>16
    avkComputeLastPos=pos : avkComputeLastOpcode=op
    If wc<1 Or pos+wc>words : ProcedureReturn 0 : EndIf
    a=0 : b=0
    If wc>1 : a=avkComputeWord(*code,pos+1) : EndIf
    If wc>2 : b=avkComputeWord(*code,pos+2) : EndIf
    If op=#SpvOpFunction
      If fn Or wc<>5 Or Not avkComputeId(a,bound) : ProcedureReturn 0 : EndIf
      sig=avkComputeWord(*code,pos+4)
      If Not avkComputeId(sig,bound) Or avkComputeWord(*code,pos+3)<>0 : ProcedureReturn 0 : EndIf
      If avkComputeSlot(sig)\typeKind<>#AVK_CTYPE_FUNCTION Or avkComputeSlot(sig)\elem<>a Or avkComputeSlot(a)\typeKind<>#AVK_CTYPE_VOID : ProcedureReturn 0 : EndIf
      If Not avkStaticDefine(b,bound,pos,0,a) : ProcedureReturn 0 : EndIf
      fn=b : avkStatic[fn]\signature=sig : avkStatic[fn]\body=pos+wc
      params=0 : label=0 : returned=0 : localsDone=0
    ElseIf fn=0
      ProcedureReturn 0
    ElseIf op=#SpvOpFunctionParameter
      If label Or wc<>3 Or params>=avkComputeSlot(sig)\count : ProcedureReturn 0 : EndIf
      If a<>avkCMType(sig*4+params) Or Not avkStaticDefine(b,bound,pos,fn,a) : ProcedureReturn 0 : EndIf
      params=params+1
    ElseIf op=#SpvOpLabel
      If label Or params<>avkComputeSlot(sig)\count Or wc<>2 Or Not avkStaticDefine(a,bound,pos,fn,0) : ProcedureReturn 0 : EndIf
      label=1
    ElseIf op=#SpvOpFunctionEnd
      If wc<>1 Or Not returned : ProcedureReturn 0 : EndIf
      avkStatic[fn]\endPos=pos : fn=0
    Else
      If Not label Or returned : ProcedureReturn 0 : EndIf
      first=3
      Select op
        Case #SpvOpVariable
          If wc<>4 Or localsDone Or avkComputeWord(*code,pos+3)<>#SpvStorageClassFunction : ProcedureReturn 0 : EndIf
          first=wc
        Case #SpvOpAccessChain
          If wc<5 Or wc>6 : ProcedureReturn 0 : EndIf
        Case #SpvOpIAdd,#SpvOpIMul
          If wc<>5 : ProcedureReturn 0 : EndIf
        Case #SpvOpLoad
          If wc<>4 : ProcedureReturn 0 : EndIf
        Case #SpvOpStore
          If wc<>3 : ProcedureReturn 0 : EndIf
          first=1
        Case #SpvOpFunctionCall
          If wc<4 Or wc>8 : ProcedureReturn 0 : EndIf
        Case #SpvOpReturn
          If wc<>1 : ProcedureReturn 0 : EndIf
          returned=1
        Default
          ProcedureReturn 0
      EndSelect
      If op<>#SpvOpVariable : localsDone=1 : EndIf
      If op<>#SpvOpStore And op<>#SpvOpReturn
        If Not avkComputeId(a,bound) : ProcedureReturn 0 : EndIf
        If Not avkComputeSlot(a)\typeKind Or Not avkStaticDefine(b,bound,pos,fn,a) : ProcedureReturn 0 : EndIf
      EndIf
      For k=first To wc-1
        If Not avkComputeId(avkComputeWord(*code,pos+k),bound) : ProcedureReturn 0 : EndIf
      Next
    EndIf
    pos=pos+wc
  Wend
  ProcedureReturn Bool(fn=0)
EndProcedure

Procedure.i avkStaticVisible(id.i,fn.i,pos.i)
  If avkStatic[id]\owner=fn And avkStatic[id]\definition<pos : ProcedureReturn Bool(avkStatic[id]\type<>0) : EndIf
  ProcedureReturn Bool(avkComputeSlot(id)\valueKind=#AVK_CVALUE_INT Or avkComputeSlot(id)\valueKind=#AVK_CVALUE_COMPOSITE Or avkComputeSlot(id)\valueKind=#AVK_CVALUE_POINTER)
EndProcedure

Procedure.i avkStaticWidth(ty.i)
  If avkComputeSlot(ty)\typeKind=#AVK_CTYPE_SINT Or avkComputeSlot(ty)\typeKind=#AVK_CTYPE_UINT : ProcedureReturn 1 : EndIf
  If avkComputeSlot(ty)\typeKind=#AVK_CTYPE_VECTOR And avkComputeSlot(avkComputeSlot(ty)\elem)\typeKind=#AVK_CTYPE_UINT : ProcedureReturn avkComputeSlot(ty)\count : EndIf
  ProcedureReturn 0
EndProcedure

Structure AvkStaticFrame Align #PB_Structure_AlignC
  functionId.i
  resume.i
EndStructure
Global Dim avkStaticFrame.AvkStaticFrame[9]

Procedure.i avkStaticRun(*code,fn.i,storage.i,*out.AvkComputeIr)
  Protected pos.i,wc.i,op.i,a.i,b.i,c.i,d.i,k.i,n.i,ty.i,ptr.i,root.i,first.i
  Protected idx.i,word.i,member.i,callee.i,param.i,mask.i
  Protected depth.i, callPos.i
  avkStatic[fn]\visited=1 : avkStatic[fn]\active=1 : pos=avkStatic[fn]\body
  While 1
    If pos=avkStatic[fn]\endPos
      avkStatic[fn]\active=0
      If depth=0 : ProcedureReturn 1 : EndIf
      depth=depth-1 : fn=avkStaticFrame[depth]\functionId : pos=avkStaticFrame[depth]\resume
      Continue
    EndIf
    op=avkComputeWord(*code,pos) & $FFFF : wc=avkComputeWord(*code,pos)>>16
    avkComputeLastPos=pos : avkComputeLastOpcode=op
    avkStaticBudget=avkStaticBudget-1
    If avkStaticBudget<0 : ProcedureReturn 0 : EndIf
    If wc>1 : a=avkComputeWord(*code,pos+1) : EndIf
    If wc>2 : b=avkComputeWord(*code,pos+2) : EndIf
    If wc>3 : c=avkComputeWord(*code,pos+3) : EndIf
    If wc>4 : d=avkComputeWord(*code,pos+4) : EndIf
    Select op
      Case #SpvOpFunctionParameter
        ptr=avkComputeWord(*code,callPos+4+param) : param=param+1
        avkStatic[b]\root=avkStatic[ptr]\root : avkStatic[b]\component=avkStatic[ptr]\component
      Case #SpvOpVariable
        If avkComputeSlot(a)\typeKind<>#AVK_CTYPE_POINTER Or avkComputeSlot(a)\storage<>#SpvStorageClassFunction Or avkStaticWidth(avkComputeSlot(a)\elem)=0 : ProcedureReturn 0 : EndIf
        avkStatic[b]\root=b : avkStatic[b]\component=0 : avkStatic[b]\initialized=0
      Case #SpvOpFunctionCall
        callee=c
        If avkStatic[callee]\body=0 Or avkStatic[callee]\type<>a : ProcedureReturn 0 : EndIf
        ty=avkStatic[callee]\signature
        If wc-4<>avkComputeSlot(ty)\count : ProcedureReturn 0 : EndIf
        For k=4 To wc-1
          ptr=avkComputeWord(*code,pos+k)
          If Not avkStaticVisible(ptr,fn,pos) Or avkStatic[ptr]\type<>avkCMType(ty*4+k-4) Or avkStatic[ptr]\root=0 : ProcedureReturn 0 : EndIf
        Next
        If depth>=8 Or avkStatic[callee]\active : ProcedureReturn 0 : EndIf
        avkStaticFrame[depth]\functionId=fn : avkStaticFrame[depth]\resume=pos+wc : depth=depth+1
        callPos=pos : param=0 : fn=callee : avkStatic[fn]\active=1 : avkStatic[fn]\visited=1
        pos=avkStatic[fn]\body : wc=0
      Case #SpvOpAccessChain
        If Not avkStaticVisible(c,fn,pos) Or Not avkStaticVisible(d,fn,pos) Or avkStaticWidth(avkStatic[d]\type)<>1 : ProcedureReturn 0 : EndIf
        ptr=avkStatic[c]\type : root=avkStatic[c]\root
        If root=0 Or avkComputeSlot(a)\typeKind<>#AVK_CTYPE_POINTER Or avkComputeSlot(a)\storage<>avkComputeSlot(ptr)\storage : ProcedureReturn 0 : EndIf
        ty=avkComputeSlot(ptr)\elem : idx=avkStatic[d]\data[0] & $FFFFFFFF
        If root=storage
          If wc<>6 Or c<>storage Or idx<>0 : ProcedureReturn 0 : EndIf
          member=avkCMType(ty*4) : k=avkComputeWord(*code,pos+5)
          If Not avkStaticVisible(k,fn,pos) Or avkStaticWidth(avkStatic[k]\type)<>1 Or avkComputeSlot(a)\elem<>avkComputeSlot(member)\elem : ProcedureReturn 0 : EndIf
          word=(avkStatic[k]\data[0] & $FFFFFFFF)+avkCMOffset(ty*4)/4
          If word>$3FFFFFFE : ProcedureReturn 0 : EndIf
        Else
          If wc<>5 Or avkComputeSlot(ty)\typeKind<>#AVK_CTYPE_VECTOR Or idx>=avkComputeSlot(ty)\count Or avkComputeSlot(a)\elem<>avkComputeSlot(ty)\elem : ProcedureReturn 0 : EndIf
          word=avkStatic[c]\component+idx
        EndIf
        avkStatic[b]\root=root : avkStatic[b]\component=word
      Case #SpvOpLoad
        If Not avkStaticVisible(c,fn,pos) : ProcedureReturn 0 : EndIf
        root=avkStatic[c]\root : first=avkStatic[c]\component : ty=avkStatic[c]\type : n=avkStaticWidth(a)
        If root=0 Or root=storage Or n=0 Or avkComputeSlot(ty)\elem<>a Or first+n>4 : ProcedureReturn 0 : EndIf
        mask=((1<<n)-1)<<first
        If (avkStatic[root]\initialized & mask)<>mask : ProcedureReturn 0 : EndIf
        For k=0 To n-1 : avkStatic[b]\data[k]=avkStatic[root]\data[first+k] : Next
      Case #SpvOpIAdd,#SpvOpIMul
        If Not avkStaticVisible(c,fn,pos) Or Not avkStaticVisible(d,fn,pos) Or avkStatic[c]\type<>a Or avkStatic[d]\type<>a Or avkStaticWidth(a)<>1 : ProcedureReturn 0 : EndIf
        If op=#SpvOpIAdd
          avkStatic[b]\data[0]=avkStatic[c]\data[0]+avkStatic[d]\data[0]
        Else
          avkStatic[b]\data[0]=avkStatic[c]\data[0]*avkStatic[d]\data[0]
        EndIf
      Case #SpvOpStore
        If Not avkStaticVisible(a,fn,pos) Or Not avkStaticVisible(b,fn,pos) : ProcedureReturn 0 : EndIf
        root=avkStatic[a]\root : first=avkStatic[a]\component : ty=avkStatic[b]\type : n=avkStaticWidth(ty)
        If root=0 Or n=0 Or avkComputeSlot(avkStatic[a]\type)\elem<>ty : ProcedureReturn 0 : EndIf
        If root=storage
          k=*out\storeCount
          If n<>1 Or k>=#ANVIL_COMPUTE_MAX_STORES : ProcedureReturn 0 : EndIf
          *out\stores[k]\sourceKind=#ANVIL_COMPUTE_SOURCE_CONSTANT
          *out\stores[k]\outputWord=first : *out\stores[k]\constantBits=avkStatic[b]\data[0] & $FFFFFFFF
          *out\storeCount=k+1
        Else
          If first+n>4 : ProcedureReturn 0 : EndIf
          For k=0 To n-1 : avkStatic[root]\data[first+k]=avkStatic[b]\data[k] : Next
          avkStatic[root]\initialized=avkStatic[root]\initialized | (((1<<n)-1)<<first)
        EndIf
      Case #SpvOpLabel,#SpvOpReturn
        ; Their position and arity were checked while indexing this function.
      Default
        ProcedureReturn 0
    EndSelect
    pos=pos+wc
  Wend
  ProcedureReturn 0
EndProcedure

Procedure.i avkAdaptStaticStores(*code,words.i,pos.i,bound.i,entry.i,storage.i,*out.AvkComputeIr)
  Protected id.i,ty.i,block.i,arr.i,k.i
  block=avkComputeSlot(avkComputeSlot(storage)\valueType)\elem : arr=avkCMType(block*4)
  If avkComputeSlot(block)\count<>1 Or Not avkComputeSlot(block)\bufferBlock Or avkComputeSlot(block)\nonWritable Or avkComputeSlot(storage)\nonWritable : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  If avkCMOffset(block*4)<0 Or (avkCMOffset(block*4) & 3) Or avkComputeSlot(arr)\typeKind<>#AVK_CTYPE_RUNTIME Or avkComputeSlot(arr)\stride<>4 Or avkStaticWidth(avkComputeSlot(arr)\elem)<>1 : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  For id=1 To bound-1
    avkComputeClear(@avkStatic[id],SizeOf(AvkStaticId))
    avkStatic[id]\type=avkComputeSlot(id)\valueType
    Select avkComputeSlot(id)\valueKind
      Case #AVK_CVALUE_INT
        avkStatic[id]\data[0]=avkComputeSlot(id)\bits
      Case #AVK_CVALUE_COMPOSITE
        For k=0 To 2 : avkStatic[id]\data[k]=avkComputeSlot(avkCMType(id*4+k))\bits : Next
      Case #AVK_CVALUE_POINTER
        If id<>storage : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
        avkStatic[id]\root=id
    EndSelect
    If avkComputeSlot(id)\memberNameMask Or avkComputeSlot(id)\memberDecorationMask
      If avkComputeSlot(id)\typeKind<>#AVK_CTYPE_STRUCT : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
      If ((avkComputeSlot(id)\memberNameMask | avkComputeSlot(id)\memberDecorationMask)>>avkComputeSlot(id)\count)<>0 : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
    EndIf
    If avkComputeSlot(id)\builtin>=0
      If avkComputeSlot(id)\builtin<>#SpvBuiltInWorkgroupSize Or avkComputeSlot(id)\valueKind<>#AVK_CVALUE_COMPOSITE : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
    EndIf
  Next
  If Not avkStaticIndex(*code,words,pos,bound) : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  If avkStatic[entry]\body=0 Or avkComputeSlot(avkStatic[entry]\signature)\count<>0 : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  avkStaticBudget=#ANVIL_SPV_MAX_WORDS*8
  If Not avkStaticRun(*code,entry,storage,*out) : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  For id=1 To bound-1
    If avkStatic[id]\body And Not avkStatic[id]\visited : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
    If avkComputeSlot(id)\named Or avkComputeSlot(id)\decorated
      If Not avkComputeSlot(id)\valueKind And Not avkComputeSlot(id)\typeKind And Not avkStatic[id]\definition : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
    EndIf
  Next
  *out\staticStores=1 : *out\valid=1
  If avkComputeStaticBytes(*out)=0 : *out\valid=0 : ProcedureReturn #ANVIL_COMPUTE_ERR : EndIf
  ProcedureReturn 0
EndProcedure
