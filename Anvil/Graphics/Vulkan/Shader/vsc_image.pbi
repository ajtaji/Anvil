; Images: sampling, fetching, gathering, loads, stores, atomics and queries, all
; as one form of instruction.
; SPDX-License-Identifier: MIT
;
; An image instruction (TEX, IMGLD, IMGST, IMGATOM) has the texture word, the
; sampler word and a condition (0: none) as its first operands, then what goes to
; the unit's registers, in the order of the codes in q, four bits each. The last
; one starts the lookup. imm is the unit's third word: operation, offsets, gather.
; p is how many words come back; they are RES 0..p-1 like a load's.
; The arithmetic for gradients is that of Mesa's nir_lower_tex.c (MIT,
; licenses/Mesa-MIT.txt).

#VSC_R_T=1 : #VSC_R_R=2 : #VSC_R_I=3 : #VSC_R_B=4 : #VSC_R_DREF=5 : #VSC_R_OFF=6 : #VSC_R_D=7
#VSC_R_S=8 : #VSC_R_SF=9 : #VSC_R_SCM=10 : #VSC_R_SLOD=11
#VSC_P2_REGULAR=$F00000 : #VSC_P2_NOAUTOLOD=2 : #VSC_P2_GATHER=128 : #VSC_P2_LODQUERY=$1000000
#VSC_P1_OUT32=1 : #VSC_P1_PERPIXEL=4
#VSC_BUILTIN_PIXEL=1002         ; the pixel's own place in whole numbers

Global vscTexCode.i,vscTexCount.i,vscTexCond.i,vscTexS.i
Global Dim vscTexArg.i[8]
Global Dim vscTexD.i[4]

Procedure vscTexBegin()
  vscTexCode=0 : vscTexCount=0 : vscTexCond=0
