; Scalar code into a program of the V3D 4.2 processor, 16 lanes at a time.
; SPDX-License-Identifier: MIT
;
; Every lane has a number in one register when the shader branches: 0 while it
; runs, else the block it waits for. A block that is jumped to starts by waking
; its lanes, and only the end of a loop really jumps back, while any lane waits
; for the loop's start. What others can see is written by running lanes alone.
; The instruction sequences for the special functions and the comparisons'
; flags are those of Mesa's nir_to_vir.c (MIT, licenses/Mesa-MIT.txt).

Global vsvUni.i,vsvUniCount.i,vsvUniRoom.i       ; the uniform recipe, and how many words it can have
Global vsvReg.i,vsvStart.i,vsvEnd.i,vsvPos.i     ; by instruction: register+1, first and last place, own place
Global vsvFlag.i                                 ; by instruction, bits #VSV_...
Global vsvBlockStart.i,vsvBlockEnd.i,vsvBlockIp.i,vsvBlockUni.i ; by order
Global vsvAll.i                                  ; every lane runs the block that is being written
Global vsvWaits.i                                ; the register of what lanes wait for, -1 without branches
Global vsvRegisters.i                            ; how many registers the program uses
Global vsvFour.i                                 ; four threads can share a processor: each has 32 registers
Global vsvPending.i                              ; words given to the memory unit and not waited for
Global vsvErr.i                                  ; the encoder's first refusal
Global vsvK.i                                    ; the block being made
Global vsvScratch.i,vsvSlots.i,vsvReloads.i      ; the scratch address, words of it a lane, first instruction made for it
Global vsvVictims.i,vsvVictimCount.i             ; what has to give up its register
Global vsvLimit.i=64                             ; registers a program may use; a check lowers it
#VSV_FUSED=1      ; a comparison made where it is used, as flags
#VSV_LEAVES=2     ; its value leaves a loop: written by running lanes only
#VSV_WAKE=1       ; by block: some lane may wait for it

; What the driver has to know about a vertex or fragment program.
Global vsvVary.i,vsvVaryCount.i                  ; fragment: its inputs in the order it takes them: place|interpolation<<16
Global Dim vsvAttr.a[32]                         ; vertex: how many numbers of the attribute at each location it reads
Global vsvReads.i                                ; vertex: 1 the instance, 2 the first instance, 4 the vertex number
Global vsvWritesDepth.i,vsvCovers.i,vsvStores.i  ; fragment: writes a depth, may drop samples, changes memory
Global vsvBlank.i                                ; writes a color nobody asked for, because it has to write something
Global vsvSingle.i                               ; vertex: never switches threads
Global vsvLast.i                                 ; the last switch is made: only results follow
Global vsvInputs.i                               ; vertex: words read from the vertex memory
Global Dim vsvSlot.i[32]
Global Dim vsvHold.i[3]                          ; until where registers 0 to 2 keep what the chip put there

; What an instruction reads, as the encoder wants it.
Global vsvMuxA.i,vsvMuxB.i,vsvRa.i,vsvRb.i,vsvImmOn.i,vsvImm.i
Global vsvPlain.i                                ; 1: no small number, the instruction has another signal

