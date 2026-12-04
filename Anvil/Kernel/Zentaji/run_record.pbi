; Two 64-byte banks precede the boot trail in RTC NVRAM. Offset 0 commits
; the tagged sequence, 8 contains deadman seconds and state, 16 the entry,
; 24 r1, 32 entry TIME or completed duration, 40/48/56 cause/PC/info.
#ZEN_RUN_FIRST=$FFFF000000060100
#ZEN_RUN_TAG=$5A52553100000000
Global zenRunCtl.i,zenRunBank.i,zenRunRetained.i,zenRunRestarted.i,zenRunGuard.i
Global Dim zenRunVolatile.q[8]

Procedure.i zrBankSequence(base.i)
 Protected h.q=PeekQ(base),i.i
 If (h&$FFFFFFFF00000000)=#ZEN_RUN_TAG
  If (h&$FFFFFFFF)=0 : ProcedureReturn 0 : EndIf
  i=PeekQ(base+8)
  If i>=1 And i<4096 And (i&255)>=1 And (i&255)<=3 : ProcedureReturn h&$FFFFFFFF : EndIf
 EndIf
 For i=0 To 56 Step 8
  If PeekQ(base+i)<>0 : ProcedureReturn -1 : EndIf
 Next
 ProcedureReturn 0
EndProcedure

Procedure.i zrNext(n.i)
 If n=$FFFFFFFF : ProcedureReturn 1 : EndIf
 ProcedureReturn n+1
EndProcedure

Procedure ZentajiRunInit(context.i,monitorBase.i)
 Protected a.i,b.i,ctl.i
 If context-64<monitorBase Or PeekQ(context-64)<>$313052524E455A : ProcedureReturn : EndIf
 ctl=PeekQ(context-56)
 If ctl<monitorBase Or ctl>context-152 Or (ctl&7)<>0 : ProcedureReturn : EndIf
 zenRunCtl=ctl
 If (PeekQ($FFFF000000060000)&$FFFF)<>7 : ProcedureReturn : EndIf
 a=zrBankSequence(#ZEN_RUN_FIRST) : b=zrBankSequence(#ZEN_RUN_FIRST+64)
 If a<0 Or b<0 : ProcedureReturn : EndIf
 If a<>0 And b<>0 And a<>zrNext(b) And b<>zrNext(a) : ProcedureReturn : EndIf
 zenRunRetained=1
 If a<>0 And (b=0 Or a=zrNext(b))
  zenRunBank=#ZEN_RUN_FIRST
 ElseIf b<>0
  zenRunBank=#ZEN_RUN_FIRST+64
 EndIf
 zenRunRestarted=Bool(zenRunBank<>0)
EndProcedure

; Called after the last CPU admission check, before the jump.
; Invalidate only the inactive bank. The assembly trampoline commits the
; new sequence at entry and marks return before any device recovery runs.
Procedure ZentajiRunStage(entry.i)
 Protected previous.i,bank.i,sequence.i
 If zenRunBank<>0 : previous=PeekQ(zenRunBank)&$FFFFFFFF : EndIf
 sequence=zrNext(previous)
 If zenRunRetained
  bank=#ZEN_RUN_FIRST
  If bank=zenRunBank : bank=bank+64 : EndIf
 ElseIf zenRunCtl<>0
  bank=zenRunCtl+24
 Else
  bank=@zenRunVolatile[0]
 EndIf
 PokeQ(bank,#ZEN_RUN_TAG) : PokeQ(bank+8,(zenRunGuard<<8)|1)
 PokeQ(bank+16,entry) : PokeQ(bank+24,0) : PokeQ(bank+40,0) : PokeQ(bank+48,0) : PokeQ(bank+56,0)
 zenRunBank=bank : zenRunRestarted=0
 If zenRunCtl<>0
  PokeQ(zenRunCtl+16,#ZEN_RUN_TAG|sequence) : PokeQ(zenRunCtl,bank)
 Else
  PokeQ(bank+32,Ticks()) : PokeQ(bank,#ZEN_RUN_TAG|sequence)
 EndIf
EndProcedure

Procedure ZentajiRunLegacyReturn(result.i)
 If zenRunCtl=0 And zenRunBank<>0
  PokeQ(zenRunBank+32,Ticks()-PeekQ(zenRunBank+32)) : PokeQ(zenRunBank+24,result)
  PokeQ(zenRunBank+8,(zenRunGuard<<8)|2)
 EndIf
EndProcedure
