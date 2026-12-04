; Board-independent command words and optional zero-based connector index.
Procedure.i ScrKeyboardWord()
 ProcedureReturn Bool(WordIs("keyboard") Or WordIs("keys") Or WordIs("kb"))
EndProcedure

Procedure.i ScrConnectorIndex(last.i)
 Protected n.i
 SkipSpace()
 If gLine[gPos]=0 : ProcedureReturn 0 : EndIf
 n=ParseDec() : SkipSpace()
 If gParseOk=0 Or n<0 Or n>last Or gLine[gPos]<>0 : ProcedureReturn -1 : EndIf
 ProcedureReturn n
EndProcedure
