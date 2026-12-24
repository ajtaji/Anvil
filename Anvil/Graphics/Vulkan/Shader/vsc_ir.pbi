; The shader compiler's intermediate form: 32-bit scalars, blocks, no patterns.
; SPDX-License-Identifier: MIT
;
; An instruction is also the value it makes, and its number is the value's
; name; 0 is no value. Operands stand in one shared pool, so every pass walks
; them the same way whatever the operation is. A boolean is 0 or all ones.
; Vectors, matrices, arrays and structures do not exist here: vsc_translate
; hands over their scalars. All tables live in one arena the caller binds.

#VSC_OK=0
#VSC_ERR_MODULE=-24001      ; not a valid module
#VSC_ERR_UNSUPPORTED=-24002 ; valid, and outside what this compiler does
#VSC_ERR_MEMORY=-24003      ; the arena is too small
#VSC_ERR_LIMIT=-24004       ; too large for the chip
#VSC_ERR_INTERNAL=-24005    ; a fault of this compiler

Structure VscIns Align #PB_Structure_AlignC
  op.l : n.l : o.l : imm.l      ; operation, operand count, first operand in the pool, plain number
  p.l : q.l                     ; two more plain numbers
  blk.l : nxt.l : prv.l : aux.l
EndStructure

Structure VscBlk Align #PB_Structure_AlignC
  first.l : last.l
  cond.l : yes.l : no.l         ; leaves to yes, or by cond to yes and no; yes=0 ends the program
  merge.l : cont.l              ; the structured merge and continue blocks, 0 when none
  order.l                       ; place in the final order, -1 when unreachable
  preds.l : npred.l             ; list in the pool
  idom.l
  loopEnd.l                     ; for a loop's first block: the order of its last one, else -1
EndStructure

; --- operations ---------------------------------------------------------
#VSC_NOP=0 : #VSC_CONST=1 : #VSC_PHI=2 : #VSC_LDS=5 : #VSC_STS=6
#VSC_IADD=10 : #VSC_ISUB=11 : #VSC_IMUL=12 : #VSC_AND=13 : #VSC_OR=14 : #VSC_XOR=15
#VSC_NOT=16 : #VSC_SHL=17 : #VSC_SHR=18 : #VSC_ASR=19
#VSC_IMIN=20 : #VSC_IMAX=21 : #VSC_UMIN=22 : #VSC_UMAX=23 : #VSC_CLZ=24 : #VSC_INEG=25
#VSC_UMUL24=26                  ; the low 24 bits of both, 32 bits of the product
#VSC_FADD=30 : #VSC_FSUB=31 : #VSC_FMUL=32 : #VSC_FMIN=33 : #VSC_FMAX=34
#VSC_FNEG=35 : #VSC_FABS=36 : #VSC_FRCP=37 : #VSC_FRSQ=38 : #VSC_FEXP2=39 : #VSC_FLOG2=40
#VSC_FSINPI=41                  ; sin(pi*x) for x in -0.5..0.5
#VSC_FTOC=48                   ; a fraction as a coverage of four samples
#VSC_FFLOOR=42 : #VSC_FCEIL=43 : #VSC_FTRUNC=44 : #VSC_FROUND=45 : #VSC_FDX=46 : #VSC_FDY=47
#VSC_F2I=50 : #VSC_F2U=51 : #VSC_I2F=52 : #VSC_U2F=53
#VSC_PACKH=54 : #VSC_UNPKL=55 : #VSC_UNPKH=56
#VSC_FEQ=60 : #VSC_FNE=61 : #VSC_FLT=62 : #VSC_FGE=63     ; FNE is true for a NaN, the others false
#VSC_IEQ=64 : #VSC_INE=65 : #VSC_ILT=66 : #VSC_IGE=67 : #VSC_ULT=68 : #VSC_UGE=69
#VSC_SEL=70
#VSC_UNIF=80                    ; imm=kind, p and q its arguments: one word of the uniform recipe
#VSC_LOAD=90                    ; offset, base; p=words, imm=flags; its words are RES 0..p-1
#VSC_RES=91                     ; word imm of its operand
#VSC_STORE=92                   ; offset, base, up to four words
#VSC_ATOM=93                    ; offset, base, data..., imm=kind
#VSC_BARRIER=94 : #VSC_MEMWAIT=95
#VSC_INPUT=100                  ; imm=location*4+component, p=interpolation
#VSC_BUILTIN=101                ; imm=builtin, p=component
#VSC_BUILTIN_GROUPSLOT=1000     ; which of the workgroup memories is this group's
#VSC_BUILTIN_SCRATCH=1001       ; the address of this lane's memory for values without a register
#VSC_OUTPUT=102                 ; value; imm=location*4+component, p=index
#VSC_OUTBUILTIN=103             ; value; imm=builtin, p=component
#VSC_KILL=104                   ; condition
#VSC_TEX=110 : #VSC_IMGLD=111 : #VSC_IMGST=112 : #VSC_IMGATOM=113
#VSC_VPMOUT=120                 ; value; word imm of a vertex program's result
#VSC_COVER=121                  ; mask: keep only these samples
#VSC_ELECT=124                  ; all ones in the first lane that runs
#VSC_LIVE=125                   ; not zero in a lane that has a pixel, at this moment
#VSC_TLBZ=122 : #VSC_TLBC=123   ; depth; four numbers of color attachment imm
#VSC_BUILTIN_INSTANCE=1003 : #VSC_BUILTIN_BASEINSTANCE=1004
#VSC_INPUT_POINT=1000           ; the inputs the chip makes for points, x and y

