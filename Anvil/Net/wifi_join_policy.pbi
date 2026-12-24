; Board-neutral saved-network scan policy for the shared CYW43 scan API.
; The caller supplies storage lookup, candidate and optional progress
; callbacks. Security setup, key derivation, radio power/firmware startup
; and address configuration remain adapter-owned.

#ANVIL_WIFI_SCAN_BUDGET_MS = 5000
#ANVIL_WIFI_SCAN_SLICE_MS  = 50

; The order of the networks: those of the preferred slot, then the others, and
; of each first a 5 GHz access point that is heard well enough to be the faster
; one, then 2.4 GHz, then 5 GHz that is heard badly. Without a preference it
; starts at the others.
#ANVIL_WIFI_PASSES = 6
#ANVIL_WIFI_OTHERS = 3
#ANVIL_WIFI_GOOD_DBM = -78            ; measured: at -73 dBm twice the speed of 2.4 GHz heard well
; The row of the scan a candidate callback is asked about, for a board that joins
; exactly that access point, and whether this board can do WPA3.
Global gAnvilWifiCandidateRow.i = -1
Global gAnvilWifiWpa3.i = 0
Procedure.i AnvilWifiCandidateInPass(slot.i, channel.i, preferredSlot.i, pass.i, rssi.i)
  Define band.i = 1
  If slot = 0 Or Bool(slot = preferredSlot) <> Bool(pass < #ANVIL_WIFI_OTHERS)
    ProcedureReturn 0
  EndIf
  If channel > 14
    band = 0 : If rssi < #ANVIL_WIFI_GOOD_DBM : band = 2 : EndIf
  EndIf
  ProcedureReturn Bool(pass % #ANVIL_WIFI_OTHERS = band)
EndProcedure

; 0 for a network that says its ways to a key and has none this board knows.
Procedure.i AnvilWifiCanKey(keys.i)
  If keys = 0 Or (keys & #CYW43_KEYS_PSK) <> 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool((keys & #CYW43_KEYS_SAE) <> 0 And gAnvilWifiWpa3 <> 0)
EndProcedure

; The find callback writes the matching stored slot to its output argument
; for (SSID pointer,length); candidate receives (slot, SSID pointer,length).
; Returns 1 when the candidate callback accepted a stored network, 0 when
; none of the scanned stored networks was accepted, or -1 if scan start
; failed / the callback contract was incomplete. Outputs are zero on entry.
Procedure.i AnvilWifiJoinKnownScan(*findFn, *candidateFn, *progressFn, *slotOut, *ssidOut, *ssidLenOut, preferredSlot.i = 0)
  Define r.i
  Define slices.i
  Define stop.i
  Define found.i
  Define i.i
  Define slot.i
  Define pass.i
  Define ssid.i
  Define ssidLen.i
  Define storedSlot.i

  If *slotOut = 0 Or *ssidOut = 0 Or *ssidLenOut = 0 Or *findFn = 0 Or *candidateFn = 0
    ProcedureReturn -1
  EndIf
  PokeL(*slotOut, 0)
  PokeI(*ssidOut, 0)
  PokeL(*ssidLenOut, 0)

  If Cyw43ScanStart(0, 2000) <> 0
    ProcedureReturn -1
  EndIf
  slices = 0
  stop = 0
  While stop = 0 And slices < (#ANVIL_WIFI_SCAN_BUDGET_MS / #ANVIL_WIFI_SCAN_SLICE_MS)
    r = Cyw43ScanPoll(#ANVIL_WIFI_SCAN_SLICE_MS)
    slices = slices + 1
    If progressFn <> 0 : progressFn() : EndIf
    If r = #CYW43_SCAN_DONE Or r = #CYW43_SCAN_FAILED
      stop = 1
    EndIf
  Wend

  found = Cyw43ScanCount()
  For pass = #ANVIL_WIFI_OTHERS * Bool(preferredSlot = 0) To #ANVIL_WIFI_PASSES - 1
    i = 0
    While i < found
      ssid = Cyw43ScanSsid(i)
      ssidLen = Cyw43ScanSsidLen(i)
      storedSlot = 0
      If ssid <> 0 And ssidLen > 0 And ssidLen <= 32
        findFn(ssid, ssidLen, @storedSlot)
      EndIf
      slot = storedSlot
      If AnvilWifiCandidateInPass(slot, Cyw43ScanChannel(i), preferredSlot, pass, Cyw43ScanRssi(i)) <> 0 And AnvilWifiCanKey(Cyw43ScanKeys(i)) <> 0
        gAnvilWifiCandidateRow = i
        If candidateFn(slot, ssid, ssidLen) <> 0
          PokeL(*slotOut, slot)
          PokeI(*ssidOut, ssid)
          PokeL(*ssidLenOut, ssidLen)
          ProcedureReturn 1
        EndIf
      EndIf
      i = i + 1
    Wend
  Next
  ProcedureReturn 0
EndProcedure
