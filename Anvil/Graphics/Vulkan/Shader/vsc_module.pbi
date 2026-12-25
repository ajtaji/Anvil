; Reading a SPIR-V module: types with their layouts, constants, decorations.
; SPDX-License-Identifier: MIT
; From the SPIR-V 1.6 specification, unified1. Numbers in Case lines are its
; opcodes. Nothing here looks at a function's body.

Structure VscId Align #PB_Structure_AlignC
  kind.l : pos.l : typ.l : dec.l   ; what it is, its instruction's word, its type, its decorations
  a.l : b.l : c.l : d.l : e.l : f.l : g.l : h.l
EndStructure
; A type: a scalars, b opcode, c element type, d count, e int width|signed<<8, f members in the pool,
;         g an image's operand word position, h how many locations it takes between stages.
; A value: a its scalars in the pool, b how many.
; A pointer: a storage class, b first slot, or the resource; c constant offset (scalars or bytes),
;            d computed offset or 0, e slots: its step, f its highest value;
;            buffers: e array element, f computed array element, g matrix stride|row major<<31,
;            h what the computed offset is a multiple of (1..16).
; An address of a buffer is a value of two scalars, the upper one 0, and becomes a
; pointer where the program goes through it.
; An image or sampler value: a image pointer's id, b sampler pointer's id.
#VSC_ID_TYPE=1 : #VSC_ID_CONST=2 : #VSC_ID_VALUE=3 : #VSC_ID_PTR=4 : #VSC_ID_LABEL=5
#VSC_ID_FUNC=6 : #VSC_ID_EXT=7 : #VSC_ID_STRING=8 : #VSC_ID_IMAGE=9 : #VSC_ID_PHI=10 : #VSC_ID_GLOBAL=11

Structure VscDec Align #PB_Structure_AlignC
  member.l : kind.l : value.l : nxt.l
EndStructure
; Struct members in the pool: type, first scalar, byte offset, matrix stride|row major<<31.
#VSC_MEMBER_WORDS=4

#VSC_SPACE_CONST=0 : #VSC_SPACE_INPUT=1 : #VSC_SPACE_UNIFORM=2 : #VSC_SPACE_OUTPUT=3
#VSC_SPACE_SHARED=4 : #VSC_SPACE_PRIVATE=6 : #VSC_SPACE_FUNCTION=7 : #VSC_SPACE_PUSH=9
#VSC_SPACE_IMAGE=11 : #VSC_SPACE_STORAGE=12
#VSC_SPACE_ADDRESS=5349           ; a buffer's address: b the scalar it is in, h what the program promises it is a multiple of

#VSC_STAGE_VERTEX=0 : #VSC_STAGE_FRAGMENT=4 : #VSC_STAGE_COMPUTE=5

Global vscCode.i,vscWords.i,vscBound.i,vscVersion.i
Global vscIds.i,vscDecs.i,vscDecCount.i,vscDecMax.i
Global vscRes.i,vscResCount.i
Global vscStage.i,vscEntryPos.i,vscEntryId.i
Global vscSharedBytes.i,vscBarriers.i,vscSubgroups.i                  ; its size; whether invocations wait for each other
Global Dim vscLocal.i[3]
Global vscLocalSizeId.i         ; the id WorkgroupSize is attached to, 0 when none
Global vscBySample.i                             ; the fragment shader runs once for every sample
Global vscInputs.i                               ; its inputs' slots, and how each is interpolated
Global Dim vscInputSlot.l[256]
Global Dim vscInputHow.a[256]
Global vscEarlyTests.i,vscDepthMode.i,vscOriginLower.i,vscPixelInteger.i
Global vscSpecMap.i,vscSpecCount.i,vscSpecData.i,vscSpecBytes.i ; VkSpecializationInfo's parts

Procedure.i vscW(at.i)
  ProcedureReturn PeekL(vscCode+at*4)&$FFFFFFFF
