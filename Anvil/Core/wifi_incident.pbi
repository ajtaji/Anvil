XIncludeFile "Anvil/Core/wifi_recorder.pbi"

; Flush the Pi monitor's pending messages before writing the incident.
Procedure.i WifiRecSave(*why, *counters)
  MsgLogFlush(1)
  ProcedureReturn WifiRecWrite(*why, *counters)
EndProcedure
