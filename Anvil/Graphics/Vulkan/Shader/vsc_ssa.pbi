; Block order, values instead of slots, and what can be left out.
; SPDX-License-Identifier: MIT

Global vscOrd.i,vscOrdCount.i     ; the blocks in their final order

Procedure.i vscL(base.i,i.i)
  ProcedureReturn PeekL(base+i*4)
EndProcedure

; --- order --------------------------------------------------------------------
; Reverse postorder that goes to the merge block first and the continue block
; second. So a loop is one unbroken run that ends with its jump back, and
; every other branch goes forward.
Procedure.i vscOrder()
  Protected stack.i,step_.i,seen.i,top.i,b.i,n.i,k.i,*blk.VscBlk,*s.VscBlk,post.i
  stack=vscAlloc(vscBlkCount*4) : step_=vscAlloc(vscBlkCount*4) : seen=vscAlloc(vscBlkCount*4) : post=vscAlloc(vscBlkCount*4)
  vscOrd=vscAlloc(vscBlkCount*4) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  ; What a branch can reach at all: bit 0 of seen.
  top=1 : PokeL(stack,1) : PokeL(seen+4,1)
  While top>0
    top=top-1 : *blk=vscBlkAt(vscL(stack,top))
    For k=0 To 1
      n=*blk\yes : If k : n=*blk\no : EndIf
      If n<>0 And vscL(seen,n)=0 : PokeL(seen+n*4,1) : PokeL(stack+top*4,n) : top=top+1 : EndIf
    Next
  Wend
  n=0 : PokeL(stack,1) : PokeL(seen+4,3) : top=1
  While top>0
    b=vscL(stack,top-1) : *blk=vscBlkAt(b) : k=vscL(step_,b)
    If k>3
      PokeL(post+n*4,b) : n=n+1 : top=top-1 : Continue
    EndIf
    PokeL(step_+b*4,k+1)
    Select k
      Case 0 : k=*blk\merge
      Case 1 : k=*blk\cont
      Case 2 : k=*blk\no
      Default : k=*blk\yes
    EndSelect
    If k<>0 And vscL(seen,k)=1 : PokeL(seen+k*4,3) : PokeL(stack+top*4,k) : top=top+1 : EndIf
  Wend
  For k=1 To vscBlkCount-1 : *blk=vscBlkAt(k) : *blk\order=-1 : *blk\loopEnd=-1 : *blk\npred=0 : Next
  vscOrdCount=n
  For k=0 To n-1 : b=vscL(post,n-1-k) : PokeL(vscOrd+k*4,b) : *blk=vscBlkAt(b) : *blk\order=k : Next
  ProcedureReturn 1
EndProcedure

; Who leads to each block, and where loops end.
Procedure.i vscPredecessors()
  Protected k.i,j.i,b.i,n.i,*blk.VscBlk,*s.VscBlk
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : *blk\npred=0 : *blk\loopEnd=-1
  Next
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k))
    If *blk\yes : *s=vscBlkAt(*blk\yes) : *s\npred=*s\npred+1 : EndIf
    If *blk\no : *s=vscBlkAt(*blk\no) : *s\npred=*s\npred+1 : EndIf
  Next
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : *blk\preds=vscPoolGet(*blk\npred) : *blk\npred=0
  Next
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  For k=0 To vscOrdCount-1
    b=vscL(vscOrd,k) : *blk=vscBlkAt(b)
    For j=0 To 1
      n=*blk\yes : If j : n=*blk\no : EndIf
      If n<>0
        *s=vscBlkAt(n) : vscPSet(*s\preds+*s\npred,b) : *s\npred=*s\npred+1
        If *s\order<=k And *s\loopEnd<k : *s\loopEnd=k : EndIf
      EndIf
    Next
  Next
  ProcedureReturn 1
EndProcedure

