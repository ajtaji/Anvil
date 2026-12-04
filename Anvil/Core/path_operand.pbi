; Read one literal filename, optionally enclosed in double quotes. The
; caller owns the buffer and decides which filesystem interprets the name.
; Returns 0 for omission, -1 for bad input, or the number of bytes copied.
Procedure.i ParsePathOperand(*dst, capacity.i)
  Define quote.i, n.i, c.i
  SkipSpace()
  If gLine[gPos] = 0
    ProcedureReturn 0
  EndIf
  quote = Bool(gLine[gPos] = 34)
  If quote <> 0
    gPos = gPos + 1
  EndIf
  n = 0
  While gLine[gPos] <> 0
    c = gLine[gPos] & $FF
    If quote <> 0
      If c = 34
        Break
      EndIf
    ElseIf c = 32 Or c = 9
      Break
    EndIf
    If n >= capacity - 1
      PokeA(*dst, 0)
      ProcedureReturn -1
    EndIf
    PokeA(*dst + n, c)
    n = n + 1
    gPos = gPos + 1
  Wend
  If quote <> 0
    If gLine[gPos] <> 34
      PokeA(*dst, 0)
      ProcedureReturn -1
    EndIf
    gPos = gPos + 1
  EndIf
  PokeA(*dst + n, 0)
  If n = 0
    ProcedureReturn -1
  EndIf
  ProcedureReturn n
EndProcedure
