; The finished program once more: the same instructions in a better order.
; SPDX-License-Identifier: MIT
;
; The generator writes one operation an instruction, where the chip has room for an
; addition, a multiplication and a signal at once, and leaves the slots behind a
; thread switch or a branch empty. This pass takes the words between two switches or
; branches, works out which needs which, and packs them anew. The rules are those of
; Mesa's qpu_schedule.c, qpu_pack.c and qpu_validate.c (MIT, licenses/Mesa-MIT.txt).
;
; What reads the uniform stream keeps its order, and so do the memory unit, the tile
; buffer and the vertex memory each. Loads of inputs depend on the exact distance of
; their instructions and stay as they are.

#VSS_MOST=192                                    ; instructions looked at together
#VSS_FLAGS=$40 : #VSS_RTOP=$80                    ; behind the six accumulators: the flags, the upper half of a multiplication
#VSS_UNIFORM=$100 : #VSS_MEMORY=$200 : #VSS_TILE=$400 : #VSS_VERTEX=$800 : #VSS_SYNC=$1000 : #VSS_PIXEL=$2000
#VSS_NOP=$3C003186BB800000
Global Dim vssWord.q[#VSS_MOST+1]
Global Dim vssRead.q[#VSS_MOST+1]                 ; registers, a bit each
Global Dim vssWrite.q[#VSS_MOST+1]
Global Dim vssIn.l[#VSS_MOST+1]                   ; accumulators and the rest
Global Dim vssOut.l[#VSS_MOST+1]
Global Dim vssEdge.l[#VSS_MOST*#VSS_MOST/2]        ; who needs whom: those of instruction i from vssEdgeAt[i] on, twice their
Global Dim vssEdgeAt.l[#VSS_MOST+1]               ; number, and one more when they may be in the same instruction, but not earlier
Global Dim vssWait.l[#VSS_MOST+1]                 ; how many it still waits for
Global Dim vssKind.l[#VSS_MOST+1]                 ; what it occupies: 1 the addition unit, 2 the multiplication, 4 another; its signal*8
Global Dim vssHeight.l[#VSS_MOST+1]
Global Dim vssNext.l[#VSS_MOST+1]                 ; those not placed yet, the most urgent first; the chain begins at #VSS_MOST
Global Dim vssPrev.l[#VSS_MOST+1]
Global Dim vssHead.l[2048]                        ; the first of a height
Global Dim vssMine.l[4]                           ; those of the instruction being made
Global vssCount.i

; How many operands an operation of the addition unit has; the other fields name it.
Procedure.i vssAddReads(op.i)
  If op=187 : ProcedureReturn 0 : EndIf
  If op=186 Or op=188 Or (op>=245 And op<=247) Or op=252 : ProcedureReturn 1 : EndIf
  ProcedureReturn 2
EndProcedure
Procedure.i vssMulReads(op.i,b.i)
  If op=15 : ProcedureReturn Bool(b<>4) : EndIf
  If op=14 : ProcedureReturn 1 : EndIf
  ProcedureReturn 2
EndProcedure
Procedure.i vssHasAdd(w.q) : ProcedureReturn Bool((w&$FF03F000)<>$BB000000) : EndProcedure
Procedure.i vssHasMul(w.q) : ProcedureReturn Bool(((w>>58)&63)<>15 Or ((w>>18)&63)<>32) : EndProcedure
; Does a signal keep a register's number where conditions would be?
Procedure.i vssSignalWrites(s.i)
  ProcedureReturn Bool((s>=4 And s<=14) Or s=16 Or s=17 Or s=20 Or s=21 Or s=25 Or s=31)
EndProcedure
Procedure.i vssSwitches(s.i)
  ProcedureReturn Bool(s=1 Or s=3 Or s=5 Or s=7 Or s=9 Or s=11 Or s=13 Or s=19 Or s=21)
EndProcedure
Procedure.i vssSmall(s.i) : ProcedureReturn Bool(s=14 Or s=15 Or s=31) : EndProcedure
Procedure.i vssIsBranch(w.q) : ProcedureReturn Bool(((w>>58)&63)=0 And ((w>>53)&24)=16) : EndProcedure

; An operand of instruction i.
Procedure vssOperand(i.i,mux.i,w.q)
  If mux<6 : vssIn[i]=vssIn[i]|(1<<mux)
  ElseIf mux=6 : vssRead[i]=vssRead[i]|(1<<((w>>6)&63))
  ElseIf vssSmall((w>>53)&31)=0 : vssRead[i]=vssRead[i]|(1<<(w&63)) : EndIf
EndProcedure
; A result of it. 0 when it goes somewhere this pass does not know.
Procedure.i vssResult(i.i,place.i,magic.i)
  Protected both.i
  If magic=0 : vssWrite[i]=vssWrite[i]|(1<<place) : ProcedureReturn 1 : EndIf
  If place<6 : vssOut[i]=vssOut[i]|(1<<place) : ProcedureReturn 1 : EndIf
  Select place
    Case 6 : ProcedureReturn 1
    Case 7 : both=#VSS_TILE
    Case 8 : both=#VSS_TILE|#VSS_UNIFORM
    Case 11,12,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46 : both=#VSS_MEMORY
    Case 13 : both=#VSS_MEMORY|#VSS_UNIFORM
    Case 18 : both=#VSS_SYNC|#VSS_MEMORY
    Default : ProcedureReturn 0
  EndSelect
  vssIn[i]=vssIn[i]|both|#VSS_PIXEL : vssOut[i]=vssOut[i]|both
  ProcedureReturn 1
EndProcedure
; Take word w as instruction i. 0 when it has to stay where it is.
Procedure.i vssTake(i.i,w.q)
  Protected s.i=(w>>53)&31,c.i=(w>>46)&127,op.i=(w>>24)&255,a.i=(w>>12)&7,b.i=(w>>15)&7,n.i
  vssWord[i]=w : vssRead[i]=0 : vssWrite[i]=0 : vssIn[i]=0 : vssOut[i]=0
  If vssIsBranch(w)
    ; Its condition, and where the uniforms go on.
    vssIn[i]=#VSS_FLAGS|#VSS_UNIFORM|#VSS_PIXEL|#VSS_MEMORY|#VSS_TILE : vssOut[i]=#VSS_UNIFORM : ProcedureReturn 1
  EndIf
  ; --- the addition unit
  If vssHasAdd(w)
    n=vssAddReads(op) : If n : vssOperand(i,a,w) : EndIf : If n>1 : vssOperand(i,b,w) : EndIf
    Select op
      Case 186
        If b>=2 And b<=4 : ProcedureReturn 0 : EndIf
        If b=6 : vssIn[i]=vssIn[i]|#VSS_PIXEL|#VSS_MEMORY|#VSS_TILE : vssOut[i]=vssOut[i]|#VSS_PIXEL|#VSS_MEMORY|#VSS_TILE : EndIf
        If b=7 : ProcedureReturn 0 : EndIf
      Case 187
        If b=0 And a>=2 : vssIn[i]=vssIn[i]|#VSS_FLAGS : EndIf
        If b=2
          If a=0 : vssIn[i]=vssIn[i]|#VSS_PIXEL|#VSS_TILE                       ; not behind a depth
          ElseIf a=5 : vssIn[i]=vssIn[i]|#VSS_MEMORY : vssOut[i]=vssOut[i]|#VSS_MEMORY
          ElseIf a=6 : vssIn[i]=vssIn[i]|#VSS_VERTEX : vssOut[i]=vssOut[i]|#VSS_VERTEX
          ElseIf a=7 : vssIn[i]=vssIn[i]|#VSS_FLAGS : EndIf
        ElseIf b=3 : vssIn[i]=vssIn[i]|#VSS_FLAGS : EndIf
      Case 188 : If b<3 : vssIn[i]=vssIn[i]|#VSS_VERTEX : vssOut[i]=vssOut[i]|#VSS_VERTEX : EndIf
      Case 189 : ProcedureReturn 0
      Case 248 : vssIn[i]=vssIn[i]|#VSS_VERTEX : vssOut[i]=vssOut[i]|#VSS_VERTEX
    EndSelect
    If op<>248 : If vssResult(i,(w>>32)&63,(w>>44)&1)=0 : ProcedureReturn 0 : EndIf : EndIf
  EndIf
  ; --- the multiplication unit
  If vssHasMul(w)
    op=(w>>58)&63 : n=vssMulReads(op,(w>>21)&7) : If n : vssOperand(i,(w>>18)&7,w) : EndIf : If n>1 : vssOperand(i,(w>>21)&7,w) : EndIf
    If op=10 : vssOut[i]=vssOut[i]|#VSS_RTOP : ElseIf op=3 : vssIn[i]=vssIn[i]|#VSS_RTOP : vssOut[i]=vssOut[i]|#VSS_RTOP : EndIf      ; used up
    If vssResult(i,(w>>38)&63,(w>>45)&1)=0 : ProcedureReturn 0 : EndIf
  EndIf
  ; --- signals and conditions
  Select s
    Case 0,1,15
    Case 4,5,31 : vssIn[i]=vssIn[i]|#VSS_MEMORY : vssOut[i]=vssOut[i]|#VSS_MEMORY
    Case 12,13 : vssIn[i]=vssIn[i]|#VSS_UNIFORM : vssOut[i]=vssOut[i]|#VSS_UNIFORM
    Case 18,19 : vssIn[i]=vssIn[i]|#VSS_UNIFORM|#VSS_MEMORY : vssOut[i]=vssOut[i]|#VSS_UNIFORM|#VSS_MEMORY
    Default : ProcedureReturn 0
  EndSelect
  If vssSignalWrites(s) : ProcedureReturn vssResult(i,c&63,c>>6) : EndIf
  If c
    If (c<$20 And (c&15)>3) Or c>=$20 : vssIn[i]=vssIn[i]|#VSS_FLAGS : EndIf
    If c<$20 Or (c<$40 And (c&3)) Or (c>=$40 And (c&12)) : vssOut[i]=vssOut[i]|#VSS_FLAGS : EndIf
  EndIf
  ProcedureReturn 1
EndProcedure

; --- two instructions as one -----------------------------------------------------------
; An addition, subtraction or copy moves to the multiplication unit, which can do them too.
Procedure.q vssOverToMul(w.q)
  Protected op.i=(w>>24)&255,a.i=(w>>12)&7,b.i=(w>>15)&7,c.i=(w>>46)&127
  Select op
    Case 56 : op=1
    Case 60 : op=2
    Case 182 : If a<>b : ProcedureReturn 0 : EndIf : op=15 : b=7
    Default : ProcedureReturn 0
  EndSelect
  If vssSignalWrites((w>>53)&31)=0 And c
    If c<4 : c=c|$10 : ElseIf c>=$20 And c<$30 And (c&3)=0 : c=c|$10 : Else : ProcedureReturn 0 : EndIf
  EndIf
  ProcedureReturn (w&$03E0000000000FFF)|(op<<58)|(c<<46)|(((w>>44)&1)<<45)|(1<<44)|(((w>>32)&63)<<38)|(6<<32)|(187<<24)|(b<<21)|(a<<18)
EndProcedure
Procedure.i vssSignals2(x.i,y.i)
  If x=4 And y=15 : ProcedureReturn 31 : EndIf
  ProcedureReturn -1
EndProcedure
Procedure.i vssSignals(x.i,y.i)                  ; both signals in one, or -1
  If x=0 : ProcedureReturn y : ElseIf y=0 : ProcedureReturn x : EndIf
  If x>y : ProcedureReturn vssSignals2(y,x) : EndIf
  ProcedureReturn vssSignals2(x,y)
EndProcedure
; The registers' numbers in word w changed: what stood in field A comes from field fromA, B from fromB.
; 0 when that would turn an operation into another.
Procedure.i vssOrder(op.i,a.i,b.i) : ProcedureReturn Bool((((op>>2)&3)<<3)+a>((op&3)<<3)+b) : EndProcedure
Procedure.q vssRename(w.q,fromA.i,fromB.i)
  Protected op.i=(w>>24)&255,a.i=(w>>12)&7,b.i=(w>>15)&7,m.i=(w>>18)&7,n.i=(w>>21)&7,x.i=a,y.i=b,r.i
  If vssHasAdd(w)
    r=vssAddReads(op)
    If r : If x=6 : x=fromA : ElseIf x=7 : x=fromB : EndIf : EndIf
    If r>1 : If y=6 : y=fromA : ElseIf y=7 : y=fromB : EndIf : EndIf
    ; Which of two operations this is, the order of the operands says.
    If op<48 Or (op>=128 And op<176) : If vssOrder(op,a,b)<>vssOrder(op,x,y) : ProcedureReturn 0 : EndIf : EndIf
  EndIf
  If vssHasMul(w)
    r=vssMulReads((w>>58)&63,n)
    If r>1 : If n=6 : n=fromA : ElseIf n=7 : n=fromB : EndIf : EndIf
    If r : If m=6 : m=fromA : ElseIf m=7 : m=fromB : EndIf : EndIf
  EndIf
  ProcedureReturn (w&~$FFF000)|(x<<12)|(y<<15)|(m<<18)|(n<<21)
EndProcedure
; Does the word read register field A (6) or B (7)?
Procedure.i vssUses(w.q,field.i)
  Protected r.i
  If field=7 And vssSmall((w>>53)&31) : ProcedureReturn 0 : EndIf
  If vssHasAdd(w)
    r=vssAddReads((w>>24)&255) : If (r And ((w>>12)&7)=field) Or (r>1 And ((w>>15)&7)=field) : ProcedureReturn 1 : EndIf
  EndIf
  If vssHasMul(w)
    r=vssMulReads((w>>58)&63,(w>>21)&7) : If (r And ((w>>18)&7)=field) Or (r>1 And ((w>>21)&7)=field) : ProcedureReturn 1 : EndIf
  EndIf
  ProcedureReturn 0
EndProcedure
Procedure.i vssIsUnit(place.i,magic.i)
  ProcedureReturn Bool(magic And (place=7 Or place=8 Or (place>=11 And place<=46)))
EndProcedure
Procedure.i vssUnits(w.q)                        ; how many units beside the two arithmetic ones it uses: one is allowed
  Protected s.i=(w>>53)&31,op.i=(w>>24)&255,b.i=(w>>15)&7,a.i=(w>>12)&7,n.i=Bool((s>=4 And s<=7) Or (s>=16 And s<=21) Or s=31)
  If vssHasAdd(w)
    ; the vertex memory, waiting for one of them, and what computes reciprocals, roots, powers and sines
    n=n+Bool(op=248 Or op=188 Or op=189 Or (op=186 And b=5) Or (op=187 And b=2 And (a=5 Or a=6)) Or vssIsUnit((w>>32)&63,(w>>44)&1))
  EndIf
  If vssHasMul(w) : n=n+vssIsUnit((w>>38)&63,(w>>45)&1) : EndIf
  ProcedureReturn n
EndProcedure
; x and y in one instruction, or 0.
Procedure.q vssMerge(x.q,y.q)
  Protected s.i,c.i,p.i,q.i,small.i,ra.i,rb.i,useA.i,useB.i,mapA.i=6,mapB.i=7,r.i,t.q
  If vssHasAdd(x) And vssHasAdd(y)
    If vssHasMul(x) Or vssHasMul(y) : ProcedureReturn 0 : EndIf
    t=vssOverToMul(y) : If t : y=t : Else : x=vssOverToMul(x) : If x=0 : ProcedureReturn 0 : EndIf : EndIf
  EndIf
  If (vssHasMul(x) And vssHasMul(y)) Or vssUnits(x)+vssUnits(y)>1 : ProcedureReturn 0 : EndIf
  s=vssSignals((x>>53)&31,(y>>53)&31) : If s<0 : ProcedureReturn 0 : EndIf
  ; --- conditions, or a signal's register in their place
  p=(x>>46)&127 : q=(y>>46)&127
  If vssSignalWrites((x>>53)&31) : If q : ProcedureReturn 0 : EndIf : c=p
  ElseIf vssSignalWrites((y>>53)&31) : If p : ProcedureReturn 0 : EndIf : c=q
  ElseIf p=0 Or q=0 : c=p|q
  Else
    If p>q : c=p : p=q : q=c : EndIf
    If p>=$20 And p<$30 And (p&3)=0 And q>=$30 And q<$40 And (q&3)=0 : c=$40|((q&12)<<2)|((p&12)>>2)
    ElseIf p>$10 And p<$14 And q>=$20 And q<$30 And (q&3)=0 : c=q|(p&3)
    ElseIf p<4 And q>=$30 And q<$40 And (q&3)=0 : c=q|p
    Else : ProcedureReturn 0 : EndIf
  EndIf
  ; --- registers: two, or one beside a small number
  small=vssSmall((x>>53)&31)|vssSmall((y>>53)&31)
  ra=(x>>6)&63 : rb=x&63 : useA=vssUses(x,6) : useB=vssUses(x,7)
  If vssSmall((y>>53)&31)
    If vssSmall((x>>53)&31) : If rb<>(y&63) : ProcedureReturn 0 : EndIf
    ElseIf useB
      If useA And ra<>rb : ProcedureReturn 0 : EndIf
      x=vssRename(x,6,6) : If x=0 : ProcedureReturn 0 : EndIf
      ra=rb : useA=1
    EndIf
    rb=y&63 : useB=0
  EndIf
  For p=6 To 7
    If vssUses(y,p)
      r=(y>>6)&63 : If p=7 : r=y&63 : EndIf
      If useA And ra=r : q=6
      ElseIf useB And rb=r : q=7
      ElseIf useA=0 : useA=1 : ra=r : q=6
      ElseIf useB=0 And small=0 : useB=1 : rb=r : q=7
      Else : ProcedureReturn 0 : EndIf
      If p=6 : mapA=q : Else : mapB=q : EndIf
    EndIf
  Next
  y=vssRename(y,mapA,mapB) : If y=0 : ProcedureReturn 0 : EndIf
  If useA=0 : ra=0 : EndIf : If useB=0 And small=0 : rb=0 : EndIf
  ; --- each unit from whom it has work of
  t=(s<<53)|(c<<46)|(ra<<6)|rb
  If vssHasAdd(x) : t=t|(x&$0000103FFF03F000) : Else : t=t|(y&$0000103FFF03F000) : EndIf
  If vssHasMul(x) : t=t|(x&$FC002FC000FC0000) : Else : t=t|(y&$FC002FC000FC0000) : EndIf
  ProcedureReturn t
EndProcedure

; --- the order --------------------------------------------------------------------------
Procedure.i vssKindOf(w.q) : ProcedureReturn vssHasAdd(w)|(vssHasMul(w)<<1)|(vssUnits(w)<<2)|(((w>>53)&31)<<8) : EndProcedure
; Who has to be over before (or be with) whom, and what each occupies.
Procedure vssLinks()
  Protected i.i,j.i,n.i,wr.q,rd.q,out.i,in.i,*w,*r,*o,*u
  For j=0 To vssCount-1 : vssWait[j]=0 : vssKind[j]=vssKindOf(vssWord[j]) : Next
  For i=0 To vssCount-1
    vssEdgeAt[i]=n : wr=vssWrite[i] : rd=vssRead[i] : out=vssOut[i] : in=vssIn[i]
    *w=@vssWrite[0]+i*8+8 : *r=@vssRead[0]+i*8+8 : *o=@vssOut[0]+i*4+4 : *u=@vssIn[0]+i*4+4
    For j=i+1 To vssCount-1
      If (wr&(PeekQ(*r)|PeekQ(*w)))|(out&(PeekL(*u)|PeekL(*o))) : vssEdge[n]=j<<1 : n=n+1 : vssWait[j]=vssWait[j]+1
      ElseIf (rd&PeekQ(*w))|(in&PeekL(*o)) : vssEdge[n]=(j<<1)|1 : n=n+1 : vssWait[j]=vssWait[j]+1 : EndIf
      *w=*w+8 : *r=*r+8 : *o=*o+4 : *u=*u+4
    Next
  Next
  vssEdgeAt[vssCount]=n
EndProcedure
; How long the longest way from each to the end is; the end of the piece counts most. Then the chain of all of them.
Procedure vssHeights(last.i)
  Protected i.i,k.i,h.i,most.i=1,slow.i,op.i,e.i,at.i
  For i=vssCount-1 To 0 Step -1
    h=1 : If i=last : h=1000 : EndIf
    ; Reciprocals and their kind take their time.
    slow=1 : op=(vssWord[i]>>24)&255 : If vssIsBranch(vssWord[i])=0 And ((op=186 And ((vssWord[i]>>15)&7)=5) Or (op=188 And ((vssWord[i]>>15)&7)>2)) : slow=3 : EndIf
    For k=vssEdgeAt[i] To vssEdgeAt[i+1]-1
      e=vssEdge[k] : op=vssHeight[e>>1] : If (e&1)=0 : op=op+slow : EndIf
      If op>h : h=op : EndIf
    Next
    vssHeight[i]=h : If h>most : most=h : EndIf
  Next
  For h=1 To most : vssHead[h]=-1 : Next
  For i=vssCount-1 To 0 Step -1 : vssNext[i]=vssHead[vssHeight[i]] : vssHead[vssHeight[i]]=i : Next
  at=#VSS_MOST
  For h=most To 1 Step -1
    i=vssHead[h] : While i>=0 : k=vssNext[i] : vssNext[at]=i : vssPrev[i]=at : at=i : i=k : Wend
  Next
  vssNext[at]=#VSS_MOST : vssPrev[#VSS_MOST]=at
EndProcedure
; The most urgent one that can go now, or -1; of equal ones the first. With a word, one that fits beside it.
Procedure.i vssBest(not_.i,word.q)
  Protected i.i=vssNext[#VSS_MOST],have.i,kind.i,s.i
  If word : have=vssKindOf(word) : s=have>>8 : EndIf
  While i<>#VSS_MOST
    If vssWait[i]=0 And i<>not_
      If word=0 : ProcedureReturn i : EndIf
      ; What can be told from the units and signals alone needs no attempt.
      kind=vssKind[i]
      If (have&kind&6)=0 And ((have&kind&1)=0 Or ((have|kind)&2)=0) And (s=0 Or kind<256 Or vssSignals(s,kind>>8)>=0)
        If vssMerge(word,vssWord[i]) : ProcedureReturn i : EndIf
      EndIf
    EndIf
    i=vssNext[i]
  Wend
  ProcedureReturn -1
EndProcedure
; i has its place: out of the chain, and those that may be beside it wait for it no more (with=1), or those behind it.
Procedure vssPlaced(i.i,with.i)
  Protected k.i
  If with : vssNext[vssPrev[i]]=vssNext[i] : vssPrev[vssNext[i]]=vssPrev[i] : EndIf
  For k=vssEdgeAt[i] To vssEdgeAt[i+1]-1
    If (vssEdge[k]&1)=with : vssWait[vssEdge[k]>>1]=vssWait[vssEdge[k]>>1]-1 : EndIf
  Next
EndProcedure
; May it stand behind a thread switch (1) or a branch? Only what is about registers alone.
Procedure.i vssBehind(i.i,thread.i)
  Protected op.i=(vssWord[i]>>24)&255,b.i=(vssWord[i]>>15)&7
  If (vssIn[i]|vssOut[i])&(#VSS_UNIFORM|#VSS_MEMORY|#VSS_TILE|#VSS_VERTEX|#VSS_SYNC|#VSS_PIXEL) : ProcedureReturn 0 : EndIf
  If thread And ((op=186 And b=5) Or (op=188 And b>2)) : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure
Global vssAt.i,vssCode.i
Procedure vssEmit(w.q)
  PokeQ(vssCode+vssAt*8,w) : vssAt=vssAt+1
EndProcedure
; One instruction from first and whatever fits beside it.
Procedure.i vssPack(first.i,last.i)
  Protected w.q=vssWord[first],n.i=1,i.i
  vssPlaced(first,1) : vssMine[0]=first
  While n<4
    i=vssBest(last,w) : If i<0 : Break : EndIf
    w=vssMerge(w,vssWord[i]) : vssPlaced(i,1) : vssMine[n]=i : n=n+1
  Wend
  vssEmit(w)
  For i=0 To n-1 : vssPlaced(vssMine[i],0) : Next
  ProcedureReturn n
EndProcedure
; The piece in vssWord. last is a switch or branch with slots behind it, or -1.
Procedure vssOrderAll(last.i,slots.i)
  Protected left.i=vssCount,i.i,k.i,ready.i
  vssLinks() : vssHeights(last)
  While left>0
    If last>=0 And left-1<=slots
      ready=Bool(vssWait[last]=0)
      i=vssNext[#VSS_MOST] : While i<>#VSS_MOST : If i<>last : If vssBehind(i,Bool(slots=2))=0 : ready=0 : EndIf : EndIf : i=vssNext[i] : Wend
      If ready
        left=left-vssPack(last,last)
        For k=1 To slots
          i=vssBest(-1,0) : If i>=0 : left=left-vssPack(i,-1) : Else : vssEmit(#VSS_NOP) : EndIf
        Next
        ProcedureReturn
      EndIf
    EndIf
    i=vssBest(last,0) : left=left-vssPack(i,last)
  Wend
EndProcedure

; count words at code. Comes back with how many there are now.
Procedure.i vscSchedule(code.i,count.i)
  Protected target.i,place.i,jumps.i,jumpCount.i,at.i,k.i,w.q,s.i,stop.i,last.i,slots.i,offset.i,push.q,pushRead.q
  target=vscAlloc(count*4+4) : place=vscAlloc(count*4+4) : jumps=vscTake(1024) : If vscErr<>0 : ProcedureReturn count : EndIf
  For at=0 To count-1
    w=PeekQ(code+at*8)
    If vssIsBranch(w)
      offset=(((w>>35)&$1FFFFF)<<3)|(((w>>24)&255)<<24) : If offset&$80000000 : offset=offset-$100000000 : EndIf
      k=at+4+offset/8 : If k<0 Or k>count Or jumpCount>=128 : ProcedureReturn count : EndIf
      PokeL(target+k*4,1) : PokeL(jumps+jumpCount*8+4,k) : jumpCount=jumpCount+1
    EndIf
  Next
  vssCode=code : vssAt=0 : at=0 : jumpCount=0
  While at<count
    vssCount=0 : last=-1 : slots=0 : stop=0 : push=0
    PokeL(place+at*4,vssAt)
    ; --- a piece: up to a switch, a branch, a loop's start or an input
    While at<count And vssCount<#VSS_MOST And stop=0
      If vssCount And PeekL(target+at*4) : Break : EndIf
      w=PeekQ(code+at*8) : s=(w>>53)&31
      If vssIsBranch(w) : stop=3
      ElseIf s>=8 And s<=11 : stop=1 : Break                                   ; an input
      ElseIf vssSwitches(s)
        stop=2 : If at+4>=count : stop=1 : Break : EndIf
        If vssSwitches((PeekQ(code+at*8+8)>>53)&31) : stop=1 : Break : EndIf    ; the last switch but one has a word of its own
      EndIf
      If stop
        For k=1 To stop : If PeekQ(code+(at+k)*8)<>#VSS_NOP : stop=1 : EndIf : Next
        If stop=1 : Break : EndIf
      EndIf
      If vssTake(vssCount,w)=0 : stop=1 : Break : EndIf
      ; The question who runs, asked again while the answer still stands.
      If w=push And stop=0 : at=at+1 : Continue : EndIf
      If vssOut[vssCount]&#VSS_FLAGS
        push=0 : If ((w>>46)&127)<4 And vssWrite[vssCount]=0 And (vssOut[vssCount]|vssIn[vssCount])=#VSS_FLAGS And ((w>>53)&31)=0 : push=w : pushRead=vssRead[vssCount] : EndIf
      ElseIf vssWrite[vssCount]&pushRead : push=0 : EndIf
      If stop>1 : last=vssCount : slots=stop : EndIf
      vssCount=vssCount+1 : at=at+1+slots
    Wend
    If vssCount
      If last>=0 And slots=3 : PokeL(jumps+jumpCount*8,vssAt) : EndIf
      vssOrderAll(last,slots)
      If last>=0 And slots=3 : PokeL(jumps+jumpCount*8,vssAt-4) : jumpCount=jumpCount+1 : EndIf
      If stop<>1 : Continue : EndIf
    EndIf
    If at>=count : Break : EndIf
    ; --- what stays as it is: inputs with the two instructions that finish the last one, the ends of threads
    k=1 : w=PeekQ(code+at*8) : s=(w>>53)&31
    If s>=8 And s<=11
      k=0 : While at+k<count : s=(PeekQ(code+(at+k)*8)>>53)&31 : If s<8 Or s>11 : If at+k+1<count : s=(PeekQ(code+(at+k+1)*8)>>53)&31 : EndIf : If s<8 Or s>11 : k=k+2 : Break : EndIf : EndIf : k=k+1 : Wend
    ElseIf vssSwitches(s) : k=4 : EndIf
    While k>0 And at<count
      If PeekL(target+at*4) : PokeL(place+at*4,vssAt) : EndIf
      If vssIsBranch(PeekQ(code+at*8)) : PokeL(jumps+jumpCount*8,vssAt) : jumpCount=jumpCount+1 : EndIf
      vssEmit(PeekQ(code+at*8)) : at=at+1 : k=k-1
    Wend
  Wend
  For k=0 To jumpCount-1
    at=PeekL(jumps+k*8) : w=PeekQ(code+at*8) : offset=(PeekL(place+PeekL(jumps+k*8+4)*4)-(at+4))*8
    PokeQ(code+at*8,(w&~(($1FFFFF<<35)|($FF<<24)))|(((offset>>3)&$1FFFFF)<<35)|(((offset>>24)&$FF)<<24))
  Next
  ProcedureReturn vssAt
EndProcedure
