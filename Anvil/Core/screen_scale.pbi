; Whole console magnification and persistent key shared by display owners.
#SCR_SCALE_MAX = 8
#SCR_SCALE_UNSET = -1

Procedure.i ScrScaleOk(n.i)
  If n >= 1 And n <= #SCR_SCALE_MAX
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i ScrScalePick(stored.i, computed.i)
  If ScrScaleOk(stored) <> 0
    ProcedureReturn stored
  EndIf
  ProcedureReturn computed
EndProcedure

Procedure.i ScrScaleKey()
  ProcedureReturn "screen.scale"
EndProcedure