; --- the uniform recipe ---------------------------------------------------
#VSC_U_CONST=1                  ; p
#VSC_U_PUSH=2                   ; the word at byte p of the push constants
#VSC_U_BUFADDR=3                ; resource p=res|element<<16: its address
#VSC_U_BUFAT=4                  ; ... the address of byte q&$FFFFFF for (q>>24)&127 bytes, bit 31 for a write; outside the range a place for zeros or lost writes
#VSC_U_BUFEND=5                 ; ... its size in whole words, in bytes: a computed offset must be below
#VSC_U_BUFSIZE=6
#VSC_U_SHARED=7                 ; workgroup memory
#VSC_U_PUSHADDR=8               ; the push constants in memory, for computed indices
#VSC_U_NUMGROUPS=9              ; component p
#VSC_U_BASEGROUP=10
#VSC_U_TEX0=11 : #VSC_U_TEX1=12 ; texture and sampler state words, p=resource, q=flags
#VSC_U_TEXSIZE=13               ; p=resource, q=component; width, height, depth, layers, levels, samples
#VSC_U_SCRATCH=14               ; memory for values without a register, p bytes for each of 32 threads
#VSC_U_VIEW=15                  ; the viewport: 0 and 1 half its size in 1/256 pixel, 2 and 3 scale and offset of the depth, 4 its bias a slope, 5 the view, 6 the draw's first vertex, 7 its number
#VSC_U_FRAGCONFIG=16
#VSC_U_BUFOUT=17                ; the offset from its address to the place for zeros, or with q=1 for lost writes
Structure VscUniform Align #PB_Structure_AlignC
  kind.l : p.l : q.l
EndStructure
Structure VscRes Align #PB_Structure_AlignC
  id.l : kind.l : set.l : binding.l : count.l : typ.l : access.l : bytes.l
EndStructure
#VSC_RES_UNIFORM=1 : #VSC_RES_STORAGE=2 : #VSC_RES_IMAGE=3 : #VSC_RES_SAMPLER=4 : #VSC_RES_COMBINED=5
#VSC_RES_STORAGEIMAGE=6 : #VSC_RES_UNIFORMTEXEL=7 : #VSC_RES_STORAGETEXEL=8 : #VSC_RES_INPUTATTACHMENT=9
#VSC_MAX_RESOURCES=256

; --- arena, failure -------------------------------------------------------
Global vscArena.i,vscArenaBytes.i,vscTop.i
Global vscErr.i,vscErrText.i,vscErrId.i,vscErrOp.i

