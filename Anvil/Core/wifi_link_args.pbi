; Shared Pi/host-radio syntax. -1 requests the current state.
Procedure.i WifiLinkOption()
 Protected k.i=ArgWord()
 If k<>0
  If (PeekA(k)|$20)=111 And (PeekA(k+1)|$20)=110 And PeekA(k+2)=0 : ProcedureReturn 1 : EndIf
  If (PeekA(k)|$20)=111 And (PeekA(k+1)|$20)=102 And (PeekA(k+2)|$20)=102 And PeekA(k+3)=0 : ProcedureReturn 0 : EndIf
 EndIf
 ProcedureReturn -1
EndProcedure

; Keep the command's query and confirmation text consistent across radios.
Procedure WifiHealReport(enabled.i,setting.i)
 If setting=0
  PrintN("Wi-Fi: automatic re-association is OFF. A dead link will be left")
  PrintN("dead so it can be observed; type wifi rejoin to recover by hand.")
 Else
  Print("Wi-Fi: automatic re-association (the backstop) is ")
  If enabled : PrintN("ON.") : Else : PrintN("OFF.") : EndIf
 EndIf
EndProcedure
