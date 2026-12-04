XIncludeFile "Anvil/Core/run_report.pbi"
XIncludeFile "Anvil/Kernel/Zentaji/run_record.pbi"

Procedure ZentajiLastRun()
 Protected b.i=zenRunBank,flags.i,state.i,dead.i,elapsed.q,ms.i=-1,hz.i
 Protected result.i,cause.i,pc.i,info.i
 If b=0
  AnvilRunReport(0,0,0,0,0,0,-1,0,0,0)
  PrintN("No payload entry is recorded.")
 Else
  flags=PeekQ(b+8) : state=flags&255 : dead=flags>>8
  elapsed=PeekQ(b+32) : hz=TickHz()
  If state<>1 And elapsed>=0 And hz>0 And hz<=$7FFFFFFFFFFFFFFF/1000
   ms=(elapsed/hz)*1000+((elapsed%hz)*1000)/hz
  EndIf
  ; A reset can interrupt a terminal write before its state is committed.
  ; Read only the fields published by the state visible on this boot.
  If state=2
   result=PeekQ(b+24)
  ElseIf state=3
   cause=PeekQ(b+40)
   pc=PeekQ(b+48)
   info=PeekQ(b+56)
  EndIf
  AnvilRunReport(PeekQ(b)&$FFFFFFFF,state,zenRunRestarted,dead,result,PeekQ(b+16),ms,cause,pc,info)
  Select state
   Case 1 : PrintN("The payload was entered. No return was recorded.")
   Case 2 : Print("The last payload returned with r1 = $") : PutHex16(result) : PrintNl()
   Case 3 : PrintN("The payload stopped at a Zentaji exception. The last fields are cause, PC and info.")
  EndSelect
  If zenRunRestarted : PrintN("The monitor restarted after this payload was entered.") : EndIf
 EndIf
 If zenRunRetained=0 : PrintN("Reset history unavailable. This record is local to the current boot.") : EndIf
EndProcedure
