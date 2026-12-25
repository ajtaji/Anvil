; SPIR-V functions into scalar instructions.
; SPDX-License-Identifier: MIT
; Calls are placed in line. A variable of a function or module, a phi, a stage
; input or output is a run of slots; vsc_ssa makes values of them. A slot
; reached by a computed index becomes a selection over the places it can be.

#VSC_MAX_FRAMES=64
Structure VscFrame Align #PB_Structure_AlignC
  resume.i : back.i : slots.i : label.i : id.i : typ.i
EndStructure
Global Dim vscFrame.VscFrame[#VSC_MAX_FRAMES]
Global vscDepth.i,vscLabel.i,vscExit.i

; --- layouts -------------------------------------------------------------------
#VSC_LAYOUT_BYTES=0     ; Offset, ArrayStride, MatrixStride as decorated
#VSC_LAYOUT_LOCATIONS=1 ; 16 bytes a location
Global Dim vscLayType.i[64]
Global Dim vscLayAt.i[64]
Global Dim vscLayNext.i[64]
Global Dim vscLayMat.i[64]
; The byte offset of every scalar of a type, as a list in the pool.
Procedure.i vscLayout(typeId.i,mode.i,mat.i)
  Protected *t.VscId=vscTypeOf(typeId),*e.VscId,out.i,n.i,top.i,at.i,k.i,r.i,stride.i,major.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  out=vscPoolGet(*t\a) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vscLayType[0]=typeId : vscLayAt[0]=0 : vscLayNext[0]=0 : vscLayMat[0]=mat
  While top>=0 And vscErr=0
    *t=vscTypeOf(vscLayType[top]) : at=vscLayAt[top] : mat=vscLayMat[top] : k=vscLayNext[top]
    stride=mat&$FFFFFF : major=(mat>>30)&1
    Select *t\b
      Case 28,29,30
        If k>=*t\d : top=top-1 : Continue : EndIf
        vscLayNext[top]=k+1
        If top>=62 : vscFail(#VSC_ERR_LIMIT,typeId,"a type is nested more than 62 deep") : ProcedureReturn 0 : EndIf
        If *t\b=30
          r=vscP(*t\f+k*4)
          If mode=#VSC_LAYOUT_BYTES
            If vscP(*t\f+k*4+2)<0 : vscFail(#VSC_ERR_MODULE,typeId,"a member of a buffer's structure has no Offset") : ProcedureReturn 0 : EndIf
            vscLayAt[top+1]=at+vscP(*t\f+k*4+2) : vscLayMat[top+1]=vscP(*t\f+k*4+3)
          Else
            *e=vscTypeOf(r) : vscLayAt[top+1]=at : vscLayMat[top+1]=0
            vscLayAt[top]=at+*e\h*16                       ; the next member follows
          EndIf
        Else
          r=*t\c : *e=vscTypeOf(r)
          If mode=#VSC_LAYOUT_BYTES : vscLayAt[top+1]=at+k*vscDec(vscLayType[top],-1,6,0) : Else : vscLayAt[top+1]=at+k* *e\h*16 : EndIf
          vscLayMat[top+1]=mat
        EndIf
        top=top+1 : vscLayType[top]=r : vscLayNext[top]=0
      Case 24
        *e=vscTypeOf(*t\c)
        If mode<>#VSC_LAYOUT_BYTES : stride=16 : EndIf
        For k=0 To *t\d-1
          For r=0 To *e\a-1
            If major : vscPSet(out+n,at+r*stride+k*4) : Else : vscPSet(out+n,at+k*stride+r*4) : EndIf
            n=n+1
          Next
        Next
        top=top-1
      Default
        ; A vector taken out of a row-major matrix keeps the matrix's step.
        If major=0 Or *t\b<>23 : stride=4 : EndIf
        For k=0 To *t\a-1 : vscPSet(out+n,at+k*stride) : n=n+1 : Next
        top=top-1
    EndSelect
  Wend
  ProcedureReturn out
EndProcedure

; --- values ------------------------------------------------------------------------
Procedure.i vscSetValue(id.i,typ.i,at.i,count.i)
  Protected *d.VscId=vscId(id),k.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  *d\kind=#VSC_ID_VALUE : *d\typ=typ : *d\a=at : *d\b=count
  For k=0 To count-1
    If vscP(at+k)<1 Or vscP(at+k)>=vscInsCount : vscFail(#VSC_ERR_INTERNAL,id,"a value was translated without all of its numbers") : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn at
EndProcedure
; Scalar k of the value whose id is in word at.
Procedure.i vscV(at.i,k.i)
  Protected p.i=vscValues(vscW(at))
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn vscP(p+k)
EndProcedure
Procedure.i vscCountOf(at.i)
  Protected *d.VscId=vscId(vscW(at))
  If *d\kind=#VSC_ID_PTR : ProcedureReturn 2 : EndIf          ; an address
  ProcedureReturn *d\b
EndProcedure
Procedure.i vscDotAt(a.i,sa.i,b.i,sb.i,n.i)      ; pool places and steps
  Protected k.i,r.i=vscFMul(vscP(a),vscP(b))
  For k=1 To n-1 : r=vscFAdd(r,vscFMul(vscP(a+k*sa),vscP(b+k*sb))) : Next
  ProcedureReturn r
EndProcedure
Procedure.i vscDet2(a.i,b.i,c.i,d.i)             ; a*d-b*c
  ProcedureReturn vscFSub(vscFMul(a,d),vscFMul(b,c))
EndProcedure
; The determinant of matrix m (columns of n) without row r and column c; n is 3 or 4.
Procedure.i vscMinor(m.i,n.i,r.i,c.i)
  Protected Dim v.i[9]
  Protected i.i,j.i,k.i
  For i=0 To n-1
    For j=0 To n-1
      If i<>c And j<>r : v[k]=vscP(m+i*n+j) : k=k+1 : EndIf
    Next
  Next
  If n=3 : ProcedureReturn vscDet2(v[0],v[1],v[2],v[3]) : EndIf
  j=vscFMul(v[0],vscDet2(v[4],v[5],v[7],v[8]))
  j=vscFSub(j,vscFMul(v[3],vscDet2(v[1],v[2],v[7],v[8])))
  ProcedureReturn vscFAdd(j,vscFMul(v[6],vscDet2(v[1],v[2],v[4],v[5])))
EndProcedure
Procedure.i vscDeterminant(m.i,n.i)
  Protected k.i,t.i,r.i
  If n=2 : ProcedureReturn vscDet2(vscP(m),vscP(m+1),vscP(m+2),vscP(m+3)) : EndIf
  For k=0 To n-1
    t=vscFMul(vscP(m+k*n),vscMinor(m,n,0,k))
    If k=0 : r=t : ElseIf k&1 : r=vscFSub(r,t) : Else : r=vscFAdd(r,t) : EndIf
  Next
  ProcedureReturn r
EndProcedure

; What an instruction makes, as a list in the pool; 0 for one that is not plain
; arithmetic. arg is the word of its first operand.
; Component k of an operand of an integer dot product, one of a vector or a byte of
; a word.
Procedure.i vscDotPart(arg.i,k.i,signed.i)
  If vscCountOf(arg)>1 : ProcedureReturn vscV(arg,k) : EndIf
  ProcedureReturn vscBitExtract(vscV(arg,0),vscC(k*8),vscC(8),signed)
EndProcedure
; Integer dot products. The plain ones keep the lower 32 bits. With an accumulator
; the sum is exact, in three words, and then as near as 32 bits come to it.
Procedure.i vscDotWhole(op.i,arg.i,nargs.i)
  Protected kind.i=(op-4450)%3,n.i=vscCountOf(arg),k.i,x.i,y.i,r.i,lo.i,mid.i,hi.i,plo.i,phi.i,top.i,c.i,was.i
  If n<2 : n=4 : EndIf
  If op<4453
    r=vscC(0) : For k=0 To n-1 : r=vsc2(#VSC_IADD,r,vsc2(#VSC_IMUL,vscDotPart(arg,k,Bool(kind<>1)),vscDotPart(arg+1,k,Bool(kind=0)))) : Next
    ProcedureReturn r
  EndIf
  lo=vscV(arg+2,0) : mid=vscC(0) : If kind<>1 : mid=vsc2(#VSC_ASR,lo,vscC(31)) : EndIf : hi=mid
  For k=0 To n-1
    x=vscDotPart(arg,k,Bool(kind<>1)) : y=vscDotPart(arg+1,k,Bool(kind=0)) : plo=vsc2(#VSC_IMUL,x,y)
    If kind=0 : phi=vscSMulHigh(x,y) : Else : phi=vscUMulHigh(x,y) : EndIf
    If kind=2 : phi=vsc2(#VSC_ISUB,phi,vsc2(#VSC_AND,y,vsc2(#VSC_ASR,x,vscC(31)))) : EndIf
    top=vscC(0) : If kind<>1 : top=vsc2(#VSC_ASR,phi,vscC(31)) : EndIf
    lo=vsc2(#VSC_IADD,lo,plo) : c=vsc2(#VSC_AND,vsc2(#VSC_ULT,lo,plo),vscC(1))
    was=mid : mid=vsc2(#VSC_IADD,mid,phi) : r=vsc2(#VSC_AND,vsc2(#VSC_ULT,mid,was),vscC(1))
    mid=vsc2(#VSC_IADD,mid,c) : r=vsc2(#VSC_IADD,r,vsc2(#VSC_AND,vsc2(#VSC_ULT,mid,c),vscC(1)))
    hi=vsc2(#VSC_IADD,vsc2(#VSC_IADD,hi,top),r)
  Next
  If kind=1 : ProcedureReturn vscSel(vsc2(#VSC_IEQ,vsc2(#VSC_OR,mid,hi),vscC(0)),lo,vscC(-1)) : EndIf
  x=vsc2(#VSC_ASR,lo,vscC(31)) : c=vsc2(#VSC_AND,vsc2(#VSC_IEQ,mid,x),vsc2(#VSC_IEQ,hi,x))
  ProcedureReturn vscSel(c,lo,vscSel(vsc2(#VSC_ILT,hi,vscC(0)),vscC($80000000),vscC($7FFFFFFF)))
EndProcedure

Procedure.i vscCompute(op.i,arg.i,nargs.i,typ.i)
  Protected *t.VscId=vscTypeOf(typ),*u.VscId,n.i=*t\a,out.i,k.i,j.i,i.i,x.i,y.i,z.i,a.i,b.i,m.i,r.i,s.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  out=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  Select op
    Case 77                                                  ; vector extract by index
      a=vscValues(vscW(arg)) : y=vscV(arg+1,0) : r=vscP(a)
      For k=1 To vscCountOf(arg)-1 : r=vscSel(vsc2(#VSC_IEQ,y,vscC(k)),vscP(a+k),r) : Next
      vscPSet(out,r)
    Case 78
      a=vscValues(vscW(arg)) : x=vscV(arg+1,0) : y=vscV(arg+2,0)
      For k=0 To n-1 : vscPSet(out+k,vscSel(vsc2(#VSC_IEQ,y,vscC(k)),x,vscP(a+k))) : Next
    Case 79
      a=vscValues(vscW(arg)) : b=vscValues(vscW(arg+1)) : m=vscCountOf(arg)
      For k=0 To n-1
        j=vscW(arg+2+k)
        If j=$FFFFFFFF : x=vscC(0) : ElseIf j<m : x=vscP(a+j) : Else : x=vscP(b+j-m) : EndIf
        vscPSet(out+k,x)
      Next
    Case 80,44,51                                            ; composite
      For k=0 To nargs-1
        a=vscValues(vscW(arg+k)) : If vscErr<>0 : ProcedureReturn 0 : EndIf
        For j=0 To vscCountOf(arg+k)-1
          If i<n : vscPSet(out+i,vscP(a+j)) : EndIf
          i=i+1
        Next
      Next
      If i<>n : vscFail(#VSC_ERR_MODULE,op,"a composite is built from the wrong number of parts") : EndIf
    Case 81,82                                               ; extract, insert by literal indices
      i=Bool(op=82) : a=vscValues(vscW(arg+i)) : If vscErr<>0 : ProcedureReturn 0 : EndIf
      *u=vscId(vscW(arg+i)) : *u=vscTypeOf(*u\typ) : j=0
      For k=arg+i+1 To arg+nargs-1
        x=vscW(k)
        If *u\b=30
          If x>=*u\d : vscFail(#VSC_ERR_MODULE,op,"an index is outside its structure") : ProcedureReturn 0 : EndIf
          j=j+vscP(*u\f+x*4+1) : *u=vscTypeOf(vscP(*u\f+x*4))
        Else
          If *u\b<23 Or x>=*u\d : vscFail(#VSC_ERR_MODULE,op,"an index is outside its composite") : ProcedureReturn 0 : EndIf
          *u=vscTypeOf(*u\c) : j=j+x* *u\a
        EndIf
        If vscErr<>0 : ProcedureReturn 0 : EndIf
      Next
      If op=81
        For k=0 To n-1 : vscPSet(out+k,vscP(a+j+k)) : Next
      Else
        For k=0 To n-1 : vscPSet(out+k,vscP(a+k)) : Next
        b=vscValues(vscW(arg))
        For k=0 To vscCountOf(arg)-1 : vscPSet(out+j+k,vscP(b+k)) : Next
      EndIf
    Case 84                                                  ; transpose: result has d columns of e
      a=vscValues(vscW(arg)) : *u=vscTypeOf(*t\c)
      For k=0 To *t\d-1 : For j=0 To *u\a-1 : vscPSet(out+k* *u\a+j,vscP(a+j* *t\d+k)) : Next : Next
    Case 142,143
      y=vscV(arg+1,0) : a=vscValues(vscW(arg))
      For k=0 To n-1 : vscPSet(out+k,vscFMul(vscP(a+k),y)) : Next
    Case 144                                                 ; vector * matrix
      a=vscValues(vscW(arg)) : b=vscValues(vscW(arg+1)) : m=vscCountOf(arg)
      For k=0 To n-1 : vscPSet(out+k,vscDotAt(a,1,b+k*m,1,m)) : Next
    Case 145                                                 ; matrix * vector
      a=vscValues(vscW(arg)) : b=vscValues(vscW(arg+1)) : m=vscCountOf(arg+1)
      For k=0 To n-1 : vscPSet(out+k,vscDotAt(a+k,n,b,1,m)) : Next
    Case 146                                                 ; matrix * matrix
      a=vscValues(vscW(arg)) : b=vscValues(vscW(arg+1)) : *u=vscTypeOf(*t\c)
      r=*u\a : m=vscCountOf(arg)/r
      For k=0 To *t\d-1 : For j=0 To r-1 : vscPSet(out+k*r+j,vscDotAt(a+j,r,b+k*m,1,m)) : Next : Next
    Case 147                                                 ; outer product
      a=vscValues(vscW(arg)) : b=vscValues(vscW(arg+1)) : m=vscCountOf(arg)
      For k=0 To *t\d-1 : For j=0 To m-1 : vscPSet(out+k*m+j,vscFMul(vscP(a+j),vscP(b+k))) : Next : Next
    Case 148
      vscPSet(out,vscDotAt(vscValues(vscW(arg)),1,vscValues(vscW(arg+1)),1,vscCountOf(arg)))
    Case 149,150,151,152                                     ; two results: low and carry, borrow or high
      m=n/2
      For k=0 To m-1
        x=vscV(arg,k) : y=vscV(arg+1,k)
        Select op
          Case 149 : a=vsc2(#VSC_IADD,x,y) : b=vsc2(#VSC_AND,vsc2(#VSC_ULT,a,x),vscC(1))
          Case 150 : a=vsc2(#VSC_ISUB,x,y) : b=vsc2(#VSC_AND,vsc2(#VSC_ULT,x,y),vscC(1))
          Case 151 : a=vsc2(#VSC_IMUL,x,y) : b=vscUMulHigh(x,y)
          Default : a=vsc2(#VSC_IMUL,x,y) : b=vscSMulHigh(x,y)
        EndSelect
        vscPSet(out+k,a) : vscPSet(out+m+k,b)
      Next
    Case 154,155
      r=vscV(arg,0)
      For k=1 To vscCountOf(arg)-1
        If op=154 : r=vsc2(#VSC_OR,r,vscV(arg,k)) : Else : r=vsc2(#VSC_AND,r,vscV(arg,k)) : EndIf
      Next
      vscPSet(out,r)
    Case 169
      m=vscCountOf(arg)
      For k=0 To n-1
        x=vscV(arg,k*Bool(m>1)) : vscPSet(out+k,vscSel(x,vscV(arg+1,k),vscV(arg+2,k)))
      Next
    Case 400                                                 ; the same numbers in a type laid out another way
      a=vscValues(vscW(arg)) : For k=0 To n-1 : vscPSet(out+k,vscP(a+k)) : Next
    Case 401,402                                             ; are two addresses the same?
      x=vsc2(#VSC_AND,vsc2(#VSC_IEQ,vscV(arg,0),vscV(arg+1,0)),vsc2(#VSC_IEQ,vscV(arg,1),vscV(arg+1,1))) : If op=402 : x=vsc1(#VSC_NOT,x) : EndIf
      vscPSet(out,x)
    Case 4450,4451,4452,4453,4454,4455 : vscPSet(out,vscDotWhole(op,arg,nargs))
    Case 201
      For k=0 To n-1 : vscPSet(out+k,vscBitInsert(vscV(arg,k),vscV(arg+1,k),vscV(arg+2,0),vscV(arg+3,0))) : Next
    Case 202,203
      For k=0 To n-1 : vscPSet(out+k,vscBitExtract(vscV(arg,k),vscV(arg+1,0),vscV(arg+2,0),Bool(op=202))) : Next
    Default
      For k=0 To n-1
        x=vscV(arg,k) : y=0
        If nargs>1 And op<>124 : y=vscV(arg+1,k) : EndIf
        r=vscCoreScalar(op,x,y,0)
        If r=0 : If vscErr=0 : vscPoolTop=out : EndIf : ProcedureReturn 0 : EndIf
        vscPSet(out+k,r)
      Next
  EndSelect
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn out
EndProcedure

Procedure.i vscMakeConst(id.i)
  Protected *d.VscId=vscId(id),*t.VscId=vscTypeOf(*d\typ),at.i=*d\pos,op.i=vscW(at)&$FFFF,words.i=vscW(at)>>16
  Protected out.i,k.i,n.i=*t\a,r.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  Select op
    Case 1,46
      out=vscPoolGet(n) : r=vscC(0) : If vscErr<>0 : ProcedureReturn 0 : EndIf
      For k=0 To n-1 : vscPSet(out+k,r) : Next
    Case 41,42,48,49
      r=Bool(op=41 Or op=48) : If op>=48 : r=vscSpecialized(id,r,1) : EndIf
      out=vscPoolGet(1) : vscPSet(out,vscC(-r))
    Case 43,50
      r=vscW(at+3) : If op=50 : r=vscSpecialized(id,r,0) : EndIf
      out=vscPoolGet(1) : vscPSet(out,vscC(r))
    Case 44,51 : out=vscCompute(44,at+3,words-3,*d\typ)
    Case 52
      out=vscCompute(vscW(at+3),at+4,words-4,*d\typ)
      If out=0 And vscErr=0 : vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+3),"a specialization constant is computed by an operation this compiler does not have") : EndIf
      If vscErr=0
        For k=0 To n-1
          If vscIsConst(vscP(out+k))=0 : vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+3),"a specialization constant could not be computed in advance") : ProcedureReturn 0 : EndIf
        Next
      EndIf
    Default : vscFail(#VSC_ERR_UNSUPPORTED,op,"the shader uses a constant of a kind this compiler does not have")
  EndSelect
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn vscSetValue(id,*d\typ,out,n)
EndProcedure

; --- pointers ----------------------------------------------------------------------
Procedure.i vscGcd(a.i,b.i)
  Protected t.i
  While b<>0 : t=a%b : a=b : b=t : Wend
  ProcedureReturn a
EndProcedure
Procedure.i vscLowBit(a.i)
  a=a&-a : If a=0 Or a>16 : a=16 : EndIf
  ProcedureReturn a
EndProcedure
; Move pointer *p by index value idx in steps of stride; count is how many there are.
Procedure vscStep(*p.VscId,idx.i,stride.i,count.i,memory.i)
  Protected t.i,low.i
  If vscIsConst(idx) : *p\c=*p\c+vscSigned(vscConstValue(idx))*stride : ProcedureReturn : EndIf
  t=vsc2(#VSC_IMUL,idx,vscC(stride))
  If memory
    low=vscLowBit(stride) : If low<*p\h : *p\h=low : EndIf
  Else
    *p\e=vscGcd(*p\e,stride) : *p\f=*p\f+(count-1)*stride
  EndIf
  If *p\d<>0 : t=vsc2(#VSC_IADD,*p\d,t) : EndIf
  *p\d=t
EndProcedure

; A value that is a buffer's address, as a pointer; anything else stays what it is.
Global Dim vscAddresses.VscId[8]
Global vscAddressNext.i
Procedure.i vscAsPointer(id.i)
  Protected *d.VscId=vscId(id),*t.VscId,*p.VscId
  If vscErr<>0 Or *d\kind<>#VSC_ID_VALUE : ProcedureReturn *d : EndIf
  *t=vscTypeOf(*d\typ) : If *t\b<>32 : ProcedureReturn *d : EndIf
  vscAddressNext=(vscAddressNext+1)&7 : *p=@vscAddresses[vscAddressNext]
  *p\kind=#VSC_ID_PTR : *p\typ=*t\c : *p\a=#VSC_SPACE_ADDRESS : *p\b=vscP(*d\a) : *p\c=0 : *p\d=0 : *p\e=0 : *p\f=0 : *p\g=0 : *p\h=16 : *p\dec=0
  ProcedureReturn *p
EndProcedure
; The type an address has, wherever it comes from.
Procedure.i vscPointerType(id.i)
  Protected *d.VscId=vscId(id)
  If *d\kind=#VSC_ID_VALUE : ProcedureReturn *d\typ : EndIf
  ProcedureReturn *d\pos                       ; vscChain keeps its result's type there
EndProcedure
; element: the word with an index in front of the others, in steps of the pointer's
; own type, or 0.
Procedure vscChain(id.i,element.i,base.i,first.i,last.i)
  Protected *b.VscId=vscAsPointer(base),*p.VscId=vscId(id),*t.VscId,*e.VscId,at.i,idx.i,k.i,memory.i,scale.i,mat.i
  If vscErr<>0 : ProcedureReturn : EndIf
  If *b\kind<>#VSC_ID_PTR : vscFail(#VSC_ERR_UNSUPPORTED,base,"the shader indexes something that is no variable") : ProcedureReturn : EndIf
  *p\kind=#VSC_ID_PTR : *p\typ=*b\typ : *p\a=*b\a : *p\b=*b\b : *p\c=*b\c : *p\d=*b\d
  *p\e=*b\e : *p\f=*b\f : *p\g=*b\g : *p\h=*b\h
  memory=Bool(*p\a=#VSC_SPACE_UNIFORM Or *p\a=#VSC_SPACE_STORAGE Or *p\a=#VSC_SPACE_PUSH Or *p\a=#VSC_SPACE_ADDRESS)
  If element
    If memory=0 : vscFail(#VSC_ERR_UNSUPPORTED,id,"the shader steps from one variable to the next") : ProcedureReturn : EndIf
    vscStep(*p,vscV(element,0),vscDec(vscPointerType(base),-1,6,4),1,1)
  EndIf
  scale=1 : If *p\a=#VSC_SPACE_SHARED : scale=4 : EndIf
  at=first
  While at<=last And vscErr=0
    *t=vscTypeOf(*p\typ) : idx=vscV(at,0) : If vscErr<>0 : ProcedureReturn : EndIf
    If *p\g=-1 And *t\b<>28 And *t\b<>29 : *p\g=0 : EndIf
    k=vscIsConst(idx)
    If *t\b=30
      If k=0 : vscFail(#VSC_ERR_MODULE,id,"a structure is indexed by a computed value") : ProcedureReturn : EndIf
      k=vscConstValue(idx) : If k>=*t\d : vscFail(#VSC_ERR_MODULE,id,"an index is outside its structure") : ProcedureReturn : EndIf
      If memory : *p\c=*p\c+vscP(*t\f+k*4+2) : *p\g=vscP(*t\f+k*4+3) : Else : *p\c=*p\c+vscP(*t\f+k*4+1)*scale : EndIf
      *p\typ=vscP(*t\f+k*4)
    ElseIf *p\g=-1                                           ; an array of resources
      *e=vscTypeOf(*t\c) : vscUnderArrays(*t\c)
      If k : *p\e=*p\e+vscConstValue(idx)*vscElements
      Else
        idx=vsc2(#VSC_IMUL,idx,vscC(vscElements)) : If *p\f<>0 : idx=vsc2(#VSC_IADD,idx,*p\f) : EndIf
        *p\f=idx
      EndIf
      *p\typ=*t\c
    ElseIf *t\b=23 Or *t\b=24 Or *t\b=28 Or *t\b=29
      *e=vscTypeOf(*t\c) : mat=*p\g
      If memory=0 : vscStep(*p,idx,*e\a*scale,*t\d,Bool(scale=4))
      ElseIf *t\b=28 Or *t\b=29 : vscStep(*p,idx,vscDec(*p\typ,-1,6,0),*t\d,1)
      ElseIf *t\b=24
        If (mat>>30)&1 : vscStep(*p,idx,4,*t\d,1) : Else : vscStep(*p,idx,mat&$FFFFFF,*t\d,1) : *p\g=0 : EndIf
      ElseIf (mat>>30)&1 : vscStep(*p,idx,mat&$FFFFFF,*t\d,1) : *p\g=0
      Else : vscStep(*p,idx,4,*t\d,1) : EndIf
      *p\typ=*t\c
    Else
      vscFail(#VSC_ERR_MODULE,id,"a single number is indexed") : ProcedureReturn
    EndIf
    at=at+1
  Wend
EndProcedure

; --- slots --------------------------------------------------------------------------
Procedure.i vscSlotGet(slot.i)
  ProcedureReturn vscEmit(#VSC_LDS,0,0,0,0,slot,0,0)
EndProcedure
Procedure vscSlotPut(slot.i,value.i)
  vscEmit(#VSC_STS,1,value,0,0,slot,0,0)
EndProcedure
Procedure.i vscSlotLoad(*p.VscId,k.i)
  Protected at.i=*p\b+*p\c+k,r.i=vscSlotGet(at),s.i
  If *p\d<>0
    For s=*p\e To *p\f Step *p\e : r=vscSel(vsc2(#VSC_IEQ,*p\d,vscC(s)),vscSlotGet(at+s),r) : Next
  EndIf
  ProcedureReturn r
EndProcedure
Procedure vscSlotStore(*p.VscId,k.i,value.i)
  Protected at.i=*p\b+*p\c+k,s.i
  If *p\d=0 : vscSlotPut(at,value) : ProcedureReturn : EndIf
  For s=0 To *p\f Step *p\e : vscSlotPut(at+s,vscSel(vsc2(#VSC_IEQ,*p\d,vscC(s)),value,vscSlotGet(at+s))) : Next
EndProcedure

; --- memory --------------------------------------------------------------------------
Global vscBase.i,vscOffset.i      ; what vscAddress found
; The image in hand: its pointer and its sampler's, and what its type says.
Global vscImg.i,vscSmp.i,vscImgDim.i,vscImgLayered.i,vscImgSamples.i,vscImgFormat.i,vscImgAxes.i
Global vscRawWords.i                             ; not 0: a store without a format writes this many words as they are
Declare vscImageType(at.i)
Declare.i vscImageRead(c.i,sample.i,out.i,n.i)
Declare vscImageWrite(c.i,sample.i,v.i)
Declare.i vscImageAtomic(*p.VscId,kind.i,data.i,other.i)
; A recipe word about the buffer behind *p, chosen among the elements of its array.
Procedure.i vscBufWord(*p.VscId,kind.i,q.i)
  Protected *r.VscRes=vscRes+*p\b*SizeOf(VscRes),v.i,k.i
  If *p\f=0 : ProcedureReturn vscUnif(kind,*p\b|(*p\e<<16),q) : EndIf
  v=vscUnif(kind,*p\b|(*p\e<<16),q)
  For k=1 To *r\count-*p\e-1 : v=vscSel(vsc2(#VSC_IEQ,*p\f,vscC(k)),vscUnif(kind,*p\b|((*p\e+k)<<16),q),v) : Next
  ProcedureReturn v
EndProcedure
; Base and offset of words words at byte at behind *p, inside the buffer.
Procedure vscAddress(*p.VscId,at.i,words.i,store.i)
  Protected off.i=*p\c+at,bytes.i=words*4,limit.i
  Select *p\a
    Case #VSC_SPACE_SHARED                                   ; one copy a running workgroup
      vscBase=vsc2(#VSC_IADD,vscUnif(#VSC_U_SHARED,0,0),vsc2(#VSC_IMUL,vscBuiltin(#VSC_BUILTIN_GROUPSLOT,0),vscC(vscSharedBytes)))
      vscOffset=vscC(off) : limit=vscSharedBytes
    Case #VSC_SPACE_PUSH : vscBase=vscUnif(#VSC_U_PUSHADDR,0,0) : vscOffset=vscC(off) : limit=256
    Case #VSC_SPACE_ADDRESS                                  ; nobody knows where it ends
      vscBase=*p\b : vscOffset=vscC(off) : If *p\d<>0 : vscOffset=vsc2(#VSC_IADD,*p\d,vscOffset) : EndIf
      ProcedureReturn
    Default
      If *p\d=0 : vscBase=vscBufWord(*p,#VSC_U_BUFAT,(off&$FFFFFF)|(bytes<<24)|(-store<<31)) : vscOffset=vscC(0) : ProcedureReturn : EndIf
      vscBase=vscBufWord(*p,#VSC_U_BUFADDR,0) : vscOffset=vsc2(#VSC_IADD,*p\d,vscC(off))
      ; An access stays in one 16-byte piece, so with its first word inside the
      ; buffer all of it is inside the buffer's memory. Else it reads zeros, or is lost.
      vscOffset=vscSel(vsc2(#VSC_ULT,vscOffset,vscBufWord(*p,#VSC_U_BUFEND,0)),vscOffset,vscBufWord(*p,#VSC_U_BUFOUT,store))
      ProcedureReturn
  EndSelect
  If *p\d=0 : ProcedureReturn : EndIf
  ; Memory of the program's own: a computed offset stays inside.
  vscOffset=vsc2(#VSC_UMIN,vsc2(#VSC_IADD,*p\d,vscOffset),vscC(((limit-bytes)&~(*p\h-1))|(off&(*p\h-1))))
EndProcedure
Global vscAligned.i=16                           ; what a load or store through an address says it is a multiple of
; How many of the n scalars at list go in one access that stays in 16 bytes.
Procedure.i vscRun(*p.VscId,list.i,n.i)
  Protected a.i=16,k.i=1,at.i=vscP(list)
  If *p\d<>0 : a=*p\h : EndIf
  If *p\a=#VSC_SPACE_ADDRESS                    ; the promise is about the address as a whole
    a=vscAligned : While k<n And k<4 And vscP(list+k)=at+k*4 And (at&(a-1))+(k+1)*4<=a : k=k+1 : Wend
    ProcedureReturn k
  EndIf
  While k<n And k<4 And vscP(list+k)=at+k*4 And ((*p\c+at)&(a-1))+(k+1)*4<=a : k=k+1 : Wend
  ProcedureReturn k
EndProcedure

#VSC_MEM_READONLY=1 : #VSC_MEM_VOLATILE=2
Procedure.i vscLoad(*p.VscId,typ.i)
  Protected *t.VscId=vscTypeOf(typ),n.i=*t\a,out.i,list.i,k.i,j.i,w.i,i.i,flags.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If n<1 Or *t\b=25 Or *t\b=26 Or *t\b=27 : vscFail(#VSC_ERR_UNSUPPORTED,typ,"the shader loads something that has no fixed size") : ProcedureReturn 0 : EndIf
  out=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  Select *p\a
    Case #VSC_SPACE_INPUT,#VSC_SPACE_OUTPUT,#VSC_SPACE_PRIVATE,#VSC_SPACE_FUNCTION
      For k=0 To n-1 : vscPSet(out+k,vscSlotLoad(*p,k)) : Next
    Case #VSC_SPACE_IMAGE                                    ; an atomic load
      vscImg=vscId(*p\b) : vscSmp=vscImg : vscImageType(*p\d) : vscImageRead(*p\c,vscP(*p\e),out,n)
    Case #VSC_SPACE_SHARED,#VSC_SPACE_PUSH,#VSC_SPACE_UNIFORM,#VSC_SPACE_STORAGE,#VSC_SPACE_ADDRESS
      If *p\a=#VSC_SPACE_SHARED
        list=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn 0 : EndIf
        For j=0 To n-1 : vscPSet(list+j,j*4) : Next
      Else
        list=vscLayout(typ,#VSC_LAYOUT_BYTES,*p\g) : If vscErr<>0 : ProcedureReturn 0 : EndIf
      EndIf
      If *p\a=#VSC_SPACE_PUSH And *p\d=0
        For k=0 To n-1 : vscPSet(out+k,vscUnif(#VSC_U_PUSH,*p\c+vscP(list+k),0)) : Next
        ProcedureReturn out
      EndIf
      If *p\a=#VSC_SPACE_PUSH Or *p\a=#VSC_SPACE_UNIFORM : flags=#VSC_MEM_READONLY : EndIf
      While k<n And vscErr=0
        w=vscRun(*p,list+k,n-k)
        vscAddress(*p,vscP(list+k),w,0)
        i=vscEmit(#VSC_LOAD,2,vscOffset,vscBase,0,flags,w,0)
        For j=0 To w-1 : vscPSet(out+k+j,vscEmit(#VSC_RES,1,i,0,0,j,0,0)) : Next
        k=k+w
      Wend
    Default : vscFail(#VSC_ERR_UNSUPPORTED,*p\a,"the shader loads from a storage class this compiler does not have")
  EndSelect
  ProcedureReturn out
EndProcedure

Procedure vscStore(*p.VscId,typ.i,at.i)
  Protected *t.VscId=vscTypeOf(typ),n.i=*t\a,list.i,k.i,j.i,w.i,i.i,*d.VscIns
  If vscErr<>0 : ProcedureReturn : EndIf
  Select *p\a
    Case #VSC_SPACE_OUTPUT,#VSC_SPACE_PRIVATE,#VSC_SPACE_FUNCTION
      For k=0 To n-1 : vscSlotStore(*p,k,vscP(at+k)) : Next
    Case #VSC_SPACE_IMAGE
      vscImg=vscId(*p\b) : vscSmp=vscImg : vscImageType(*p\d) : vscImageWrite(*p\c,vscP(*p\e),at)
    Case #VSC_SPACE_SHARED,#VSC_SPACE_STORAGE,#VSC_SPACE_ADDRESS
      If *p\a=#VSC_SPACE_SHARED
        list=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn : EndIf
        For j=0 To n-1 : vscPSet(list+j,j*4) : Next
      Else
        list=vscLayout(typ,#VSC_LAYOUT_BYTES,*p\g) : If vscErr<>0 : ProcedureReturn : EndIf
      EndIf
      While k<n And vscErr=0
        w=vscRun(*p,list+k,n-k)
        vscAddress(*p,vscP(list+k),w,1)
        i=vscRaw(#VSC_STORE,2+w,0,w,0) : If i=0 : ProcedureReturn : EndIf
        *d=vscInsAt(i) : vscPSet(*d\o,vscOffset) : vscPSet(*d\o+1,vscBase)
        For j=0 To w-1 : vscPSet(*d\o+2+j,vscP(at+k+j)) : Next
        vscAppend(i,vscCur)
        k=k+w
      Wend
    Default : vscFail(#VSC_ERR_UNSUPPORTED,*p\a,"the shader stores to a storage class this compiler does not have")
  EndSelect
EndProcedure

Procedure.i vscPointer(at.i)                    ; the pointer whose id is in word at
  Protected *p.VscId=vscAsPointer(vscW(at))
  If *p\kind<>#VSC_ID_PTR : vscFail(#VSC_ERR_UNSUPPORTED,vscW(at),"the shader uses a pointer that names no variable") : EndIf
  ProcedureReturn *p
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_image.pbi"

#VSC_AT_ADD=1 : #VSC_AT_SUB=2 : #VSC_AT_SWAP=3 : #VSC_AT_CMPSWAP=4 : #VSC_AT_UMIN=5 : #VSC_AT_UMAX=6
#VSC_AT_IMIN=7 : #VSC_AT_IMAX=8 : #VSC_AT_AND=9 : #VSC_AT_OR=10 : #VSC_AT_XOR=11
Procedure.i vscAtomic(op.i,at.i)                ; at: the word of the instruction
  Protected *p.VscId=vscPointer(at+3),kind.i,data.i,other.i,i.i,*d.VscIns
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  Select op
    Case 229 : kind=#VSC_AT_SWAP
    Case 230 : kind=#VSC_AT_CMPSWAP : data=vscV(at+7,0) : other=vscV(at+8,0)
    Case 232 : kind=#VSC_AT_ADD : data=vscC(1)
    Case 233 : kind=#VSC_AT_ADD : data=vscC(-1)
    Case 234 : kind=#VSC_AT_ADD
    Case 235 : kind=#VSC_AT_ADD : data=vsc1(#VSC_INEG,vscV(at+6,0))
    Case 236 : kind=#VSC_AT_IMIN
    Case 237 : kind=#VSC_AT_UMIN
    Case 238 : kind=#VSC_AT_IMAX
    Case 239 : kind=#VSC_AT_UMAX
    Case 240 : kind=#VSC_AT_AND
    Case 241 : kind=#VSC_AT_OR
    Case 242 : kind=#VSC_AT_XOR
  EndSelect
  If data=0 : data=vscV(at+6,0) : EndIf
  If *p\a=#VSC_SPACE_IMAGE : ProcedureReturn vscImageAtomic(*p,kind,data,other) : EndIf
  If *p\a<>#VSC_SPACE_STORAGE And *p\a<>#VSC_SPACE_SHARED And *p\a<>#VSC_SPACE_ADDRESS : vscFail(#VSC_ERR_UNSUPPORTED,op,"the shader has an atomic operation outside buffers and shared memory") : ProcedureReturn 0 : EndIf
  vscAddress(*p,0,1,1)
  i=vscRaw(#VSC_ATOM,3+Bool(other<>0),kind,0,0) : If i=0 : ProcedureReturn 0 : EndIf
  *d=vscInsAt(i) : vscPSet(*d\o,vscOffset) : vscPSet(*d\o+1,vscBase) : vscPSet(*d\o+2,data)
  If other<>0 : vscPSet(*d\o+3,other) : EndIf       ; the value to compare with
  vscAppend(i,vscCur)
  ProcedureReturn i
EndProcedure

; --- GLSL.std.450 ---------------------------------------------------------------------
Declare vscInterpolate(f.i,arg.i,out.i,n.i)
Procedure.i vscGlslCall(f.i,arg.i,nargs.i,typ.i)
  Protected *t.VscId=vscTypeOf(typ),*u.VscId,n.i=*t\a,out.i,k.i,j.i,m.i,a.i,b.i,x.i,y.i,z.i,r.i,s.i
  Protected Dim v.i[4]
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  out=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  If f>=76 And f<=78 : vscInterpolate(f,arg,out,n) : ProcedureReturn out : EndIf
  a=vscValues(vscW(arg)) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  m=vscCountOf(arg) : If nargs>1 And f<>35 And f<>51 : b=vscValues(vscW(arg+1)) : EndIf
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  Select f
    Case 33 : *u=vscId(vscW(arg)) : *u=vscTypeOf(*u\typ) : vscPSet(out,vscDeterminant(a,*u\d))
    Case 34                                                 ; inverse: cofactors by the determinant
      m=*t\d : r=vsc1(#VSC_FRCP,vscDeterminant(a,m))
      If m=2
        vscPSet(out,vscFMul(vscP(a+3),r)) : vscPSet(out+3,vscFMul(vscP(a),r)) : r=vsc1(#VSC_FNEG,r)
        vscPSet(out+1,vscFMul(vscP(a+1),r)) : vscPSet(out+2,vscFMul(vscP(a+2),r))
      Else
        s=vsc1(#VSC_FNEG,r)
        For k=0 To m-1 : For j=0 To m-1
          x=r : If (k+j)&1 : x=s : EndIf
          vscPSet(out+k*m+j,vscFMul(vscMinor(a,m,k,j),x))
        Next : Next
      EndIf
    Case 35,36,51,52                                         ; modf and frexp, two results
      m=n : If f=36 Or f=52 : m=n/2 : Else : s=vscPoolGet(n) : If vscErr<>0 : ProcedureReturn 0 : EndIf : EndIf
      For k=0 To m-1
        x=vscP(a+k)
        If f<50
          y=vsc1(#VSC_FTRUNC,x) : r=vscFSub(x,y)
        Else
          z=vsc2(#VSC_FEQ,x,vscC(0))
          y=vscSel(z,vscC(0),vsc2(#VSC_ISUB,vsc2(#VSC_AND,vsc2(#VSC_SHR,x,vscC(23)),vscC(255)),vscC(126)))
          r=vscSel(z,x,vsc2(#VSC_OR,vsc2(#VSC_AND,x,vscC($807FFFFF)),vscC(#VSC_HALF)))
        EndIf
        vscPSet(out+k,r)
        If m<>n : vscPSet(out+m+k,y) : Else : vscPSet(s+k,y) : EndIf
      Next
      If m=n : *u=vscPointer(arg+1) : If vscErr=0 : vscStore(*u,*u\typ,s) : EndIf : EndIf
    Case 54 : vscPSet(out,vscPackNorm(a,4,1))
    Case 55 : vscPSet(out,vscPackNorm(a,4,0))
    Case 56 : vscPSet(out,vscPackNorm(a,2,1))
    Case 57 : vscPSet(out,vscPackNorm(a,2,0))
    Case 58 : vscPSet(out,vsc2(#VSC_PACKH,vscP(a),vscP(a+1)))
    Case 60,61 : For k=0 To 1 : vscPSet(out+k,vscUnpackNorm(vscP(a),k,2,Bool(f=60))) : Next
    Case 62 : vscPSet(out,vsc1(#VSC_UNPKL,vscP(a))) : vscPSet(out+1,vsc1(#VSC_UNPKH,vscP(a)))
    Case 63,64 : For k=0 To 3 : vscPSet(out+k,vscUnpackNorm(vscP(a),k,4,Bool(f=63))) : Next
    Case 66,67                                                ; length, distance
      s=vscPoolGet(m) : If vscErr<>0 : ProcedureReturn 0 : EndIf
      For k=0 To m-1 : x=vscP(a+k) : If f=67 : x=vscFSub(x,vscP(b+k)) : EndIf : vscPSet(s+k,x) : Next
      If m=1 : r=vsc1(#VSC_FABS,vscP(s)) : Else : r=vscSqrt(vscDotAt(s,1,s,1,m)) : EndIf
      vscPSet(out,r)
    Case 68
      For k=0 To 2
        j=(k+1)%3 : m=(k+2)%3
        vscPSet(out+k,vscFSub(vscFMul(vscP(a+j),vscP(b+m)),vscFMul(vscP(b+j),vscP(a+m))))
      Next
    Case 69
      If n=1 : vscPSet(out,vscFSign(vscP(a)))
      Else
        r=vsc1(#VSC_FRSQ,vscDotAt(a,1,a,1,n))
        For k=0 To n-1 : vscPSet(out+k,vscFMul(vscP(a+k),r)) : Next
      EndIf
    Case 70                                                    ; faceforward N, I, Nref
      r=vsc2(#VSC_FLT,vscDotAt(vscValues(vscW(arg+2)),1,b,1,n),vscC(0))
      For k=0 To n-1 : vscPSet(out+k,vscSel(r,vscP(a+k),vsc1(#VSC_FNEG,vscP(a+k)))) : Next
    Case 71                                                    ; reflect I, N
      r=vscFMul(vscC(#VSC_TWO),vscDotAt(b,1,a,1,n))
      For k=0 To n-1 : vscPSet(out+k,vscFSub(vscP(a+k),vscFMul(r,vscP(b+k)))) : Next
    Case 72                                                    ; refract I, N, eta
      z=vscV(arg+2,0) : x=vscDotAt(b,1,a,1,n)
      y=vscFSub(vscC(#VSC_ONE),vscFMul(vscFMul(z,z),vscFSub(vscC(#VSC_ONE),vscFMul(x,x))))
      s=vsc2(#VSC_FLT,y,vscC(0)) : r=vscFAdd(vscFMul(z,x),vscSqrt(y))
      For k=0 To n-1 : vscPSet(out+k,vscSel(s,vscC(0),vscFSub(vscFMul(z,vscP(a+k)),vscFMul(r,vscP(b+k))))) : Next
    Default
      For k=0 To n-1
        x=vscP(a+k) : y=0 : z=0 : If nargs>1 : y=vscP(b+k) : EndIf : If nargs>2 : z=vscV(arg+2,k) : EndIf
        r=vscGlslScalar(f,x,y,z)
        If r=0 : vscFail(#VSC_ERR_UNSUPPORTED,f,"the shader calls a GLSL.std.450 function this compiler does not have") : ProcedureReturn 0 : EndIf
        vscPSet(out+k,r)
      Next
  EndSelect
  ProcedureReturn out
EndProcedure

; --- stage inputs and outputs ------------------------------------------------------------
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_stages.pbi"
Procedure.i vscBuiltinIn(b.i,k.i)
  Protected idx.i,xy.i,q.i
  If b=4440 : ProcedureReturn vscUnif(#VSC_U_VIEW,5,0) : EndIf                               ; the view of a pass with several
  If b=4438 : ProcedureReturn vscC(0) : EndIf                                                ; the only device
  If vscStage=#VSC_STAGE_VERTEX
    Select b
      Case 42 : ProcedureReturn vscBuiltin(42,0)                                             ; the index with its offset
      Case 43 : ProcedureReturn vsc2(#VSC_IADD,vscBuiltin(#VSC_BUILTIN_INSTANCE,0),vscBuiltin(#VSC_BUILTIN_BASEINSTANCE,0))
      Case 4425 : ProcedureReturn vscBuiltin(#VSC_BUILTIN_BASEINSTANCE,0)
      Case 4424 : ProcedureReturn vscUnif(#VSC_U_VIEW,6,0)                                   ; the first vertex, or what is added to an index
      Case 4426 : ProcedureReturn vscUnif(#VSC_U_VIEW,7,0)                                   ; which draw of a list
    EndSelect
    vscFail(#VSC_ERR_UNSUPPORTED,b,"the vertex shader reads a built-in this device does not have") : ProcedureReturn 0
  ElseIf vscStage=#VSC_STAGE_FRAGMENT
    ProcedureReturn vscFragmentBuiltin(b,k)
  EndIf
  Select b
    Case 24 : ProcedureReturn vscUnif(#VSC_U_NUMGROUPS,k,0)
    Case 36,38,40,41                                                                         ; subgroups: 16 invocations in a row
      vscSubgroups=1
      If b=36 : ProcedureReturn vscC(16) : ElseIf b=38 : ProcedureReturn vscC((vscLocal[0]*vscLocal[1]*vscLocal[2]+15)/16) : EndIf
      If b=40 : ProcedureReturn vsc2(#VSC_SHR,vscBuiltin(29,0),vscC(4)) : EndIf
      ProcedureReturn vsc2(#VSC_AND,vscBuiltin(29,0),vscC(15))
    Case 25 : ProcedureReturn vscC(vscLocal[k])
    Case 27,28
      idx=vscBuiltin(29,0)
      If k=0 : q=vscUDivRem(idx,vscC(vscLocal[0]),1)
      Else
        xy=vscLocal[0] : If k=2 : xy=xy*vscLocal[1] : EndIf
        q=vscUDivRem(idx,vscC(xy),0) : If k=1 : q=vscUDivRem(q,vscC(vscLocal[1]),1) : EndIf
      EndIf
      If b=27 : ProcedureReturn q : EndIf
      ProcedureReturn vsc2(#VSC_IADD,q,vsc2(#VSC_IMUL,vscBuiltin(26,k),vscC(vscLocal[k])))
  EndSelect
  ProcedureReturn vscBuiltin(b,k)
EndProcedure
Procedure.i vscInterpolationOf(id.i,member.i)
  Protected r.i
  If vscDec(id,member,14,-1)>=0 : r=1 : ElseIf vscDec(id,member,13,-1)>=0 : r=2 : EndIf
  If vscDec(id,member,16,-1)>=0 : r=r|4 : EndIf
  If vscDec(id,member,17,-1)>=0 : r=r|8 : EndIf
  ProcedureReturn r
EndProcedure
Procedure vscInterfacePart(typ.i,slot.i,loc.i,comp.i,builtin.i,how.i,output.i)
  Protected *t.VscId=vscTypeOf(typ),k.i,list.i,at.i
  If vscErr<>0 : ProcedureReturn : EndIf
  If builtin<0 : list=vscLayout(typ,#VSC_LAYOUT_LOCATIONS,0) : EndIf
  For k=0 To *t\a-1
    If vscErr<>0 : ProcedureReturn : EndIf
    If builtin>=0
      If output : vscEmit(#VSC_OUTBUILTIN,1,vscSlotGet(slot+k),0,0,builtin,k,0) : Else : vscSlotPut(slot+k,vscBuiltinIn(builtin,k)) : EndIf
    Else
      at=loc*4+comp+vscP(list+k)/4
      If output=0
        If (how&8) And vscKey\samples=4 : vscBySample=1 : EndIf
        If vscInputs<256 : vscInputSlot[vscInputs]=slot+k : vscInputHow[vscInputs]=how : vscInputs=vscInputs+1 : EndIf
      EndIf
      If output : vscEmit(#VSC_OUTPUT,1,vscSlotGet(slot+k),0,0,at,how,0) : Else : vscSlotPut(slot+k,vscEmit(#VSC_INPUT,0,0,0,0,at,how,0)) : EndIf
    EndIf
  Next
EndProcedure
; One variable of the entry point's interface.
Procedure vscInterface(id.i,output.i)
  Protected *v.VscId=vscId(id),*t.VscId=vscTypeOf(*v\typ),k.i,loc.i,at.i,m.i,b.i,how.i,*e.VscId
  If vscErr<>0 : ProcedureReturn : EndIf
  loc=vscDec(id,-1,30,-1)
  If *t\b=30 And (vscDec(*v\typ,-1,2,-1)>=0)
    at=loc
    For k=0 To *t\d-1
      m=vscP(*t\f+k*4) : *e=vscTypeOf(m) : b=vscDec(*v\typ,k,11,-1)
      If vscDec(*v\typ,k,30,-1)>=0 : at=vscDec(*v\typ,k,30,-1) : EndIf
      If b<0 And at<0 : vscFail(#VSC_ERR_MODULE,id,"a stage input or output has no Location") : ProcedureReturn : EndIf
      how=vscDec(id,-1,32,0) : If output=0 : how=vscInterpolationOf(*v\typ,k)|vscInterpolationOf(id,-1) : EndIf
      vscInterfacePart(m,*v\b+vscP(*t\f+k*4+1),at,vscDec(*v\typ,k,31,0),b,how,output)
      If b<0 : at=at+*e\h : EndIf
    Next
    ProcedureReturn
  EndIf
  b=vscDec(id,-1,11,-1)
  If b<0 And loc<0 : vscFail(#VSC_ERR_MODULE,id,"a stage input or output has no Location") : ProcedureReturn : EndIf
  how=vscDec(id,-1,32,0) : If output=0 : how=vscInterpolationOf(id,-1) : EndIf
  vscInterfacePart(*v\typ,*v\b,loc,vscDec(id,-1,31,0),b,how,output)
EndProcedure
Procedure vscInterfaceAll(space.i)
  Protected at.i=vscEntryPos+3+vscTextWords(vscEntryPos+3),last.i=vscEntryPos+(vscW(vscEntryPos)>>16)-1,k.i,*v.VscId
  For k=at To last
    *v=vscId(vscW(k))
    If vscErr=0 And *v\kind=#VSC_ID_PTR And *v\a=space : vscInterface(vscW(k),Bool(space=#VSC_SPACE_OUTPUT)) : EndIf
  Next
EndProcedure

; --- functions ------------------------------------------------------------------------------
; Blocks for the labels of a function, slots for its phis. Done for every call.
Procedure.i vscOpenFunction(id.i)
  Protected *f.VscId=vscId(id),at.i,op.i,*d.VscId,*t.VscId,first.i
  If *f\kind<>#VSC_ID_FUNC : vscFail(#VSC_ERR_MODULE,id,"the module calls something that is no function") : ProcedureReturn 0 : EndIf
  at=*f\pos
  Repeat
    op=vscW(at)&$FFFF
    If op=248
      *d=vscId(vscW(at+1)) : *d\kind=#VSC_ID_LABEL : *d\pos=at : *d\a=vscNewBlock()
      If first=0 : first=*d\a : EndIf
    ElseIf op=245
      *d=vscId(vscW(at+2)) : *t=vscTypeOf(vscW(at+1)) : *d\kind=#VSC_ID_PHI : *d\typ=vscW(at+1)
      *d\h=vscSlotCount : vscSlotCount=vscSlotCount+*t\a
    EndIf
    at=at+(vscW(at)>>16)
  Until op=56 Or at>=vscWords Or vscErr<>0
  If first=0 : vscFail(#VSC_ERR_MODULE,id,"the module calls a function without a body") : EndIf
  ProcedureReturn first
EndProcedure
; What the phis of a block take when it is entered from the current label.
Procedure vscPhiStores(label.i)
  Protected *l.VscId=vscId(label),at.i,op.i,k.i,j.i,p.i,*d.VscId
  If vscErr<>0 : ProcedureReturn : EndIf
  If *l\kind<>#VSC_ID_LABEL : vscFail(#VSC_ERR_MODULE,label,"a branch goes to something that is no block") : ProcedureReturn : EndIf
  at=*l\pos+2
  Repeat
    op=vscW(at)&$FFFF
    If op=245
      *d=vscId(vscW(at+2))
      For k=at+3 To at+(vscW(at)>>16)-2 Step 2
        If vscW(k+1)=vscLabel
          p=vscValues(vscW(k)) : If vscErr<>0 : ProcedureReturn : EndIf
          For j=0 To vscCountOf(k)-1 : vscSlotPut(*d\h+j,vscP(p+j)) : Next
        EndIf
      Next
    EndIf
    at=at+(vscW(at)>>16)
  Until (op<>245 And op<>8 And op<>317) Or vscErr<>0
EndProcedure
Procedure.i vscBlockOf(label.i)
  Protected *l.VscId=vscId(label)
  vscPhiStores(label)
  ProcedureReturn *l\a
EndProcedure

Procedure vscSwitch(at.i,words.i)
  Protected sel.i=vscV(at+1,0),k.i,j.i,other.i,def.i,next_.i,cond.i,list.i
  ; Every phi store stands in front of the first test: the slots are the phis' own.
  def=vscBlockOf(vscW(at+2))
  list=vscPoolGet((words-3)/2+1) : If vscErr<>0 : ProcedureReturn : EndIf
  For k=0 To (words-3)/2-1 : vscPSet(list+k,vscBlockOf(vscW(at+4+k*2))) : Next
  For k=0 To (words-3)/2-1
    other=vscP(list+k) : If other=0 Or vscErr<>0 : Continue : EndIf
    cond=vscC(0)
    For j=k To (words-3)/2-1
      If vscP(list+j)=other : cond=vsc2(#VSC_OR,cond,vsc2(#VSC_IEQ,sel,vscC(vscW(at+3+j*2)))) : If j>k : vscPSet(list+j,0) : EndIf : EndIf
    Next
    next_=vscNewBlock() : If vscErr<>0 : ProcedureReturn : EndIf
    vscGoIf(cond,other,next_) : vscCur=next_
  Next
  vscGo(def)
EndProcedure

; Make id entry *q the same thing as *p, with its own decorations.
Procedure vscSameAs(*q.VscId,*p.VscId)
  Protected dec.i=*q\dec,k.i
  For k=0 To SizeOf(VscId)-4 Step 4 : PokeL(*q+k,PeekL(*p+k)) : Next
  *q\dec=dec
EndProcedure

; The alignment memory operands from word at on give, 16 without one.
Procedure.i vscAlignment(at.i,last.i)
  Protected a.i=16
  If at<last : If vscW(at)&2 : a=vscLowBit(vscW(at+1)) : EndIf : EndIf
  ProcedureReturn a
EndProcedure
; Zeros in every variable of the workgroup's memory that begins with them: each
; invocation clears a part, 16 bytes at a time, and all wait for one another.
Procedure vscClearShared()
  Protected id.i,*d.VscId,*t.VscId,slot.i,head.i,body.i,done.i,*b.VscBlk,x.i,*n.VscIns,i.i,k.i,any.i
  For id=1 To vscBound-1
    *d=vscIds+id*SizeOf(VscId)
    If *d\kind<>#VSC_ID_PTR Or *d\a<>#VSC_SPACE_SHARED : Continue : EndIf
    If (vscW(*d\pos)>>16)<5 : Continue : EndIf
    *t=vscTypeOf(*d\typ) : any=1 : slot=vscSlotCount : vscSlotCount=vscSlotCount+1
    head=vscNewBlock() : body=vscNewBlock() : done=vscNewBlock() : If vscErr<>0 : ProcedureReturn : EndIf
    vscSlotPut(slot,vsc2(#VSC_IADD,vsc2(#VSC_SHL,vscBuiltin(29,0),vscC(4)),vscC(*d\c))) : vscGo(head) : vscCur=head
    *b=vscBlkAt(head) : *b\merge=done : *b\cont=body
    x=vscSlotGet(slot) : vscGoIf(vsc2(#VSC_ULT,x,vscC(*d\c+*t\a*4)),body,done) : vscCur=body
    i=vscRaw(#VSC_STORE,6,0,4,0) : If i=0 : ProcedureReturn : EndIf
    *n=vscInsAt(i) : vscPSet(*n\o,vscSlotGet(slot)) : vscPSet(*n\o+1,vsc2(#VSC_IADD,vscUnif(#VSC_U_SHARED,0,0),vsc2(#VSC_IMUL,vscBuiltin(#VSC_BUILTIN_GROUPSLOT,0),vscC(vscSharedBytes))))
    For k=0 To 3 : vscPSet(*n\o+2+k,vscC(0)) : Next
    vscAppend(i,vscCur)
    vscSlotPut(slot,vsc2(#VSC_IADD,vscSlotGet(slot),vscC(16*vscLocal[0]*vscLocal[1]*vscLocal[2]))) : vscGo(head) : vscCur=done
  Next
  If any : vscBarriers=1 : vscEmit(#VSC_BARRIER,0,0,0,0,2,0,0) : EndIf
EndProcedure

; The functions, from the entry point on.
Procedure vscBody()
  Protected at.i,op.i,words.i,id.i,typ.i,k.i,n.i,out.i,x.i,y.i,first.i
  Protected *d.VscId,*p.VscId,*t.VscId,*f.VscFrame,*b.VscBlk,*q.VscId
  *d=vscId(vscEntryId)
  first=vscOpenFunction(vscEntryId) : If vscErr<>0 : ProcedureReturn : EndIf
  vscGo(first) : vscCur=0 : vscDepth=0
  at=*d\pos : *f=@vscFrame[0] : *f\back=vscExit : *f\slots=0 : *f\id=0
  While vscErr=0
    op=vscW(at)&$FFFF : words=vscW(at)>>16 : vscErrOp=op
    If vscCur=0 And op<>248 And op<>56 And op<>54 And op<>55 And op<>8 And op<>317
      vscFail(#VSC_ERR_MODULE,op,"an instruction stands outside every block") : ProcedureReturn
    EndIf
    Select op
      Case 0,8,317,54,55,3,247                              ; lines, function head, parameters (set by the call)
        If op=247
          *b=vscBlkAt(vscCur) : *d=vscId(vscW(at+1)) : *b\merge=*d\a
        EndIf
      Case 246
        *b=vscBlkAt(vscCur) : *d=vscId(vscW(at+1)) : *b\merge=*d\a : *d=vscId(vscW(at+2)) : *b\cont=*d\a
      Case 248 : vscLabel=vscW(at+1) : *d=vscId(vscLabel) : vscCur=*d\a
      Case 245
        id=vscW(at+2) : *d=vscId(id) : *t=vscTypeOf(vscW(at+1)) : n=*t\a : out=vscPoolGet(n)
        If vscErr=0
          For k=0 To n-1 : vscPSet(out+k,vscSlotGet(*d\h+k)) : Next
          vscSetValue(id,vscW(at+1),out,n)
        EndIf
      Case 249 : vscGo(vscBlockOf(vscW(at+1))) : vscCur=0
      Case 250
        x=vscV(at+1,0) : k=vscBlockOf(vscW(at+2)) : n=vscBlockOf(vscW(at+3)) : vscGoIf(x,k,n) : vscCur=0
      Case 251 : vscSwitch(at,words) : vscCur=0
      Case 252,4416                                         ; kill, terminate: the pixel is gone, the rest does not matter
        If vscStage<>#VSC_STAGE_FRAGMENT : vscFail(#VSC_ERR_MODULE,op,"a shader that is no fragment shader ends a pixel") : ProcedureReturn : EndIf
        vscEmit(#VSC_KILL,1,vscC(-1),0,0,0,0,0) : vscGo(vscExit) : vscCur=0
      Case 5380 : vscEmit(#VSC_KILL,1,vscC(-1),0,0,0,0,0)   ; demote to helper
      Case 253,254,255
        *f=@vscFrame[vscDepth]
        If op=254
          k=vscValues(vscW(at+1))
          If vscErr=0 : For n=0 To vscCountOf(at+1)-1 : vscSlotPut(*f\slots+n,vscP(k+n)) : Next : EndIf
        EndIf
        vscGo(*f\back) : vscCur=0
      Case 57                                               ; call
        id=vscW(at+2) : *t=vscTypeOf(vscW(at+1))
        If vscDepth+1>=#VSC_MAX_FRAMES : vscFail(#VSC_ERR_LIMIT,id,"the shader's calls are nested more than 63 deep") : ProcedureReturn : EndIf
        *d=vscId(vscW(at+3)) : If *d\kind<>#VSC_ID_FUNC : vscFail(#VSC_ERR_MODULE,id,"the module calls something that is no function") : ProcedureReturn : EndIf
        n=*d\pos+(vscW(*d\pos)>>16)
        For k=at+4 To at+words-1
          While (vscW(n)&$FFFF)=8 Or (vscW(n)&$FFFF)=317 : n=n+(vscW(n)>>16) : Wend
          If (vscW(n)&$FFFF)<>55 : vscFail(#VSC_ERR_MODULE,id,"a call has more arguments than its function") : ProcedureReturn : EndIf
          *p=vscId(vscW(k)) : *q=vscId(vscW(n+2)) : If vscErr<>0 : ProcedureReturn : EndIf
          If *p\kind<>#VSC_ID_VALUE And *p\kind<>#VSC_ID_PTR And *p\kind<>#VSC_ID_IMAGE : vscFail(#VSC_ERR_MODULE,vscW(k),"a call passes something that is no value") : ProcedureReturn : EndIf
          vscSameAs(*q,*p)
          n=n+(vscW(n)>>16)
        Next
        first=vscOpenFunction(vscW(at+3)) : If vscErr<>0 : ProcedureReturn : EndIf
        vscDepth=vscDepth+1 : *f=@vscFrame[vscDepth]
        *f\resume=at+words : *f\back=vscNewBlock() : *f\label=vscLabel : *f\id=id : *f\typ=vscW(at+1)
        *f\slots=vscSlotCount : vscSlotCount=vscSlotCount+*t\a
        ; Where the call goes on comes after everything the call does, like a merge block.
        *b=vscBlkAt(vscCur) : *b\merge=*f\back
        vscGo(first) : vscCur=0
        at=*d\pos : Continue
      Case 56
        If vscDepth=0 : ProcedureReturn : EndIf
        *f=@vscFrame[vscDepth] : vscCur=*f\back : vscLabel=*f\label
        *t=vscTypeOf(*f\typ) : out=vscPoolGet(*t\a) : If vscErr<>0 : ProcedureReturn : EndIf
        For k=0 To *t\a-1 : vscPSet(out+k,vscSlotGet(*f\slots+k)) : Next
        vscSetValue(*f\id,*f\typ,out,*t\a)
        at=*f\resume : vscDepth=vscDepth-1 : Continue
      Case 59                                               ; a function's variable
        *p=vscTypeOf(vscW(at+1)) : *t=vscTypeOf(*p\c) : *d=vscId(vscW(at+2)) : If vscErr<>0 : ProcedureReturn : EndIf
        *d\kind=#VSC_ID_PTR : *d\typ=*p\c : *d\a=#VSC_SPACE_FUNCTION : *d\b=vscSlotCount
        *d\c=0 : *d\d=0 : *d\e=0 : *d\f=0 : *d\g=0 : *d\h=16
        vscSlotCount=vscSlotCount+*t\a
        If words>4 : k=vscValues(vscW(at+4)) : vscStore(*d,*p\c,k) : EndIf
      Case 61
        vscAligned=vscAlignment(at+4,at+words) : *p=vscPointer(at+3) : typ=vscW(at+1) : *t=vscTypeOf(typ) : If vscErr<>0 : ProcedureReturn : EndIf
        If *t\b>=25 And *t\b<=27
          *d=vscId(vscW(at+2)) : *d\kind=#VSC_ID_IMAGE : *d\typ=typ : *d\a=vscW(at+3) : *d\b=vscW(at+3)
        Else
          vscSetValue(vscW(at+2),typ,vscLoad(*p,typ),*t\a)
        EndIf
      Case 62
        vscAligned=vscAlignment(at+3,at+words) : *p=vscPointer(at+1) : k=vscValues(vscW(at+2)) : If vscErr=0 : vscStore(*p,*p\typ,k) : EndIf
      Case 63                                               ; copy memory
        vscAligned=vscAlignment(at+3,at+words) : *p=vscPointer(at+2) : *d=vscPointer(at+1)
        If vscErr=0 : k=vscLoad(*p,*p\typ) : vscStore(*d,*d\typ,k) : EndIf
      Case 65,66 : vscChain(vscW(at+2),0,vscW(at+3),at+4,at+words-1) : *d=vscId(vscW(at+2)) : *d\pos=vscW(at+1)
      Case 67,70 : vscChain(vscW(at+2),at+4,vscW(at+3),at+5,at+words-1) : *d=vscId(vscW(at+2)) : *d\pos=vscW(at+1)
      Case 68                                               ; the length of a buffer's last array
        *p=vscPointer(at+3) : *t=vscTypeOf(*p\typ) : If vscErr<>0 : ProcedureReturn : EndIf
        n=vscP(*t\f+vscW(at+4)*4+2) : k=vscDec(vscP(*t\f+vscW(at+4)*4),-1,6,4)
        x=vscBufWord(*p,#VSC_U_BUFSIZE,0) : x=vsc2(#VSC_ISUB,vsc2(#VSC_UMAX,x,vscC(n)),vscC(n))
        out=vscPoolGet(1) : If vscErr=0 : vscPSet(out,vscUDivRem(x,vscC(k),0)) : vscSetValue(vscW(at+2),vscW(at+1),out,1) : EndIf
      Case 83                                               ; copy object, pointers and images too
        *p=vscId(vscW(at+3)) : *q=vscId(vscW(at+2)) : If vscErr=0 : vscSameAs(*q,*p) : EndIf
      Case 1                                                ; undefined value
        *d=vscId(vscW(at+2)) : *d\pos=at : *d\typ=vscW(at+1) : vscMakeConst(vscW(at+2))
      Case 12
        *d=vscId(vscW(at+3)) : If vscErr<>0 : ProcedureReturn : EndIf
        If *d\kind=#VSC_ID_EXT And *d\a=2 : at=at+words : Continue : EndIf                 ; notes for tools, nothing reads what they give
        If *d\kind<>#VSC_ID_EXT Or *d\a<>1 : vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+3),"the shader calls a function set this compiler does not have") : ProcedureReturn : EndIf
        *t=vscTypeOf(vscW(at+1)) : vscSetValue(vscW(at+2),vscW(at+1),vscGlslCall(vscW(at+4),at+5,words-5,vscW(at+1)),*t\a)
      Case 224                                              ; a subgroup runs together anyway
        If vscConstWord(vscW(at+1))=3 : vscEmit(#VSC_MEMWAIT,0,0,0,0,0,0,0) : Else : vscBarriers=1 : vscEmit(#VSC_BARRIER,0,0,0,0,vscConstWord(vscW(at+1)),0,0) : EndIf
      Case 333                                              ; the subgroup's first
        vscSubgroups=1 : out=vscPoolGet(1) : If vscErr=0 : vscPSet(out,vscEmit(#VSC_ELECT,0,0,0,0,0,0,0)) : vscSetValue(vscW(at+2),vscW(at+1),out,1) : EndIf
      Case 5381                                             ; is this a helper now?
        out=vscPoolGet(1) : If vscErr=0 : vscPSet(out,vsc2(#VSC_IEQ,vscEmit(#VSC_LIVE,0,0,0,0,0,0,0),vscC(0))) : vscSetValue(vscW(at+2),vscW(at+1),out,1) : EndIf
      Case 225 : vscEmit(#VSC_MEMWAIT,0,0,0,0,0,0,0)
      Case 227                                              ; atomic load and store
        *p=vscPointer(at+3) : If vscErr=0 : vscSetValue(vscW(at+2),vscW(at+1),vscLoad(*p,vscW(at+1)),1) : EndIf
      Case 228 : *p=vscPointer(at+1) : k=vscValues(vscW(at+4)) : If vscErr=0 : vscStore(*p,*p\typ,k) : EndIf
      Case 229,230,232,233,234,235,236,237,238,239,240,241,242
        x=vscAtomic(op,at) : out=vscPoolGet(1) : If vscErr=0 : vscPSet(out,x) : vscSetValue(vscW(at+2),vscW(at+1),out,1) : EndIf
      Default
        ; Everything left is arithmetic with a result.
        If op=60 Or (op>=86 And op<=107) : vscImageInstruction(op,at,words) : at=at+words : Continue : EndIf
        *t=vscTypeOf(vscW(at+1)) : If vscErr<>0 : ProcedureReturn : EndIf
        out=vscCompute(op,at+3,words-3,vscW(at+1))
        If out=0 : vscFail(#VSC_ERR_UNSUPPORTED,vscW(at+2),"the shader has an instruction this compiler does not have") : ProcedureReturn : EndIf
        vscSetValue(vscW(at+2),vscW(at+1),out,*t\a)
    EndSelect
    at=at+words
    If at>=vscWords And vscErr=0 : vscFail(#VSC_ERR_MODULE,op,"the module ends inside a function") : EndIf
  Wend
EndProcedure

; The whole shader into blocks 1 (inputs and first values) to vscExit (outputs).
Procedure.i vscTranslate()
  Protected id.i,*d.VscId,*b.VscBlk
  vscCur=vscNewBlock() : vscExit=vscNewBlock() : If vscErr<>0 : ProcedureReturn 0 : EndIf
  *b=vscBlkAt(vscCur) : *b\merge=vscExit
  For id=1 To vscBound-1                                    ; variables that start with a value
    *d=vscIds+id*SizeOf(VscId)
    If *d\kind=#VSC_ID_PTR And (*d\a=#VSC_SPACE_PRIVATE Or *d\a=#VSC_SPACE_OUTPUT)
      If (vscW(*d\pos)>>16)>4 : vscStore(*d,*d\typ,vscValues(vscW(*d\pos+4))) : EndIf
    EndIf
  Next
  If vscStage=#VSC_STAGE_COMPUTE : vscClearShared() : EndIf
  vscInterfaceAll(#VSC_SPACE_INPUT) : If vscStage=#VSC_STAGE_FRAGMENT And vscErr=0 : vscClip() : EndIf
  vscBody() : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vscCur=vscExit
  vscInterfaceAll(#VSC_SPACE_OUTPUT)
  vscCur=0
  ProcedureReturn Bool(vscErr=0)
EndProcedure