EndProcedure
Procedure vscTexPut(code.i,value.i)
  If vscTexCount>=8 : vscFail(#VSC_ERR_LIMIT,code,"an image lookup has more arguments than the unit takes") : ProcedureReturn : EndIf
  vscTexArg[vscTexCount]=value : vscTexCode=vscTexCode|(code<<(vscTexCount*4)) : vscTexCount=vscTexCount+1
EndProcedure
Procedure.i vscTexEmit(op.i,p0.i,p1.i,p2.i,words.i)
  Protected i.i,k.i,*d.VscIns
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  i=vscRaw(op,3+vscTexCount,p2,words,vscTexCode) : If i=0 : ProcedureReturn 0 : EndIf
  *d=vscInsAt(i) : vscPSet(*d\o,p0) : vscPSet(*d\o+1,p1) : vscPSet(*d\o+2,vscTexCond)
  For k=0 To vscTexCount-1 : vscPSet(*d\o+3+k,vscTexArg[k]) : Next
  vscAppend(i,vscCur)
  ProcedureReturn i
EndProcedure
; Word k of what image instruction i brings.
Procedure.i vscTexWord(i.i,k.i)
  ProcedureReturn vscEmit(#VSC_RES,1,i,0,0,k,0,0)
EndProcedure

Procedure vscImageType(at.i)                    ; at: the word of OpTypeImage
  vscImgDim=vscW(at+3) : vscImgLayered=vscW(at+5) : vscImgSamples=vscW(at+6) : vscImgFormat=vscW(at+8)
  Select vscImgDim
    Case 0,5 : vscImgAxes=1
    Case 1,4,6 : vscImgAxes=2
    Default : vscImgAxes=3
  EndSelect
EndProcedure
Procedure.i vscOpenImage(id.i)
  Protected *i.VscId=vscId(id),*t.VscId
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If *i\kind<>#VSC_ID_IMAGE : vscFail(#VSC_ERR_UNSUPPORTED,id,"the shader uses an image that is no loaded variable") : ProcedureReturn 0 : EndIf
  *t=vscTypeOf(*i\typ) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vscImg=vscId(*i\a) : vscSmp=vscId(*i\b) : vscImageType(*t\g)
  ProcedureReturn 1
EndProcedure
Procedure.i vscImageSize(part.i)                ; width, height, depth, layers, levels, samples
  ProcedureReturn vscBufWord(vscImg,#VSC_U_TEXSIZE,part)
EndProcedure

; Whole-number coordinates at c into the registers, S kept back in vscTexS.
; With inside set, a place beyond the image makes vscTexCond false.
Procedure vscImagePlace(c.i,sample.i,inside.i)
  Protected x.i=vscP(c),y.i,k.i,r.i
  If vscImgDim=6                                 ; an input attachment: relative to the pixel
    x=vsc2(#VSC_IADD,x,vscBuiltin(#VSC_BUILTIN_PIXEL,0)) : y=vsc2(#VSC_IADD,vscP(c+1),vscBuiltin(#VSC_BUILTIN_PIXEL,1))
  ElseIf vscImgAxes>1 : y=vscP(c+1) : EndIf
  If inside
    r=vsc2(#VSC_ULT,x,vscImageSize(0))
    If vscImgAxes>1 : r=vsc2(#VSC_AND,r,vsc2(#VSC_ULT,y,vscImageSize(1))) : EndIf
    If vscImgDim=2 : r=vsc2(#VSC_AND,r,vsc2(#VSC_ULT,vscP(c+2),vscImageSize(2))) : EndIf
    ; A cube's third number is its face, or six times the cube and the face.
    If vscImgDim=3 : r=vsc2(#VSC_AND,r,vsc2(#VSC_ULT,vscP(c+2),vsc2(#VSC_IMUL,vscImageSize(3),vscC(6))))
    ElseIf vscImgLayered : r=vsc2(#VSC_AND,r,vsc2(#VSC_ULT,vscP(c+vscImgAxes),vscImageSize(3))) : EndIf
    vscTexCond=r
  EndIf
  If vscImgSamples                               ; four samples are two by two texels
    If sample=0 : sample=vscC(0) : EndIf
    x=vsc2(#VSC_IADD,vsc2(#VSC_SHL,x,vscC(1)),vsc2(#VSC_AND,sample,vscC(1)))
    y=vsc2(#VSC_IADD,vsc2(#VSC_SHL,y,vscC(1)),vsc2(#VSC_SHR,sample,vscC(1)))
  EndIf
  If vscImgAxes>1 : vscTexPut(#VSC_R_T,y) : EndIf
  If vscImgDim=2 : vscTexPut(#VSC_R_R,vscP(c+2))
  ElseIf vscImgDim=3 : vscTexPut(#VSC_R_I,vscP(c+2))
  ElseIf vscImgDim=6 : vscTexPut(#VSC_R_I,vscUnif(#VSC_U_VIEW,5,0))     ; every view of a pass reads its own layer
  ElseIf vscImgLayered : vscTexPut(#VSC_R_I,vscP(c+vscImgAxes)) : EndIf
  vscTexS=x
EndProcedure

; --- storage -----------------------------------------------------------------------
Procedure.i vscToField(x.i,how.i,bits.i)         ; a component as bits bits: 1 whole number, 2 unorm, 3 snorm
  Protected top.i=(1<<bits)-1
  If how=2 : x=vsc1(#VSC_F2U,vsc1(#VSC_FROUND,vscFMul(vscFClamp(x,vscC(0),vscC(#VSC_ONE)),vsc1(#VSC_U2F,vscC(top)))))
  ElseIf how=3
    x=vsc1(#VSC_F2I,vsc1(#VSC_FROUND,vscFMul(vscFClamp(x,vscC($BF800000),vscC(#VSC_ONE)),vsc1(#VSC_U2F,vscC(top>>1)))))
  EndIf
  If how<>2 And bits<32 : x=vsc2(#VSC_AND,x,vscC(top)) : EndIf
  ProcedureReturn x
EndProcedure
; A texel of the image's format from the numbers at v, into vscTexD. How many words.
Procedure.i vscPackTexel(v.i)
  Protected how.i,bits.i=32,n.i=4,k.i,w.i,at.i,x.i,Dim part.i[4]
  Select vscImgFormat
    Case 1,21,30                                 ; four words
    Case 6,25,35 : n=2
    Case 3,24,33 : n=1
    Case 2,7,9                                   ; half floats
      If vscImgFormat=9 : vscTexD[0]=vsc2(#VSC_PACKH,vscP(v),vscC(0)) : ProcedureReturn 1 : EndIf
      vscTexD[0]=vsc2(#VSC_PACKH,vscP(v),vscP(v+1)) : If vscImgFormat=7 : ProcedureReturn 1 : EndIf
      vscTexD[1]=vsc2(#VSC_PACKH,vscP(v+2),vscP(v+3)) : ProcedureReturn 2
    Case 8                                       ; 11, 11 and 10 bits: a half float without its sign and last bits
      For k=0 To 2 : part[k]=vsc2(#VSC_PACKH,vsc2(#VSC_FMAX,vscP(v+k),vscC(0)),vscC(0)) : Next
      x=vsc2(#VSC_OR,vsc2(#VSC_SHR,part[0],vscC(4)),vsc2(#VSC_SHL,vsc2(#VSC_SHR,part[1],vscC(4)),vscC(11)))
      vscTexD[0]=vsc2(#VSC_OR,x,vsc2(#VSC_SHL,vsc2(#VSC_SHR,part[2],vscC(5)),vscC(22))) : ProcedureReturn 1
    Case 11,34                                   ; 10, 10, 10 and 2 bits
      how=2 : If vscImgFormat=34 : how=1 : EndIf
      For k=0 To 3
        x=vscToField(vscP(v+k),how,10-8*Bool(k=3)) : If k : x=vsc2(#VSC_SHL,x,vscC(k*10)) : w=vsc2(#VSC_OR,w,x) : Else : w=x : EndIf
      Next
      vscTexD[0]=w : ProcedureReturn 1
    Case 4 : how=2 : bits=8
    Case 13 : how=2 : bits=8 : n=2
    Case 15 : how=2 : bits=8 : n=1
    Case 5 : how=3 : bits=8
    Case 18 : how=3 : bits=8 : n=2
    Case 20 : how=3 : bits=8 : n=1
    Case 10 : how=2 : bits=16
    Case 12 : how=2 : bits=16 : n=2
    Case 14 : how=2 : bits=16 : n=1
    Case 16 : how=3 : bits=16
    Case 17 : how=3 : bits=16 : n=2
    Case 19 : how=3 : bits=16 : n=1
    Case 22,31 : how=1 : bits=16
    Case 26,36 : how=1 : bits=16 : n=2
    Case 28,38 : how=1 : bits=16 : n=1
    Case 23,32 : how=1 : bits=8
    Case 27,37 : how=1 : bits=8 : n=2
    Case 29,39 : how=1 : bits=8 : n=1
    Default
      If vscRawWords : n=vscRawWords : Else : vscFail(#VSC_ERR_UNSUPPORTED,vscImgFormat,"the shader writes to an image without saying its format") : ProcedureReturn 0 : EndIf
  EndSelect
  If how=0
    For k=0 To n-1 : vscTexD[k]=vscP(v+k) : Next : ProcedureReturn n
  EndIf
  For k=0 To n-1
    x=vscToField(vscP(v+k),how,bits) : at=(k*bits)&31
    If at : w=vsc2(#VSC_OR,w,vsc2(#VSC_SHL,x,vscC(at))) : Else : w=x : EndIf
    vscTexD[(k*bits)>>5]=w
  Next
  ProcedureReturn (n*bits+31)>>5
EndProcedure

Procedure.i vscStorageWord()
  ProcedureReturn vscBufWord(vscImg,#VSC_U_TEX0,31)        ; bit 4: as a storage image
EndProcedure
; The numbers of the texel at coordinates c: of a storage image, zeros outside it,
; or of a level of a sampled one.
Procedure.i vscImageRead(c.i,sample.i,out.i,n.i)
  Protected i.i,k.i,cond.i
  vscTexBegin() : vscImagePlace(c,sample,1) : cond=vscTexCond : vscTexPut(#VSC_R_SF,vscTexS)
  i=vscTexEmit(#VSC_IMGLD,vscStorageWord(),vscC(#VSC_P1_OUT32|#VSC_P1_PERPIXEL),#VSC_P2_REGULAR,n) : If i=0 : ProcedureReturn 0 : EndIf
  For k=0 To n-1 : vscPSet(out+k,vscSel(cond,vscTexWord(i,k),vscC(0))) : Next
  ProcedureReturn 1
EndProcedure
Procedure.i vscImageFetch(c.i,sample.i,level.i,out.i,n.i)
  Protected i.i,k.i
  vscTexBegin() : vscImagePlace(c,sample,0)
  If level : vscTexPut(#VSC_R_B,level) : EndIf
  vscTexPut(#VSC_R_SF,vscTexS)
  i=vscTexEmit(#VSC_TEX,vscBufWord(vscImg,#VSC_U_TEX0,(1<<n)-1),vscC(#VSC_P1_OUT32),#VSC_P2_REGULAR,n) : If i=0 : ProcedureReturn 0 : EndIf
  For k=0 To n-1 : vscPSet(out+k,vscTexWord(i,k)) : Next
  ProcedureReturn 1
EndProcedure
Procedure vscImageWrite(c.i,sample.i,v.i)
  Protected n.i,k.i
  n=vscPackTexel(v) : If vscErr<>0 : ProcedureReturn : EndIf
  vscTexBegin() : vscImagePlace(c,sample,1)
  For k=0 To n-1 : vscTexPut(#VSC_R_D,vscTexD[k]) : Next
  vscTexPut(#VSC_R_SF,vscTexS)
  vscTexEmit(#VSC_IMGST,vscStorageWord(),vscC(#VSC_P1_OUT32|#VSC_P1_PERPIXEL),#VSC_P2_REGULAR,0)
EndProcedure
; An atomic operation on one word; kind is a #VSC_AT_ number, other what to compare with.
Procedure.i vscImageAtomic(*p.VscId,kind.i,data.i,other.i)
  Protected i.i,sample.i
  vscImg=vscId(*p\b) : vscSmp=vscImg : vscImageType(*p\d) : sample=vscP(*p\e)
  vscTexBegin() : vscImagePlace(*p\c,sample,1)
  If other : vscTexPut(#VSC_R_D,other) : EndIf
  vscTexPut(#VSC_R_D,data) : vscTexPut(#VSC_R_SF,vscTexS)
  i=vscTexEmit(#VSC_IMGATOM,vscStorageWord(),vscC(#VSC_P1_OUT32|#VSC_P1_PERPIXEL),kind,1)
  ProcedureReturn vscTexWord(i,0)
EndProcedure

; --- levels of detail ------------------------------------------------------------------
Procedure.i vscLogOfSquare(a.i)                 ; half the logarithm: the level for a squared length
  ProcedureReturn vscFMul(vsc1(#VSC_FLOG2,a),vscC($3F000000))
EndProcedure
; The level gradients dx and dy ask for at coordinate c.
Procedure.i vscGradientLevel(c.i,dx.i,dy.i)
  Protected k.i,x.i,y.i,a.i,b.i,rz.i,cz.i,cy.i,Dim v.i[9],Dim q.i[9],w.i
  If vscImgDim<>3
    For k=0 To vscImgAxes-1
      w=vsc1(#VSC_U2F,vscImageSize(k)) : x=vscFMul(vscP(dx+k),w) : y=vscFMul(vscP(dy+k),w)
      If k : a=vscFAdd(a,vscFMul(x,x)) : b=vscFAdd(b,vscFMul(y,y)) : Else : a=vscFMul(x,x) : b=vscFMul(y,y) : EndIf
    Next
    ProcedureReturn vscLogOfSquare(vsc2(#VSC_FMAX,a,b))
  EndIf
  ; A cube: the gradients on the face the coordinate points at.
  For k=0 To 2 : v[k]=vscP(c+k) : v[3+k]=vscP(dx+k) : v[6+k]=vscP(dy+k) : Next
  x=vsc1(#VSC_FABS,v[0]) : y=vsc1(#VSC_FABS,v[1]) : a=vsc1(#VSC_FABS,v[2])
  cz=vsc2(#VSC_FGE,a,vsc2(#VSC_FMAX,x,y)) : cy=vsc2(#VSC_FGE,y,vsc2(#VSC_FMAX,x,a))
  For k=0 To 6 Step 3                             ; the major axis last
    q[k]=vscSel(cz,v[k],vscSel(cy,v[k],v[k+1])) : q[k+1]=vscSel(cz,v[k+1],v[k+2]) : q[k+2]=vscSel(cz,v[k+2],vscSel(cy,v[k+1],v[k]))
  Next
  rz=vsc1(#VSC_FRCP,q[2]) : x=vscFMul(q[0],rz) : y=vscFMul(q[1],rz)
  For k=3 To 6 Step 3
    v[k]=vscFMul(rz,vscFSub(q[k],vscFMul(x,q[k+2]))) : v[k+1]=vscFMul(rz,vscFSub(q[k+1],vscFMul(y,q[k+2])))
  Next
  a=vsc2(#VSC_FMAX,vscFAdd(vscFMul(v[3],v[3]),vscFMul(v[4],v[4])),vscFAdd(vscFMul(v[6],v[6]),vscFMul(v[7],v[7])))
  w=vsc1(#VSC_U2F,vscImageSize(0))
  ProcedureReturn vscFSub(vscLogOfSquare(vscFMul(vscFMul(w,w),a)),vscC(#VSC_ONE))
EndProcedure

; --- sampling --------------------------------------------------------------------------
Procedure.i vscSample(op.i,at.i,words.i,out.i,n.i)
  Protected c.i=vscValues(vscW(at+4)),ref.i,arg.i=at+5,mask.i,level.i,bias.i,dx.i,dy.i,off.i,k.i,r.i,i.i,p2.i=#VSC_P2_REGULAR,last.i,m.i,start.i=#VSC_R_S,four.i,j.i,plain.i,first.i
  Protected Dim v.i[4]
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  For k=0 To vscImgAxes-1 : v[k]=vscP(c+k) : Next
  If op=89 Or op=90 Or op=93 Or op=94 Or op=97 : ref=vscV(arg,0) : arg=arg+1 : EndIf
  If op=96 : p2=p2|((vscConstWord(vscW(arg))&3)<<5) : arg=arg+1 : EndIf
  If op=96 Or op=97 : p2=p2|#VSC_P2_GATHER|#VSC_P2_NOAUTOLOD : EndIf
  If arg<at+words : mask=vscW(arg) : arg=arg+1 : EndIf
  If mask&1 : bias=vscV(arg,0) : arg=arg+1 : EndIf
  If mask&2 : level=vscV(arg,0) : arg=arg+1 : EndIf
  If mask&4 : dx=vscValues(vscW(arg)) : dy=vscValues(vscW(arg+1)) : arg=arg+2 : EndIf
  If mask&24 : off=vscValues(vscW(arg)) : arg=arg+1 : EndIf
  If mask&32 : four=vscValues(vscW(arg)) : arg=arg+1 : last=3 : EndIf
  If mask&~$7F3F : vscFail(#VSC_ERR_UNSUPPORTED,mask,"the shader samples an image with an operand this compiler does not have") : EndIf
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If op>=91 And op<=94                            ; projective: everything by the last number
    r=vsc1(#VSC_FRCP,vscP(c+vscCountOf(at+4)-1))
    For k=0 To vscImgAxes-1 : v[k]=vscFMul(v[k],r) : Next
    If ref : ref=vscFMul(ref,r) : EndIf
  EndIf
  If dx : level=vscGradientLevel(c,dx,dy) : EndIf
  If level=0 And vscStage<>#VSC_STAGE_FRAGMENT And (p2&#VSC_P2_GATHER)=0 : level=vscC(0) : EndIf
  If vscImgDim=3
    r=vsc1(#VSC_FRCP,vsc2(#VSC_FMAX,vsc2(#VSC_FMAX,vsc1(#VSC_FABS,v[0]),vsc1(#VSC_FABS,v[1])),vsc1(#VSC_FABS,v[2])))
    For k=0 To 2 : v[k]=vscFMul(v[k],r) : Next
    start=#VSC_R_SCM
  EndIf
  ; Four offsets are four lookups, each of which gives one number.
  plain=p2 : first=start
  For j=0 To last
  p2=plain : start=first : If four : off=four+j*2 : EndIf
  vscTexBegin()
  If vscImgAxes>1 : vscTexPut(#VSC_R_T,v[1]) : EndIf
  If vscImgAxes>2 : vscTexPut(#VSC_R_R,v[2]) : EndIf
  If vscImgLayered : vscTexPut(#VSC_R_I,vsc1(#VSC_FROUND,vscP(c+vscImgAxes))) : EndIf
  If ref : vscTexPut(#VSC_R_DREF,ref) : EndIf
  If level
    p2=p2|#VSC_P2_NOAUTOLOD : vscTexPut(#VSC_R_B,level) : If start=#VSC_R_S : start=#VSC_R_SLOD : EndIf
  ElseIf bias : vscTexPut(#VSC_R_B,bias) : EndIf
  If off
    m=1 : For k=0 To vscImgAxes-1 : If vscIsConst(vscP(off+k))=0 : m=0 : EndIf : Next
    If m
      For k=0 To vscImgAxes-1 : p2=p2|((vscConstValue(vscP(off+k))&15)<<(8+k*4)) : Next
    Else
      r=vsc2(#VSC_AND,vscP(off),vscC(15))
      For k=1 To vscImgAxes-1 : r=vsc2(#VSC_OR,r,vsc2(#VSC_SHL,vsc2(#VSC_AND,vscP(off+k),vscC(15)),vscC(k*4))) : Next
      vscTexPut(#VSC_R_OFF,r)
    EndIf
  EndIf
  vscTexPut(start,v[0])
  m=n : If ref And (p2&#VSC_P2_GATHER)=0 : m=1 : EndIf
  i=vscTexEmit(#VSC_TEX,vscBufWord(vscImg,#VSC_U_TEX0,(1<<m)-1),vscBufWord(vscSmp,#VSC_U_TEX1,#VSC_P1_OUT32),p2,m)
  If i=0 : ProcedureReturn 0 : EndIf
  If four : vscPSet(out+j,vscTexWord(i,0)) : EndIf
  Next
  If four : ProcedureReturn 1 : EndIf
  ; The unit hands a gathered square over from its upper left texel on, row by row;
  ; SPIR-V begins at the lower left and goes round.
  For k=0 To m-1 : r=k : If p2&#VSC_P2_GATHER : r=($1E>>(k*2))&3 : EndIf : vscPSet(out+k,vscTexWord(i,r)) : Next
  ProcedureReturn 1
EndProcedure

; The level a sample would use, clamped and as computed.
Procedure vscLevelQuery(at.i,out.i)
  Protected c.i=vscValues(vscW(at+4)),i.i,start.i=#VSC_R_S,k.i,r.i,Dim v.i[4]
  If vscErr<>0 : ProcedureReturn : EndIf
  For k=0 To vscImgAxes-1 : v[k]=vscP(c+k) : Next
  If vscImgDim=3
    r=vsc1(#VSC_FRCP,vsc2(#VSC_FMAX,vsc2(#VSC_FMAX,vsc1(#VSC_FABS,v[0]),vsc1(#VSC_FABS,v[1])),vsc1(#VSC_FABS,v[2])))
    For k=0 To 2 : v[k]=vscFMul(v[k],r) : Next : start=#VSC_R_SCM
  EndIf
  vscTexBegin()
  If vscImgAxes>1 : vscTexPut(#VSC_R_T,v[1]) : EndIf
  If vscImgAxes>2 : vscTexPut(#VSC_R_R,v[2]) : EndIf
  vscTexPut(start,v[0])
  i=vscTexEmit(#VSC_TEX,vscBufWord(vscImg,#VSC_U_TEX0,3),vscBufWord(vscSmp,#VSC_U_TEX1,#VSC_P1_OUT32),#VSC_P2_REGULAR|#VSC_P2_LODQUERY,2)
  vscPSet(out,vscTexWord(i,0)) : vscPSet(out+1,vscTexWord(i,1))
EndProcedure

; Instruction op at word at, one of 60 and 86 to 107.
Procedure vscImageInstruction(op.i,at.i,words.i)
  Protected *d.VscId,*i.VscId,*t.VscId,out.i,n.i,arg.i,mask.i,sample.i,level.i,k.i,r.i
  If op=99                                                  ; write: image, coordinate, texel
    If vscOpenImage(vscW(at+1))=0 : ProcedureReturn : EndIf
    If words>4 : mask=vscW(at+4) : If mask&64 : sample=vscV(at+5,0) : EndIf : EndIf
    k=vscValues(vscW(at+2)) : r=vscValues(vscW(at+3)) : If vscErr=0 : vscImageWrite(k,sample,r) : EndIf
    ProcedureReturn
  EndIf
  *d=vscId(vscW(at+2)) : *t=vscTypeOf(vscW(at+1)) : If vscErr<>0 : ProcedureReturn : EndIf
  Select op
    Case 60                                                 ; a pointer to one texel
      *i=vscPointer(at+3) : If vscErr<>0 : ProcedureReturn : EndIf
      *t=vscTypeOf(*i\typ) : n=*t\g : *t=vscTypeOf(vscW(at+1))
      *d\kind=#VSC_ID_PTR : *d\typ=*t\c : *d\a=#VSC_SPACE_IMAGE : *d\b=vscW(at+3) : *d\c=vscValues(vscW(at+4)) : *d\d=n : *d\e=vscValues(vscW(at+5))
      ProcedureReturn
    Case 86                                                 ; an image and a sampler together
      *i=vscId(vscW(at+3)) : *d\a=*i\a : *i=vscId(vscW(at+4)) : *d\b=*i\b : *d\kind=#VSC_ID_IMAGE : *d\typ=vscW(at+1) : ProcedureReturn
    Case 100
      *i=vscId(vscW(at+3)) : *d\a=*i\a : *d\b=*i\b : *d\kind=#VSC_ID_IMAGE : *d\typ=vscW(at+1) : ProcedureReturn
  EndSelect
  If vscOpenImage(vscW(at+3))=0 : ProcedureReturn : EndIf
  n=*t\a : out=vscPoolGet(n+4) : If vscErr<>0 : ProcedureReturn : EndIf
  Select op
    Case 87 To 94,96,97 : vscSample(op,at,words,out,n)
    Case 95,98                                              ; fetch, read
      arg=at+6 : If words>5 : mask=vscW(at+5) : EndIf
      If mask&1 : arg=arg+1 : EndIf
      If mask&2 : level=vscV(arg,0) : arg=arg+1 : EndIf
      If mask&24 : r=vscValues(vscW(arg)) : arg=arg+1 : EndIf
      If mask&64 : sample=vscV(arg,0) : EndIf
      k=vscValues(vscW(at+4)) : If vscErr<>0 : ProcedureReturn : EndIf
      If r                                                  ; an offset: moved coordinates
        arg=vscPoolGet(4) : If vscErr<>0 : ProcedureReturn : EndIf
        For n=0 To vscImgAxes+vscImgLayered-1
          If n<vscImgAxes : vscPSet(arg+n,vsc2(#VSC_IADD,vscP(k+n),vscP(r+n))) : Else : vscPSet(arg+n,vscP(k+n)) : EndIf
        Next
        k=arg : n=*t\a
      EndIf
      If op=98 And vscImgDim<>6 : vscImageRead(k,sample,out,n)
      Else : vscImageFetch(k,sample,level,out,n) : EndIf
    Case 103,104                                            ; size
      k=vscImgAxes : If vscImgDim=3 : k=2 : EndIf
      For r=0 To n-1
        If r>=k : vscPSet(out+r,vscImageSize(3))
        ElseIf op=103 : vscPSet(out+r,vsc2(#VSC_UMAX,vsc2(#VSC_SHR,vscImageSize(r),vscV(at+4,0)),vscC(1)))
        Else : vscPSet(out+r,vscImageSize(r)) : EndIf
      Next
    Case 105 : vscLevelQuery(at,out)
    Case 106 : vscPSet(out,vscImageSize(4))
    Case 107 : vscPSet(out,vscImageSize(5))
    Default : vscFail(#VSC_ERR_UNSUPPORTED,op,"the shader has an image instruction this compiler does not have")
  EndSelect
  If vscErr=0 : vscSetValue(vscW(at+2),vscW(at+1),out,n) : EndIf
EndProcedure
