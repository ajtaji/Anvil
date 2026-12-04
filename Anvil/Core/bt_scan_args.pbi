; Classic HCI inquiry duration, in units of 1.28 seconds.
Procedure.i BtScanUnits()
  Protected units.i
  SkipSpace()
  If gLine[gPos] = 0 : ProcedureReturn 4 : EndIf
  units = ParseDec()
  SkipSpace()
  If gParseOk = 0 Or gParseOver <> 0 Or gLine[gPos] <> 0 Or units < 1 Or units > 48
    PrintN("!! the scan length is 1 to 48 units of 1.28 seconds. Nothing was done.")
    ProcedureReturn 0
  EndIf
  ProcedureReturn units
EndProcedure
