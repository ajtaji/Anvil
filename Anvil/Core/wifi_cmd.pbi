XIncludeFile "Anvil/Services/wifi_control.pbi"

XIncludeFile "Anvil/Core/wifi_profile_cmd.pbi"
XIncludeFile "Anvil/Core/wifi_channel_args.pbi"
XIncludeFile "Anvil/Core/wifi_link_args.pbi"

; Print a duration counter without multiplying it (a long-running board can
; overflow ticks * 1000). Totals are milliseconds; maxima are microseconds.
Procedure wifi_BusTotal(label.i, ticks.i)
  Define perMs.i
  UartWriteStr(label)
  perMs = SdioTickHz() / 1000
  If perMs > 0
    PrintDec(ticks / perMs)
    PrintN(" ms")
  Else
    PrintDec(ticks)
    PrintN(" ticks (counter frequency unavailable)")
  EndIf
EndProcedure

Procedure wifi_BusMax(label.i, ticks.i)
  Define perUs.i
  UartWriteStr(label)
  perUs = SdioTickHz() / 1000000
  If perUs > 0
    PrintDec(ticks / perUs)
    PrintN(" us")
  Else
    PrintDec(ticks)
    PrintN(" ticks (counter frequency unavailable)")
  EndIf
EndProcedure

; Read-only radio transport evidence. Nothing here resets a counter or writes
; a register, so before/after readings can be compared around one transfer.
Procedure WifiBusStatus()
  PrintN("Wi-Fi SDIO transport counters since this radio was brought up:")
  Print("  bus ") : PrintDec(SdioClockKhz()) : Print(" kHz, ")
  PrintDec(SdioBusWidth()) : Print("-bit; F2 block ")
  PrintDec(Cyw43F2BlockSize()) : Print(" bytes, block mode ")
  If Cyw43BlockMode() <> 0 : PrintN("ON") : Else : PrintN("OFF") : EndIf

  Print("  CMD53 calls ") : PrintDec(SdioCmd53Calls())
  Print(" (read ") : PrintDec(SdioCmd53ReadCalls())
  Print(", write ") : PrintDec(SdioCmd53WriteCalls())
  Print("); bytes requested ") : PrintDec(SdioCmd53Bytes())
  Print("; failures ") : PrintDec(SdioCmd53Failures()) : PrintNl()
  Print("  CMD53 block mode ") : PrintDec(SdioCmd53BlockCalls())
  Print(", byte mode ") : PrintDec(SdioCmd53ByteCalls()) : PrintNl()
  wifi_BusTotal("  CMD53 total service ", SdioCmd53Ticks())
  wifi_BusMax("  slowest CMD53 ", SdioCmd53MaxTicks())
  wifi_BusTotal("  waiting for buffer ready ", SdioCmd53ReadyTicks())
  wifi_BusMax("  slowest buffer-ready wait ", SdioCmd53ReadyMaxTicks())
  wifi_BusTotal("  waiting for transfer complete ", SdioCmd53EndTicks())
  wifi_BusMax("  slowest transfer-complete wait ", SdioCmd53EndMaxTicks())

  Print("  F2 reads ") : PrintDec(Cyw43F2ReadCalls())
  Print(" / ") : PrintDec(Cyw43F2ReadBytes())
  Print(" bytes requested; writes ") : PrintDec(Cyw43F2WriteCalls())
  Print(" / ") : PrintDec(Cyw43F2WriteBytes())
  Print(" bytes requested; failures ") : PrintDec(Cyw43F2Failures()) : PrintNl()
  Print("  receive first reads ") : PrintDec(Cyw43RxFirstReads())
  Print(", rest reads ") : PrintDec(Cyw43RxRestReads())
  Print(", empty polls ") : PrintDec(Cyw43RxEmpty()) : PrintNl()
  Print("  SDPCM channels: data ") : PrintDec(Cyw43RxDataChannel())
  Print(", control ") : PrintDec(Cyw43RxControl())
  Print(", event ") : PrintDec(Cyw43RxEvent())
  Print(", glom ") : PrintDec(Cyw43RxGlom())
  Print(", unknown ") : PrintDec(Cyw43RxUnknownChannel()) : PrintNl()
  Print("  glom descriptors ") : PrintDec(Cyw43RxGlomDescriptors())
  Print(", superframes ") : PrintDec(Cyw43RxGlomSuperframes())
  Print(", packets ") : PrintDec(Cyw43RxGlomPackets())
  Print(", failures ") : PrintDec(Cyw43RxGlomFailures()) : PrintNl()
  Print("  data frames delivered ") : PrintDec(Cyw43RxDataFrames())
  Print(", retained in control waits ") : PrintDec(Cyw43RxDataQueuedInControlPoll())
  Print(", TX-credit waits ") : PrintDec(Cyw43RxDataQueuedInCreditPoll())
  Print(", event waits ") : PrintDec(Cyw43RxDataQueuedInEventPoll()) : PrintNl()
  Print("  retained queue now ") : PrintDec(Cyw43RxQueueDepth())
  Print(", high-water ") : PrintDec(Cyw43RxQueueHighWater())
  Print(", total entries ") : PrintDec(Cyw43RxQueueTotal())
  Print(", full/refused ") : PrintDec(Cyw43RxQueueFull()) : PrintNl()
  Print("  receive terminates started ") : PrintDec(Cyw43RxAbortStarted())
  Print(", completed ") : PrintDec(Cyw43RxAbortDone())
  Print(", failed ") : PrintDec(Cyw43RxAbortFailed())
  Print(", active ") : PrintDec(Cyw43RxAbortActive())
  Print(", unsafe latch ") : PrintDec(Cyw43RxAbortFault()) : PrintNl()
  Print("  TX-credit polls ") : PrintDec(Cyw43CreditPolls())
  Print(", still stalled after 5 ms ") : PrintDec(Cyw43Stalls()) : PrintNl()
  Print("  SDPCM sequence mismatches ") : PrintDec(Cyw43RxSeqMismatch())
  If Cyw43RxSeqMismatch() <> 0
    Print("; last expected ") : PrintDec(Cyw43RxSeqLastExpected())
    Print(", got ") : PrintDec(Cyw43RxSeqLastGot())
  EndIf
  PrintNl()
  Print("  NEXTLEN offered ") : PrintDec(Cyw43RxNextLenCount())
  Print(" times; largest ") : PrintDec(Cyw43RxNextLenMax() * 16) : PrintN(" bytes")
  Print("  malformed: bad header ") : PrintDec(Cyw43RxBadHdr())
  Print(", too large ") : PrintDec(Cyw43RxTooBig())
  Print(", short ") : PrintDec(Cyw43RxShort()) : PrintNl()
  If Cyw43RxBadHdr() <> 0
    Print("    last bad length $") : PutHexN(Cyw43RxBadLastSize(), 4)
    Print(", complement $") : PutHexN(Cyw43RxBadLastComplement(), 4) : PrintNl()
  EndIf
  If Cyw43RxTooBig() <> 0
    Print("    oversized glom ") : PrintDec(Cyw43RxTooBigGlom())
    Print("; last length ") : PrintDec(Cyw43RxTooBigLastSize())
    Print(", raw channel $") : PutHexN(Cyw43RxTooBigLastChannel(), 2) : PrintNl()
  EndIf
  Print("  last SDIO error ") : PrintDec(SdioLastError())
  Print(", interrupt $") : PutHexN(SdioLastIntr(), 8)
  Print(", status $") : PutHexN(SdioLastStatus(), 8) : PrintNl()
  PrintN("  These are observations, not a speed claim. After one transfer, compare")
  PrintN("  tcp status for each socket; net's preferred-route footer does not identify")
  PrintN("  this radio. Queue full, glom failure or terminate failure is a loss alarm.")