; The nearest block every way to a block goes through (Cooper, Harvey, Kennedy).
Procedure.i vscDominators()
  Protected k.i,j.i,a.i,c.i,d.i,changed.i,*blk.VscBlk,*x.VscBlk
  For k=0 To vscOrdCount-1 : *blk=vscBlkAt(vscL(vscOrd,k)) : *blk\idom=-1 : Next
  *blk=vscBlkAt(vscL(vscOrd,0)) : *blk\idom=0
  Repeat
    changed=0
    For k=1 To vscOrdCount-1
      *blk=vscBlkAt(vscL(vscOrd,k)) : d=-1
      For j=0 To *blk\npred-1
        *x=vscBlkAt(vscP(*blk\preds+j)) : a=*x\order
        If *x\idom<0 : Continue : EndIf
        If d<0 : d=a : Continue : EndIf
        c=d
        While a<>c
          If a>c : *x=vscBlkAt(vscL(vscOrd,a)) : a=*x\idom : Else : *x=vscBlkAt(vscL(vscOrd,c)) : c=*x\idom : EndIf
        Wend
        d=a
      Next
      If *blk\idom<>d : *blk\idom=d : changed=1 : EndIf
    Next
  Until changed=0
  ; A jump back has to go to a block that every way into the loop passes.
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k))
    For j=0 To *blk\npred-1
      *x=vscBlkAt(vscP(*blk\preds+j)) : a=*x\order
      If a>=k
        While a>k : *x=vscBlkAt(vscL(vscOrd,a)) : a=*x\idom : Wend
        If a<>k : vscFail(#VSC_ERR_MODULE,0,"the shader jumps into a loop past its first block") : ProcedureReturn 0 : EndIf
      EndIf
    Next
  Next
  ProcedureReturn 1
EndProcedure
Procedure.i vscDominates(a.i,b.i)               ; blocks
  Protected *abl.VscBlk=vscBlkAt(a),*blk.VscBlk=vscBlkAt(b),k.i=*blk\order
  While k>*abl\order : *blk=vscBlkAt(vscL(vscOrd,k)) : k=*blk\idom : Wend
  ProcedureReturn Bool(k=*abl\order)
EndProcedure

; --- replacing --------------------------------------------------------------------
; An instruction that is gone names in p what stands for it.
Procedure.i vscFind(i.i)
  Protected r.i=i,*d.VscIns=vscInsAt(i),n.i
  While *d\op=#VSC_NOP And *d\p<>0 : r=*d\p : *d=vscInsAt(r) : Wend
  While i<>r : *d=vscInsAt(i) : n=*d\p : *d\p=r : i=n : Wend
  ProcedureReturn r
EndProcedure
Procedure vscReplace(i.i,by.i)
  Protected *d.VscIns=vscInsAt(i)
  vscUnlink(i) : *d\p=by
EndProcedure

; --- slots to values ----------------------------------------------------------------
Procedure.i vscSlotsToValues()
  Protected head.i,tail.i,k.i,b.i,i.i,s.i,n.i,cur.i,j.i,p.i,top.i,first.i,last.i,nxt.i
  Protected up.i,def.i,live.i,outv.i,work.i,phis.i,phi.i,undefined.i,*blk.VscBlk,*d.VscIns,*x.VscBlk
  head=vscAlloc((vscSlotCount+1)*4) : tail=vscAlloc((vscSlotCount+1)*4)
  up=vscAlloc(vscOrdCount*4) : def=vscAlloc(vscOrdCount*4) : live=vscAlloc(vscOrdCount*4) : outv=vscAlloc(vscOrdCount*4)
  work=vscAlloc(vscOrdCount*4) : undefined=vscConst(0) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  ; Every slot's loads and stores in order, chained by aux.
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i)
      If *d\op=#VSC_LDS Or *d\op=#VSC_STS
        s=*d\imm : *d\aux=0
        If vscL(tail,s)=0 : PokeL(head+s*4,i) : Else : *d=vscInsAt(vscL(tail,s)) : *d\aux=i : EndIf
        PokeL(tail+s*4,i) : *d=vscInsAt(i)
      EndIf
      i=*d\nxt
    Wend
  Next
  For s=0 To vscSlotCount-1
    i=vscL(head,s) : If i=0 : Continue : EndIf
    ; Which blocks read it before they write it, and which write it.
    top=0 : first=vscOrdCount : last=-1
    While i<>0
      *d=vscInsAt(i) : *blk=vscBlkAt(*d\blk) : k=*blk\order
      If *d\op=#VSC_LDS
        If vscL(def,k)=0 And vscL(up,k)=0 : PokeL(up+k*4,1) : PokeL(live+k*4,1) : PokeL(work+top*4,k) : top=top+1 : EndIf
      Else
        PokeL(def+k*4,1)
      EndIf
      If k<first : first=k : EndIf : If k>last : last=k : EndIf
      i=*d\aux
    Wend
    ; Where its value on entry is still wanted.
    While top>0
      top=top-1 : k=vscL(work,top) : *blk=vscBlkAt(vscL(vscOrd,k)) : If k<first : first=k : EndIf : If k>last : last=k : EndIf
      For j=0 To *blk\npred-1
        *x=vscBlkAt(vscP(*blk\preds+j)) : p=*x\order : If p<first : first=p : EndIf : If p>last : last=p : EndIf
        If vscL(def,p)=0 And vscL(live,p)=0 : PokeL(live+p*4,1) : PokeL(work+top*4,p) : top=top+1 : EndIf
      Next
    Wend
    phis=0 : i=vscL(head,s)
    For k=first To last
      b=vscL(vscOrd,k) : *blk=vscBlkAt(b) : cur=0
      If vscL(live,k)
        cur=undefined
        If *blk\npred=1
          *x=vscBlkAt(vscP(*blk\preds)) : If *x\order<k : cur=vscL(outv,*x\order) : EndIf
          If cur=0 : cur=undefined : EndIf
        ElseIf *blk\npred>1
          cur=vscRaw(#VSC_PHI,*blk\npred,0,0,0) : If cur=0 : ProcedureReturn 0 : EndIf
          If *blk\first<>0 : vscInsertBefore(cur,*blk\first) : Else : vscAppend(cur,b) : EndIf
          *d=vscInsAt(cur) : *d\aux=phis : phis=cur
        EndIf
      EndIf
      While i<>0
        *d=vscInsAt(i) : If *d\blk<>b : Break : EndIf
        nxt=*d\aux
        If *d\op=#VSC_LDS
          If cur=0 : cur=undefined : EndIf
          vscReplace(i,cur)
        Else
          cur=vscFind(vscArg(i,0)) : vscUnlink(i)
        EndIf
        i=nxt
      Wend
      PokeL(outv+k*4,cur)
    Next
    ; Now every block's last value is known, those behind a jump back too.
    phi=phis
    While phi<>0
      *d=vscInsAt(phi) : *blk=vscBlkAt(*d\blk)
      For j=0 To *blk\npred-1
        *x=vscBlkAt(vscP(*blk\preds+j)) : cur=vscL(outv,*x\order) : If cur=0 : cur=undefined : EndIf
        vscPSet(*d\o+j,cur)
      Next
      phi=*d\aux : *d\aux=0
    Wend
    For k=first To last : PokeL(up+k*4,0) : PokeL(def+k*4,0) : PokeL(live+k*4,0) : PokeL(outv+k*4,0) : Next
  Next
  ProcedureReturn Bool(vscErr=0)
EndProcedure

; --- simplify ------------------------------------------------------------------------
Procedure.i vscCommutes(op.i)
  Select op
    Case #VSC_IADD,#VSC_IMUL,#VSC_AND,#VSC_OR,#VSC_XOR,#VSC_IMIN,#VSC_IMAX,#VSC_UMIN,#VSC_UMAX,#VSC_UMUL24,#VSC_FADD,#VSC_FMUL,#VSC_IEQ,#VSC_INE,#VSC_FEQ,#VSC_FNE : ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure
; An instruction that may stand for a later equal one.
Procedure.i vscShareable(*d.VscIns)
  If vscPure(*d\op) Or *d\op=#VSC_RES Or *d\op=#VSC_INPUT Or *d\op=#VSC_FDX Or *d\op=#VSC_FDY : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(*d\op=#VSC_LOAD And (*d\imm&#VSC_MEM_READONLY))
EndProcedure

Procedure.i vscSimplifyAll()
  Protected heads.i,k.i,i.i,nxt.i,j.i,h.i,a.i,b.i,c.i,same.i,changed.i,round.i,fold.i
  Protected *blk.VscBlk,*d.VscIns,*e.VscIns
  heads=vscAlloc(4096*4) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  Repeat
    changed=0 : round=round+1
    For k=0 To 4095 : PokeL(heads+k*4,0) : Next
    For k=0 To vscOrdCount-1
      *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
      While i<>0
        *d=vscInsAt(i) : nxt=*d\nxt
        For j=0 To *d\n-1 : vscPSet(*d\o+j,vscFind(vscP(*d\o+j))) : Next
        If *d\op=#VSC_PHI
          ; A phi that has one value besides itself chooses nothing.
          same=0
          For j=0 To *d\n-1
            a=vscP(*d\o+j)
            If a=i Or a=same : Continue : EndIf
            If same<>0 : same=-1 : Break : EndIf
            same=a
          Next
          If same=0 : same=vscConst(0) : EndIf
          If same>0 : vscReplace(i,same) : changed=1 : EndIf
        ElseIf vscShareable(*d)
          a=0 : b=0 : c=0
          If *d\n>0 : a=vscP(*d\o) : EndIf : If *d\n>1 : b=vscP(*d\o+1) : EndIf : If *d\n>2 : c=vscP(*d\o+2) : EndIf
          If vscPure(*d\op) And *d\n>0
            j=vscSimplify(*d\op,*d\n,a,b,c)
            If vscErr<>0 : ProcedureReturn 0 : EndIf
            If j<>0 : vscReplace(i,vscFind(j)) : changed=1 : i=nxt : Continue : EndIf
          EndIf
          If a>b And vscCommutes(*d\op) : vscPSet(*d\o,b) : vscPSet(*d\o+1,a) : j=a : a=b : b=j : EndIf
          h=(*d\op*31+*d\imm*17+*d\p*13+*d\q*7+a*5+b*3+c)&4095
          j=vscL(heads,h)
          While j<>0
            *e=vscInsAt(j)
            If *e\op=*d\op And *e\imm=*d\imm And *e\p=*d\p And *e\q=*d\q And *e\n=*d\n
              If (*d\n<1 Or vscP(*e\o)=a) And (*d\n<2 Or vscP(*e\o+1)=b) And (*d\n<3 Or vscP(*e\o+2)=c)
                If vscDominates(*e\blk,*d\blk) : Break : EndIf
              EndIf
            EndIf
            j=*e\aux
          Wend
          If j<>0
            vscReplace(i,j) : changed=1
          Else
            *d\aux=vscL(heads,h) : PokeL(heads+h*4,i)
          EndIf
        EndIf
        i=nxt
      Wend
      If *blk\cond
        *blk\cond=vscFind(*blk\cond)
        If vscIsConst(*blk\cond)
          If vscConstValue(*blk\cond)=0 : *blk\yes=*blk\no : EndIf
          *blk\cond=0 : *blk\no=0 : fold=1
        EndIf
      EndIf
    Next
  Until changed=0 Or round>=8 Or vscErr<>0
  ProcedureReturn 1+fold
EndProcedure

; After branches became plain: order anew, and drop phi operands of ways that are gone.
Procedure.i vscReorder()
  Protected k.i,j.i,m.i,i.i,p.i,had.i,hadCount.i,*blk.VscBlk,*d.VscIns,old.i,oldCount.i
  old=vscOrd : oldCount=vscOrdCount
  ; Remember the ways of before in idom's and aux's place: a copy of preds and npred.
  had=vscAlloc(vscBlkCount*8) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  For k=0 To oldCount-1
    j=vscL(old,k) : *blk=vscBlkAt(j) : PokeL(had+j*8,*blk\preds) : PokeL(had+j*8+4,*blk\npred)
  Next
  If vscOrder()=0 Or vscPredecessors()=0 Or vscDominators()=0 : ProcedureReturn 0 : EndIf
  For k=0 To vscOrdCount-1
    j=vscL(vscOrd,k) : *blk=vscBlkAt(j) : hadCount=PeekL(had+j*8+4)
    i=*blk\first
    While i<>0
      *d=vscInsAt(i) : If *d\op<>#VSC_PHI : Break : EndIf
      ; Both lists name the ways in the order of their blocks; find each by name.
      m=vscPoolGet(*blk\npred) : If vscErr<>0 : ProcedureReturn 0 : EndIf
      For j=0 To *blk\npred-1
        For p=0 To hadCount-1
          If vscP(PeekL(had+vscL(vscOrd,k)*8)+p)=vscP(*blk\preds+j) : vscPSet(m+j,vscP(*d\o+p)) : Break : EndIf
        Next
      Next
      *d\o=m : *d\n=*blk\npred
      i=*d\nxt
    Wend
  Next
  ProcedureReturn 1
EndProcedure

; Neighbors in the order that simply follow one another become one block. Only
; neighbors: what stands behind a loop must not move into it. The ways into the
; other blocks keep their places, because phis name them by place.
Procedure.i vscJoinBlocks()
  Protected k.i,j.i,n.i,i.i,a.i,b.i,*blk.VscBlk,*s.VscBlk,*t.VscBlk,*d.VscIns,*x.VscIns
  k=0
  While k<vscOrdCount
    b=vscL(vscOrd,k) : If b=0 : k=k+1 : Continue : EndIf
    *blk=vscBlkAt(b) : a=*blk\yes : n=k+1
    While n<vscOrdCount And vscL(vscOrd,n)=0 : n=n+1 : Wend
    If a=0 Or *blk\cond<>0 Or n>=vscOrdCount : k=k+1 : Continue : EndIf
    *s=vscBlkAt(a) : If vscL(vscOrd,n)<>a Or *s\npred<>1 : k=k+1 : Continue : EndIf
    i=*s\first
    While i<>0 : *d=vscInsAt(i) : *d\blk=b : i=*d\nxt : Wend
    If *s\first<>0
      *d=vscInsAt(*s\first) : *d\prv=*blk\last
      If *blk\last<>0 : *x=vscInsAt(*blk\last) : *x\nxt=*s\first : Else : *blk\first=*s\first : EndIf
      *blk\last=*s\last
    EndIf
    For j=0 To 1
      i=*s\yes : If j : i=*s\no : EndIf
      If i<>0
        *t=vscBlkAt(i) : For i=0 To *t\npred-1 : If vscP(*t\preds+i)=a : vscPSet(*t\preds+i,b) : EndIf : Next
      EndIf
    Next
    *blk\yes=*s\yes : *blk\no=*s\no : *blk\cond=*s\cond : *s\order=-1 : PokeL(vscOrd+n*4,0)
  Wend
  n=0
  For k=0 To vscOrdCount-1
    b=vscL(vscOrd,k) : If b<>0 : PokeL(vscOrd+n*4,b) : *blk=vscBlkAt(b) : *blk\order=n : *blk\loopEnd=-1 : n=n+1 : EndIf
  Next
  vscOrdCount=n
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k))
    For j=0 To *blk\npred-1
      *t=vscBlkAt(vscP(*blk\preds+j)) : If *t\order>=k And *t\order>*blk\loopEnd : *blk\loopEnd=*t\order : EndIf
    Next
  Next
  ProcedureReturn 1