Global vscIns.i,vscInsMax.i,vscInsCount.i
Global vscBlk.i,vscBlkMax.i,vscBlkCount.i
Global vscPool.i,vscPoolMax.i,vscPoolTop.i
Global vscCur.i                 ; the block instructions are added to
Global vscConstHash.i           ; 1024 list heads over the constants
Global vscSlotCount.i

Procedure.i vscFail(code.i,id.i,*text)
  If vscErr=0 : vscErr=code : vscErrId=id : vscErrText=*text : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVscBind(base.i,bytes.i)
  If base<=0 Or (base&15)<>0 Or bytes<1048576 : ProcedureReturn 0 : EndIf
  vscArena=base : vscArenaBytes=bytes
  ProcedureReturn 1
EndProcedure

; Memory as it is, or 0 with the failure recorded.
Procedure.i vscTake(bytes.i)
  Protected at.i=vscTop
  bytes=(bytes+15)&~15
  If bytes<0 Or vscTop+bytes>vscArena+vscArenaBytes
    vscFail(#VSC_ERR_MEMORY,0,"the shader is too large for the compiler's working memory") : ProcedureReturn 0
  EndIf
  vscTop=at+bytes
  ProcedureReturn at
EndProcedure
; The same, cleared.
Procedure.i vscAlloc(bytes.i)
  Protected at.i=vscTake(bytes),n.i
  If at<>0 : For n=at To vscTop-8 Step 8 : PokeQ(n,0) : Next : EndIf
  ProcedureReturn at
EndProcedure

Procedure.i vscInsAt(i.i)
  ProcedureReturn vscIns+i*SizeOf(VscIns)
EndProcedure
Procedure.i vscBlkAt(i.i)
  ProcedureReturn vscBlk+i*SizeOf(VscBlk)
EndProcedure

Procedure.i vscPoolGet(n.i)
  Protected at.i=vscPoolTop
  If at+n>vscPoolMax : vscFail(#VSC_ERR_MEMORY,0,"the shader has more operands than the compiler's working memory holds") : ProcedureReturn 0 : EndIf
  vscPoolTop=at+n
  ProcedureReturn at
EndProcedure
Procedure.i vscP(at.i)
  ProcedureReturn PeekL(vscPool+at*4)
EndProcedure
Procedure vscPSet(at.i,value.i)
  PokeL(vscPool+at*4,value)
EndProcedure

; Operand k of instruction i.
Procedure.i vscArg(i.i,k.i)
  Protected *d.VscIns=vscIns+i*SizeOf(VscIns)
  ProcedureReturn PeekL(vscPool+(*d\o+k)*4)
EndProcedure

; Tables for an id bound and a word count. The arena's rest is shared out.
Procedure.i vscIrBegin()
  Protected left.i,*z.VscIns
  vscBlkMax=16384 : vscBlk=vscTake(vscBlkMax*SizeOf(VscBlk))
  vscConstHash=vscAlloc(4096)
  left=vscArena+vscArenaBytes-vscTop
  ; Half for instructions, an eighth for operands; the rest for later passes.
  vscInsMax=left/2/SizeOf(VscIns) : vscIns=vscTake(vscInsMax*SizeOf(VscIns))
  vscPoolMax=left/8/4 : vscPool=vscTake(vscPoolMax*4) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  ; Instruction 0 stands for none and must name nothing, whatever the memory held.
  *z=vscIns : *z\op=0 : *z\n=0 : *z\o=0 : *z\imm=0 : *z\p=0 : *z\q=0 : *z\blk=0 : *z\nxt=0 : *z\prv=0 : *z\aux=0
  vscInsCount=1 : vscBlkCount=1 : vscPoolTop=1 : vscCur=0 : vscSlotCount=0
  ProcedureReturn Bool(vscErr=0)
EndProcedure

Procedure.i vscNewBlock()
  Protected *b.VscBlk
  If vscBlkCount>=vscBlkMax : vscFail(#VSC_ERR_LIMIT,0,"the shader has more than 16383 blocks after its calls are placed in line") : ProcedureReturn 0 : EndIf
  *b=vscBlkAt(vscBlkCount)
  *b\first=0 : *b\last=0 : *b\cond=0 : *b\yes=0 : *b\no=0 : *b\merge=0 : *b\cont=0
  *b\preds=0 : *b\npred=0 : *b\idom=0 : *b\order=-1 : *b\loopEnd=-1
  vscBlkCount=vscBlkCount+1
  ProcedureReturn vscBlkCount-1
EndProcedure

; --- instructions ---------------------------------------------------------
; A new instruction with n operand places, not yet in a block.
Procedure.i vscRaw(op.i,n.i,imm.i,p.i,q.i)
  Protected i.i=vscInsCount,*d.VscIns
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If i>=vscInsMax : vscFail(#VSC_ERR_MEMORY,0,"the shader has more instructions than the compiler's working memory holds") : ProcedureReturn 0 : EndIf
  *d=vscInsAt(i)
  *d\op=op : *d\n=n : *d\imm=imm : *d\p=p : *d\q=q : *d\blk=0 : *d\nxt=0 : *d\prv=0 : *d\aux=0
  *d\o=0 : If n>0 : *d\o=vscPoolGet(n) : EndIf
  vscInsCount=i+1
  ProcedureReturn i
EndProcedure

Procedure vscAppend(i.i,block.i)
  Protected *d.VscIns=vscInsAt(i),*b.VscBlk=vscBlkAt(block)
  *d\blk=block : *d\nxt=0 : *d\prv=*b\last
  If *b\last<>0
    *d=vscInsAt(*b\last) : *d\nxt=i
  Else
    *b\first=i
  EndIf
  *b\last=i
EndProcedure

; Put i in front of instruction before, which is in a block.
Procedure vscInsertBefore(i.i,before.i)
  Protected *d.VscIns=vscInsAt(i),*x.VscIns=vscInsAt(before),*y.VscIns,*b.VscBlk=vscBlkAt(*x\blk)
  *d\blk=*x\blk : *d\nxt=before : *d\prv=*x\prv
  If *x\prv<>0 : *y=vscInsAt(*x\prv) : *y\nxt=i : Else : *b\first=i : EndIf
  *x\prv=i
EndProcedure

Procedure vscInsertAfter(i.i,behind.i)
  Protected *x.VscIns=vscInsAt(behind),n.i=*x\nxt
  If n<>0 : vscInsertBefore(i,n) : Else : vscAppend(i,*x\blk) : EndIf
EndProcedure
; Take i out of its block and leave it whole.
Procedure vscDetach(i.i)
  Protected *d.VscIns=vscInsAt(i),*x.VscIns,*b.VscBlk=vscBlkAt(*d\blk)
  If *d\prv<>0 : *x=vscInsAt(*d\prv) : *x\nxt=*d\nxt : Else : *b\first=*d\nxt : EndIf
  If *d\nxt<>0 : *x=vscInsAt(*d\nxt) : *x\prv=*d\prv : Else : *b\last=*d\prv : EndIf
  *d\nxt=0 : *d\prv=0
EndProcedure

Procedure vscUnlink(i.i)
  Protected *d.VscIns=vscInsAt(i),*x.VscIns,*b.VscBlk=vscBlkAt(*d\blk)
  If *d\prv<>0 : *x=vscInsAt(*d\prv) : *x\nxt=*d\nxt : Else : *b\first=*d\nxt : EndIf
  If *d\nxt<>0 : *x=vscInsAt(*d\nxt) : *x\prv=*d\prv : Else : *b\last=*d\prv : EndIf
  *d\op=#VSC_NOP : *d\n=0 : *d\p=0 : *d\nxt=0 : *d\prv=0
EndProcedure

; One constant a value. Constants stand in no block.
Procedure.i vscConst(value.i)
  Protected v.i=value&$FFFFFFFF,h.i=((v>>20)!(v>>10)!v)&1023,i.i,*d.VscIns
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  i=PeekL(vscConstHash+h*4)
  While i<>0
    *d=vscInsAt(i)
    If (*d\imm&$FFFFFFFF)=v : ProcedureReturn i : EndIf
    i=*d\aux
  Wend
  i=vscRaw(#VSC_CONST,0,v,0,0) : If i=0 : ProcedureReturn 0 : EndIf
  *d=vscInsAt(i) : *d\aux=PeekL(vscConstHash+h*4) : PokeL(vscConstHash+h*4,i)
  ProcedureReturn i
EndProcedure
Procedure.i vscIsConst(i.i)
  Protected *d.VscIns=vscInsAt(i)
  ProcedureReturn Bool(i<>0 And *d\op=#VSC_CONST)
EndProcedure
Procedure.i vscConstValue(i.i)
  Protected *d.VscIns=vscInsAt(i)
  ProcedureReturn *d\imm&$FFFFFFFF
EndProcedure

; --- folding --------------------------------------------------------------
Procedure.i vscSigned(v.i)
  v=v&$FFFFFFFF
  If v>$7FFFFFFF : v=v-$100000000 : EndIf
  ProcedureReturn v
EndProcedure
; 1 for a number that every chip computes alike: zero, or neither tiny, infinite nor NaN.
Procedure.i vscPlainFloat(v.i)
  Protected e.i=(v>>23)&255
  ProcedureReturn Bool((v&$7FFFFFFF)=0 Or (e<>0 And e<>255))
EndProcedure

Global vscFoldTo.i
Structure VscFloat Align #PB_Structure_AlignC
  f.f
EndStructure
; The value of op over plain numbers in vscFoldTo, or 0 when it has to stay.
Procedure.i vscFold(op.i,x.i,y.i,z.i)
  Protected r.i,sx.i=vscSigned(x),sy.i=vscSigned(y),a.f,b.f,c.f,t.l,n.i,*bits.VscFloat=@t
  If (op>=#VSC_FADD And op<=#VSC_FMAX) Or (op>=#VSC_FEQ And op<=#VSC_FGE)
    If vscPlainFloat(x)=0 Or vscPlainFloat(y)=0 : ProcedureReturn 0 : EndIf
    t=sx : a=*bits\f : t=sy : b=*bits\f
  EndIf
  Select op
    Case #VSC_IADD : r=x+y
    Case #VSC_ISUB : r=x-y
    Case #VSC_IMUL : r=x*y
    Case #VSC_AND : r=x&y
    Case #VSC_OR : r=x|y
    Case #VSC_XOR : r=x!y
    Case #VSC_NOT : r=~x
    Case #VSC_INEG : r=-x
    Case #VSC_SHL : r=x<<(y&31)
    Case #VSC_SHR : r=x>>(y&31)
    Case #VSC_ASR : r=sx>>(y&31)
    Case #VSC_IMIN : If sx<sy : r=x : Else : r=y : EndIf
    Case #VSC_IMAX : If sx>sy : r=x : Else : r=y : EndIf
    Case #VSC_UMIN : If x<y : r=x : Else : r=y : EndIf
    Case #VSC_UMAX : If x>y : r=x : Else : r=y : EndIf
    Case #VSC_UMUL24 : r=(x&$FFFFFF)*(y&$FFFFFF)
    Case #VSC_CLZ
      r=32 : n=x : While n<>0 : n=n>>1 : r=r-1 : Wend
    Case #VSC_IEQ : r=-Bool(x=y)
    Case #VSC_INE : r=-Bool(x<>y)
    Case #VSC_ILT : r=-Bool(sx<sy)
    Case #VSC_IGE : r=-Bool(sx>=sy)
    Case #VSC_ULT : r=-Bool(x<y)
    Case #VSC_UGE : r=-Bool(x>=y)
    Case #VSC_SEL : If x<>0 : r=y : Else : r=z : EndIf
    Case #VSC_FNEG : r=x!$80000000
    Case #VSC_FABS : r=x&$7FFFFFFF
    Case #VSC_FEQ : r=-Bool(a=b)
    Case #VSC_FNE : r=-Bool(a<>b)
    Case #VSC_FLT : r=-Bool(a<b)
    Case #VSC_FGE : r=-Bool(a>=b)
    Case #VSC_FADD,#VSC_FSUB,#VSC_FMUL
      If op=#VSC_FADD : c=a+b : ElseIf op=#VSC_FSUB : c=a-b : Else : c=a*b : EndIf
      *bits\f=c : r=t
      ; A result that left the plain numbers is left to the chip.
      If vscPlainFloat(r&$FFFFFFFF)=0 : ProcedureReturn 0 : EndIf
      If (r&$7FFFFFFF)=0 And op=#VSC_FMUL And (x&$7FFFFFFF)<>0 And (y&$7FFFFFFF)<>0 : ProcedureReturn 0 : EndIf
    Default : ProcedureReturn 0
  EndSelect
  vscFoldTo=r&$FFFFFFFF
  ProcedureReturn 1
EndProcedure

; 1 for an operation that only depends on its operands and has no effect.
Procedure.i vscPure(op.i)
  If op>=#VSC_IADD And op<=#VSC_SEL And op<>#VSC_FDX And op<>#VSC_FDY : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(op=#VSC_UNIF Or op=#VSC_BUILTIN)
EndProcedure

; What op(a,b,c) is without computing it, or 0. Sees constants and identities.
Procedure.i vscSimplify(op.i,n.i,a.i,b.i,c.i)
  Protected ca.i,cb.i,cc.i,x.i,y.i,z.i,*d.VscIns
  If n>0 : ca=vscIsConst(a) : If ca : x=vscConstValue(a) : EndIf : EndIf
  If n>1 : cb=vscIsConst(b) : If cb : y=vscConstValue(b) : EndIf : EndIf
  If n>2 : cc=vscIsConst(c) : If cc : z=vscConstValue(c) : EndIf : EndIf
  If ca And (n<2 Or cb) And (n<3 Or cc)
    If vscFold(op,x,y,z) : ProcedureReturn vscConst(vscFoldTo) : EndIf
  EndIf
  Select op
    Case #VSC_IADD
      If ca And x=0 : ProcedureReturn b : EndIf
      If cb And y=0 : ProcedureReturn a : EndIf
    Case #VSC_ISUB
      If cb And y=0 : ProcedureReturn a : EndIf
      If a=b : ProcedureReturn vscConst(0) : EndIf
    Case #VSC_IMUL
      If (ca And x=0) Or (cb And y=0) : ProcedureReturn vscConst(0) : EndIf
      If ca And x=1 : ProcedureReturn b : EndIf
      If cb And y=1 : ProcedureReturn a : EndIf
    Case #VSC_AND
      If (ca And x=0) Or (cb And y=0) : ProcedureReturn vscConst(0) : EndIf
      If ca And x=$FFFFFFFF : ProcedureReturn b : EndIf
      If (cb And y=$FFFFFFFF) Or a=b : ProcedureReturn a : EndIf
    Case #VSC_OR
      If (ca And x=$FFFFFFFF) Or (cb And y=$FFFFFFFF) : ProcedureReturn vscConst(-1) : EndIf
      If ca And x=0 : ProcedureReturn b : EndIf
      If (cb And y=0) Or a=b : ProcedureReturn a : EndIf
    Case #VSC_XOR
      If ca And x=0 : ProcedureReturn b : EndIf
      If cb And y=0 : ProcedureReturn a : EndIf
      If a=b : ProcedureReturn vscConst(0) : EndIf
    Case #VSC_SHL,#VSC_SHR,#VSC_ASR
      If cb And (y&31)=0 : ProcedureReturn a : EndIf
    Case #VSC_NOT,#VSC_FNEG,#VSC_INEG
      *d=vscInsAt(a) : If *d\op=op : ProcedureReturn vscArg(a,0) : EndIf
    Case #VSC_FMUL
      If ca And x=$3F800000 : ProcedureReturn b : EndIf
      If cb And y=$3F800000 : ProcedureReturn a : EndIf
    Case #VSC_SEL
      If b=c : ProcedureReturn b : EndIf
      If ca : If x<>0 : ProcedureReturn b : EndIf : ProcedureReturn c : EndIf
      If cb And cc And y=$FFFFFFFF And z=0 : ProcedureReturn a : EndIf
    Case #VSC_IEQ,#VSC_IGE,#VSC_UGE
      If a=b : ProcedureReturn vscConst(-1) : EndIf
    Case #VSC_INE,#VSC_ILT,#VSC_ULT
      If a=b : ProcedureReturn vscConst(0) : EndIf
    Case #VSC_IMIN,#VSC_IMAX,#VSC_UMIN,#VSC_UMAX,#VSC_FMIN,#VSC_FMAX
      If a=b : ProcedureReturn a : EndIf
  EndSelect
  ProcedureReturn 0
EndProcedure

; Add an instruction to the current block.
Procedure.i vscEmit(op.i,n.i,a.i,b.i,c.i,imm.i,p.i,q.i)
  Protected i.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  If (n>0 And a=0) Or (n>1 And b=0) Or (n>2 And c=0) : vscFail(#VSC_ERR_INTERNAL,op,"an instruction got no value for an operand") : ProcedureReturn 0 : EndIf
  i=vscRaw(op,n,imm,p,q) : If i=0 : ProcedureReturn 0 : EndIf
  If n>0 : vscPSet(vscPoolTop-n,a) : EndIf
  If n>1 : vscPSet(vscPoolTop-n+1,b) : EndIf
  If n>2 : vscPSet(vscPoolTop-n+2,c) : EndIf
  vscAppend(i,vscCur)
  ProcedureReturn i
EndProcedure
; What the stage hands a shader is read in the first block, whoever asks for it.
Procedure.i vscBuiltin(which.i,component.i)
  Protected here.i=vscCur,i.i
  vscCur=1 : i=vscEmit(#VSC_BUILTIN,0,0,0,0,which,component,0) : vscCur=here
  ProcedureReturn i
EndProcedure
Procedure.i vsc1(op.i,a.i)
  Protected s.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  s=vscSimplify(op,1,a,0,0) : If s<>0 : ProcedureReturn s : EndIf
  ProcedureReturn vscEmit(op,1,a,0,0,0,0,0)
EndProcedure
Procedure.i vsc2(op.i,a.i,b.i)
  Protected s.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  s=vscSimplify(op,2,a,b,0) : If s<>0 : ProcedureReturn s : EndIf
  ProcedureReturn vscEmit(op,2,a,b,0,0,0,0)
EndProcedure
Procedure.i vscSel(c.i,a.i,b.i)
  Protected s.i
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  s=vscSimplify(#VSC_SEL,3,c,a,b) : If s<>0 : ProcedureReturn s : EndIf
  ProcedureReturn vscEmit(#VSC_SEL,3,c,a,b,0,0,0)
EndProcedure
Procedure.i vscF(bits.i)
  ProcedureReturn vscConst(bits)
EndProcedure
Procedure.i vscUnif(kind.i,p.i,q.i)
  ProcedureReturn vscEmit(#VSC_UNIF,0,0,0,0,kind,p,q)
EndProcedure

; Close the current block.
Procedure vscGo(target.i)
  Protected *b.VscBlk=vscBlkAt(vscCur)
  *b\cond=0 : *b\yes=target : *b\no=0
EndProcedure
Procedure vscGoIf(cond.i,yes.i,no.i)
  Protected *b.VscBlk=vscBlkAt(vscCur)
  If vscErr<>0 : ProcedureReturn : EndIf
  If yes=no : vscGo(yes) : ProcedureReturn : EndIf
  If vscIsConst(cond)
    If vscConstValue(cond)<>0 : vscGo(yes) : Else : vscGo(no) : EndIf
    ProcedureReturn
  EndIf
  *b\cond=cond : *b\yes=yes : *b\no=no
EndProcedure