; --- emitting -------------------------------------------------------------------
Procedure vsvOut(rc.i)
  If rc<>0 And vsvErr=0
    vsvErr=rc
    If rc=#V3DQ_ERR_FULL : vscFail(#VSC_ERR_LIMIT,V3dQpuCount(),"the shader's program does not fit the space for it")
    Else : vscFail(#VSC_ERR_INTERNAL,rc*100-V3dQpuHazardName(),"the instruction encoder refused what the shader compiler made") : EndIf
  EndIf
EndProcedure
Procedure vsvUniAdd(kind.i,p.i,q.i)
  Protected *u.VscUniform=vsvUni+vsvUniCount*SizeOf(VscUniform)
  If vsvUniCount>=vsvUniRoom : vscFail(#VSC_ERR_LIMIT,vsvUniRoom,"the shader reads more uniform words than its program can have instructions") : ProcedureReturn : EndIf
  *u\kind=kind : *u\p=p : *u\q=q : vsvUniCount=vsvUniCount+1
EndProcedure
; A small number an instruction can carry itself: -16..15, or 2^-8..2^7.
Procedure.i vsvSmall(v.i)
  v=v&$FFFFFFFF
  If v<=15 Or v>=$FFFFFFF0 : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool((v&$7FFFFF)=0 And v>=$3B800000 And v<=$43000000)
EndProcedure
; One uniform word into accumulator r.
Procedure vsvLoadUniform(kind.i,p.i,q.i,r.i)
  vsvOut(V3dQpuNopSig(#V3DQ_SIG_LDUNIFRF,r,1)) : vsvUniAdd(kind,p,q)
EndProcedure
Procedure vsvLoadConst(value.i,r.i)
  vsvLoadUniform(#VSC_U_CONST,value,0,r)
EndProcedure

; Set the operand fields to read values a and b (b=0: one operand). Constants
; that are no small numbers and uniforms go through accumulators 3 and 4.
Procedure vsvRead(a.i,b.i)
  Protected k.i,v.i,mux.i,*d.VscIns,ra.i=-1,rb.i=-1,r.i
  vsvImmOn=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=0 : vsvMuxB=0
  For k=0 To 1
    v=a : If k : v=b : EndIf
    If v=0 : Continue : EndIf
    If k=1 And b=a : vsvMuxB=vsvMuxA : Continue : EndIf
    *d=vscInsAt(v)
    If *d\op=#VSC_CONST Or *d\op=#VSC_UNIF
      If *d\op=#VSC_CONST And vsvPlain=0 And vsvImmOn=0 And vsvSmall(*d\imm) And rb<0
        vsvImmOn=1 : vsvImm=*d\imm : rb=64 : mux=#V3DQ_MUX_B
      Else
        If *d\op=#VSC_CONST : vsvLoadConst(*d\imm,3+k) : Else : vsvLoadUniform(*d\imm,*d\p,*d\q,3+k) : EndIf
        mux=#V3DQ_MUX_R3+k
      EndIf
    Else
      r=vscL(vsvReg,v)-1
      If r<0 : vscFail(#VSC_ERR_INTERNAL,v,"a value has no register where it is read") : ProcedureReturn : EndIf
      If ra=r Or ra<0 : ra=r : mux=#V3DQ_MUX_A
      ElseIf rb<0 : rb=r : mux=#V3DQ_MUX_B
      Else : vscFail(#VSC_ERR_INTERNAL,v,"an instruction reads three registers") : ProcedureReturn : EndIf
    EndIf
    If k=0 : vsvMuxA=mux : Else : vsvMuxB=mux : EndIf
  Next
  If ra>=0 : vsvRa=ra : EndIf
  If rb>=0 And rb<64 : vsvRb=rb : EndIf
EndProcedure
Procedure vsvFinish()
  V3dQpuRaddr(vsvRa,vsvRb)
  If vsvImmOn : V3dQpuRaddr(vsvRa,0) : vsvOut(V3dQpuSmallImm(vsvImm)) : EndIf
  vsvOut(V3dQpuEmit())
EndProcedure
; An addition-unit or multiplication-unit operation on what vsvRead set.
Procedure vsvAdd(op.i,dst.i,magic.i,cond.i,push.i,update.i)
  V3dQpuReset() : V3dQpuAdd(op,dst,magic,vsvMuxA,vsvMuxB) : V3dQpuFlags(cond,0,push,0,update,0)
  vsvFinish()
EndProcedure
Procedure vsvMul(op.i,dst.i,magic.i)
  V3dQpuReset() : V3dQpuMul(op,dst,magic,vsvMuxA,vsvMuxB)
  vsvFinish()
EndProcedure
; Copy value v. The addition unit's OR of a thing with itself.
Procedure vsvMove(v.i,dst.i,magic.i,cond.i)
  vsvRead(v,0) : vsvMuxB=vsvMuxA : vsvAdd(#V3DQ_A_OR,dst,magic,cond,0,0)
EndProcedure
; Copy a register or accumulator (mux R0..R5, or 6 with register r).
Procedure vsvMoveRaw(mux.i,r.i,dst.i,magic.i,cond.i,push.i,update.i)
  vsvImmOn=0 : vsvRa=r : vsvRb=0 : vsvMuxA=mux : vsvMuxB=mux : vsvAdd(#V3DQ_A_OR,dst,magic,cond,push,update)
EndProcedure
Procedure vsvNops(n.i)
  While n>0 : vsvOut(V3dQpuNop()) : n=n-1 : Wend
EndProcedure

; --- lanes -------------------------------------------------------------------------
; Flag A: this lane runs.
Procedure vsvPushRunning()
  vsvMoveRaw(#V3DQ_MUX_A,vsvWaits,#V3DQ_WADDR_NOP,1,0,#V3DQ_PF_PUSHZ,0)
EndProcedure
; Flag A: this lane waits for block order k.
Procedure vsvPushWaiting(k.i)
  vsvImmOn=0 : vsvRa=vsvWaits : vsvRb=0 : vsvMuxA=#V3DQ_MUX_A
  If k+1<=15 : vsvImmOn=1 : vsvImm=k+1 : vsvMuxB=#V3DQ_MUX_B : Else : vsvLoadConst(k+1,3) : vsvMuxB=#V3DQ_MUX_R3 : EndIf
  vsvAdd(#V3DQ_A_XOR,#V3DQ_WADDR_NOP,1,0,#V3DQ_PF_PUSHZ,0)
EndProcedure
; The lanes with flag A set now wait for block order k (-1: run).
Procedure vsvWaitFor(k.i,cond.i)
  vsvImmOn=0 : vsvRa=0 : vsvRb=0
  If k+1<=15 : vsvImmOn=1 : vsvImm=k+1 : vsvMuxA=#V3DQ_MUX_B : Else : vsvLoadConst(k+1,3) : vsvMuxA=#V3DQ_MUX_R3 : EndIf
  vsvMuxB=vsvMuxA : vsvAdd(#V3DQ_A_OR,vsvWaits,0,cond,0,0)
EndProcedure
; The condition a write needs that only running lanes make, 0 where all run.
Procedure.i vsvRunning()
  If vsvWaits<0 Or vsvAll : ProcedureReturn 0 : EndIf
  vsvPushRunning()
  ProcedureReturn #V3DQ_COND_IFA
EndProcedure

; --- comparisons ----------------------------------------------------------------------
Procedure.i vsvIsCompare(op.i)
  ProcedureReturn Bool(op>=#VSC_FEQ And op<=#VSC_UGE)
EndProcedure
; Put condition c in flag A: pushed, or (join) combined with the A before by AND.
; Returns 1 when A then says the condition is false. A joined condition comes out true.
Procedure.i vsvPushCondition(c.i,wanted.i,join.i)
  Protected *d.VscIns=vscInsAt(c),op.i,flag.i,no.i,x.i,y.i
  If vsvIsCompare(*d\op) And (vscL(vsvFlag,c)&#VSV_FUSED)
    x=vscArg(c,0) : y=vscArg(c,1)
    Select *d\op
      Case #VSC_FEQ : op=#V3DQ_A_FCMP : flag=0
      Case #VSC_FNE : op=#V3DQ_A_FCMP : flag=0 : no=1
      Case #VSC_FLT : op=#V3DQ_A_FCMP : flag=1
      Case #VSC_FGE : op=#V3DQ_A_FCMP : flag=2 : x=y : y=vscArg(c,0)     ; carry of x compared with y: x<=y
      Case #VSC_IEQ : op=#V3DQ_A_XOR : flag=0
      Case #VSC_INE : op=#V3DQ_A_XOR : flag=0 : no=1
      Case #VSC_ILT : op=#V3DQ_A_MIN : flag=2 : x=y : y=vscArg(c,0)      ; carry of min(x,y): x>y
      Case #VSC_IGE : op=#V3DQ_A_MIN : flag=2 : x=y : y=vscArg(c,0) : no=1
      Case #VSC_ULT : op=#V3DQ_A_SUB : flag=2
      Default : op=#V3DQ_A_SUB : flag=2 : no=1
    EndSelect
    vsvRead(x,y)
  Else
    op=#V3DQ_A_OR : flag=0 : no=1 : vsvRead(c,0) : vsvMuxB=vsvMuxA
  EndIf
  If join
    ; ANDZ, ANDNZ / ANDN, ANDNN / ANDC, ANDNC
    If wanted=0 : no=1-no : EndIf
    vsvAdd(op,#V3DQ_WADDR_NOP,1,0,0,#V3DQ_UF_ANDZ+flag*4+no)
    ProcedureReturn 0
  EndIf
  vsvAdd(op,#V3DQ_WADDR_NOP,1,0,#V3DQ_PF_PUSHZ+flag,0)
  If wanted=0 : no=1-no : EndIf
  ProcedureReturn no
EndProcedure

; --- places and registers ---------------------------------------------------------------
Procedure vsvUse(v.i,at.i)
  If v<>0 And vscL(vsvEnd,v)<at : PokeL(vsvEnd+v*4,at) : EndIf
EndProcedure
Procedure.i vsvNoRegister(op.i)
  ProcedureReturn Bool(op=#VSC_CONST Or op=#VSC_UNIF Or op=#VSC_LOAD Or op=#VSC_STORE Or op=#VSC_BARRIER Or op=#VSC_MEMWAIT Or op=#VSC_OUTPUT Or op=#VSC_OUTBUILTIN Or op=#VSC_KILL Or (op>=#VSC_TEX And op<=#VSC_IMGATOM) Or (op>=#VSC_VPMOUT And op<=#VSC_TLBC))
EndProcedure
; A result that may go where an operand was: made by one instruction that reads first.
Procedure.i vsvOneStep(op.i)
  Select op
    Case #VSC_IMUL,#VSC_SEL,#VSC_PHI,#VSC_RES,#VSC_ATOM,#VSC_BUILTIN,#VSC_INPUT : ProcedureReturn 0
  EndSelect
  ProcedureReturn Bool(vsvIsCompare(op)=0)
EndProcedure

; Which comparisons can be made as flags where they are wanted: those used only by
; selections and the branch of their own block, not too far away.
Procedure vsvFuse()
  Protected k.i,i.i,j.i,a.i,*blk.VscBlk,*d.VscIns,*c.VscIns
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : If vsvIsCompare(*d\op) : PokeL(vsvFlag+i*4,#VSV_FUSED) : EndIf
      i=*d\nxt
    Wend
  Next
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i)
      For j=0 To *d\n-1
        a=vscP(*d\o+j) : *c=vscInsAt(a)
        If vsvIsCompare(*c\op) And (*d\op<>#VSC_SEL Or j<>0 Or *c\blk<>*d\blk Or vscL(vsvPos,i)-vscL(vsvPos,a)>40) : PokeL(vsvFlag+a*4,0) : EndIf
      Next
      i=*d\nxt
    Wend
    a=*blk\cond
    If a<>0
      *c=vscInsAt(a) : If vsvIsCompare(*c\op) And (*c\blk<>vscL(vscOrd,k) Or vscL(vsvBlockEnd,k)-vscL(vsvPos,a)>40) : PokeL(vsvFlag+a*4,0) : EndIf
    EndIf
  Next
EndProcedure

Procedure.i vsvPlaces()
  Protected k.i,i.i,j.i,at.i,a.i,p.i,s.i,e.i,hs.i,le.i,changed.i,*blk.VscBlk,*d.VscIns,*x.VscBlk,*c.VscIns
  at=2
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : PokeL(vsvBlockStart+k*4,at) : at=at+2 : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : PokeL(vsvPos+i*4,at) : PokeL(vsvEnd+i*4,-1)
      ; A load's words come with the load, wherever the scalar code names them.
      If *d\op=#VSC_RES : PokeL(vsvPos+i*4,vscL(vsvPos,vscArg(i,0))) : EndIf
      at=at+2 : i=*d\nxt
    Wend
    PokeL(vsvBlockEnd+k*4,at) : at=at+2
  Next
  vsvFuse()
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : p=vscL(vsvPos,i)
      s=p+vsvOneStep(*d\op) : If *d\op=#VSC_BUILTIN : s=vscL(vsvBlockStart,0) : EndIf        ; read at the start
      If *d\op=#VSC_PHI
        s=vscL(vsvBlockStart,k)
        For j=0 To *blk\npred-1
          *x=vscBlkAt(vscP(*blk\preds+j)) : e=vscL(vsvBlockEnd,*x\order)
          vsvUse(vscP(*d\o+j),e) : If e<s : s=e : EndIf : vsvUse(i,e)
        Next
        vsvUse(i,vscL(vsvBlockStart,k))
      ElseIf (vscL(vsvFlag,i)&#VSV_FUSED)=0
        For j=0 To *d\n-1
          a=vscP(*d\o+j) : vsvUse(a,p)
          If vscL(vsvFlag,a)&#VSV_FUSED : vsvUse(vscArg(a,0),p) : vsvUse(vscArg(a,1),p) : EndIf
        Next
      EndIf
      PokeL(vsvStart+i*4,s) : If vscL(vsvEnd,i)<s : vsvUse(i,s) : EndIf
      i=*d\nxt
    Wend
    a=*blk\cond
    If a<>0
      p=vscL(vsvBlockEnd,k) : vsvUse(a,p)
      If vscL(vsvFlag,a)&#VSV_FUSED : vsvUse(vscArg(a,0),p) : vsvUse(vscArg(a,1),p) : EndIf
    EndIf
  Next
  ; A value that lives into a loop lives through all of it: the loop comes back for
  ; it. One that is made in a loop and read behind it keeps its register from the
  ; loop's start, because lanes that left early hold theirs while others go round.
  Repeat
    changed=0
    For k=0 To vscOrdCount-1
      *blk=vscBlkAt(vscL(vscOrd,k)) : If *blk\loopEnd<0 : Continue : EndIf
      hs=vscL(vsvBlockStart,k) : le=vscL(vsvBlockEnd,*blk\loopEnd)
      For i=1 To vscInsCount-1
        *d=vscInsAt(i) : If *d\op=#VSC_NOP Or vsvNoRegister(*d\op) : Continue : EndIf
        s=vscL(vsvStart,i) : e=vscL(vsvEnd,i)
        If s<hs And e>=hs And e<le : PokeL(vsvEnd+i*4,le) : changed=1
        ElseIf s>hs And s<=le And e>le
          PokeL(vsvStart+i*4,hs) : changed=1
          If *d\op<>#VSC_PHI : PokeL(vsvFlag+i*4,vscL(vsvFlag,i)|#VSV_LEAVES) : EndIf
        EndIf
      Next
    Next
  Until changed=0
  ProcedureReturn at
EndProcedure

#VSV_SPILLED=-77
#VSV_OWN=64                                      ; a store of a value without a register
; Of the values that hold a register at place p, the one that is wanted again last.
Procedure.i vsvChoose(p.i,now.i)
  Protected i.i,best.i,far.i=p,e.i,*d.VscIns
  For i=1 To vscInsCount-1
    *d=vscInsAt(i)
    If (vscL(vsvReg,i)=0 And i<>now) Or i=vsvScratch Or (i>=vsvReloads And vsvReloads>0) Or *d\op=#VSC_NOP Or *d\aux=#VSV_SPILLED : Continue : EndIf
    e=vscL(vsvEnd,i) : If vscL(vsvStart,i)<=p And e>far : far=e : best=i : EndIf
  Next
  ProcedureReturn best
EndProcedure

; Value v goes to memory where it is made and comes back where it is read.
Procedure.i vsvReload(slot.i,before.i,block.i)
  Protected l.i,r.i
  l=vscRaw(#VSC_LOAD,2,0,1,0) : r=vscRaw(#VSC_RES,1,0,0,0) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vscPSet(vscPoolTop-3,vscConst(slot*64)) : vscPSet(vscPoolTop-2,vsvScratch) : vscPSet(vscPoolTop-1,l)
  If before<>0 : vscInsertBefore(l,before) : vscInsertBefore(r,before) : Else : vscAppend(l,block) : vscAppend(r,block) : EndIf
  ProcedureReturn r
EndProcedure
; Keep value v in a slot: behind instruction behind, or at the end of a block.
Procedure vsvKeep(slot.i,v.i,behind.i,block.i)
  Protected i.i=vscRaw(#VSC_STORE,3,#VSV_OWN,1,0)
  If i=0 : ProcedureReturn : EndIf
  vscPSet(vscPoolTop-3,vscConst(slot*64)) : vscPSet(vscPoolTop-2,vsvScratch) : vscPSet(vscPoolTop-1,v)
  If behind<>0 : vscInsertAfter(i,behind) : Else : vscAppend(i,block) : EndIf
EndProcedure
; Colors go out behind the last thread switch, and a reload switches: what a color
; needs comes back in front of the first of them.
Procedure.i vsvBeforeColors(i.i)
  Protected *d.VscIns=vscInsAt(i),*p.VscIns
  While *d\op=#VSC_TLBZ Or *d\op=#VSC_TLBC
    If *d\prv=0 : Break : EndIf
    *p=vscInsAt(*d\prv) : If *p\op<>#VSC_TLBZ And *p\op<>#VSC_TLBC : Break : EndIf
    i=*d\prv : *d=*p
  Wend
  ProcedureReturn i
EndProcedure
; A phi without a register: every way in leaves its value in one slot, and the lanes
; that arrive move it to the slot the phi is read from. Two, because a lane that
; leaves for elsewhere at the end of a way may still need the old value.
Procedure vsvSpillPhi(v.i,slot.i)
  Protected *d.VscIns=vscInsAt(v),*blk.VscBlk=vscBlkAt(*d\blk),j.i,a.i,b.i,x.i,i.i=*d\nxt,*n.VscIns
  For j=0 To *d\n-1
    a=vscP(*d\o+j) : b=vscP(*blk\preds+j)
    If a=v : a=vsvReload(slot,0,b) : EndIf
    vsvKeep(slot+1,a,0,b) : If vscErr<>0 : ProcedureReturn : EndIf
  Next
  While i<>0 : *n=vscInsAt(i) : If *n\op<>#VSC_PHI : Break : EndIf : i=*n\nxt : Wend
  b=*d\blk
  If i<>0 : x=vsvReload(slot+1,i,0) : Else : x=vsvReload(slot+1,0,b) : EndIf
  If vscErr<>0 : ProcedureReturn : EndIf
  vsvKeep(slot,x,x,0) : vscUnlink(v)
EndProcedure
Procedure vsvSpill(v.i)
  Protected k.i,i.i,j.i,r.i,nxt.i,slot.i=vsvSlots,*blk.VscBlk,*d.VscIns,phi.i
  If vsvReloads=0 : vsvReloads=vscInsCount : EndIf
  *d=vscInsAt(v) : phi=Bool(*d\op=#VSC_PHI) : vsvSlots=slot+1+phi
  If vsvScratch=0
    *blk=vscBlkAt(vscL(vscOrd,0)) : vsvScratch=vscRaw(#VSC_BUILTIN,0,#VSC_BUILTIN_SCRATCH,0,0) : If vscErr<>0 : ProcedureReturn : EndIf
    If *blk\first<>0 : vscInsertBefore(vsvScratch,*blk\first) : Else : vscAppend(vsvScratch,vscL(vscOrd,0)) : EndIf
  EndIf
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0 And vscErr=0
      *d=vscInsAt(i) : nxt=*d\nxt : r=0 : If i=v : i=nxt : Continue : EndIf
      For j=0 To *d\n-1
        If vscP(*d\o+j)<>v : Continue : EndIf
        If *d\op=#VSC_PHI : r=vsvReload(slot,0,vscP(*blk\preds+j))       ; at the end of the way in
        ElseIf r=0 : r=vsvReload(slot,vsvBeforeColors(i),0) : EndIf
        vscPSet(*d\o+j,r)
      Next
      i=nxt
    Wend
    If *blk\cond=v : *blk\cond=vsvReload(slot,0,vscL(vscOrd,k)) : EndIf
  Next
  If vscErr<>0 : ProcedureReturn : EndIf
  If phi : vsvSpillPhi(v,slot) : ProcedureReturn : EndIf
  *d=vscInsAt(v) : *d\aux=#VSV_SPILLED : vsvKeep(slot,v,v,0)
EndProcedure

; Registers by a scan over the places. 1, or 0 when limit registers do not do: then
; the values that had to make room on the way are listed.
Procedure.i vsvAllocate(places.i,limit.i)
  Protected heads.i,nxt.i,i.i,p.i,r.i,v.i,*d.VscIns
  Protected Dim busy.i[64]
  heads=vscAlloc((places+2)*4) : nxt=vscAlloc(vscInsCount*4) : vsvVictims=vscTake(1024) : vsvVictimCount=0 : If vscErr<>0 : ProcedureReturn 0 : EndIf
  For r=0 To 63 : busy[r]=-1 : Next
  For r=0 To 2 : busy[r]=vsvHold[r] : Next
  vsvRegisters=0 : vsvWaits=-1
  If vscOrdCount>1
    For r=0 To 2 : If busy[r]<0 : Break : EndIf : Next
    vsvWaits=r : busy[r]=places+2 : vsvRegisters=r+1
  EndIf
  For i=1 To vscInsCount-1
    *d=vscInsAt(i) : PokeL(vsvReg+i*4,0)
    If *d\op=#VSC_NOP Or vsvNoRegister(*d\op) Or (vscL(vsvFlag,i)&#VSV_FUSED) : Continue : EndIf
    p=vscL(vsvStart,i) : PokeL(nxt+i*4,vscL(heads,p)) : PokeL(heads+p*4,i)
  Next
  For p=0 To places
    i=vscL(heads,p)
    While i<>0
      r=0 : While r<limit And busy[r]>=p : r=r+1 : Wend
      If r>=limit
        v=vsvChoose(p,i) : If v=0 Or vsvVictimCount>=256 : ProcedureReturn 0 : EndIf
        PokeL(vsvVictims+vsvVictimCount*4,v) : vsvVictimCount=vsvVictimCount+1
        If v=i : i=vscL(nxt,i) : Continue : EndIf
        r=vscL(vsvReg,v)-1 : PokeL(vsvReg+v*4,0)
      EndIf
      busy[r]=vscL(vsvEnd,i) : PokeL(vsvReg+i*4,r+1) : If r+1>vsvRegisters : vsvRegisters=r+1 : EndIf
      i=vscL(nxt,i)
    Wend
  Next
  ProcedureReturn Bool(vsvVictimCount=0)
EndProcedure

; --- instructions ------------------------------------------------------------------------
Global vsvDst.i,vsvDstMagic.i
; Where the result of i goes; through accumulator 2 when only running lanes may write it.
Procedure vsvOpen(i.i)
  vsvDst=vscL(vsvReg,i)-1 : vsvDstMagic=0
  If vsvDst<0 : vsvDst=#V3DQ_WADDR_NOP : vsvDstMagic=1
  ElseIf (vscL(vsvFlag,i)&#VSV_LEAVES) And vsvWaits>=0 And vsvAll=0 : vsvDst=#V3DQ_WADDR_R2 : vsvDstMagic=1 : EndIf
EndProcedure
Procedure vsvClose(i.i)
  If vsvDstMagic And vsvDst=#V3DQ_WADDR_R2 : vsvPushRunning() : vsvMoveRaw(#V3DQ_MUX_R2,0,vscL(vsvReg,i)-1,0,#V3DQ_COND_IFA,0,0) : EndIf
EndProcedure
Procedure vsvImmMove(value.i,cond.i)                 ; a small number to the open result
  vsvImmOn=1 : vsvImm=value : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_B : vsvMuxB=#V3DQ_MUX_B
  vsvAdd(#V3DQ_A_OR,vsvDst,vsvDstMagic,cond,0,0)
EndProcedure

Procedure vsvWaitMemory()
  If vsvPending>0 : vsvOut(V3dQpuAdd0(#V3DQ_A_TMUWT,#V3DQ_WADDR_NOP,1)) : vsvPending=0 : EndIf
EndProcedure
; The memory unit's word: which operation on how many words, lanes on their own.
; Loads of a fragment shader, and what it puts aside, are for whole squares of
; pixels: the ones beside a triangle need values too, for the slopes.
Procedure.i vsvMemoryWord(op.i,words.i,square.i)
  Protected t.i=7
  If words>1 : t=words : EndIf
  If vscStage=#VSC_STAGE_FRAGMENT And square : ProcedureReturn $FFFFFF00|(op<<3)|t : EndIf
  ProcedureReturn $FFFFFF80|(op<<3)|t
EndProcedure
; Hand over offset and base, which starts the access. Only running lanes take part.
Procedure vsvAccess(offset.i,base.i,op.i,words.i,switch_.i,square.i)
  Protected cond.i,port.i=#V3DQ_WADDR_TMUA,word.i=vsvMemoryWord(op,words,square)
  cond=vsvRunning()
  vsvPlain=switch_ : vsvRead(offset,base) : vsvPlain=0
  If word<>$FFFFFFFF : port=#V3DQ_WADDR_TMUAU : vsvUniAdd(#VSC_U_CONST,word,0) : EndIf
  V3dQpuReset() : If switch_ : vsvOut(V3dQpuSig(#V3DQ_SIG_THRSW)) : EndIf
  V3dQpuAdd(#V3DQ_A_ADD,port,1,vsvMuxA,vsvMuxB) : V3dQpuFlags(cond,0,0,0,0,0) : V3dQpuRaddr(vsvRa,vsvRb)
  If vsvImmOn
    V3dQpuRaddr(vsvRa,0) : V3dQpuAdd(#V3DQ_A_ADD,port,1,vsvMuxA,vsvMuxB) : vsvOut(V3dQpuSmallImm(vsvImm))
  EndIf
  vsvOut(V3dQpuEmit())
  If switch_ : vsvNops(2) : EndIf
EndProcedure
; The words a load brings, in order, to those that want them; mask says which come.
Procedure vsvResults(load.i,words.i,mask.i)
  Protected k.i,i.i,found.i,*d.VscIns
  For k=0 To words-1
    If (mask&(1<<k))=0 : Continue : EndIf
    found=0 : *d=vscInsAt(load) : i=*d\nxt
    While i<>0
      *d=vscInsAt(i) : If *d\op=#VSC_RES And *d\imm=k And vscArg(i,0)=load : found=i : Break : EndIf
      i=*d\nxt
    Wend
    If found
      vsvOpen(found) : vsvOut(V3dQpuNopSig(#V3DQ_SIG_LDTMU,vsvDst,vsvDstMagic)) : vsvClose(found)
    Else
      vsvOut(V3dQpuNopSig(#V3DQ_SIG_LDTMU,#V3DQ_WADDR_NOP,1))
    EndIf
  Next
EndProcedure
; Which of its words somebody reads.
Procedure.i vsvWanted(load.i)
  Protected mask.i,*d.VscIns=vscInsAt(load),i.i=*d\nxt
  While i<>0
    *d=vscInsAt(i) : If *d\op=#VSC_RES And vscArg(i,0)=load : mask=mask|(1<<*d\imm) : EndIf
    i=*d\nxt
  Wend
  ProcedureReturn mask
EndProcedure
; One word that sets up a lookup. mask replaces the return words of a texture word.
Procedure vsvSetup(v.i,mask.i)
  Protected *d.VscIns=vscInsAt(v)
  If *d\op=#VSC_CONST Or *d\op=#VSC_UNIF
    vsvOut(V3dQpuNopSig(#V3DQ_SIG_WRTMUC,0,0))
    If *d\op=#VSC_CONST : vsvUniAdd(#VSC_U_CONST,*d\imm,0)
    ElseIf *d\imm=#VSC_U_TEX0 : vsvUniAdd(*d\imm,*d\p,(*d\q&~15)|mask)
    Else : vsvUniAdd(*d\imm,*d\p,*d\q) : EndIf
  Else : vsvMove(v,#V3DQ_WADDR_TMUC,1,0) : EndIf
EndProcedure
Procedure.i vsvTexPort(code.i)
  Select code
    Case #VSC_R_T : ProcedureReturn #V3DQ_WADDR_TMUT
    Case #VSC_R_R : ProcedureReturn #V3DQ_WADDR_TMUR
    Case #VSC_R_I : ProcedureReturn #V3DQ_WADDR_TMUI
    Case #VSC_R_B : ProcedureReturn #V3DQ_WADDR_TMUB
    Case #VSC_R_DREF : ProcedureReturn #V3DQ_WADDR_TMUDREF
    Case #VSC_R_OFF : ProcedureReturn #V3DQ_WADDR_TMUOFF
    Case #VSC_R_D : ProcedureReturn #V3DQ_WADDR_TMUD
    Case #VSC_R_SF : ProcedureReturn #V3DQ_WADDR_TMUSF
    Case #VSC_R_SCM : ProcedureReturn #V3DQ_WADDR_TMUSCM
    Case #VSC_R_SLOD : ProcedureReturn #V3DQ_WADDR_TMUSLOD
  EndSelect
  ProcedureReturn #V3DQ_WADDR_TMUS
EndProcedure
Declare.i vsvAtomicOp(kind.i)
Procedure vsvImage(i.i)
  Protected *d.VscIns=vscInsAt(i),k.i,n.i=*d\n-4,mask.i,dynamic.i,*p.VscIns=vscInsAt(vscArg(i,0)),p2.i=*d\imm,code.i,cond.i,no.i,c.i=vscArg(i,2),switch_.i=Bool(*d\op<>#VSC_IMGST)
  vsvWaitMemory()
  mask=vsvWanted(i) : dynamic=Bool(*p\op<>#VSC_UNIF)
  If dynamic Or *d\op=#VSC_IMGATOM : mask=(1<<*d\p)-1 : EndIf
  If *d\op=#VSC_IMGATOM : p2=vsvAtomicOp(p2)<<20 : EndIf
  vsvSetup(vscArg(i,0),mask) : vsvSetup(vscArg(i,1),0) : If p2<>#VSC_P2_REGULAR : vsvSetup(vscConst(p2),0) : EndIf
  For k=0 To n-1 : vsvMove(vscArg(i,3+k),vsvTexPort((*d\q>>(k*4))&15),1,0) : Next
  code=(*d\q>>(n*4))&15
  If code=#VSC_R_SF Or *d\op<>#VSC_TEX                      ; a real address: only from lanes that run
    cond=vsvRunning()
    If c<>0
      If cond : vsvPushCondition(c,1,1) : Else : no=vsvPushCondition(c,1,0) : cond=#V3DQ_COND_IFA+no*2 : EndIf
    EndIf
  EndIf
  vsvPlain=switch_ : vsvRead(vscArg(i,3+n),0) : vsvPlain=0 : vsvMuxB=vsvMuxA
  V3dQpuReset() : If switch_ : vsvOut(V3dQpuSig(#V3DQ_SIG_THRSW)) : EndIf
  V3dQpuAdd(#V3DQ_A_OR,vsvTexPort(code),1,vsvMuxA,vsvMuxB) : V3dQpuFlags(cond,0,0,0,0,0)
  vsvFinish()
  If switch_ : vsvNops(2) : vsvResults(i,*d\p,mask) : Else : vsvPending=vsvPending+n+1 : EndIf
EndProcedure
Procedure.i vsvAtomicOp(kind.i)
  Select kind
    Case #VSC_AT_ADD : ProcedureReturn 0
    Case #VSC_AT_SUB : ProcedureReturn 1
    Case #VSC_AT_SWAP : ProcedureReturn 2
    Case #VSC_AT_CMPSWAP : ProcedureReturn 3
    Case #VSC_AT_UMIN : ProcedureReturn 4
    Case #VSC_AT_UMAX : ProcedureReturn 5
    Case #VSC_AT_IMIN : ProcedureReturn 6
    Case #VSC_AT_IMAX : ProcedureReturn 7
    Case #VSC_AT_AND : ProcedureReturn 8
    Case #VSC_AT_OR : ProcedureReturn 9
  EndSelect
  ProcedureReturn 10
EndProcedure

; The operation for a scalar one that is a single instruction of the addition unit, or -1.
Procedure.i vsvAddOp(op.i)
  Select op
    Case #VSC_IADD : ProcedureReturn #V3DQ_A_ADD
    Case #VSC_ISUB : ProcedureReturn #V3DQ_A_SUB
    Case #VSC_AND : ProcedureReturn #V3DQ_A_AND
    Case #VSC_OR : ProcedureReturn #V3DQ_A_OR
    Case #VSC_XOR : ProcedureReturn #V3DQ_A_XOR
    Case #VSC_NOT : ProcedureReturn #V3DQ_A_NOT
    Case #VSC_INEG : ProcedureReturn #V3DQ_A_NEG
    Case #VSC_SHL : ProcedureReturn #V3DQ_A_SHL
    Case #VSC_SHR : ProcedureReturn #V3DQ_A_SHR
    Case #VSC_ASR : ProcedureReturn #V3DQ_A_ASR
    Case #VSC_IMIN : ProcedureReturn #V3DQ_A_MIN
    Case #VSC_IMAX : ProcedureReturn #V3DQ_A_MAX
    Case #VSC_UMIN : ProcedureReturn #V3DQ_A_UMIN
    Case #VSC_UMAX : ProcedureReturn #V3DQ_A_UMAX
    Case #VSC_CLZ : ProcedureReturn #V3DQ_A_CLZ
    Case #VSC_FADD : ProcedureReturn #V3DQ_A_FADD
    Case #VSC_FSUB : ProcedureReturn #V3DQ_A_FSUB
    Case #VSC_FMIN : ProcedureReturn #V3DQ_A_FMIN
    Case #VSC_FMAX : ProcedureReturn #V3DQ_A_FMAX
    Case #VSC_FRCP : ProcedureReturn #V3DQ_A_RECIP
    Case #VSC_FRSQ : ProcedureReturn #V3DQ_A_RSQRT
    Case #VSC_FEXP2 : ProcedureReturn #V3DQ_A_EXP
    Case #VSC_FLOG2 : ProcedureReturn #V3DQ_A_LOG
    Case #VSC_FSINPI : ProcedureReturn #V3DQ_A_SIN
    Case #VSC_FFLOOR : ProcedureReturn #V3DQ_A_FFLOOR
    Case #VSC_FCEIL : ProcedureReturn #V3DQ_A_FCEIL
    Case #VSC_FTRUNC : ProcedureReturn #V3DQ_A_FTRUNC
    Case #VSC_FROUND : ProcedureReturn #V3DQ_A_FROUND
    Case #VSC_FTOC : ProcedureReturn #V3DQ_A_FTOC
    Case #VSC_FDX : ProcedureReturn #V3DQ_A_FDX
    Case #VSC_FDY : ProcedureReturn #V3DQ_A_FDY
    Case #VSC_F2I : ProcedureReturn #V3DQ_A_FTOIZ
    Case #VSC_F2U : ProcedureReturn #V3DQ_A_FTOUZ
    Case #VSC_I2F : ProcedureReturn #V3DQ_A_ITOF
    Case #VSC_U2F : ProcedureReturn #V3DQ_A_UTOF
    Case #VSC_PACKH : ProcedureReturn #V3DQ_A_VFPACK
  EndSelect
  ProcedureReturn -1
EndProcedure

; A number of a vertex attribute out of the vertex memory.
Procedure vsvAttribute(i.i)
  Protected *d.VscIns=vscInsAt(i)
  vsvRead(vscConst(vsvSlot[*d\imm>>2]+(*d\imm&3)),0)
  vsvAdd(#V3DQ_A_LDVPMV_IN,vscL(vsvReg,i)-1,0,0,0,0)
EndProcedure
; The inputs of a fragment shader come in one order, that of the program. LDVARY
; gives a slope and leaves the constant part in accumulator 5: a smooth value is
; slope * W + constant. A run of them overlaps, two instructions each.
Global vsvVaryDone.i
Procedure vsvVaryings(i.i)
  Protected *d.VscIns=vscInsAt(i),how.i,dst.i,before.i=-1,was.i
  If vscL(vsvPos,i)<=vsvVaryDone : ProcedureReturn : EndIf
  Repeat
    V3dQpuReset()
    If i<>0 And *d\op=#VSC_INPUT : vsvOut(V3dQpuSig(#V3DQ_SIG_LDVARY)) : V3dQpuSigAddr(0,1) : EndIf
    If before>=0                                  ; the end of the one before
      Select was&3
        Case 1 : V3dQpuAdd(#V3DQ_A_OR,before,0,#V3DQ_MUX_R5,#V3DQ_MUX_R5)
        Case 2 : V3dQpuAdd(#V3DQ_A_FADD,before,0,#V3DQ_MUX_R0,#V3DQ_MUX_R5)
        Default : V3dQpuAdd(#V3DQ_A_FADD,before,0,#V3DQ_MUX_R1,#V3DQ_MUX_R5)
      EndSelect
    EndIf
    vsvOut(V3dQpuEmit())
    If i=0 Or *d\op<>#VSC_INPUT : Break : EndIf
    how=*d\p : was=how : before=vscL(vsvReg,i)-1 : vsvVaryDone=vscL(vsvPos,i)
    PokeL(vsvVary+vsvVaryCount*4,(*d\imm&$FFFF)|(how<<16)) : vsvVaryCount=vsvVaryCount+1
    If how&3 : vsvOut(V3dQpuNop())
    Else : V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMUL,#V3DQ_WADDR_R1,1,#V3DQ_MUX_R0,#V3DQ_MUX_A) : V3dQpuRaddr(Bool(how&4),0) : vsvOut(V3dQpuEmit()) : EndIf
    i=*d\nxt : If i : *d=vscInsAt(i) : EndIf
  ForEver
EndProcedure
; Results go out behind the last switch. A program that may drop samples hands the
; rasterizer's depth on itself, or the depth test would have run without knowing;
; one without any color does the same, because it has to write something. When the
; tests come first it must not touch the depth: then it is the first color, which no
; one stores, as the masks leave out what the shader does not write.
Procedure vsvLastSwitch()
  Protected k.i
  If vsvLast : ProcedureReturn : EndIf
  vsvWaitMemory() : vsvLast=1 : If vsvSingle=0 : vsvOut(V3dQpuLastThrsw()) : EndIf
  If vscStage=#VSC_STAGE_FRAGMENT And vsvWritesDepth=2
    vsvImmOn=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_A : vsvMuxB=#V3DQ_MUX_A : vsvAdd(#V3DQ_A_OR,#V3DQ_WADDR_TLBU,1,0,0,0) : vsvUniAdd(#VSC_U_CONST,$FFFFFF84,0)
  EndIf
  If vscStage=#VSC_STAGE_FRAGMENT And vsvBlank
    For k=0 To 1+(vscKey\raw&1)*2
      vsvImmOn=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_A : vsvMuxB=#V3DQ_MUX_A : vsvAdd(#V3DQ_A_OR,#V3DQ_WADDR_TLB+Bool(k=0),1,0,0,0)
      If k=0 : vsvUniAdd(#VSC_U_CONST,$FFFFFFFF-(vscKey\raw&1)*$C0,0) : EndIf
    Next
  EndIf
EndProcedure
; A color: four half floats in two words, or up to four words as they are.
Procedure vsvColor(i.i)
  Protected *d.VscIns=vscInsAt(i),k.i,n.i=4,a.i=vscArg(i,0),c.i=vscArg(i,2),rt.i=*d\imm
  If vscKey\raw&(1<<rt)
    For k=0 To n-1
      vsvMove(vscArg(i,k),#V3DQ_WADDR_TLB+Bool(k=0),1,0) : If k=0 : vsvUniAdd(#VSC_U_CONST,$FFFFFF3F-(rt<<3),0) : EndIf
    Next
  Else
    If vscKey\swapped&(1<<rt) : k=a : a=c : c=k : EndIf
    vsvRead(a,vscArg(i,1)) : vsvAdd(#V3DQ_A_VFPACK,#V3DQ_WADDR_TLBU,1,0,0,0) : vsvUniAdd(#VSC_U_CONST,$FFFFFFFF-(rt<<3),0)
    vsvRead(c,vscArg(i,3)) : vsvAdd(#V3DQ_A_VFPACK,#V3DQ_WADDR_TLB,1,0,0,0)
  EndIf
EndProcedure

Procedure vsvInstruction(i.i)
  Protected *d.VscIns=vscInsAt(i),op.i=*d\op,a.i,b.i,c.i,k.i,no.i,x.i
  If (vscL(vsvFlag,i)&#VSV_FUSED) Or op=#VSC_PHI Or op=#VSC_RES Or op=#VSC_UNIF : ProcedureReturn : EndIf
  If *d\n>0 : a=vscArg(i,0) : EndIf : If *d\n>1 : b=vscArg(i,1) : EndIf : If *d\n>2 : c=vscArg(i,2) : EndIf
  vsvOpen(i)
  x=vsvAddOp(op)
  If x>=0
    vsvRead(a,b) : vsvAdd(x,vsvDst,vsvDstMagic,0,0,0)
  ElseIf vsvIsCompare(op)
    ; As a value: all ones or 0.
    PokeL(vsvFlag+i*4,vscL(vsvFlag,i)|#VSV_FUSED) : no=vsvPushCondition(i,1,0) : PokeL(vsvFlag+i*4,vscL(vsvFlag,i)&~#VSV_FUSED)
    vsvImmMove(0,0) : vsvImmMove(-1,#V3DQ_COND_IFA+no*2)
  Else
    Select op
      Case #VSC_FMUL : vsvRead(a,b) : vsvMul(#V3DQ_M_FMUL,vsvDst,vsvDstMagic)
      Case #VSC_UMUL24 : vsvRead(a,b) : vsvMul(#V3DQ_M_UMUL24,vsvDst,vsvDstMagic)
      Case #VSC_IMUL
        vsvRead(a,b) : vsvMul(#V3DQ_M_MULTOP,#V3DQ_WADDR_NOP,1) : vsvMul(#V3DQ_M_UMUL24,vsvDst,vsvDstMagic)
      Case #VSC_FNEG
        vsvRead(a,vscConst($80000000)) : vsvAdd(#V3DQ_A_XOR,vsvDst,vsvDstMagic,0,0,0)
      Case #VSC_FABS,#VSC_UNPKL,#VSC_UNPKH
        vsvRead(a,0) : V3dQpuReset() : V3dQpuMul(#V3DQ_M_FMOV,vsvDst,vsvDstMagic,vsvMuxA,0)
        x=#V3DQ_UNPACK_ABS : If op=#VSC_UNPKL : x=#V3DQ_UNPACK_L : ElseIf op=#VSC_UNPKH : x=#V3DQ_UNPACK_H : EndIf
        V3dQpuMulPacking(0,x,0) : vsvFinish()
      Case #VSC_SEL
        no=vsvPushCondition(a,1,0)
        vsvMove(c,vsvDst,vsvDstMagic,0) : vsvMove(b,vsvDst,vsvDstMagic,#V3DQ_COND_IFA+no*2)
      Case #VSC_LOAD
        If (*d\imm&#VSC_MEM_READONLY)=0 Or (vsvFour And vsvPending>3) : vsvWaitMemory() : EndIf
        vsvAccess(a,b,15,*d\p,1,1) : vsvResults(i,*d\p,15)
        ProcedureReturn
      Case #VSC_STORE
        If vsvPending+*d\p>8 Or (vsvFour And vsvPending+*d\p>3) : vsvWaitMemory() : EndIf
        For k=0 To *d\p-1 : vsvMove(vscArg(i,2+k),#V3DQ_WADDR_TMUD,1,0) : Next
        vsvAccess(a,b,15,*d\p,0,Bool(*d\imm&#VSV_OWN)) : vsvPending=vsvPending+*d\p+1
        ProcedureReturn
      Case #VSC_ATOM
        vsvWaitMemory()
        ; A compare and swap hands over two words, the one to compare with first, and
        ; gets one back. Any other way stores the wrong word (measured on the chip).
        If *d\n>3 : vsvMove(vscArg(i,3),#V3DQ_WADDR_TMUD,1,0) : EndIf
        vsvMove(c,#V3DQ_WADDR_TMUD,1,0)
        vsvAccess(a,b,vsvAtomicOp(*d\imm),*d\n-2,1,0)
        vsvOpen(i) : vsvOut(V3dQpuNopSig(#V3DQ_SIG_LDTMU,vsvDst,vsvDstMagic))
      Case #VSC_LIVE : vsvOut(V3dQpuAdd0(#V3DQ_A_MSF,vsvDst,vsvDstMagic))
      Case #VSC_ELECT
        ; 0 where no invocation is, or where one does not run; then the first other lane.
        vsvOut(V3dQpuAdd0(#V3DQ_A_MSF,#V3DQ_WADDR_R0,1))
        If vsvRunning() : vsvImmOn=1 : vsvImm=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_B : vsvMuxB=#V3DQ_MUX_B : vsvAdd(#V3DQ_A_OR,#V3DQ_WADDR_R0,1,#V3DQ_COND_IFA+2,0,0) : EndIf
        vsvMoveRaw(#V3DQ_MUX_R0,0,#V3DQ_WADDR_NOP,1,0,#V3DQ_PF_PUSHZ,0)
        vsvOut(V3dQpuAdd0(#V3DQ_A_FLNAFIRST,#V3DQ_WADDR_R0,1))
        vsvImmOn=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=0 : vsvAdd(#V3DQ_A_NEG,vsvDst,vsvDstMagic,0,0,0)
      Case #VSC_TEX,#VSC_IMGLD,#VSC_IMGST,#VSC_IMGATOM : vsvImage(i) : ProcedureReturn
      Case #VSC_MEMWAIT : vsvWaitMemory() : ProcedureReturn
      Case #VSC_BARRIER
        vsvWaitMemory()
        vsvOut(V3dQpuAdd0(#V3DQ_A_BARRIERID,#V3DQ_WADDR_SYNCB,1))
        vsvOut(V3dQpuNopSig(#V3DQ_SIG_THRSW,0,0)) : vsvNops(2)
        ProcedureReturn
      Case #VSC_BUILTIN : ProcedureReturn                                 ; read at the start
      Case #VSC_INPUT : If vscStage=#VSC_STAGE_VERTEX : vsvAttribute(i) : Else : vsvVaryings(i) : EndIf : ProcedureReturn
      Case #VSC_KILL
        x=vsvRunning() : If vscIsConst(a)=0 : If x : vsvPushCondition(a,1,1) : Else : no=vsvPushCondition(a,1,0) : x=#V3DQ_COND_IFA+no*2 : EndIf : EndIf
        vsvImmOn=1 : vsvImm=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_B : vsvMuxB=0 : vsvAdd(#V3DQ_A_SETMSF,#V3DQ_WADDR_NOP,1,x,0,0)
        ProcedureReturn
      Case #VSC_COVER
        vsvOut(V3dQpuAdd0(#V3DQ_A_MSF,#V3DQ_WADDR_R0,1))
        vsvRead(a,0) : vsvMuxB=#V3DQ_MUX_R0 : vsvAdd(#V3DQ_A_AND,#V3DQ_WADDR_R0,1,0,0,0)
        vsvImmOn=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=0 : vsvAdd(#V3DQ_A_SETMSF,#V3DQ_WADDR_NOP,1,0,0,0)
        ProcedureReturn
      Case #VSC_VPMOUT
        vsvRead(vscConst(*d\imm),a) : vsvAdd(#V3DQ_A_STVPMV,#V3DQ_WADDR_NOP,1,0,0,0) : ProcedureReturn
      Case #VSC_TLBZ : vsvLastSwitch() : vsvMove(a,#V3DQ_WADDR_TLBU,1,0) : vsvUniAdd(#VSC_U_CONST,$FFFFFF8C,0) : ProcedureReturn
      Case #VSC_TLBC : vsvLastSwitch() : vsvColor(i) : ProcedureReturn
      Default : vscFail(#VSC_ERR_UNSUPPORTED,op,"the V3D generator does not have an operation yet") : ProcedureReturn
    EndSelect
  EndIf
  vsvClose(i)
EndProcedure

; --- blocks ----------------------------------------------------------------------------------
; The phis of block order s take their values of the way from block b, in the lanes cond
; says. Copies wait until nothing else needs what they overwrite.
Procedure vsvPhiCopies(b.i,s.i,cond.i)
  Protected *into.VscBlk=vscBlkAt(vscL(vscOrd,s)),*d.VscIns,i.i,k.i,n.i,list.i,j.i,left.i,busy.i,moved.i,r.i,src.i
  For k=0 To *into\npred-1 : If vscP(*into\preds+k)=b : Break : EndIf : Next
  i=*into\first : list=vscPoolGet(0)
  While i<>0
    *d=vscInsAt(i) : If *d\op<>#VSC_PHI : Break : EndIf
    src=vscP(*d\o+k)
    If vscL(vsvReg,i)>0 And vscL(vsvReg,src)<>vscL(vsvReg,i)
      list=vscPoolGet(2)-n*2 : If vscErr<>0 : ProcedureReturn : EndIf
      vscPSet(list+n*2,vscL(vsvReg,i)-1) : vscPSet(list+n*2+1,src) : n=n+1
    EndIf
    i=*d\nxt
  Wend
  left=n
  While left>0 And vscErr=0
    moved=0
    For j=0 To n-1
      r=vscP(list+j*2) : If r<0 : Continue : EndIf
      busy=0
      For k=0 To n-1
        If k<>j And vscP(list+k*2)>=0 And vscP(list+k*2+1)>0 And vscL(vsvReg,vscP(list+k*2+1))=r+1 : busy=1 : EndIf
      Next
      If busy : Continue : EndIf
      If vscP(list+j*2+1)<0 : vsvMoveRaw(#V3DQ_MUX_R0,0,r,0,cond,0,0) : Else : vsvMove(vscP(list+j*2+1),r,0,cond) : EndIf
      vscPSet(list+j*2,-1) : left=left-1 : moved=1
    Next
    If moved=0
      ; A ring: put one of its values aside. Its old place is then free.
      For j=0 To n-1 : If vscP(list+j*2)>=0 : Break : EndIf : Next
      src=vscP(list+j*2+1) : vsvMoveRaw(#V3DQ_MUX_A,vscL(vsvReg,src)-1,#V3DQ_WADDR_R0,1,0,0,0) : vscPSet(list+j*2+1,-1)
    EndIf
  Wend
EndProcedure

; --- lanes that stay together ---------------------------------------------------------------
; Where a branch asks the same of all lanes, they stay together, and the program can jump
; instead of letting some of them wait. vsvSame says of an instruction that all lanes get
; the same result, vsvEnter of a block that all lanes come to it (a loop: the first time), vsvWhole
; that all of them run it whenever it runs, vsvDirect that they also come the same way.
Global vsvSame.i,vsvEnter.i,vsvWhole.i,vsvDirect.i
Global vsvJumps.i,vsvJumpCount.i                 ; branches forward: word, uniform, block
Procedure.i vsvSameArgs(*d.VscIns)
  Protected j.i
  For j=0 To *d\n-1 : If PeekA(vsvSame+vscP(*d\o+j))=0 : ProcedureReturn 0 : EndIf : Next
  ProcedureReturn 1
EndProcedure
; Do all lanes leave block order k the same way?
Procedure.i vsvOneWay(k.i)
  Protected *blk.VscBlk=vscBlkAt(vscL(vscOrd,k))
  If PeekA(vsvWhole+k)=0 : ProcedureReturn 0 : EndIf
  If *blk\cond=0 : ProcedureReturn 1 : EndIf
  ProcedureReturn PeekA(vsvSame+*blk\cond)
EndProcedure
Procedure vsvTogether()
  Protected closed.i,k.i,j.i,i.i,h.i,s.i,n.i,ok.i,changed.i,*blk.VscBlk,*x.VscBlk,*d.VscIns,*l.VscIns
  vsvSame=vscAlloc(vscInsCount+16) : vsvEnter=vscAlloc(vscOrdCount+16) : vsvWhole=vscAlloc(vscOrdCount+16) : vsvDirect=vscAlloc(vscOrdCount+16) : closed=vscAlloc(vscOrdCount+16) : vsvJumps=vscTake(3072) : vsvJumpCount=0
  If vscErr<>0 : ProcedureReturn : EndIf
  If vscOrdCount<2 : ProcedureReturn : EndIf
  If vscDominators()=0 : ProcedureReturn : EndIf
  ; Lanes go back at the end of a loop's last block only.
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k))
    For j=0 To *blk\npred-1 : *x=vscBlkAt(vscP(*blk\preds+j)) : If *x\order>=k And *x\order<>*blk\loopEnd : ProcedureReturn : EndIf : Next
  Next
  ; Between a block and the nearest one all ways to it pass: does everybody who enters
  ; come out here? Then the lanes that went different ways are all here again.
  For k=1 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : h=*blk\idom : ok=1 : *x=vscBlkAt(vscL(vscOrd,h)) : i=Bool(*x\loopEnd>=0 And *x\loopEnd<k)
    For j=h To k-1
      *x=vscBlkAt(vscL(vscOrd,j)) : If (j>h And *x\idom<h) Or *x\yes=0 : ok=0 : Break : EndIf
      For n=0 To 1
        s=*x\yes : If n : s=*x\no : EndIf : If s=0 : Continue : EndIf
        *blk=vscBlkAt(s) : If *blk\order>k Or *blk\order<h Or (*blk\order=h And i=0) : ok=0 : EndIf
      Next
      If ok=0 : Break : EndIf
    Next
    PokeA(closed+k,ok)
  Next
  ; All of it is taken for granted first, and taken back where it does not hold.
  For i=0 To vscInsCount-1 : PokeA(vsvSame+i,1) : Next : For k=0 To vscOrdCount-1 : PokeA(vsvEnter+k,1) : PokeA(vsvWhole+k,1) : PokeA(vsvDirect+k,1) : Next
  Repeat
    changed=0
    For k=0 To vscOrdCount-1
      *blk=vscBlkAt(vscL(vscOrd,k))
      ok=1 : n=1                                                   ; do all come the same way: forward, and back?
      For j=0 To *blk\npred-1
        *x=vscBlkAt(vscP(*blk\preds+j)) : If vsvOneWay(*x\order)=0 : If *x\order<k : ok=0 : Else : n=0 : EndIf : EndIf
      Next
      If (ok=0 Or n=0) And PeekA(vsvDirect+k) : PokeA(vsvDirect+k,0) : changed=1 : EndIf
      If ok=0 And PeekA(closed+k)
        *x=vscBlkAt(vscL(vscOrd,*blk\idom)) : ok=PeekA(vsvWhole+*blk\idom)
        If *x\loopEnd>=0 And *x\loopEnd<k : ok=PeekA(vsvEnter+*blk\idom) : EndIf       ; out of a loop come all who went in
      EndIf
      If ok=0 And PeekA(vsvEnter+k) : PokeA(vsvEnter+k,0) : changed=1 : EndIf
      If (ok=0 Or n=0) And PeekA(vsvWhole+k) : PokeA(vsvWhole+k,0) : changed=1 : EndIf
      i=*blk\first
      While i<>0
        *d=vscInsAt(i)
        If PeekA(vsvSame+i)
          Select *d\op
            Case #VSC_CONST,#VSC_UNIF : ok=1
            Case #VSC_BUILTIN : ok=0
            Case #VSC_PHI : ok=Bool(PeekA(vsvDirect+k) And PeekA(vsvWhole+k)) : If ok : ok=vsvSameArgs(*d) : EndIf
            Case #VSC_RES                                          ; a load from one place nobody writes to
              *l=vscInsAt(vscArg(i,0)) : ok=Bool(*l\op=#VSC_LOAD And (*l\imm&#VSC_MEM_READONLY)) : If ok : ok=vsvSameArgs(*l) : EndIf
            Default : ok=vscPure(*d\op) : If ok : ok=vsvSameArgs(*d) : EndIf
          EndSelect
          If ok=0 : PokeA(vsvSame+i,0) : changed=1 : EndIf
        EndIf
        i=*d\nxt
      Wend
    Next
  Until changed=0
EndProcedure
; Does the program go back from the end of block order k, to loop order j or (-1) to any?
Procedure.i vsvTurns(k.i,j.i=-1)
  Protected h.i,i.i,*x.VscBlk,*y.VscBlk
  For h=0 To k
    *x=vscBlkAt(vscL(vscOrd,h)) : If *x\loopEnd<>k Or (j>=0 And h<>j) : Continue : EndIf
    For i=0 To *x\npred-1 : *y=vscBlkAt(vscP(*x\preds+i)) : If *y\order>=h And vsvOneWay(*y\order)=0 : ProcedureReturn 1 : EndIf : Next
  Next
  ProcedureReturn 0
EndProcedure

; Lanes with the condition leave block b for block order s. The next block needs no waiting, unless
; the program goes back first for others: who is through with a loop must not run it again.
Procedure vsvLeave(b.i,s.i,cond.i)
  vsvPhiCopies(b,s,cond)
  If s<>vsvK+1 Or vsvTurns(vsvK) : vsvWaitFor(s,cond) : EndIf
EndProcedure

Procedure vsvJumpBack(k.i)
  Protected at.i,who.i=#V3DQ_MSFIGN_NONE
  ; Nobody waits for squares without a pixel, nor for lanes without a vertex: what those
  ; keep in memory never gets there, and a counter that comes back from it has no end.
  If vscStage=#VSC_STAGE_FRAGMENT : who=#V3DQ_MSFIGN_Q : ElseIf vscStage=#VSC_STAGE_VERTEX : who=#V3DQ_MSFIGN_P : EndIf
  vsvPushWaiting(k) : at=V3dQpuCount()
  V3dQpuReset()
  V3dQpuBranchSet(#V3DQ_BR_ANYA,who,#V3DQ_BDEST_REL,1,#V3DQ_BDEST_REL,0,(vscL(vsvBlockIp,k)-(at+4))*8,0)
  vsvOut(V3dQpuEmit())
  vsvUniAdd(#VSC_U_CONST,(vscL(vsvBlockUni,k)-(vsvUniCount+1))*4,0)
  vsvNops(3)
EndProcedure

; All lanes go on at block order s: always, or with flag A of the first lane set or not.
Procedure vsvJump(s.i,cond.i)
  Protected at.i=V3dQpuCount(),offset.i
  If s<=vsvK : offset=(vscL(vsvBlockIp,s)-(at+4))*8
  ElseIf vsvJumpCount>=256 : vscFail(#VSC_ERR_LIMIT,0,"the shader has too many branches") : ProcedureReturn
  Else : PokeL(vsvJumps+vsvJumpCount*12,at) : PokeL(vsvJumps+vsvJumpCount*12+4,vsvUniCount) : PokeL(vsvJumps+vsvJumpCount*12+8,s) : vsvJumpCount=vsvJumpCount+1 : EndIf
  V3dQpuReset() : V3dQpuBranchSet(cond,#V3DQ_MSFIGN_NONE,#V3DQ_BDEST_REL,1,#V3DQ_BDEST_REL,0,offset,0) : vsvOut(V3dQpuEmit())
  offset=0 : If s<=vsvK : offset=(vscL(vsvBlockUni,s)-(vsvUniCount+1))*4 : EndIf
  vsvUniAdd(#VSC_U_CONST,offset,0) : vsvNops(3)
EndProcedure
; Where the branches forward go, once that is known.
Procedure vsvLand()
  Protected k.i,at.i,n.i,s.i,offset.i,w.q,code.i=V3dQpuProgramAddr(),*u.VscUniform
  For k=0 To vsvJumpCount-1
    at=PeekL(vsvJumps+k*12) : n=PeekL(vsvJumps+k*12+4) : s=PeekL(vsvJumps+k*12+8)
    offset=(vscL(vsvBlockIp,s)-(at+4))*8 : w=PeekQ(code+at*8)
    PokeQ(code+at*8,w|(((offset>>3)&$1FFFFF)<<35)|(((offset>>24)&255)<<24))
    *u=vsvUni+n*SizeOf(VscUniform) : *u\p=(vscL(vsvBlockUni,s)-(n+1))*4
  Next
EndProcedure
; The end of block b, order k, that all lanes leave the same way.
Procedure vsvLeaveTogether(b.i,k.i)
  Protected *blk.VscBlk=vscBlkAt(b),*x.VscBlk=vscBlkAt(*blk\yes),y.i=*x\order,n.i,no.i,wanted.i=1
  If *blk\cond
    *x=vscBlkAt(*blk\no) : n=*x\order : If y=k+1 : y=n : n=k+1 : wanted=0 : EndIf
    no=vsvPushCondition(*blk\cond,wanted,0)
    vsvPhiCopies(b,y,#V3DQ_COND_IFA+no*2) : vsvJump(y,#V3DQ_BR_A0+no) : y=n
  EndIf
  vsvPhiCopies(b,y,0) : If y<>k+1 : vsvJump(y,#V3DQ_BR_ALWAYS) : EndIf
EndProcedure

; Behind block k, whose lanes wait for blocks further on: the next block may be one only entered
; together, from elsewhere, and it does not ask who waits. Go to the first one they can wait for.
Procedure vsvPass(k.i)
  Protected *blk.VscBlk,*x.VscBlk,j.i,s.i
  If k+1>=vscOrdCount Or vsvOneWay(k) : ProcedureReturn : EndIf
  If PeekA(vsvWhole+k+1)=0 Or PeekA(vsvDirect+k+1)=0 : ProcedureReturn : EndIf
  For s=k+2 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,s))
    For j=0 To *blk\npred-1
      *x=vscBlkAt(vscP(*blk\preds+j)) : If *x\order<=k And vsvOneWay(*x\order)=0 : vsvJump(s,#V3DQ_BR_ALWAYS) : ProcedureReturn : EndIf
    Next
  Next
  vscFail(#VSC_ERR_INTERNAL,0,"lanes wait for no block")
EndProcedure

Procedure vsvBlock(k.i)
  Protected b.i=vscL(vscOrd,k),*blk.VscBlk=vscBlkAt(b),*x.VscBlk,*d.VscIns,i.i,j.i,y.i,n.i,wake.i
  vsvK=k : PokeL(vsvBlockIp+k*4,V3dQpuCount()) : PokeL(vsvBlockUni+k*4,vsvUniCount)
  For j=0 To *blk\npred-1 : *x=vscBlkAt(vscP(*blk\preds+j)) : If (*x\order+1<>k Or vsvTurns(k-1)) And vsvOneWay(*x\order)=0 : wake=1 : EndIf : Next
  vsvAll=PeekA(vsvWhole+k)
  If wake : vsvPushWaiting(k) : vsvWaitFor(-1,#V3DQ_COND_IFA) : EndIf
  i=*blk\first
  While i<>0 And vscErr=0
    *d=vscInsAt(i) : vsvInstruction(i) : i=*d\nxt
  Wend
  vsvWaitMemory()
  If *blk\yes=0 : ProcedureReturn : EndIf
  *x=vscBlkAt(*blk\yes) : y=*x\order
  If vsvOneWay(k) : vsvLeaveTogether(b,k)
  ElseIf *blk\cond=0
    vsvPushRunning() : vsvLeave(b,y,#V3DQ_COND_IFA)
  Else
    *x=vscBlkAt(*blk\no) : n=*x\order
    ; The way that is not simply the next block goes first; whoever still runs then
    ; takes the other one.
    vsvPushRunning()
    If y<>k+1
      vsvPushCondition(*blk\cond,1,1) : vsvLeave(b,y,#V3DQ_COND_IFA) : j=n
    Else
      vsvPushCondition(*blk\cond,0,1) : vsvLeave(b,n,#V3DQ_COND_IFA) : j=y
    EndIf
    vsvPushRunning() : vsvLeave(b,j,#V3DQ_COND_IFA)
  EndIf
  ; Loops that end here, the inner one first.
  For j=k To 0 Step -1
    *x=vscBlkAt(vscL(vscOrd,j)) : If *x\loopEnd=k And vsvTurns(k,j) : vsvJumpBack(j) : EndIf
  Next
  vsvPass(k)
EndProcedure

; Every word of a load right behind the load, wherever it was asked for.
Procedure vsvGatherResults()
  Protected k.i,i.i,nxt.i,*blk.VscBlk,*d.VscIns
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : nxt=*d\nxt
      If *d\op=#VSC_RES And *d\prv<>vscArg(i,0) : vscDetach(i) : vscInsertAfter(i,vscArg(i,0)) : EndIf
      i=nxt
    Wend
  Next
EndProcedure

; What the chip puts into registers, taken before anything else.
Procedure vsvPayload(emit.i)
  Protected i.i,k.i,bits.i=6,n.i=vscLocal[0]*vscLocal[1]*vscLocal[2],*blk.VscBlk=vscBlkAt(vscL(vscOrd,0)),*d.VscIns
  If n>64 : bits=7 : EndIf : If n>128 : bits=8 : EndIf
  If emit=0 : For k=0 To 2 : vsvHold[k]=-1 : Next : EndIf
  i=*blk\first
  While i<>0
    *d=vscInsAt(i)
    If *d\op=#VSC_INPUT And vscStage=#VSC_STAGE_FRAGMENT And emit=0
      If (*d\p&3)=0 : k=Bool(*d\p&4) : If vsvHold[k]<vscL(vsvPos,i) : vsvHold[k]=vscL(vsvPos,i) : EndIf : EndIf
    EndIf
    If *d\op=#VSC_BUILTIN
      If emit=0 And vscStage<>#VSC_STAGE_VERTEX : For k=0 To 2 : If vsvHold[k]<vscL(vsvBlockStart,0) : vsvHold[k]=vscL(vsvBlockStart,0) : EndIf : Next : EndIf
      If emit
        vsvOpen(i) : vsvImmOn=1 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_A : vsvMuxB=#V3DQ_MUX_B
        Select *d\imm
          Case 15                                                          ; the pixel
            Select *d\p
              Case 0 : vsvOut(V3dQpuAdd0(#V3DQ_A_FXCD,vsvDst,vsvDstMagic))
              Case 1 : vsvOut(V3dQpuAdd0(#V3DQ_A_FYCD,vsvDst,vsvDstMagic))
              Case 2 : vsvMoveRaw(#V3DQ_MUX_A,2,vsvDst,vsvDstMagic,0,0,0)
              Default : vsvMoveRaw(#V3DQ_MUX_A,0,vsvDst,vsvDstMagic,0,0,0)
            EndSelect
          Case #VSC_BUILTIN_PIXEL : If *d\p : vsvOut(V3dQpuAdd0(#V3DQ_A_YCD,vsvDst,vsvDstMagic)) : Else : vsvOut(V3dQpuAdd0(#V3DQ_A_XCD,vsvDst,vsvDstMagic)) : EndIf
          Case 17 : vsvOut(V3dQpuAdd0(#V3DQ_A_REVF,vsvDst,vsvDstMagic))
          Case 18 : vsvOut(V3dQpuAdd0(#V3DQ_A_SAMPID,vsvDst,vsvDstMagic))
          Case 20 : vsvOut(V3dQpuAdd0(#V3DQ_A_MSF,vsvDst,vsvDstMagic))
          Case #VSC_BUILTIN_INSTANCE : vsvRead(vscConst(0),0) : vsvAdd(#V3DQ_A_LDVPMV_IN,vsvDst,vsvDstMagic,0,0,0)
          Case #VSC_BUILTIN_BASEINSTANCE : vsvRead(vscConst(vsvReads&1),0) : vsvAdd(#V3DQ_A_LDVPMV_IN,vsvDst,vsvDstMagic,0,0,0)
          Case 42 : vsvRead(vscConst((vsvReads&1)+((vsvReads>>1)&1)),0) : vsvAdd(#V3DQ_A_LDVPMV_IN,vsvDst,vsvDstMagic,0,0,0)
          Case 29 : vsvRa=2 : vsvImm=-bits : vsvAdd(#V3DQ_A_SHR,vsvDst,vsvDstMagic,0,0,0)    ; the invocation in its group
          Case 26
            If *d\p=1 : vsvImm=-16 : vsvAdd(#V3DQ_A_SHR,vsvDst,vsvDstMagic,0,0,0)
            Else
              vsvImmOn=0 : vsvRa=*d\p : vsvLoadConst($FFFF,3) : vsvMuxB=#V3DQ_MUX_R3 : vsvAdd(#V3DQ_A_AND,vsvDst,vsvDstMagic,0,0,0)
            EndIf
          Case #VSC_BUILTIN_GROUPSLOT
            vsvRa=2 : vsvImm=-16 : vsvAdd(#V3DQ_A_SHR,#V3DQ_WADDR_R0,1,0,0,0)
            vsvImmOn=0 : vsvRa=0 : vsvLoadConst((1<<(16-bits))-1,3) : vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=#V3DQ_MUX_R3 : vsvAdd(#V3DQ_A_AND,vsvDst,vsvDstMagic,0,0,0)
          Case #VSC_BUILTIN_SCRATCH                                                          ; base + thread * bytes + lane * 4
            vsvOut(V3dQpuAdd0(#V3DQ_A_TIDX,#V3DQ_WADDR_R0,1)) : vsvLoadConst(vsvSlots*64,3)
            vsvImmOn=0 : vsvRa=0 : vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=#V3DQ_MUX_R3 : vsvMul(#V3DQ_M_UMUL24,#V3DQ_WADDR_R0,1)
            vsvOut(V3dQpuAdd0(#V3DQ_A_EIDX,#V3DQ_WADDR_R1,1))
            vsvImmOn=1 : vsvImm=2 : vsvMuxA=#V3DQ_MUX_R1 : vsvMuxB=#V3DQ_MUX_B : vsvAdd(#V3DQ_A_SHL,#V3DQ_WADDR_R1,1,0,0,0)
            vsvImmOn=0 : vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=#V3DQ_MUX_R1 : vsvAdd(#V3DQ_A_ADD,#V3DQ_WADDR_R0,1,0,0,0)
            vsvLoadUniform(#VSC_U_SCRATCH,vsvSlots*64,0,3)
            vsvMuxA=#V3DQ_MUX_R0 : vsvMuxB=#V3DQ_MUX_R3 : vsvAdd(#V3DQ_A_ADD,vsvDst,vsvDstMagic,0,0,0)
          Default : vscFail(#VSC_ERR_UNSUPPORTED,*d\imm,"a shader reads a built-in this chip does not have")
        EndSelect
        vsvClose(i)
      EndIf
    EndIf
    i=*d\nxt
  Wend
EndProcedure

; What the finished code says about the stage around it.
Procedure vsvInterface()
  Protected k.i,i.i,nxt.i,n.i,color.i,own.i,switches.i,*blk.VscBlk,*d.VscIns,Dim point.i[2]
  vsvReads=0 : vsvWritesDepth=0 : vsvCovers=0 : vsvStores=0 : vsvVaryCount=0 : vsvVaryDone=-1 : vsvLast=0 : vsvInputs=0
  For k=0 To 31 : vsvAttr[k]=0 : vsvSlot[k]=0 : Next
  vsvVary=vscTake(1024) : If vscErr<>0 : ProcedureReturn : EndIf
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i) : nxt=*d\nxt
      Select *d\op
        Case #VSC_LOAD,#VSC_ATOM,#VSC_TEX,#VSC_IMGLD,#VSC_IMGATOM,#VSC_BARRIER : switches=1 : If *d\op=#VSC_ATOM Or *d\op=#VSC_IMGATOM : vsvStores=1 : EndIf
        Case #VSC_STORE,#VSC_IMGST : vsvStores=1
        Case #VSC_KILL,#VSC_COVER : vsvCovers=1
        Case #VSC_TLBZ : own=1
        Case #VSC_TLBC : color=1
        Case #VSC_INPUT
          If vscStage=#VSC_STAGE_VERTEX
            If *d\imm>=128 : vscFail(#VSC_ERR_LIMIT,*d\imm>>2,"the vertex shader reads an attribute beyond location 31") : ProcedureReturn : EndIf
            If (vscKey\blueFirst&(1<<(*d\imm>>2))) And (*d\imm&1)=0 : *d\imm=*d\imm!2 : EndIf
            If vsvAttr[*d\imm>>2]<=(*d\imm&3) : vsvAttr[*d\imm>>2]=(*d\imm&3)+1 : EndIf
          ElseIf *d\imm>=#VSC_INPUT_POINT : point[*d\imm&1]=i : EndIf
        Case #VSC_BUILTIN
          If *d\imm=#VSC_BUILTIN_INSTANCE : vsvReads=vsvReads|1 : ElseIf *d\imm=#VSC_BUILTIN_BASEINSTANCE : vsvReads=vsvReads|2 : ElseIf *d\imm=42 And vscStage=#VSC_STAGE_VERTEX : vsvReads=vsvReads|4 : EndIf
      EndSelect
      i=nxt
    Wend
  Next
  If point[0] Or point[1]
    ; The chip hands these over before the others, always both, x first.
    k=vscCur : vscCur=vscL(vscOrd,0) : *blk=vscBlkAt(vscCur)
    For n=1 To 0 Step -1
      If point[n]=0 : point[n]=vscEmit(#VSC_INPUT,0,0,0,0,#VSC_INPUT_POINT+n,0,0) : If vscErr<>0 : ProcedureReturn : EndIf : EndIf
      If point[n]<>*blk\first : vscDetach(point[n]) : vscInsertBefore(point[n],*blk\first) : EndIf
    Next
    vscCur=k
  EndIf
  If vsvReads And vscKey\active : If vsvAttr[vscKey\active-1]=0 : vsvAttr[vscKey\active-1]=1 : EndIf : EndIf
  vsvInputs=(vsvReads&1)+((vsvReads>>1)&1)+((vsvReads>>2)&1)
  For k=0 To 31 : vsvSlot[k]=vsvInputs : vsvInputs=vsvInputs+vsvAttr[k] : Next
  vsvSingle=Bool(vscStage=#VSC_STAGE_VERTEX And switches=0)
  ; The depth goes through the shader when pixels may still drop out in it, and when it stores: otherwise the chip leaves
  ; out what fails the tests before the shader runs, and its stores are missing.
  vsvBlank=0 : If own : vsvWritesDepth=1 : ElseIf vscEarlyTests : vsvBlank=Bool(color=0) : ElseIf color=0 Or vsvCovers Or vsvStores : vsvWritesDepth=2 : EndIf
EndProcedure

XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_schedule.pbi"

; The memory unit's queue has 16 places a processor. Do the longest accesses fit into
; the four that each of four threads has? The words stored count, and the address.
Procedure.i vsvFits()
  Protected k.i,i.i,*blk.VscBlk,*d.VscIns
  For k=0 To vscOrdCount-1
    *blk=vscBlkAt(vscL(vscOrd,k)) : i=*blk\first
    While i<>0
      *d=vscInsAt(i)
      Select *d\op
        Case #VSC_STORE : If *d\p>3 : ProcedureReturn 0 : EndIf
        Case #VSC_ATOM : If *d\n>4 : ProcedureReturn 0 : EndIf
        Case #VSC_TEX,#VSC_IMGLD,#VSC_IMGST,#VSC_IMGATOM : If *d\n>7 : ProcedureReturn 0 : EndIf         ; three setup words and the address are none of the others
      EndSelect
      i=*d\nxt
    Wend
  Next
  ProcedureReturn 1
EndProcedure

; The program for what AnvilVscCompile left. Its size in bytes, or 0 with vscErr set.
Procedure.i AnvilVscGenerate(code.i,codeBytes.i)
  Protected places.i,k.i,mark.i,done.i
  vsvErr=0 : vsvUniCount=0 : vsvPending=0 : vsvScratch=0 : vsvSlots=0 : vsvReloads=0
  vsvBlockStart=vscTake(vscOrdCount*4) : vsvBlockEnd=vscTake(vscOrdCount*4) : vsvBlockIp=vscTake(vscOrdCount*4) : vsvBlockUni=vscTake(vscOrdCount*4)
  ; An instruction reads one word at most, so the space for the program is the limit, and not a number of its own.
  vsvUniRoom=codeBytes/8 : vsvUni=vscTake(vsvUniRoom*SizeOf(VscUniform)) : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vsvGatherResults() : vsvInterface() : mark=vscTop : If vscErr<>0 : ProcedureReturn 0 : EndIf
  Repeat
    ; Again from the start after each value that had to give way.
    vscTop=mark
    vsvReg=vscAlloc((vscInsCount+64)*4) : vsvFlag=vscAlloc((vscInsCount+64)*4)
    vsvStart=vscTake(vscInsCount*4) : vsvEnd=vscTake(vscInsCount*4) : vsvPos=vscTake(vscInsCount*4)
    If vscErr<>0 : ProcedureReturn 0 : EndIf
    For k=0 To vscInsCount-1 : PokeL(vsvEnd+k*4,-1) : PokeL(vsvStart+k*4,0) : PokeL(vsvPos+k*4,0) : Next
    places=vsvPlaces() : If vscErr<>0 : ProcedureReturn 0 : EndIf
    vsvPayload(0) : done=vsvAllocate(places,vsvLimit) : If vscErr<>0 : ProcedureReturn 0 : EndIf
    If done=0
      If vsvVictimCount=0 Or vsvSlots>=512 : vscFail(#VSC_ERR_LIMIT,vsvLimit,"the shader needs more registers and memory at once than this chip has") : ProcedureReturn 0 : EndIf
      For k=0 To vsvVictimCount-1 : vsvSpill(vscL(vsvVictims,k)) : Next
    EndIf
  Until done<>0 Or vscErr<>0
  If vsvReloads>0 : vsvSingle=0 : EndIf
  vsvFour=Bool(vsvRegisters<=32 And vsvSlots=0) : If vsvFour : vsvFour=vsvFits() : EndIf
  vsvTogether() : If vscErr<>0 : ProcedureReturn 0 : EndIf
  vsvOut(V3dQpuProgramBeginSeg(code,codeBytes,vsvSingle)) : vsvPayload(1)
  If vsvWaits>=0
    ; Every lane runs, except those of a group's last batch that have no invocation.
    vsvImmOn=1 : vsvImm=0 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_B : vsvMuxB=#V3DQ_MUX_B : vsvAdd(#V3DQ_A_OR,vsvWaits,0,0,0,0)
    If vscStage=#VSC_STAGE_COMPUTE And ((vscLocal[0]*vscLocal[1]*vscLocal[2])&15)<>0
      V3dQpuReset() : V3dQpuAdd(#V3DQ_A_MSF,#V3DQ_WADDR_NOP,1,0,0) : V3dQpuFlags(0,0,#V3DQ_PF_PUSHZ,0,0,0) : vsvOut(V3dQpuEmit())
      vsvImmOn=1 : vsvImm=-1 : vsvRa=0 : vsvRb=0 : vsvMuxA=#V3DQ_MUX_B : vsvMuxB=#V3DQ_MUX_B : vsvAdd(#V3DQ_A_OR,vsvWaits,0,#V3DQ_COND_IFA,0,0)
    EndIf
  EndIf
  k=0
  While k<vscOrdCount And vscErr=0 : vsvBlock(k) : k=k+1 : Wend
  vsvLand() : vsvAll=0
  If vscStage=#VSC_STAGE_COMPUTE : vsvOut(V3dQpuThreadEnd())
  Else
    vsvLastSwitch() : If vscStage=#VSC_STAGE_VERTEX : vsvOut(V3dQpuAdd0(#V3DQ_A_VPMWT,#V3DQ_WADDR_NOP,1)) : EndIf
    vsvOut(V3dQpuProgramEndThrsw())
  EndIf
  vsvOut(V3dQpuProgramEnd())
  If vscErr<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn vscSchedule(code,V3dQpuProgramBytes()/8)*8
EndProcedure
