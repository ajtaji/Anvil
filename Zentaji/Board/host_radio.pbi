; Host radios share the network device's optional control window.
; A pending operation survives a monitor prompt so pairing can wait for its UI.
; RAD1 $F8 bit 0 supports ordered guest profiles; bit 1 grants management.
; Bit 2 allows request $22 to carry an ASCII inquiry length (1..48).
; Bit 3 provides guest Bluetooth admission at $E8 and open request $27.
; Bit 5 supports read-only Wi-Fi channel sampling, request $17.
; Bit 7 provides an independent maintenance submission, state and observation.
; Bit 6 exposes a completed Wi-Fi observation at $100.
; Request $16 consists of printable slot, SSID length+32, phrase length+32,
; and the exact bytes of the SSID and phrase, repeated in preference order.
XIncludeFile "Anvil/Core/wifi_recorder.pbi"

Global zeWifiTracked.i,zeWifiLink.i,zeWifiJoinFailed.i,zeWifiLost.i
Global Dim zeWifiReason.a[256]

#ZE_WIFI_INTERVAL=20000000
Global zeHealthOn.i=1,zeHealthPending.i,zeHealthMisses.i,zeHealthRecoveries.i
Global zeHealOn.i=1,zeHealRecheck.i
Global zeHealthDeadline.q,zeHealthPoll.q
Global Dim zeJoinCandidate.a[256]
Global Dim zeHealthProfile.a[256]