EndProcedure

; Keep what has an effect, and what that needs.
Procedure.i vscDropDead()
  Protected live.i,work.i,top.i,k.i,i.i,j.i,a.i,nxt.i,*blk.VscBlk,*d.VscIns
  live=vscAlloc(vscInsCount) : work=vscAlloc(vscInsCount*4) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i)
      Select *d\op
        Case #VSC_STORE,#VSC_ATOM,#VSC_BARRIER,#VSC_MEMWAIT,#VSC_OUTPUT,#VSC_OUTBUILTIN,#VSC_KILL,#VSC_IMGST,#VSC_IMGATOM,#VSC_VPMOUT,#VSC_COVER,#VSC_TLBZ,#VSC_TLBC
          PokeA(live+i,1) : PokeL(work+top*4,i) : top=top+1
      EndSelect
      i=*d\nxt
    Wend
    If *blk\cond
      *blk\cond=vscFind(*blk\cond)
      If PeekA(live+*blk\cond)=0 : PokeA(live+*blk\cond,1) : PokeL(work+top*4,*blk\cond) : top=top+1 : EndIf
    EndIf
  Next
  While top>0
    top=top-1 : *d=vscInsAt(vscL(work,top))
    For j=0 To *d\n-1
      a=vscFind(vscP(*d\o+j)) : vscPSet(*d\o+j,a)
      If PeekA(live+a)=0 : PokeA(live+a,1) : PokeL(work+top*4,a) : top=top+1 : EndIf
    Next
  Wend
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : nxt=*d\nxt
      If PeekA(live+i)=0 : vscUnlink(i) : EndIf
      i=nxt
    Wend
  Next
  ProcedureReturn 1
EndProcedure

; A SPIR-V entry point as simplified scalar code, blocks in order. 1 when it worked;
; vscErr, vscErrText, vscErrId and vscErrOp say why not.
Procedure.i AnvilVscCompile(*code,bytes.i,stage.i,*entry)
  Protected r.i
  If vscReadModule(*code,bytes,stage,*entry)=0 : ProcedureReturn 0 : EndIf
  If vscTranslate()=0 : ProcedureReturn 0 : EndIf
  vscStageEnd() : If vscErr<>0 : ProcedureReturn 0 : EndIf
  If vscOrder()=0 Or vscPredecessors()=0 Or vscDominators()=0 : ProcedureReturn 0 : EndIf
  If vscSlotsToValues()=0 : ProcedureReturn 0 : EndIf
  Repeat
    r=vscSimplifyAll() : If r=0 Or vscErr<>0 : ProcedureReturn 0 : EndIf
    If r=2 : If vscReorder()=0 : ProcedureReturn 0 : EndIf : EndIf
  Until r=1
  If vscDropDead()=0 Or vscJoinBlocks()=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(vscErr=0)
EndProcedure
