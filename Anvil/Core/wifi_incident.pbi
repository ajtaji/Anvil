XIncludeFile "Anvil/Core/wifi_recorder.pbi"
XIncludeFile "Anvil/Core/storage_owner.pbi"

; Flush the Pi monitor's pending messages before writing the incident.
; Without the boot medium (storage_owner.pbi) the incident stays in the recorder's memory
; and its reason is kept; WifiRecOwed writes the newest of them once the medium is here.
Global *wrec_owedWhy, wrec_owed.i
Procedure.i WifiRecSave(*why, *counters)
  If StorageElsewhere() <> 0
    *wrec_owedWhy = *why
    wrec_owed = wrec_owed + 1
    ProcedureReturn 0
  EndIf
  MsgLogFlush(1)
  ProcedureReturn WifiRecWrite(*why, *counters)
EndProcedure
Procedure WifiRecOwed(*counters)
  If wrec_owed = 0 Or StorageElsewhere() <> 0 : ProcedureReturn : EndIf
  wrec_owed = 0
  WifiRecSave(*wrec_owedWhy, *counters)
EndProcedure
