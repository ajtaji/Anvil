; Resident lexer character classification.
Procedure.i ZfLower(c.i)
 If c>=65 And c<=90 : ProcedureReturn c+32 : EndIf
 ProcedureReturn c
EndProcedure

Procedure.i ZfNameByte(c.i)
 c=ZfLower(c)
 ProcedureReturn Bool((c>=97 And c<=122) Or c=95 Or (c>=48 And c<=57))
EndProcedure
