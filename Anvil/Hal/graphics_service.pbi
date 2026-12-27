; SPDX-License-Identifier: MIT
; Resident graphics registration and payload scope, no hardware or renderer.
; Include neon_service_api.pbi first. A failed leave latches ownership; a later
; enter cannot silently discard it. Recover is an explicit kernel operation.
Procedure.i gsrUnbound(op.i,context.i,request.i,bytes.i)
  ProcedureReturn #NEON_SERVICE_ERR_UNBOUND
EndProcedure
Procedure.i gsrResetUnbound()
  ProcedureReturn 0
EndProcedure
Global gsrDispatch.i=@gsrUnbound,gsrReset.i=@gsrResetUnbound
Global gsrBound.i,gsrScope.i,gsrBusy.i,gsrFailure.i
; A REQUEST OF A PROGRAM AT EXCEPTION LEVEL 0 (Anvil/Kernel/AArch64/level0_kit.pbi). While it is carried out these are the only
; memory it may name: the monitor's own copy of its record, and the one block that was judged to be the program's, where the
; monitor finds it. Whoever would ask InPayload otherwise asks SvcJudgedMay. The program's core writes them, around one call.
Global gSvcJudged.i, gSvcRecordLo.i, gSvcRecordHi.i, gSvcBlockLo.i, gSvcBlockHi.i
Procedure.i SvcJudgedMay(lo.i, hi.i)
  If lo < 1 Or hi < lo : ProcedureReturn 0 : EndIf
  If lo >= gSvcRecordLo And hi <= gSvcRecordHi : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(lo >= gSvcBlockLo And hi <= gSvcBlockHi)
EndProcedure
Procedure SvcJudgedNone()
  gSvcJudged = 0 : gSvcRecordLo = 1 : gSvcRecordHi = 0 : gSvcBlockLo = 1 : gSvcBlockHi = 0
EndProcedure
Procedure SvcJudgedRecord(at.i, bytes.i)
  gSvcRecordLo = at : gSvcRecordHi = at + bytes - 1 : gSvcJudged = 1
EndProcedure

Procedure.i GraphicsServiceBind(dispatch.i,reset.i)
  If dispatch=0 Or reset=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If gsrBound<>0 Or gsrScope<>0 Or gsrBusy<>0 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
  gsrDispatch=dispatch : gsrReset=reset : gsrBound=1
  ProcedureReturn 0
EndProcedure
Procedure.i GraphicsServiceAvailable()
  ProcedureReturn gsrBound
EndProcedure
Procedure.i GraphicsServiceState()
  ProcedureReturn gsrScope
EndProcedure
; Where the monitor works on two cores the screen is this one's, and the other may want
; something of it, a copy of the newest frame. It sets gsrKnock, and between two requests
; of the program's, here, the board's gsrDoor answers. Nobody knocks where it is unbound.
Procedure gsrNobody()
EndProcedure
Global gsrKnock.i
Global *gsrDoor=@gsrNobody
Global gsrWhere.i=0,gsrWhereOp.i=-1     ; which door it is, for the one who answers: a sentence's words, and a drawing request's number
Procedure.i GraphicsServiceCall(op.i,context.i,request.i,bytes.i)
  Protected rc.i
  If gsrKnock<>0 : gsrWhere="a drawing request" : gsrWhereOp=op : gsrDoor() : EndIf
  If gsrBusy<>0 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
  If op<>#NEON_SERVICE_QUERY And gsrScope<>1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  gsrBusy=1 : rc=gsrDispatch(op,context,request,bytes) : gsrBusy=0
  ProcedureReturn rc
EndProcedure
Procedure.i GraphicsServiceEnter()
  If gsrBusy<>0 Or gsrScope=1 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
  If gsrScope=2 : ProcedureReturn gsrFailure : EndIf
  gsrFailure=0 : gsrScope=1 : ProcedureReturn 0
EndProcedure
Procedure.i GraphicsServiceLeave()
  Protected rc.i
  If gsrBusy<>0 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
  If gsrScope=0 : ProcedureReturn 0 : EndIf
  If gsrScope=2 : ProcedureReturn gsrFailure : EndIf
  gsrBusy=1 : rc=gsrReset() : gsrBusy=0
  If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
  If rc=0
    gsrScope=0 : gsrFailure=0
  Else
    gsrScope=2 : gsrFailure=rc
  EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i GraphicsServiceRecover()
  Protected rc.i
  If gsrBusy<>0 Or gsrScope=1 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
  If gsrScope=0 : ProcedureReturn 0 : EndIf
  gsrBusy=1 : rc=gsrReset() : gsrBusy=0
  If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
  If rc=0 : gsrScope=0 : gsrFailure=0 : Else : gsrFailure=rc : EndIf
  ProcedureReturn rc
EndProcedure