EndProcedure

Procedure WifiRxReadyStatus()
  If WifiRxReadyActive() = 0
    If Cyw43RxIrqRestorePending() <> 0
      PrintN("Wi-Fi receive-readiness capture is OFF, but exact SDIO restoration is still pending.")
      PrintN("Type wifi rxready disable to retry restoration through the old transport.")
    Else
      PrintN("Wi-Fi receive-readiness is OFF: the radio is asked on every pass. It is armed when the radio starts.")
    EndIf
    ProcedureReturn
  EndIf
  If WifiRxReadyGenerationValid() = 0
    PrintN("!! Wi-Fi receive-readiness capture belongs to a different radio generation.")
    PrintN("   No correlation is reported; type wifi rxready disable to restore it.")
    ProcedureReturn
  EndIf
  Print("Wi-Fi receive-readiness capture generation ") : PrintDec(WifiRxReadyGeneration())
  Print(", elapsed ") : PrintDec(WifiRxReadyElapsed()) : PrintN(" ms:")
  Print("  raw CARD_INT pending ") : PrintDec(WifiRxReadyRawDelta())
  Print(", FRAME_IND ") : PrintDec(WifiRxReadyFrameDelta()) : PrintNl()
  Print("  legacy F2 first reads ") : PrintDec(WifiRxReadyFirstDelta())
  Print(", empty first reads ") : PrintDec(WifiRxReadyEmptyDelta())
  Print(", all CMD53 calls ") : PrintDec(WifiRxReadyCmd53Delta()) : PrintNl()
  Print("  first reads pending/quiet ") : PrintDec(WifiRxReadyFirstPendingDelta())
  Print("/") : PrintDec(WifiRxReadyFirstQuietDelta()) : PrintNl()
  Print("  nonempty pending/quiet ") : PrintDec(WifiRxReadyNonPendingDelta())
  Print("/") : PrintDec(WifiRxReadyNonQuietDelta())
  Print(", empty pending/quiet ") : PrintDec(WifiRxReadyEmptyPendingDelta())
  Print("/") : PrintDec(WifiRxReadyEmptyQuietDelta()) : PrintNl()
  Print("  lifetime zero cause ") : PrintDec(Cyw43RxIrqZeroCause())
  Print(", rearm pending ") : PrintDec(Cyw43RxIrqRearmReady())
  Print(", nested ") : PrintDec(Cyw43RxIrqNestedCalls())
  Print(", fault ") : PrintDec(Cyw43RxIrqFault()) : PrintNl()
  Print("  frame latch inherited/new ") : PrintDec(WifiRxReadyInheritedDelta())
  Print("/") : PrintDec(WifiRxReadyNewDelta()) : PrintNl()
  Print("  quiet nonempty channel data/control/event/glom/unknown/malformed ")
  PrintDec(WifiRxReadyQDataDelta()) : Print("/") : PrintDec(WifiRxReadyQControlDelta())
  Print("/") : PrintDec(WifiRxReadyQEventDelta()) : Print("/") : PrintDec(WifiRxReadyQGlomDelta())
  Print("/") : PrintDec(WifiRxReadyQUnknownDelta()) : Print("/") : PrintDec(WifiRxReadyQMalformedDelta()) : PrintNl()
  Print("  quiet nonempty previous NEXTLEN ") : PrintDec(WifiRxReadyQPrevNextDelta())
  Print(", sequence continuous/gap ") : PrintDec(WifiRxReadyQSeqOkDelta())
  Print("/") : PrintDec(WifiRxReadyQSeqGapDelta()) : PrintNl()
  Print("  quiet nonempty post-read host pending/quiet/failure ") : PrintDec(WifiRxReadyQPostPendingDelta())
  Print("/") : PrintDec(WifiRxReadyQPostQuietDelta()) : Print("/") : PrintDec(WifiRxReadyQPostFailDelta()) : PrintNl()
  PrintN("  Post-read host status is correlation only; it does not prove which cause produced the frame.")
  Print("  passes the quiet line answered without a read ") : PrintDec(Cyw43RxSpared())
  Print(", frames read whole by their announced length ") : PrintDec(Cyw43RxAheadReads())
  Print(", wrongly announced ") : PrintDec(Cyw43RxAheadWrong()) : PrintNl()
  PrintN("  The line gates the reads; every 10 ms of quiet the header is read all the same.")