Procedure zeWifiRecord(request.i,observed.i,detail.i)
 Protected why.i
 If observed=0 : ProcedureReturn : EndIf
 WifiRec(#WR_HOST_RESULT,request,observed)
 Select observed
  Case 1,3
   If zeWifiLost<>0
    why="Host Wi-Fi association restored." : zeWifiLost=0
   ElseIf observed=3 And zeWifiJoinFailed<>0
    why="Host Wi-Fi association succeeded after a failed join."
   EndIf
   zeWifiLink=1
   If observed=3 : zeWifiJoinFailed=0 : EndIf
  Case 2
   If zeWifiLink=1 : why="Host Wi-Fi link disconnected." : zeWifiLost=1 : EndIf
   zeWifiLink=2
  Case 4
   why="Host Wi-Fi association request failed." : zeWifiJoinFailed=1
 EndSelect
 If why<>0 : WifiRecWrite(why,detail) : EndIf
EndProcedure

; Called only on the monitor thread. Take a completed observation once, even
; when the operator never asks for its result. The mailbox remains readable.
Procedure zeWifiCollect()
 Protected base.i=#ZEN_ETH_BASE,request.i,observed.i,detail.i,i.i,n.i,ch.i,word.q,state.i
 If zeWifiTracked=0 : ProcedureReturn : EndIf
 state=PeekQ(base+$D0)
 If state=0 Or PeekQ(base+$F0)<>zeWifiTracked : zeWifiTracked=0 : ProcedureReturn : EndIf
 If state<>2 : ProcedureReturn : EndIf
 ; A foreground command accepted during a maintenance check runs second on
 ; the host. Its result must also enter the guest incident history second.
 If zeHealthPending<>0 And PeekQ(base+$110)=2 : ProcedureReturn : EndIf
 If gHwFileOpen<>0 Or FsIsOpen()<>0 : ProcedureReturn : EndIf
 request=zeWifiTracked : zeWifiTracked=0
 observed=PeekQ(base+$100)
 If observed=3
  zeHealthProfile[0]=0
  If request=$14
   For i=0 To 255
    zeHealthProfile[i]=zeJoinCandidate[i]
    If zeJoinCandidate[i]=0 : Break : EndIf
   Next
  EndIf
 EndIf
 If observed=1 Or observed=3 : zeHealthMisses=0 : EndIf
 If observed=4
   ; Only the failure reply is retained. The submitted argument can contain a key.
   n=PeekQ(base+$D8)
   If n>255 : n=255 : EndIf
   For i=0 To n-1
    If (i&7)=0 : word=PeekQ(base+$1000+i) : EndIf
    ch=(word>>((i&7)*8))&255
    If ch<32 Or ch>=127 : Break : EndIf
    zeWifiReason[i]=ch
   Next
   zeWifiReason[i]=0 : detail=@zeWifiReason[0]
 EndIf
 zeWifiRecord(request,observed,detail)
EndProcedure

Procedure HwHostRadioIncidentHistory()
 zeWifiCollect()
 WifiRecShow()
EndProcedure

Procedure.i zeRadioGuestProfiles(base.i,port.i)
 Protected slot.i,ssid.i,phrase.i,ns.i,np.i,i.i,caps.i
 slot=SettingsWifiNextSlot(0)
 If slot=0 : PrintN("No guest Wi-Fi network is stored. Use wifi ssid <slot> <name>.") : ProcedureReturn 0 : EndIf
 caps=PeekQ(base+$F8)
 If (caps & 1)=0 : PrintN("This host radio cannot join from guest profiles.") : ProcedureReturn 0 : EndIf
 If (caps & 2)=0 : PrintN("Radio control requires radios manage in the machine description.") : ProcedureReturn 0 : EndIf
 While slot<>0
  ssid=SettingsWifiSlotSsid(slot) : phrase=SettingsWifiSlotPassword(slot)
  ns=StrLenZ(ssid) : np=0
  If phrase<>0 : np=StrLenZ(phrase) : EndIf
  If ns<1 Or ns>32 Or np>63 Or (np<>0 And np<8)
   If port=base+$120 : PokeQ(port,0)
   Else : PokeQ(base+$D8,0) : PrintN("Invalid guest Wi-Fi profile. Check wifi show before joining.") : EndIf
   ProcedureReturn 0
  EndIf
  PokeQ(port,48+slot) : PokeQ(port,32+ns) : PokeQ(port,32+np)
  For i=0 To ns-1 : PokeQ(port,PeekA(ssid+i)&255) : Next
  For i=0 To np-1 : PokeQ(port,PeekA(phrase+i)&255) : Next
  slot=SettingsWifiNextSlot(slot)
 Wend
 ProcedureReturn 1
EndProcedure

Procedure zeWifiHealthTick()
 Protected base.i=#ZEN_ETH_BASE,now.q,observed.i,request.i,i.i,state.i
 zeWifiCollect()
 If zeHealthOn=0 And zeHealthPending=0 : ProcedureReturn : EndIf
 now=HwMicros()
 If zeHealthPending<>0
  If now<zeHealthPoll : ProcedureReturn : EndIf
  zeHealthPoll=now+100000
  state=PeekQ(base+$110)
  If state=0
   ; The device can reset while the guest remains resident.
   zeHealthPending=0 : zeHealthMisses=0 : zeHealRecheck=0 : ProcedureReturn
  EndIf
  If state<>2 Or gHwFileOpen<>0 Or FsIsOpen()<>0 : ProcedureReturn : EndIf
  observed=PeekQ(base+$118) : request=zeHealthPending : zeHealthPending=0
  zeWifiRecord(request,observed,0)
  If request<>$11
   If observed=3 : zeHealthRecoveries=zeHealthRecoveries+1 : EndIf
   zeHealthMisses=0
  ElseIf observed=2 And zeHealthOn<>0
   If zeHealthMisses<2 : zeHealthMisses=zeHealthMisses+1 : EndIf
  Else
   zeHealthMisses=0
  EndIf
  zeWifiCollect()
  If request=$11 And zeHealRecheck<>0
   ; This sample started before healing was enabled. Record it, but use
   ; a fresh association observation for any newly permitted host join.
   zeHealRecheck=0 : ProcedureReturn
  EndIf
  If zeHealthMisses<2 Or zeHealthOn=0 Or zeHealOn=0 : ProcedureReturn : EndIf
  zeHealthMisses=0
  If (PeekQ(base+$F8)&2)=0 Or zeWifiTracked<>0 Or PeekQ(base+$D0)=1 : ProcedureReturn : EndIf
  PokeQ(base+$120,0)
  If zeHealthProfile[0]<>0
   For i=0 To 254
    If zeHealthProfile[i]=0 : Break : EndIf
    PokeQ(base+$120,zeHealthProfile[i]&255)
   Next
   request=$14
  Else
   If SettingsWifiNextSlot(0)=0 : ProcedureReturn : EndIf
   If zeRadioGuestProfiles(base,base+$120)=0 : ProcedureReturn : EndIf
   request=$16
  EndIf
  WifiRec(#WR_HOST_REQUEST,request,0)
 Else
  If now<zeHealthDeadline : ProcedureReturn : EndIf
  zeHealthDeadline=now+#ZE_WIFI_INTERVAL
  If PeekQ(base+$C0)<>$31444152 Or (PeekQ(base+$F8)&128)=0 : ProcedureReturn : EndIf
  If PeekQ(base+$D0)=1 Or zeWifiTracked<>0 : ProcedureReturn : EndIf
  request=$11
 EndIf
 PokeQ(base+$108,request) : zeHealthPending=request : zeHealthPoll=now+100000
EndProcedure

Procedure HwHostRadioHealth(setting.i,heal.i)
 Protected base.i=#ZEN_ETH_BASE
 If PeekQ(base+$C0)<>$31444152 : PrintN("Host radios are unavailable.") : ProcedureReturn : EndIf
 If (PeekQ(base+$F8)&128)=0 : PrintN("This runner does not support independent Wi-Fi link checks.") : ProcedureReturn : EndIf
 If heal<>0
  If setting>=0 And setting<>zeHealOn
   zeHealOn=setting
   If setting<>0 And zeHealthOn<>0
    zeHealthDeadline=0 : zeHealRecheck=Bool(zeHealthPending=$11)
   EndIf
  EndIf
  WifiHealReport(zeHealOn,setting)
  If (PeekQ(base+$F8)&2)=0
   PrintN("Read-only radio. Guest recovery requires radios manage.")
  ElseIf zeHealthOn=0
   PrintN("Link checks are OFF. Use wifi link on to resume monitoring.")
  ElseIf zeHealthPending=$14 Or zeHealthPending=$16
   PrintN("A previously submitted host join is finishing.")
  EndIf
  ProcedureReturn
 EndIf
 If setting>=0 And setting<>zeHealthOn
  zeHealthOn=setting : zeHealthMisses=0 : zeHealthDeadline=0
 EndIf
 Print("Guest Wi-Fi link checks: ")
 If zeHealthOn : PrintN("ON.") : Else : PrintN("OFF.") : EndIf
 PrintN("Association check every 20 seconds. The host manages physical keepalives and DHCP.")
 If (PeekQ(base+$F8)&2)<>0
  If zeHealOn
   PrintN("Two disconnected checks trigger recovery using a selected profile or stored guest slots.")
  Else
   PrintN("Automatic recovery is OFF. Link checks still record disconnects while monitoring is ON.")
  EndIf
 Else
  PrintN("Read-only radio. Guest recovery requires radios manage.")
 EndIf
 Print("Automatic re-associations since boot: ") : PrintDec(zeHealthRecoveries) : PrintNl()
EndProcedure

Procedure.i zeRadioRequestName(request.i)
 Select request
  Case 0 : ProcedureReturn "none"
  Case $11 : ProcedureReturn "Wi-Fi status"
  Case $12 : ProcedureReturn "Wi-Fi scan"
  Case $13 : ProcedureReturn "Wi-Fi profiles"
  Case $14 : ProcedureReturn "Wi-Fi host profile join"
  Case $16 : ProcedureReturn "Wi-Fi guest profile join"
  Case $17 : ProcedureReturn "Wi-Fi channel samples"
  Case $18 : ProcedureReturn "Wi-Fi drop"
  Case $21 : ProcedureReturn "Bluetooth status"
  Case $22 : ProcedureReturn "Bluetooth scan"
  Case $23 : ProcedureReturn "Bluetooth devices"
  Case $24 : ProcedureReturn "Bluetooth pair"
  Case $27 : ProcedureReturn "Bluetooth up"
 EndSelect
 ProcedureReturn "unknown"
EndProcedure

Procedure HwHostRadioDiagnostics()
 Protected base.i=#ZEN_ETH_BASE,caps.i,request.i,state.i,bytes.i
 If PeekQ(base+$C0)<>$31444152
  PrintN("RAD1 radio transport unavailable.") : ProcedureReturn
 EndIf
 caps=PeekQ(base+$F8) : request=PeekQ(base+$F0) : state=PeekQ(base+$D0)
 ; A worker may finish between register reads. Only a published result
 ; has a length. Reading metadata leaves the request and result in place.
 If state=2 : bytes=PeekQ(base+$D8) : EndIf
 PrintN("RAD1 shared Wi-Fi and Bluetooth transport")
 Print("Radio control: ")
 If (caps & 2)<>0 : PrintN("manage") : Else : PrintN("read-only") : EndIf
 Print("Guest profile join supported: ")
 If (caps & 1)<>0 : PrintN("yes") : Else : PrintN("no") : EndIf
 Print("Timed Bluetooth inquiry supported: ")
 If (caps & 4)<>0 : PrintN("yes") : Else : PrintN("no") : EndIf
 If (caps & 8)<>0
  If PeekQ(base+$E8)<>0 : PrintN("Guest Bluetooth transport: up") : Else : PrintN("Guest Bluetooth transport: down") : EndIf
 EndIf
 Print("Request: ") : PrintDec(request) : Print(" (") : UartWriteStr(zeRadioRequestName(request)) : PrintN(")")
 Print("State: ")
 Select state
  Case 0 : PrintN("idle")
  Case 1 : PrintN("pending")
  Case 2 : PrintN("result ready")
  Default : Print("unknown ") : PrintDec(state) : PrintNl()
 EndSelect
 Print("Result bytes: ") : PrintDec(bytes) : PrintNl()
EndProcedure

Procedure HwHostRadioCommand(bluetooth.i,op.i,arg.i)
 Protected base.i=#ZEN_ETH_BASE,kind.i=1,request.i,state.i,size.i,i.i,ch.i,word.q,deadline.q
 If bluetooth : kind=2 : EndIf
 If PeekQ(base+$C0)<>$31444152
  PrintN("Host radios are unavailable. A live machine needs radios host or radios manage.")
  ProcedureReturn
 EndIf
 zeWifiHealthTick()
 state=PeekQ(base+$D0)
 If bluetooth<>0
  If (PeekQ(base+$F8) & 8)=0
   If op=7 Or op=8 : PrintN("This runner does not support Bluetooth transport control.") : ProcedureReturn : EndIf
  ElseIf op=8
   PokeQ(base+$E8,0)
   PrintN("Guest Bluetooth transport is down.")
   If PeekQ(base+$D0)=1 And PeekQ(base+$F0)/16=2
    PrintN("The submitted Bluetooth request is finishing. Read it with bt result.")
   EndIf
   ProcedureReturn
  ElseIf op<>5 And op<>7 And PeekQ(base+$E8)=0
   PrintN("Guest Bluetooth transport is down. Use bt up.") : ProcedureReturn
  EndIf
 EndIf
 If op=5
  If state=0 Or PeekQ(base+$F0)/16<>kind
   PrintN("There is no result for this radio.") : ProcedureReturn
  EndIf
 Else
  If state=1 : PrintN("A radio operation is pending. Use its result command.") : ProcedureReturn : EndIf
  If zeWifiTracked<>0 : PrintN("A Wi-Fi observation is waiting for guest storage.") : ProcedureReturn : EndIf
  request=kind*16+op
  If request=$18 And (PeekQ(base+$F8) & 256)=0
   PrintN("This runner does not support Wi-Fi drop.") : ProcedureReturn
  EndIf
  If request=$17 And (PeekQ(base+$F8) & 32)=0
   PrintN("This runner does not support Wi-Fi channel sampling.") : ProcedureReturn
  EndIf
  If request=$22 And arg<>0 And (PeekQ(base+$F8) & 4)=0
   PrintN("This runner supports only its default Bluetooth scan length.") : ProcedureReturn
  EndIf
  PokeQ(base+$D8,0)
  If op=6
   If zeRadioGuestProfiles(base,base+$E0)=0 : ProcedureReturn : EndIf
  ElseIf arg<>0
   While PeekA(arg+i)<>0
    If i>=255 : PrintN("Radio argument exceeds 255 bytes.") : ProcedureReturn : EndIf
    PokeQ(base+$E0,PeekA(arg+i)&255) : i=i+1
   Wend
  EndIf
  If request=$14
   For i=0 To 255
    zeJoinCandidate[i]=PeekA(arg+i)
    If zeJoinCandidate[i]=0 : Break : EndIf
   Next
  EndIf
  If (request=$11 Or request=$14 Or request=$16) And (PeekQ(base+$F8)&64)<>0
   zeWifiTracked=request
   WifiRec(#WR_HOST_REQUEST,request,0)
  EndIf
  PokeQ(base+$C8,request)
 EndIf
 deadline=HwMicros()+1000000
 While PeekQ(base+$D0)=1 And HwMicros()<deadline
  delayMicroseconds(10000)
 Wend
 If PeekQ(base+$D0)=1
  If bluetooth : PrintN("Bluetooth operation pending. Type bt result.")
  Else : PrintN("Wi-Fi operation pending. Type wifi result.") : EndIf
  ProcedureReturn
 EndIf
 zeWifiHealthTick()
 size=PeekQ(base+$D8)
 If size<1 Or size>8192 : PrintN("Host radio response is unavailable.") : ProcedureReturn : EndIf
 For i=0 To size-1
  If (i&7)=0 : word=PeekQ(base+$1000+i) : EndIf
  ch=(word>>((i&7)*8))&255
  If ch=10 : PrintNl()
  ElseIf ch>=32 And ch<127 : PrintChar(ch)
  EndIf
 Next
EndProcedure