EndProcedure
Procedure.i vscId(id.i)
  If id<1 Or id>=vscBound : vscFail(#VSC_ERR_MODULE,id,"the module uses an id outside its bound") : id=0 : EndIf
  ProcedureReturn vscIds+id*SizeOf(VscId)
EndProcedure
Procedure.i vscTypeOf(id.i)
  Protected *d.VscId=vscId(id)
  If *d\kind<>#VSC_ID_TYPE : vscFail(#VSC_ERR_MODULE,id,"the module names something as a type that is none") : ProcedureReturn vscIds : EndIf
  ProcedureReturn *d
EndProcedure

; --- decorations ------------------------------------------------------------
Procedure vscDecorate(id.i,member.i,kind.i,value.i)
  Protected *t.VscId=vscId(id),*d.VscDec
  If vscErr<>0 : ProcedureReturn : EndIf
  If vscDecCount>=vscDecMax : vscFail(#VSC_ERR_MEMORY,id,"the module has more decorations than the compiler's working memory holds") : ProcedureReturn : EndIf
  *d=vscDecs+vscDecCount*SizeOf(VscDec)
  *d\member=member : *d\kind=kind : *d\value=value : *d\nxt=*t\dec : *t\dec=vscDecCount
  vscDecCount=vscDecCount+1
EndProcedure
; The value of a decoration, or none when it is absent. member is -1 for the id itself.
Procedure.i vscDec(id.i,member.i,kind.i,none.i)
  Protected *t.VscId=vscId(id),*d.VscDec,n.i=*t\dec
  While n<>0
    *d=vscDecs+n*SizeOf(VscDec)
    If *d\kind=kind And *d\member=member : ProcedureReturn *d\value : EndIf
    n=*d\nxt
  Wend
  ProcedureReturn none
EndProcedure

; --- constants ----------------------------------------------------------------
; Made in vsc_translate, which can compute, and in the order of the module,
; so that what a constant is built from is there already.
Declare.i vscMakeConst(id.i)
; The address behind such a pointer as a value.
Procedure.i vscPointerValue(*p.VscId)
  Protected out.i=vscPoolGet(2),v.i=*p\b
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If *p\d<>0 : v=vsc2(#VSC_IADD,v,*p\d) : EndIf
  If *p\c<>0 : v=vsc2(#VSC_IADD,v,vscC(*p\c)) : EndIf
  vscPSet(out,v) : vscPSet(out+1,vscC(0))
  ProcedureReturn out
EndProcedure
; The scalars of a value or constant, as a place in the pool.
Procedure.i vscValues(id.i)
  Protected *d.VscId=vscId(id)
  If *d\kind<>#VSC_ID_VALUE
    If *d\kind=#VSC_ID_PTR And *d\a=#VSC_SPACE_ADDRESS : ProcedureReturn vscPointerValue(*d) : EndIf
    If *d\kind=#VSC_ID_PTR : vscFail(#VSC_ERR_UNSUPPORTED,id,"the shader uses a pointer as a plain value")
    Else : vscFail(#VSC_ERR_MODULE,id,"the module uses a value it did not make") : EndIf
    ProcedureReturn 0
  EndIf
  ProcedureReturn *d\a
EndProcedure
Procedure.i vscConstWord(id.i)
  Protected at.i=vscValues(id),i.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  i=vscP(at)
  If vscIsConst(i)=0 : vscFail(#VSC_ERR_MODULE,id,"the module needs a constant where it has none") : ProcedureReturn 0 : EndIf
  ProcedureReturn vscConstValue(i)
EndProcedure
; The word a specialization gives constant id, else its own.
Procedure.i vscSpecialized(id.i,own.i,boolean.i)
  Protected spec.i=vscDec(id,-1,1,-1),n.i,*m
  If spec<0 : ProcedureReturn own : EndIf
  For n=0 To vscSpecCount-1
    *m=vscSpecMap+n*16                ; constantID, offset, size (a pointer's width)
    If (PeekL(*m)&$FFFFFFFF)=spec
      If PeekQ(*m+8)<>4 Or (PeekL(*m+4)&$FFFFFFFF)+4>vscSpecBytes : vscFail(#VSC_ERR_UNSUPPORTED,id,"a specialization constant is given another size than 4 bytes") : ProcedureReturn own : EndIf
      own=PeekL(vscSpecData+(PeekL(*m+4)&$FFFFFFFF))&$FFFFFFFF
      If boolean : own=Bool(own<>0) : EndIf
      ProcedureReturn own
    EndIf
  Next
  ProcedureReturn own
EndProcedure

; --- types ----------------------------------------------------------------------
Procedure vscReadType(op.i,at.i,words.i)
  Protected id.i=vscW(at+1),*t.VscId=vscId(id),*e.VscId,n.i,k.i,total.i
  If vscErr<>0 : ProcedureReturn : EndIf
  If *t\kind<>0 And op<>39 And *t\b<>39 : vscFail(#VSC_ERR_MODULE,id,"the module defines an id twice") : ProcedureReturn : EndIf
  *t\kind=#VSC_ID_TYPE : *t\b=op : *t\pos=at : *t\h=1
  Select op
    Case 19,33 : *t\a=0                                    ; void, function
    Case 20 : *t\a=1                                       ; bool
    Case 21                                                ; int
      *t\a=1 : *t\e=vscW(at+2)|(vscW(at+3)<<8)
      If vscW(at+2)<>32 : vscFail(#VSC_ERR_UNSUPPORTED,id,"the shader uses integers of another width than 32 bits") : EndIf
    Case 22                                                ; float
      *t\a=1 : *t\e=vscW(at+2)
      If vscW(at+2)<>32 : vscFail(#VSC_ERR_UNSUPPORTED,id,"the shader uses floats of another width than 32 bits") : EndIf
    Case 23,24                                             ; vector, matrix
      *e=vscTypeOf(vscW(at+2)) : *t\c=vscW(at+2) : *t\d=vscW(at+3) : *t\a=*e\a*vscW(at+3)
      If vscW(at+3)<2 Or vscW(at+3)>4 : vscFail(#VSC_ERR_MODULE,id,"a vector or matrix has another size than 2, 3 or 4") : EndIf
      If op=24 : *t\h=vscW(at+3) : EndIf
    Case 25 : *t\a=1 : *t\c=vscW(at+2) : *t\g=at           ; image
    Case 26 : *t\a=1                                       ; sampler
    Case 27 : *t\a=1 : *t\c=vscW(at+2)                     ; sampled image
      *e=vscTypeOf(*t\c) : *t\g=*e\g
    Case 28                                                ; array
      *e=vscTypeOf(vscW(at+2)) : n=vscConstWord(vscW(at+3))
      *t\c=vscW(at+2) : *t\d=n : *t\a=*e\a*n : *t\h=*e\h*n
      If n<1 Or *t\a>65536 : vscFail(#VSC_ERR_LIMIT,id,"an array has no elements, or more than 65536 numbers") : EndIf
    Case 29 : *t\c=vscW(at+2) : *t\d=0 : *t\a=0            ; array without a size
    Case 30                                                ; structure
      *t\h=0 : n=words-2 : *t\d=n : *t\f=vscPoolGet(n*#VSC_MEMBER_WORDS)
      For k=0 To n-1
        If vscErr<>0 : ProcedureReturn : EndIf
        *e=vscTypeOf(vscW(at+2+k))
        vscPSet(*t\f+k*4,vscW(at+2+k)) : vscPSet(*t\f+k*4+1,total)
        vscPSet(*t\f+k*4+2,vscDec(id,k,35,-1))
        vscPSet(*t\f+k*4+3,vscDec(id,k,7,0)|(Bool(vscDec(id,k,4,-1)>=0)<<30))
        total=total+*e\a : *t\h=*t\h+*e\h
      Next
      *t\a=total
    Case 32 : *t\a=1+Bool(vscW(at+2)=#VSC_SPACE_ADDRESS) : *t\c=vscW(at+3) : *t\d=vscW(at+2)   ; pointer
    Case 39 : *t\d=vscW(at+2) : *t\a=1+Bool(vscW(at+2)=#VSC_SPACE_ADDRESS)                     ; forward pointer
    Default : vscFail(#VSC_ERR_UNSUPPORTED,op,"the shader uses a type this compiler does not have")
  EndSelect
EndProcedure

; --- global variables --------------------------------------------------------------
; What stands behind array levels; how many elements in all in vscElements.
Global vscElements.i
Procedure.i vscUnderArrays(typeId.i)
  Protected *t.VscId=vscTypeOf(typeId)
  vscElements=1
  While vscErr=0 And (*t\b=28 Or *t\b=29)
    If *t\b=28 : vscElements=vscElements* *t\d : Else : vscElements=0 : EndIf
    typeId=*t\c : *t=vscTypeOf(typeId)
  Wend
  ProcedureReturn typeId
EndProcedure

Procedure vscReadGlobal(at.i,words.i)
  Protected id.i=vscW(at+2),*v.VscId=vscId(id),*p.VscId=vscTypeOf(vscW(at+1)),*t.VscId,*r.VscRes
  Protected space.i=vscW(at+3),under.i,kind.i
  If vscErr<>0 : ProcedureReturn : EndIf
  *v\kind=#VSC_ID_PTR : *v\pos=at : *v\typ=*p\c : *v\a=space : *v\h=16
  *t=vscTypeOf(*p\c)
  Select space
    Case #VSC_SPACE_INPUT,#VSC_SPACE_OUTPUT,#VSC_SPACE_PRIVATE
      *v\b=vscSlotCount : vscSlotCount=vscSlotCount+*t\a
    Case #VSC_SPACE_SHARED
      *v\b=-1 : *v\c=vscSharedBytes : vscSharedBytes=(vscSharedBytes+*t\a*4+15)&~15
    Case #VSC_SPACE_PUSH : *v\b=-2
    Case #VSC_SPACE_CONST,#VSC_SPACE_UNIFORM,#VSC_SPACE_STORAGE
      under=vscUnderArrays(*p\c) : *t=vscTypeOf(under)
      If space=#VSC_SPACE_UNIFORM
        kind=#VSC_RES_UNIFORM
        If vscDec(under,-1,3,-1)>=0 : kind=#VSC_RES_STORAGE : *v\a=#VSC_SPACE_STORAGE : EndIf
      ElseIf space=#VSC_SPACE_STORAGE : kind=#VSC_RES_STORAGE
      ElseIf *t\b=26 : kind=#VSC_RES_SAMPLER
      ElseIf *t\b=27
        kind=#VSC_RES_COMBINED : If vscW(*t\g+3)=5 : kind=#VSC_RES_UNIFORMTEXEL : EndIf
      ElseIf *t\b=25
        kind=#VSC_RES_IMAGE
        If vscW(*t\g+7)=2 : kind=#VSC_RES_STORAGEIMAGE : EndIf
        If vscW(*t\g+3)=6 : kind=#VSC_RES_INPUTATTACHMENT : EndIf
        If vscW(*t\g+3)=5 : kind=#VSC_RES_UNIFORMTEXEL+Bool(vscW(*t\g+7)=2) : EndIf
      EndIf
      If kind=0 : vscFail(#VSC_ERR_UNSUPPORTED,id,"a shader resource is of a kind this compiler does not have") : ProcedureReturn : EndIf
      If vscResCount>=#VSC_MAX_RESOURCES : vscFail(#VSC_ERR_LIMIT,id,"the module declares more than 256 resources") : ProcedureReturn : EndIf
      *r=vscRes+vscResCount*SizeOf(VscRes)
      *r\id=id : *r\kind=kind : *r\count=vscElements : *r\typ=under
      *r\set=vscDec(id,-1,34,0) : *r\binding=vscDec(id,-1,33,0)
      *v\b=vscResCount : *v\g=-1 : vscResCount=vscResCount+1
    Default : vscFail(#VSC_ERR_UNSUPPORTED,space,"a variable is in a storage class this compiler does not have")
  EndSelect
EndProcedure

; --- the walk ----------------------------------------------------------------------
Procedure.i vscCapability(c.i)
  Select c
    Case 0,1,25,27,28,29,30,31,32,33,34,35,40,45,48,43,44,46,47,49,50,51,52,55,56,57 : ProcedureReturn 1
    Case 5345,5346,5347,4441,4442 : ProcedureReturn 1   ; Vulkan memory model, buffer addresses, variable pointers
    Case 61,4427,4437,4439,5379,6016,6017,6018,6019 : ProcedureReturn 1        ; subgroups, draw parameters, device groups, several views, helpers, dot products
  EndSelect
  ProcedureReturn 0
EndProcedure
; A literal string at word at, compared with *name.
Procedure.i vscSameText(at.i,*name)
  Protected n.i
  While PeekA(vscCode+at*4+n)=PeekA(*name+n)
    If PeekA(*name+n)=0 : ProcedureReturn 1 : EndIf
    n=n+1
  Wend
  ProcedureReturn 0
EndProcedure
Procedure.i vscStartsWith(at.i,*name)
  Protected n.i
  While PeekA(*name+n)<>0
    If PeekA(vscCode+at*4+n)<>PeekA(*name+n) : ProcedureReturn 0 : EndIf
    n=n+1
  Wend
  ProcedureReturn 1
EndProcedure
Procedure.i vscTextWords(at.i)
  Protected n.i
  While at+n<vscWords
    If (vscW(at+n)>>24)=0 : ProcedureReturn n+1 : EndIf
    n=n+1
  Wend
  ProcedureReturn n
EndProcedure

; Everything in front of the functions, and where the functions are.
Procedure.i vscReadModule(*code,bytes.i,stage.i,*entry)
  Protected at.i,op.i,words.i,k.i,n.i,inside.i,*d.VscId,*g.VscDec,id.i
  vscTop=vscArena : vscErr=0 : vscErrText=0 : vscErrId=0 : vscErrOp=0
  If vscArena=0 : vscErr=#VSC_ERR_INTERNAL : vscErrText="the shader compiler has no working memory" : ProcedureReturn 0 : EndIf
  vscCode=*code : vscWords=bytes/4 : vscStage=stage : vscEntryPos=0 : vscEntryId=0
  vscSharedBytes=0 : vscBarriers=0 : vscSubgroups=0 : vscLocal[0]=1 : vscLocal[1]=1 : vscLocal[2]=1 : vscLocalSizeId=0
  vscBySample=0 : vscInputs=0 : vscEarlyTests=0 : vscDepthMode=0 : vscOriginLower=0 : vscPixelInteger=0
  If bytes<20 Or (bytes&3)<>0 Or vscW(0)<>$07230203 : ProcedureReturn vscFail(#VSC_ERR_MODULE,0,"the code is no SPIR-V module of this machine's byte order") : EndIf
  vscVersion=vscW(1) : vscBound=vscW(3)
  If (vscVersion&$FF0000FF)<>0 Or vscVersion<$10000 Or vscVersion>$10600 : ProcedureReturn vscFail(#VSC_ERR_UNSUPPORTED,0,"the module is of a SPIR-V version after 1.6") : EndIf
  If vscBound<1 Or vscBound>4194303 : ProcedureReturn vscFail(#VSC_ERR_MODULE,0,"the module's id bound is out of range") : EndIf
  vscIds=vscAlloc(vscBound*SizeOf(VscId))
  vscDecMax=vscWords/3+16 : vscDecs=vscAlloc(vscDecMax*SizeOf(VscDec)) : vscDecCount=1
  vscRes=vscAlloc(#VSC_MAX_RESOURCES*SizeOf(VscRes)) : vscResCount=0
  If vscErr<>0 Or vscIrBegin()=0 : ProcedureReturn 0 : EndIf
  at=5
  While at<vscWords And vscErr=0
    op=vscW(at)&$FFFF : words=vscW(at)>>16 : vscErrOp=op
    If words=0 Or at+words>vscWords : ProcedureReturn vscFail(#VSC_ERR_MODULE,op,"an instruction of the module reaches past its end") : EndIf
    If inside=0
      Select op
        Case 0,2,3,4,5,6,7,8,10,14,317,330,5632,5633     ; names, sources, lines, extensions, memory model, names of meanings
        Case 11                                          ; extended instructions
          *d=vscId(vscW(at+1)) : *d\kind=#VSC_ID_EXT : *d\pos=at
          If vscSameText(at+2,"GLSL.std.450") : *d\a=1 : EndIf
          If vscStartsWith(at+2,"NonSemantic.") : *d\a=2 : EndIf
        Case 12                                          ; one of them, which only notes for tools may be here
          *d=vscId(vscW(at+3)) : If vscErr<>0 : ProcedureReturn 0 : EndIf
          If *d\kind<>#VSC_ID_EXT Or *d\a<>2 : ProcedureReturn vscFail(#VSC_ERR_MODULE,vscW(at+3),"the module calls a function set outside its functions") : EndIf
        Case 17
          If vscCapability(vscW(at+1))=0 : ProcedureReturn vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+1),"the shader needs a capability this compiler does not have") : EndIf
        Case 15
          If vscW(at+1)=stage And vscSameText(at+3,*entry) : vscEntryPos=at : vscEntryId=vscW(at+2) : EndIf
        Case 16,331                                      ; execution modes
          If vscW(at+1)=vscEntryId
            Select vscW(at+2)
              Case 6 : vscPixelInteger=1
              Case 7                                     ; origin upper left
              Case 8 : vscOriginLower=1
              Case 9 : vscEarlyTests=1
              Case 12,14,15,16 : vscDepthMode=vscW(at+2)
              Case 17 : For k=0 To 2 : vscLocal[k]=vscW(at+3+k) : Next
              Case 38 : vscLocalSizeId=-at               ; ids, constants come later
              Case 4421,4459,4460,4461,4462,4463         ; subgroups that stay together; float controls: what a chip without tiny numbers does anyway
              Default : ProcedureReturn vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+2),"the shader asks for an execution mode this compiler does not have")
            EndSelect
          EndIf
        Case 71,332                                      ; decorate
          k=0 : If words>3 : k=vscW(at+3) : EndIf
          vscDecorate(vscW(at+1),-1,vscW(at+2),k)
          If vscW(at+2)=11 And k=25 : vscLocalSizeId=vscW(at+1) : EndIf
        Case 72
          k=0 : If words>4 : k=vscW(at+4) : EndIf
          vscDecorate(vscW(at+1),vscW(at+2),vscW(at+3),k)
        Case 73                                          ; decoration group: its own decorations are already on it
          *d=vscId(vscW(at+1)) : *d\kind=#VSC_ID_STRING
        Case 74,75                                       ; group decorate
          For n=at+2 To at+words-1 Step 1+Bool(op=75)
            *d=vscId(vscW(at+1)) : k=*d\dec
            id=-1 : If op=75 : id=vscW(n+1) : EndIf
            While k<>0 And vscErr=0
              *g=vscDecs+k*SizeOf(VscDec) : vscDecorate(vscW(n),id,*g\kind,*g\value) : k=*g\nxt
            Wend
          Next
        Case 1,41,42,43,44,45,46,48,49,50,51,52          ; undefined value and constants
          *d=vscId(vscW(at+2)) : *d\kind=#VSC_ID_CONST : *d\pos=at : *d\typ=vscW(at+1) : vscMakeConst(vscW(at+2))
        Case 59 : vscReadGlobal(at,words)
        Case 54 : inside=1
        Case 19 To 39 : vscReadType(op,at,words)
        Default : ProcedureReturn vscFail(#VSC_ERR_UNSUPPORTED,op,"the module has an instruction this compiler does not know in front of its functions")
      EndSelect
    EndIf
    If op=54 : *d=vscId(vscW(at+2)) : *d\kind=#VSC_ID_FUNC : *d\pos=at : *d\typ=vscW(at+1) : EndIf
    at=at+words
  Wend
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If vscEntryPos=0 : ProcedureReturn vscFail(#VSC_ERR_MODULE,0,"the module has no entry point of that name and stage") : EndIf
  If vscLocalSizeId<0
    n=-vscLocalSizeId : vscLocalSizeId=0
    For k=0 To 2 : vscLocal[k]=vscConstWord(vscW(n+3+k)) : Next
  ElseIf vscLocalSizeId>0
    k=vscValues(vscLocalSizeId)
    If vscErr=0 : For n=0 To 2 : vscLocal[n]=vscConstValue(vscP(k+n)) : Next : EndIf
  EndIf
  ProcedureReturn Bool(vscErr=0)
EndProcedure