EndProcedure

Procedure CmdWifi()
  Define replyStatus.i
  Define replyValueOk.i
  Define v.i
  Define n.i
  Define k.i
  Define r.i

  SkipSpace()
  gWordAt = gPos
  SkipWord()
  gWordLen = gPos - gWordAt

  r = WifiProfileCommand()
  If r = #WIFI_PROFILE_CHANGED : WifiConfigChanged() : EndIf
  If r <> 0 : ProcedureReturn : EndIf

  ; scan - bring the radio up and report which stored networks are on
  ; the air. The bring-up reads 600 KB of firmware off the stick and
  ; runs once; a second scan reuses the radio already up.
  If WordIs("scan") <> 0
    ; A scan replaces the firmware's result table. It therefore owns the
    ; radio generation just as a manual join does; an automatic selector
    ; must not resume later against a different table.
    WifiRecoveryCancel()
    n = WifiScanMatch()
    ; Scan is a foreground owner and cancels any older automatic generation.
    ; Reconcile afterward: an already-keyed link is untouched, an unready
    ; radio gets radio initialization, and a ready/unkeyed radio resumes the
    ; association machine against the scan result it just produced.
    WifiRecoveryReconcile(1)
    ProcedureReturn
  EndIf

  ; join - associate and run the four-way handshake to a known network.
  ; Done at boot too; this is for re-trying it from the prompt.
  ;
  ; ALREADY JOINED IS SAID, NOT SWALLOWED. Every step below is a no-op
  ; when the state says up (WifiJoinKnown returns 1 keyed, WifiDhcp
  ; returns 1 leased, the console is already armed), so this used to
  ; print NOTHING - and on a board whose link had silently died with the
  ; state still claiming up (silicon, 2026-08-30), the one command a
  ; person reaches for first did nothing and said nothing. Say what the
  ; state is and name the command that forces a fresh association.
  If WordIs("join") <> 0 Or WordIs("connect") <> 0 Or WordIs("switch") <> 0
    v = ArgRest()
    If v = 0 And WordIs("switch") <> 0
      PrintN("Type wifi scan, then wifi switch followed by a saved network name.")
      ProcedureReturn
    EndIf
    If v <> 0
      wifi_EnsureSettings()
      n = SettingsWifiFindSsid(v)
      If n = 0
        PrintN("Wi-Fi: that exact network name is not saved. Type wifi show for saved names.")
        ProcedureReturn
      EndIf
      If SettingsWifiSlotPassword(n) = 0
        PrintN("Wi-Fi: the selected network has no saved passphrase.")
        ProcedureReturn
      EndIf
      If WifiControlAvailable() = 0
        PrintN("Wi-Fi: manual control is unavailable on this composition.")
        ProcedureReturn
      EndIf
      WifiRejoin(1, n)
      NetConsoleRearm()
      ProcedureReturn
    EndIf
    ; FIRST, ARM FROM WHATEVER STATE THE BOARD IS ALREADY IN. Typing
    ; `wifi join` on a board that is keyed and addressed used to be the
    ; only way an operator could get the network console listening, and
    ; it worked by accident - the join re-ran DHCP and the DHCP armed.
    ; Arming is now re-derived from the board's address (see
    ; NetConsoleRearm), so ask for it here, before the "nothing to do"
    ; answer below, and the command does what the person typing it meant
    ; even when the association itself really has nothing left to do.
    NetConsoleRearm()
    If gWifiKeyed <> 0 And gWifiHaveIp <> 0
      PrintN("Wi-Fi already believes it is joined and leased, so join has nothing")
      PrintN("to do. If the link is actually dead (the network console is deaf),")
      PrintN("type wifi rejoin - it forces a fresh association and a fresh lease.")
      PrintN("The health check also detects a silent link and reconnects on its")
      PrintN("own within about a minute.")
      ProcedureReturn
    EndIf
    ; A manual join owns the radio now. Cancel any automatic recovery
    ; generation before the synchronous compatibility path reads settings.
    If WifiControlAvailable()=0
      PrintN("Wi-Fi: manual control is unavailable on this composition.")
      ProcedureReturn
    EndIf
    WifiRecoveryCancel()
    r=WifiControlCall(#WIFI_CONTROL_MANUAL_BEGIN,2,0)
    If WifiJoinKnown() <> 0
      If WifiDhcp() <> 0
        r=WifiControlCall(#WIFI_CONTROL_RECOVERED,0,0)
        NetConsoleRearm()
      Else
        r=WifiControlCall(#WIFI_CONTROL_MANUAL_FAILED,2,2)
      EndIf
    Else
      r=WifiControlCall(#WIFI_CONTROL_MANUAL_FAILED,2,1)
      WifiRecoveryInitialJoinFailed()
    EndIf
    ; AND AGAIN AFTER THE ATTEMPT, whatever it returned. DHCP may have
    ; bound the lease on a path of its own (the portable dhcp command
    ; runs over whichever link is up and does not know this file's
    ; flags), and a join that reports failure while the board is in fact
    ; addressed must still leave the console listening.
    NetConsoleRearm()
    ProcedureReturn
  EndIf

  ; ip / status - show this board's own MAC and address on the network.
  If WordIs("ip") <> 0 Or WordIs("status") <> 0 Or WordIs("addr") <> 0
    WifiPrintNet()
    ProcedureReturn
  EndIf

  If WordIs("bus") <> 0 Or WordIs("transport") <> 0
    WifiBusStatus()
    ProcedureReturn
  EndIf

  If WordIs("rxready") <> 0
    SkipSpace()
    gWordAt = gPos
    SkipWord()
    gWordLen = gPos - gWordAt
    If gWordLen = 0 Or WordIs("capture") <> 0 Or WordIs("status") <> 0
      WifiRxReadyStatus()
    ElseIf WordIs("arm") <> 0
      If WifiRxReadyArm() <> 0
        PrintN("Wi-Fi receive-readiness capture is armed for this radio generation.")
        WifiRxReadyStatus()
      Else
        PrintN("!! Wi-Fi receive-readiness capture could not be armed (code -7371).")
        PrintN("   The radio must be fully up, with no initialization or restore pending.")
        PrintN("   If an older capture owns restoration, retry wifi rxready disable first.")
      EndIf
    ElseIf WordIs("disable") <> 0 Or WordIs("off") <> 0
      If WifiRxReadyDisable() <> 0
        PrintN("Wi-Fi receive-readiness capture is disabled and its SDIO masks are restored.")
      Else
        PrintN("!! Wi-Fi receive-readiness capture could not restore its SDIO masks (code -7372).")
        PrintN("   Ownership was retained; retry wifi rxready disable before radio reset.")
      EndIf
    Else
      PrintN("!! wifi rxready accepts arm, capture, or disable (code -7373). Nothing changed.")
    EndIf
    ProcedureReturn
  EndIf

  ; rejoin / reconnect - re-associate and re-lease now, without waiting for
  ; the health check to notice a drop. Useful after moving the board, or to
  ; prove the recovery path by hand.
  If WordIs("rejoin") <> 0 Or WordIs("reconnect") <> 0
    ; gWifiHealPend means a heal attempt already reset the keyed/leased
    ; gates and failed part-way - the board HAS connected this boot, so
    ; rejoin is exactly the right command and must not be refused.
    If gWifiKeyed = 0 And gWifiHaveIp = 0 And gWifiHealPend = 0
      PrintN("Wi-Fi has never connected this boot, so there is nothing to rejoin.")
      PrintN("Type wifi join to connect for the first time.")
      ProcedureReturn
    EndIf
    WifiRejoin(1)
    ProcedureReturn
  EndIf

  ; link - the state of the keepalive + auto-reconnect, and a switch for it.
  ; `wifi link off` stops the periodic keepalive/health check; `wifi link on`
  ; starts it again. `wifi drop` simulates an access-point deauth (a REAL
  ; disassociation) so the detector can be watched reconnecting on its own.
  ; incidents - WIFILOG.TXT: every Wi-Fi failure detected, the events that led to it (saved before
  ; recovery touched anything), each recovery step and its outcome. See Anvil/Core/wifi_incident.pbi.
  If WordIs("incidents") <> 0 Or WordIs("log") <> 0
    WifiRecShow()
    ProcedureReturn
  EndIf

  If WordIs("link") <> 0 Or WordIs("health") <> 0
    k=WifiLinkOption()
    If k>=0
      WifiLinkSet(k)
      If k
        PrintN("Wi-Fi keepalive and auto-reconnect are ON.")
      Else
        PrintN("Wi-Fi keepalive and auto-reconnect are OFF. The board will not")
        PrintN("re-associate by itself if the access point drops it.")
      EndIf
      ProcedureReturn
    EndIf
    Print("Wi-Fi keepalive and auto-reconnect: ")
    If WifiLinkActive() <> 0
      PrintN("ON.")
    Else
      PrintN("OFF.")
    EndIf
    Print("  A keepalive frame goes out every ")
    PrintDec(#WIFI_KA_MS / 1000)
    PrintN(" seconds so the access point does not")
    PrintN("  idle the board out, and on the same cadence the firmware is asked")
    PrintN("  whether it is still associated; two 'no' answers in a row trigger a")
    PrintN("  re-association and a fresh DHCP lease.")
    Print("  Re-associations since boot: ")
    PrintDec(WifiRejoinCount())
    PrintNl()
    PrintN("  wifi link off   stop it     wifi link on   start it")
    PrintN("  wifi drop       simulate an access-point drop and watch it recover")
    ProcedureReturn
  EndIf

  ; rpicfg - what the firmware answered to each Raspberry Pi OS setting.
  If WordIs("rpicfg") <> 0
    Define rpiI.i
    PrintN("Raspberry Pi OS radio settings (Cyw43ConfigLikeRaspbian), firmware answers (0 = accepted):")
    PrintN("  0 mpc 1   1 txbf 1   2 scan channel 40   3 scan unassoc 40   4 scan passive 120")
    PrintN("  5 bcn_timeout 4   6 roam_off 1   7 roam trigger -75   8 roam delta 20")
    PrintN("  9 arp_ol 9   10 arpoe 1   11 ndoe 1   12 fakefrag 1")
    Print(" ")
    For rpiI = 0 To 12
      Print("  ") : PrintDec(rpiI) : Print(":") : PrintDec(Cyw43RpiConfigRc(rpiI))
    Next
    PrintNl()
    ProcedureReturn
  EndIf

  ; chan [n] - sample the firmware's channel reply n times (default 100),
  ; 50 ms apart: hardware / target / scan channel. Read-only. Answers
  ; whether the radio leaves the association's channel (2026-10-15).
  If WordIs("chan") <> 0 Or WordIs("channel") <> 0
    Define chN.i, chI.i, chOff.i, chFail.i, chHw0.i, chTg0.i
    chN = WifiChannelSamples()
    chOff = 0 : chFail = 0
    For chI = 1 To chN
      If Cyw43ReadChannelInfo(200) <> 0
        chFail = chFail + 1
      Else
        If chI = 1 Or cyw43_chHw <> cyw43_chTarget Or cyw43_chScan > 0
          Print("  #") : PrintDec(chI) : Print("  hw ") : PrintDec(cyw43_chHw)
          Print("  target ") : PrintDec(cyw43_chTarget) : Print("  scan ") : PrintDec(cyw43_chScan)
          Print("  (reply ") : PrintDec(cyw43_chLen) : PrintN(" bytes)")
        EndIf
        If cyw43_chHw <> cyw43_chTarget : chOff = chOff + 1 : EndIf
      EndIf
      delay(50)
    Next
    Print("wifi chan: ") : PrintDec(chN) : Print(" samples, hardware off the target channel in ")
    PrintDec(chOff) : Print(", read failures ") : PrintDec(chFail) : PrintNl()
    ProcedureReturn
  EndIf

  ; drop - the test hook. Really disassociate, then let the automatic
  ; health check detect it and reconnect. This proves the whole loop on
  ; silicon without waiting for a two-hour idle-out.
  If WordIs("drop") <> 0
    WifiLinkDrop()
    ProcedureReturn
  EndIf

  ; deaf <seconds> [ask] - a payload without a payload: the radio goes
  ; unserviced for that long, then the board does what it does when a
  ; payload returns. With ask, a group rekey is requested first, so the
  ; access point's kick lands while nobody listens - the lost-link case
  ; reproduced in a minute instead of waiting for the hourly rekey.
  If WordIs("deaf") <> 0
    n = ParseDec()
    If n < 1 Or n > 600
      PrintN("wifi deaf <seconds> [ask]   - 1 to 600 seconds.")
      ProcedureReturn
    EndIf
    r = 0
    k = ArgWord()
    If k <> 0
      If (PeekA(k) | $20) = 97
        r = 1
      EndIf
    EndIf
    If WifiControlAvailable()=0
      PrintN("Wi-Fi: the radio test is unavailable on this composition.")
      ProcedureReturn
    EndIf
    Print("Wi-Fi: not servicing the radio for ")
    PrintDec(n)
    If r <> 0
      PrintN(" s, after asking for a group rekey...")
    Else
      PrintN(" s...")
    EndIf
    r=WifiControlCall(#WIFI_CONTROL_DEAF,n,r)
    If r<>0
      PrintN("Wi-Fi: the radio test is unavailable or its arguments were refused.")
      ProcedureReturn
    EndIf
    PrintN("Wi-Fi: listening again; the link check runs now. wifi incidents shows what happened.")
    ProcedureReturn
  EndIf

  ; iovar <name> - read one 32-bit firmware variable (bcn_timeout, roam_off,
  ; PM-adjacent knobs) off the radio as it is, not as this file believes
  ; it set it. Read-only: nothing here writes to the firmware.
  If WordIs("iovar") <> 0
    k = ArgWord()
    n = 0
    If k <> 0
      While PeekA(k + n) <> 0 And n < 32
        n = n + 1
      Wend
    EndIf
    If n < 1 Or n >= 32
      PrintN("wifi iovar <name>   - read one 32-bit firmware variable, e.g. bcn_timeout.")
      ProcedureReturn
    EndIf
    If gWifiUp = 0
      PrintN("Wi-Fi: the radio is not up, so there is no firmware to ask.")
      ProcedureReturn
    EndIf
    r = Cyw43GetIovarData(k, n, n + 1 + 4, 2000)
    ; Snapshot the borrowed reply before console output can service transport.
    If r = #CYW43_IO_OK
      replyValueOk = Cyw43ReplyI32(@v)
    Else
      replyStatus = Cyw43IoctlStatus()
    EndIf
    str_print_at(k)
    If r <> #CYW43_IO_OK
      Print(": the firmware refused the read (rc ")
      PrintDec(r)
      Print(", firmware status ")
      PrintDec(replyStatus)
      PrintN(").")
      ProcedureReturn
    EndIf
    If replyValueOk = 0
      PrintN(": the firmware reply does not contain a complete 32-bit value.")
      ProcedureReturn
    EndIf
    Print(" = ")
    PrintDec(v)
    PrintN("")
    ProcedureReturn
  EndIf

  ; rekey [on|off] - service the access point's mid-session rekey (the
  ; TX-only-death CURE) or, off, log it without answering to reproduce the
  ; death. Bare word shows the state.
  If WordIs("rekey") <> 0
    k = ArgWord()
    If k <> 0
      If (PeekA(k) | $20) = 111 And (PeekA(k + 1) | $20) = 110 And PeekA(k + 2) = 0
        gWifiRekeyOn = 1
        PrintN("Wi-Fi: mid-session rekey servicing is ON (the cure). Group-key and")
        PrintN("PTK rekeys the access point starts are answered, so the link stays up.")
        ProcedureReturn
      EndIf
      If (PeekA(k) | $20) = 111 And (PeekA(k + 1) | $20) = 102 And (PeekA(k + 2) | $20) = 102 And PeekA(k + 3) = 0
        gWifiRekeyOn = 0
        PrintN("Wi-Fi: mid-session rekey servicing is OFF. A rekey will be logged")
        PrintN("but NOT answered - the link will go TX-only dead when one arrives.")
        ProcedureReturn
      EndIf
      ; ask [group|pair] - send a signed EAPOL-Key Request so the access
      ; point rekeys NOW (WifiRekeyAsk). With servicing on it is answered;
      ; with servicing off the access point kicks the board within seconds.
      If (PeekA(k) | $20) = 97 And (PeekA(k + 1) | $20) = 115 And (PeekA(k + 2) | $20) = 107 And PeekA(k + 3) = 0
        k = ArgWord()
        n = 0
        If k <> 0
          If (PeekA(k) | $20) = 112
            n = 1
          EndIf
        EndIf
        r = WifiControlCall(#WIFI_CONTROL_REKEY,n,0)
        If r = 0
          If n <> 0
            PrintN("Wi-Fi: asked the access point for a PAIRWISE rekey (EAPOL-Key Request sent).")
          Else
            PrintN("Wi-Fi: asked the access point for a GROUP rekey (EAPOL-Key Request sent).")
          EndIf
          PrintN("Type wifi eapol to see whether it answered.")
        Else
          Print("Wi-Fi: the request was not sent (")
          If r = -1
            PrintN("no keyed session to sign it with).")
          Else
            Print("driver rc ")
            PrintDec(r)
            PrintN(").")
          EndIf
        EndIf
        ProcedureReturn
      EndIf
    EndIf
    Print("Wi-Fi: mid-session rekey servicing is ")
    If gWifiRekeyOn <> 0
      PrintN("ON (the cure).")
    Else
      PrintN("OFF (death will be reproduced).")
    EndIf
    ProcedureReturn
  EndIf

  ; heal [on|off] - the automatic re-association backstop. Off lets a
  ; death PERSIST for observation; manual wifi rejoin still works.
  If WordIs("heal") <> 0
    k=WifiLinkOption()
    If k>=0 : WifiHealSet(k) : EndIf
    WifiHealReport(gWifiHealOn,k)
    ProcedureReturn
  EndIf

  ; eapol - the mid-session rekey evidence. This is the panel that proves
  ; cure vs mitigation: a rekey arriving (frames seen), being answered
  ; (group/PTK serviced), and the re-association count STAYING 0.
  If WordIs("eapol") <> 0
    PrintN("Wi-Fi mid-session rekey (the TX-only-death root cause):")
    Print("  servicing (the cure)      ")
    If gWifiRekeyOn <> 0
      PrintN("ON")
    Else
      PrintN("OFF")
    EndIf
    Print("  auto-heal (the backstop)  ")
    If gWifiHealOn <> 0
      PrintN("ON")
    Else
      PrintN("OFF")
    EndIf
    Print("  EAPOL-Key frames seen     ")
    PrintDec(gWifiEapolSeen)
    PrintNl()
    Print("  group rekeys serviced     ")
    PrintDec(gWifiGrpKeyed)
    PrintNl()
    Print("  PTK rekeys serviced       ")
    PrintDec(gWifiPtkKeyed)
    PrintNl()
    Print("  rekeys not serviced       ")
    PrintDec(gWifiEapolErr)
    PrintNl()
    If gWifiEapolFailStage <> #WIFI_EAPOL_FAIL_NONE
      Print("  last failure              ")
      UartWriteStr(wifi_EapolFailureName(gWifiEapolFailStage))
      Print(" (stage ")
      PrintDec(gWifiEapolFailStage)
      Print(", rc ")
      PrintDec(gWifiEapolFailRc)
      PrintN(")")
    Else
      PrintN("  last failure              none")
    EndIf
    Print("  failure cleanup pending   ")
    If gWifiEapolRecover <> 0
      PrintN("YES")
    Else
      PrintN("no")
    EndIf
    Print("  re-associations (want 0)  ")
    PrintDec(WifiRejoinCount())
    PrintNl()
    If gWifiEapolLast <> 0
      Print("  last EAPOL key-info $")
      PutHexN(gWifiEapolInfo, 4)
      Print("  (")
      PrintDec((millis() - gWifiEapolLast) / 1000)
      PrintN(" s ago)")
    Else
      PrintN("  no EAPOL frame has arrived this session yet.")
    EndIf
    Print("  deauth/disassoc events    ")
    PrintDec(gWifiDeauths)
    PrintNl()
    If gWifiEvtType >= 0
      Print("  last radio event ")
      UartWriteStr(Cyw43EventName(gWifiEvtType))
      Print(" reason ")
      PrintDec(gWifiEvtReason)
      Print("  (")
      PrintDec((millis() - gWifiEvtLast) / 1000)
      PrintN(" s ago)")
    EndIf
    PrintN("  A rekey that arrives and is serviced with the count still 0 is the")
    PrintN("  cure; a death that only heals fast is the mitigation.")
    ProcedureReturn
  EndIf

  Print("? wifi does not know the word ")
  n = 0
  While n < gWordLen And n < 24
    UartWrite(gLine[gWordAt + n] & $FF)
    n = n + 1
  Wend
  PrintN(", so nothing was done and nothing was changed.")
  Print("  Four networks can be stored, in slots 1 to ")
  PrintDec(SettingsWifiSlots())
  PrintN(". THE NUMBER IS THE ORDER")
  PrintN("  THEY WOULD BE TRIED IN - slot 1 first.")
  PrintN("  wifi                       list every slot, passphrases hidden")
  PrintN("  wifi show                  the same thing, spelled out")
  PrintN("  wifi ssid <slot> <name>    the name is the rest of the line")
  PrintN("  wifi phrase <slot> <phrase>")
  PrintN("                             the phrase is the rest of the line. It is a")
  PrintN("                             different word from wifi password on purpose")
  PrintN("  wifi find <name>           which slot holds that name. EXACT: case and")
  PrintN("                             a 2.4ghz suffix both count")
  PrintN("  wifi forget <slot>         clear one slot, name and passphrase")
  PrintN("  wifi keys                  the settings names, for settings reveal")
  PrintN("  The older single-network pair, still read and read LAST:")
  PrintN("  wifi network <name>        the name is the whole rest of the line")
  PrintN("  wifi password <phrase>     the phrase is the whole rest of the line")
  PrintN("  wifi passphrase <phrase>   the same command, spelled the other way")
  PrintN("  wifi forget                take both of them back out")
  PrintN("  Bringing the radio up and staying connected:")
  PrintN("  wifi scan                  which stored networks are on the air now")
  PrintN("  wifi join                  associate and key to a stored network")
  PrintN("  wifi switch <name>         join a saved network and prefer it on reboot")
  PrintN("  wifi join <name>           same as wifi switch <name>")
  PrintN("  wifi ip                    this board's MAC and address")
  PrintN("  wifi bus                   read-only SDIO/frame-loss counters")
  PrintN("  wifi rejoin                re-associate and re-lease right now")
  PrintN("  wifi link [on|off]         the keepalive + auto-reconnect, and its count")
  PrintN("  wifi drop                  simulate an access-point drop and watch it recover")
  PrintN("  wifi rekey ask [group|pair] ask the access point to rekey now")
  PrintN("  wifi deaf <s> [ask]        leave the radio unserviced like a payload; ask = get kicked")
  PrintN("  wifi eapol                 the mid-session rekey panel (root-cause evidence)")
  PrintN("  wifi rekey [on|off]        service the hourly rekey (the cure), or reproduce it")
  PrintN("  wifi heal [on|off]         the automatic re-association backstop")
EndProcedure
