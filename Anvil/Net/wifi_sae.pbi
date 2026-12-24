; SPDX-License-Identifier: MIT
; ======================================================================
;  wifi_sae.pbi - the authentication of a WPA3-Personal join, which this
;  radio's firmware leaves to the host (IEEE 802.11-2020 12.4.8).
;
;  Needs cyw43.pbi, Anvil/Crypto/sae.pbi and millis() before it.
;
;     WifiSaeArm(ownMac, password, bytes, ssid, ssidBytes)   before the join
;     WifiSaeStep()                                          after each poll
;     WifiSaeDone() / WifiSaeFailed()                        how it stands
;     SaePmk()                                               the key, once done
;     WifiSaeEnd()                                           wipes it all
;
;  A step never waits. It answers what the firmware or the access point asked,
;  sends its last frame again when no answer came within a second, and gives
;  up after five times. The working out of one step takes some tenths of a
;  second of this processor.
; ======================================================================
#WSAE_IDLE = 0
#WSAE_ARMED = 1                        ; until the firmware asks
#WSAE_COMMITTED = 2
#WSAE_CONFIRMED = 3
#WSAE_DONE = 4
#WSAE_FAILED = 5
#WSAE_AGAIN_MS = 1000
#WSAE_TRIES = 5
#WSAE_EXTRA_MS = 5000                  ; what a join may take longer for it
#WSAE_TOKEN = 256
; Why it failed; a positive number is the access point's own status code.
#WSAE_E_START = -1                     ; no random numbers, or no element for this password
#WSAE_E_SEND = -2                      ; the radio refused a frame or the report
#WSAE_E_COMMIT = -3                    ; the other end's fields are not allowed
#WSAE_E_CONFIRM = -4                   ; the other end does not know the password
#WSAE_E_SILENT = -5
Global wsaeState.i, wsaeError.i, wsaeTries.i, wsaeAt.i, wsaeId.i, wsaeCounter.i
Global wsaePassword.i, wsaePasswordBytes.i, wsaeSsidBytes.i, wsaeBytes.i, wsaeTokenBytes.i
Global Dim wsaeSsid.a[32]
Global Dim wsaeOwn.a[6]
Global Dim wsaePeer.a[6]
Global Dim wsaeFrom.a[6]
Global Dim wsaeTokenData.a[#WSAE_TOKEN]
Global Dim wsaeFrame.a[#CYW43_AUTHQ_BYTES]           ; the last one sent
Global Dim wsaeHeard.a[#CYW43_AUTHQ_BYTES]

Procedure WifiSaeEnd()
  Define i.i
  SaeWipe() : Cyw43JoinExtraTime(0)
  For i = 0 To #CYW43_AUTHQ_BYTES - 1 : wsaeFrame[i] = 0 : wsaeHeard[i] = 0 : Next
  wsaeState = #WSAE_IDLE : wsaePassword = 0 : wsaePasswordBytes = 0 : wsaeTokenBytes = 0
EndProcedure
; The password's bytes stay the caller's, and have to stay until the join is over.
Procedure WifiSaeArm(ownMac.i, password.i, bytes.i, ssid.i, ssidBytes.i)
  Define i.i
  WifiSaeEnd()
  For i = 0 To 5 : wsaeOwn[i] = PeekA(ownMac + i) : Next
  If ssidBytes > 32 : ssidBytes = 32 : EndIf
  For i = 0 To ssidBytes - 1 : wsaeSsid[i] = PeekA(ssid + i) : Next
  wsaeSsidBytes = ssidBytes : wsaePassword = password : wsaePasswordBytes = bytes
  wsaeError = 0 : wsaeState = #WSAE_ARMED : Cyw43JoinExtraTime(#WSAE_EXTRA_MS)
EndProcedure
Procedure.i WifiSaeDone() : ProcedureReturn Bool(wsaeState = #WSAE_DONE) : EndProcedure
Procedure.i WifiSaeFailed() : ProcedureReturn Bool(wsaeState = #WSAE_FAILED) : EndProcedure
Procedure.i WifiSaeError() : ProcedureReturn wsaeError : EndProcedure
Procedure.i WifiSaeState() : ProcedureReturn wsaeState : EndProcedure

Procedure wsae_Fail(why.i)
  wsaeError = why : wsaeState = #WSAE_FAILED
  Cyw43AuthReport(#CYW43_EXTAUTH_FAIL, @wsaePeer[0], @wsaeSsid[0], wsaeSsidBytes, 0, 2000)
  SaeWipe() : Cyw43JoinRefuse()
EndProcedure
Procedure wsae_Transmit()
  wsaeId = wsaeId + 1 : If wsaeId > $7FFFFFFF : wsaeId = 1 : EndIf
  wsaeAt = millis()
  If Cyw43AuthFrameSend(@wsaePeer[0], @wsaeFrame[0], wsaeBytes, wsaeId, 2000) <> 0 : wsae_Fail(#WSAE_E_SEND) : EndIf
EndProcedure
Procedure wsae_Head(transaction.i)
  wsaeFrame[0] = 3 : wsaeFrame[1] = 0 : wsaeFrame[2] = transaction : wsaeFrame[3] = 0 : wsaeFrame[4] = 0 : wsaeFrame[5] = 0
EndProcedure
Procedure wsae_SendCommit()
  wsae_Head(1) : wsaeBytes = 6 + SaeWriteCommit(@wsaeFrame[6], @wsaeTokenData[0], wsaeTokenBytes)
  wsaeState = #WSAE_COMMITTED : wsaeTries = 0 : wsae_Transmit()
EndProcedure
Procedure wsae_SendConfirm()
  wsaeCounter = wsaeCounter + 1
  wsae_Head(2) : wsaeBytes = 6 + SaeWriteConfirm(@wsaeFrame[6], wsaeCounter)
  wsaeState = #WSAE_CONFIRMED : wsae_Transmit()
EndProcedure

Procedure wsae_Hear(n.i)
  Define i.i, transaction.i, status.i
  For i = 0 To 5 : If wsaeFrom[i] <> wsaePeer[i] : ProcedureReturn : EndIf : Next
  If wsaeHeard[0] <> 3 Or wsaeHeard[1] <> 0 : ProcedureReturn : EndIf
  transaction = wsaeHeard[2] | (wsaeHeard[3] << 8) : status = wsaeHeard[4] | (wsaeHeard[5] << 8)
  If transaction = 1 And wsaeState = #WSAE_COMMITTED
    If status = 76                                                              ; ANTI_CLOGGING_TOKEN_REQUIRED: the group, then the token
      If n < 9 Or n - 8 > #WSAE_TOKEN Or wsaeTokenBytes > 0 : wsae_Fail(status) : ProcedureReturn : EndIf
      wsaeTokenBytes = n - 8 : For i = 0 To wsaeTokenBytes - 1 : wsaeTokenData[i] = wsaeHeard[8 + i] : Next
      wsae_SendCommit() : ProcedureReturn
    EndIf
    If status <> 0 : wsae_Fail(status) : ProcedureReturn : EndIf
    If SaePeerCommit(@wsaeHeard[6], n - 6) = 0 : wsae_Fail(#WSAE_E_COMMIT) : ProcedureReturn : EndIf
    wsaeTries = 0 : wsaeCounter = 0 : wsae_SendConfirm()
  ElseIf transaction = 2 And wsaeState = #WSAE_CONFIRMED
    If status <> 0 : wsae_Fail(status) : ProcedureReturn : EndIf
    If SaePeerConfirm(@wsaeHeard[6], n - 6) = 0 : wsae_Fail(#WSAE_E_CONFIRM) : ProcedureReturn : EndIf
    If Cyw43AuthReport(#CYW43_EXTAUTH_SUCCESS, @wsaePeer[0], @wsaeSsid[0], wsaeSsidBytes, SaePmkid(), 2000) <> 0 : wsae_Fail(#WSAE_E_SEND) : ProcedureReturn : EndIf
    wsaeState = #WSAE_DONE
  EndIf
EndProcedure

Procedure WifiSaeStep()
  Define n.i
  If wsaeState = #WSAE_IDLE : ProcedureReturn : EndIf
  If Cyw43ExtAuthTake(@wsaePeer[0]) <> 0
    ; Also when it asks once more: a new authentication has new numbers.
    wsaeTokenBytes = 0
    If SaeBegin(@wsaeOwn[0], @wsaePeer[0], wsaePassword, wsaePasswordBytes) = 0 : wsae_Fail(#WSAE_E_START) : ProcedureReturn : EndIf
    wsae_SendCommit()
  EndIf
  While wsaeState = #WSAE_COMMITTED Or wsaeState = #WSAE_CONFIRMED
    n = Cyw43AuthFrameTake(@wsaeHeard[0], @wsaeFrom[0]) : If n = 0 : Break : EndIf
    wsae_Hear(n)
  Wend
  If (wsaeState = #WSAE_COMMITTED Or wsaeState = #WSAE_CONFIRMED) And ((millis() - wsaeAt) & $FFFFFFFF) >= #WSAE_AGAIN_MS
    wsaeTries = wsaeTries + 1
    If wsaeTries >= #WSAE_TRIES : wsae_Fail(#WSAE_E_SILENT) : ProcedureReturn : EndIf
    If wsaeState = #WSAE_CONFIRMED : wsae_SendConfirm() : Else : wsae_Transmit() : EndIf
  EndIf
EndProcedure
