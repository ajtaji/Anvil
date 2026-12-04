; SPDX-License-Identifier: MIT
; The display backend owns scanout. Console geometry is in logical pixels.
Procedure.i ScrRotOk(deg.i)
  If deg = 0 Or deg = 90 Or deg = 180 Or deg = 270
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i ScrSideways(deg.i)
  If deg = 90 Or deg = 270
    ProcedureReturn 1
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i ScrLogicalW(deg.i, panelW.i, panelH.i)
  If ScrSideways(deg) <> 0
    ProcedureReturn panelH
  EndIf
  ProcedureReturn panelW
EndProcedure

Procedure.i ScrLogicalH(deg.i, panelW.i, panelH.i)
  If ScrSideways(deg) <> 0
    ProcedureReturn panelW
  EndIf
  ProcedureReturn panelH
EndProcedure

Procedure.i ScrRotKey()
  ProcedureReturn "screen.rotate"
EndProcedure
