; Shared machine line consumed by board_run.parse_last_run. State is published
; by each board's entry path. The last three fields carry native fault details.
Procedure AnvilRunReport(run.i,state.i,restarted.i,dead.i,result.i,entry.i,ms.i,cause.i,pc.i,info.i)
 Print("LASTRUN ") : PutHexN(run,8) : Print(" ") : PutHexN(state,2)
 Print(" ") : PutHexN(restarted,2) : Print(" ") : PutHexN(dead,2)
 Print(" ") : PutHex16(result) : Print(" ") : PutHex16(entry)
 Print(" ") : PutHex16(ms) : Print(" ") : PutHex16(cause)
 Print(" ") : PutHex16(pc) : Print(" ") : PutHex16(info) : PrintNl()
EndProcedure
