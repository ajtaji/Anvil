
; Same sampling window on the Pi radio and a host-managed radio.
Procedure.i WifiChannelSamples()
  Protected count.i
  count = ParseDec()
  If gParseOk = 0 Or count < 1 : ProcedureReturn 100 : EndIf
  If count > 2000 : ProcedureReturn 2000 : EndIf
  ProcedureReturn count
EndProcedure
