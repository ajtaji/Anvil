XIncludeFile "Anvil/Core/wifi_profile_cmd.pbi"
XIncludeFile "Anvil/Core/wifi_channel_args.pbi"
XIncludeFile "Anvil/Core/wifi_link_args.pbi"
XIncludeFile "Anvil/Core/bt_scan_args.pbi"

; Monitor commands for a board whose physical radios belong to a host.
; The board owns transport, asynchronous completion and device discovery.
Procedure AnvilCmdHostRadio(bluetooth.i)
 Protected op.i,arg.i,units.i
 SkipSpace()
 If gLine[gPos]=0
  If bluetooth=0
   gWordLen=0
   WifiProfileCommand()
  EndIf
  op=1
 Else
  gWordAt=gPos : SkipWord() : gWordLen=gPos-gWordAt
  If bluetooth<>0 And (WordIs("up") Or WordIs("down"))
   If WordIs("up") : op=7 : Else : op=8 : EndIf
   If ArgRest()<>0
    If op=7 : PrintN("The host manages Bluetooth firmware and baud. Use bt up without arguments.")
    Else : PrintN("Use bt down without arguments.") : EndIf
    ProcedureReturn
   EndIf
   HwHostRadioCommand(bluetooth,op,0) : ProcedureReturn
  EndIf
  If bluetooth<>0 And WordIs("scan")
   SkipSpace()
   If gLine[gPos]<>0
    units=BtScanUnits()
    If units=0 : ProcedureReturn : EndIf
    PmfPutDec(units,@gNumBuf[0]) : arg=@gNumBuf[0]
   EndIf
   HwHostRadioCommand(bluetooth,2,arg) : ProcedureReturn
  EndIf
  If (bluetooth=0 And (WordIs("bus") Or WordIs("transport"))) Or (bluetooth<>0 And WordIs("diag"))
   If ArgRest()<>0
    PrintN("Radio diagnostics take no arguments.")
   Else
    HwHostRadioDiagnostics()
   EndIf
   ProcedureReturn
  EndIf
  If bluetooth=0
   If WordIs("link") Or WordIs("health") Or WordIs("heal")
    op=WordIs("heal")
    HwHostRadioHealth(WifiLinkOption(),op) : ProcedureReturn
   EndIf
   If WordIs("incidents") Or WordIs("log")
    If ArgRest()<>0 : PrintN("Use wifi incidents or wifi log without arguments.") : ProcedureReturn : EndIf
    HwHostRadioIncidentHistory() : ProcedureReturn
   EndIf
   If WordIs("chan") Or WordIs("channel")
    PmfPutDec(WifiChannelSamples(),@gNumBuf[0])
    HwHostRadioCommand(0,7,@gNumBuf[0]) : ProcedureReturn
   EndIf
   If WifiProfileCommand()<>0 : ProcedureReturn : EndIf
   If WordIs("ip") Or WordIs("addr")
    If ArgRest()<>0
     PrintN("Use wifi ip or wifi addr without arguments.")
    Else
     HwHostRadioGuestAddress()
    EndIf
    ProcedureReturn
   EndIf
  EndIf
  If WordIs("status") : op=1
  ElseIf WordIs("scan") : op=2
  ElseIf WordIs("result") : op=5
  ElseIf bluetooth=0 And WordIs("drop") : op=8
  ElseIf bluetooth=0 And WordIs("profiles") : op=3
  ElseIf bluetooth<>0 And WordIs("devices") : op=3
  ElseIf bluetooth=0 And (WordIs("join") Or WordIs("connect")) : op=4
  ElseIf bluetooth=0 And (WordIs("rejoin") Or WordIs("reconnect")) : op=6
  ElseIf bluetooth<>0 And WordIs("pair") : op=4
  EndIf
  arg=ArgRest()
  If op=4 And arg=0
   If bluetooth : op=0 : Else : op=6 : EndIf
  EndIf
  If op<>4 And arg<>0 : op=0 : EndIf
 EndIf
 If op=0
  If bluetooth
   PrintN("Use bt status, up, down, scan [1..48], devices, pair AA:BB:CC:DD:EE:FF, result or diag.")
  Else
   PrintN("Use wifi show, ssid, phrase, find, keys, forget, network, password or passphrase.")
   PrintN("Use wifi join/connect or rejoin/reconnect for guest slots. Use wifi join <host profile> for a host profile.")
   PrintN("Host radio: wifi status, scan, profiles, result, bus or transport.")
   PrintN("Guest network address: wifi ip or wifi addr.")
   PrintN("Use wifi chan [count] or wifi channel [count] to sample the host radio.")
   PrintN("Use wifi link or wifi health [on|off] for automatic link checks.")
   PrintN("Use wifi drop to disconnect the host Wi-Fi link on a managed machine.")
   PrintN("Use wifi heal [on|off] to control automatic recovery independently.")
   PrintN("Use wifi incidents or wifi log for the guest Wi-Fi incident history.")
  EndIf
  ProcedureReturn
 EndIf
 If bluetooth=0 And op=1 : HwHostRadioGuestAddress() : EndIf
 HwHostRadioCommand(bluetooth,op,arg)
EndProcedure
