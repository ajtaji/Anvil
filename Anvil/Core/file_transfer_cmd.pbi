; SPDX-License-Identifier: MIT
; ======================================================================
;  putfile and getfile - A FILE STRAIGHT ONTO THE MEDIUM, OR OFF IT.
;
;      putfile <path> <length> <crc32>       the numbers in hexadecimal
;      getfile <path> [<from> [<length>]]
;
;  `wb` and `net recv` fill memory and `save` writes it out; `load` and `readback` go the other way. That takes a place in
;  memory as long as the file, and while a program runs the memory is the program's. These two need none: a piece is
;  received and written, or read and sent. So they run beside a program as well (RaspberryPi4/Board/console_core.pi4),
;  with the program's core doing each step of the file, and at the prompt the same way.
;  tools/anvil_file.py is the other end of both.
;
;  PUTFILE'S WIRE IS wb's (Anvil/Core/xfer.pbi), with the file's name in the place of the address:
;      board:  rdy framed
;      host:   datagrams, each [0 'A' 'N' 'V'][4-byte LE crc32][4-byte LE offset][at most 1024 bytes], in order; the next
;              when the last is echoed. No other form is taken
;      board:  the offset, once the bytes are taken; every thirty-second time that is after a write to the medium
;      host:   the offset $FFFFFFFF, the end; again until it hears the verdict. $FFFFFFFE when it gives up
;      board:  while it reads the file back, about once a second, [0 'A' 'N' 'V'][crc32][how far it is]
;      board:  $F0F0F0F0 the file is in place, $E1E1E1E1 it is not and the old one is as it was. Then the sentence
;  The bytes of a file cannot be taken for commands, now or after the command has ended: netconsole.pbi, A FILE'S BYTES ARE
;  NEVER TYPING. It also repeats the verdict to a host that has missed it.
;
;  THE NAME HAS THE OLD FILE UNTIL THE LAST STEP. The bytes go to clusters no entry names. When all are there they are READ
;  BACK FROM THE MEDIUM and their CRC-32 is compared with the one the host gave, so it covers what is stored and not only
;  what came; on exFAT, where all of it is one step, the bytes that came have their CRC-32 compared and the
;  medium's are compared with them. Then one write of the directory entry makes them the file (HwFileStoreEnd). A transfer
;  that breaks, a wrong checksum, a program that opens the file or needs the space meanwhile: all of them
;  leave the old file. What the checksum does not cover is the entry itself and what the medium does later.
;
;  GETFILE'S WIRE IS readback's: a line that says what comes, base64, and a line with the count and the CRC-32.
;  At most #RB_NET_MAX bytes a command; the first line has the whole length, so a host asks for the next piece.
;
;  A DEPLOYED BOARD has neither: they are commands, and it has no console (Anvil/Core/deployed.pbi).
; ======================================================================
#FT_PIECE  = 32768                      ; one step's writing (hwfile_beside.pbi)
#FT_QUIET_MS = #XFER_QUIET_MS
Global Dim gFtBuf.i[#FT_PIECE / 8 + 2]

Procedure ft_SaidMedium()
  Print("   The medium said: ") : UartWriteStr(HwFileErrorText()) : PrintNl()
EndProcedure

; To the host now, and kept for what it may still send (netconsole.pbi).
Procedure ft_Verdict(id.i, word.i)
  CompilerIf #ANVIL_WIFI_OTA = 1
  NetConsoleXferEnded(id, word)
  ota_Reply(word)
  CompilerEndIf
EndProcedure

; "Still at work": the bytes are all here and are being looked at on the medium, `at` of them so far. At most once a
; second, and at every step when a step takes longer.
Global gFtSaidMs.i
Procedure ft_StillAtWork(id.i, at.i)
  CompilerIf #ANVIL_WIFI_OTA = 1
  Dim word.a[#NETCON_XFER_HEAD]
  Define i.i
  If at > 0 And ((millis() - gFtSaidMs) & $FFFFFFFF) < 1000 : ProcedureReturn : EndIf
  gFtSaidMs = millis()
  word[0] = 0 : word[1] = 65 : word[2] = 78 : word[3] = 86
  For i = 0 To 3
    word[4 + i] = (id >> (i * 8)) & $FF
    word[8 + i] = (at >> (i * 8)) & $FF
  Next
  NetConsoleSendPeer(@word[0], #NETCON_XFER_HEAD)
  CompilerEndIf
EndProcedure

Procedure CmdPutFile()
  CompilerIf #ANVIL_WIFI_OTA = 1
  Define total.i, want.i, at.i, have.i, n.i, pd.i, from.i, i.i, ok.i
  If RequireCap(#CAP_STORAGE, "putfile", "this board has no block storage medium Anvil can write") = 0 : ProcedureReturn : EndIf
  n = ParseStoragePath()
  If n > 0
    total = ParseHex()
    ok = gParseOk
    want = ParseHex()
    ok = Bool(ok <> 0 And gParseOk <> 0 And total >= 0)
  EndIf
  If n <= 0 Or ok = 0
    PrintN("!! putfile <path> <length> <crc32> takes a file from the host that types it and puts it")
    PrintN("   on the medium. The numbers are hexadecimal. Nothing was received. tools/anvil_file.py")
    PrintN("   put does all of it.")
    ProcedureReturn
  EndIf
  If NetConsoleOwnsCommand() = 0 Or NetConsolePeerOk() = 0
    PrintN("!! putfile takes the file from the network console's host, and this command did not come")
    PrintN("   from one. Nothing was received.")
    ProcedureReturn
  EndIf
  If HwStorageUp() = 0 : ProcedureReturn : EndIf
  If HwFileStoreBegin(@gName[0], total) = 0
    Print("!! ") : UartWriteStr(@gName[0]) : PrintN(" cannot be written, so nothing was received.")
    ft_SaidMedium()
    HwFileStoreDrop()
    ProcedureReturn
  EndIf
  NetConsoleXferBegun()
  PrintN("rdy framed")
  NetConsoleFlush()

  ok = 1
  Repeat
    n = NetConsolePollUdp(#FT_QUIET_MS)
    If n < 0 : ok = 0 : Break : EndIf
    pd = NetUdpRxData()
    If NetConsoleXferFrame(pd, n) = 0 : Continue : EndIf                      ; a key, or somebody's older tool
    If NetConsoleXferId(pd) <> (want & $FFFFFFFF) : Continue : EndIf          ; of an earlier transfer
    from = NetConsoleXferOffset(pd)
    pd = pd + #NETCON_XFER_HEAD
    n = n - #NETCON_XFER_HEAD
    If from = #NETCON_XFER_GIVEN_UP : ok = 0 : Break : EndIf
    If from = #NETCON_XFER_END
      If at < total : ok = 0 : EndIf
      Break
    EndIf
    If from > at : Continue : EndIf    ; one before it is missing, and the host sends that again
    If from = at
      If n < 1 Or at + n > total Or n > #FT_PIECE : ok = 0 : Break : EndIf
      For i = 0 To n - 1
        PokeA(@gFtBuf[0] + have, PeekA(pd + i))
        have = have + 1
        If have = #FT_PIECE
          If HwFileStorePart(@gFtBuf[0], have) = 0 : ok = -1 : Break : EndIf
          have = 0
        EndIf
      Next
      If ok < 0 : Break : EndIf
      at = at + n
    EndIf
    ota_Reply(from)                    ; one that came twice is echoed twice
  ForEver
  If ok > 0 And have > 0
    If HwFileStorePart(@gFtBuf[0], have) = 0 : ok = -1 : EndIf
  EndIf
  If ok > 0
    ft_StillAtWork(want, 0)
    HwFileStoreBackBegin()
    from = 0
    While ok > 0 And from < total
      n = HwFileStoreBack()
      If n <= 0 : ok = -1 : EndIf
      from = from + n
      ft_StillAtWork(want, from)
    Wend
    If ok > 0 And HwFileStoreBackIs(want) = 0
      ft_Verdict(want, #OTA_BAD)       ; first, so that the host stops
      HwFileStoreDrop()
      Print("!! all ") : PrintDec(total) : Print(" bytes came, but what is on the medium of them has not the checksum ")
      PutHex8(want) : PrintN(".")
      PrintN("   It was not put in place, and the file is what it was.")
      ProcedureReturn
    EndIf
  EndIf
  If ok > 0
    If HwFileStoreEnd() = 0 : ok = -2 : EndIf
    If ok > 0
      If HwFileStoreSync() = 0 : ok = 2 : EndIf        ; in place, and nobody can say that the medium has it for good
    EndIf
  EndIf
  If ok > 0
    ft_Verdict(want, #OTA_OK)
    Print("Put ") : UartWriteStr(@gName[0]) : Print(" on the medium, ") : PrintDec(total)
    Print(" bytes, crc32 ") : PutHex8(want) : PrintNl()
    If ok = 2
      PrintN("!! the flush behind it did not come through, so keep the power on, and look at the file again.")
      ft_SaidMedium()
    EndIf
    HwFileStoreDrop()                  ; what the old content had
    ProcedureReturn
  EndIf
  ft_Verdict(want, #OTA_BAD)           ; first, so that the host stops
  HwFileStoreDrop()
  If ok = 0
    Print("!! the transfer stopped after ") : PrintDec(at) : Print(" of ") : PrintDec(total) : PrintN(" bytes.")
    PrintN("   The file on the medium is what it was.")
  Else
    Print("!! the medium did not take the file after ") : PrintDec(at) : PrintN(" bytes had come.")
    ft_SaidMedium()
    If ok = -1 : PrintN("   The file there is what it was.") : EndIf
  EndIf
  CompilerElse
  PrintN("!! this board has no network console, so there is no host to take a file from.")
  CompilerEndIf
EndProcedure

Procedure CmdGetFile()
  CompilerIf #ANVIL_WIFI_OTA = 1
  Define from.i, n.i, size.i, at.i, take.i, got.i, crc.i, toPeer.i, why.i
  If RequireCap(#CAP_STORAGE, "getfile", "this board has no block storage medium Anvil can read") = 0 : ProcedureReturn : EndIf
  If ParseStoragePath() <= 0
    PrintN("!! getfile <path> [<from> [<length>]] sends a file to whoever types it, as base64 with a")
    PrintN("   count and a crc32. The numbers are hexadecimal. Nothing was read. tools/anvil_file.py")
    PrintN("   get does all of it.")
    ProcedureReturn
  EndIf
  from = ParseHex()
  If gParseOk = 0 : from = 0 : EndIf
  n = ParseHex()
  If gParseOk = 0 : n = #RB_NET_MAX : EndIf
  If HwStorageUp() = 0 : ProcedureReturn : EndIf
  If HwFileOpen(@gName[0]) = 0
    Print("!! ") : UartWriteStr(@gName[0]) : PrintN(" could not be opened, so nothing was sent.")
    ft_SaidMedium()
    ProcedureReturn
  EndIf
  size = HwFileSize()
  If from < 0 Or from > size Or n < 0
    HwFileClose()
    Print("!! the file has ") : PrintDec(size) : PrintN(" bytes, and that part is not in it. Nothing was sent.")
    ProcedureReturn
  EndIf
  If n > #RB_NET_MAX : n = #RB_NET_MAX : EndIf
  If n > size - from : n = size - from : EndIf
  Print("getfile of ") : PrintDec(size) : Print(" bytes, from ") : PrintDec(from) : Print(", ")
  PrintDec(n) : PrintN(" bytes base64")
  toPeer = NetConsoleOwnsCommand()
  crc = $FFFFFFFF
  While at < n And why = 0
    If OutBreakCtrlC() <> 0 Or gConWaitHook() <> 0 : why = 1 : Break : EndIf
    take = n - at
    If take > #RB_BLOCK_SRC : take = #RB_BLOCK_SRC : EndIf
    got = HwFileReadAt(from + at, @rbSrc[0], take)
    If got <> take
      why = 2
    ElseIf ConsoleWriteBulk(toPeer, @rbOut[0], rb_EncodeBlock(take)) = 0
      why = 3
    Else
      crc = Crc32Part(crc, @rbSrc[0], take)
      at = at + take
    EndIf
  Wend
  HwFileClose()
  If why = 2
    PrintN("!! the file could not be read to the end of that part.")
    ft_SaidMedium()
  ElseIf why = 3
    PrintN("!! the link refused a block, so the rest was not sent.")
  EndIf
  If why = 0 : Print("getfile end ") : Else : Print("getfile stopped after ") : EndIf
  PrintDec(at) : Print(" bytes crc32 ") : PutHexN(crc ! $FFFFFFFF, 8) : PrintNl()
  CompilerElse
  PrintN("!! this board has no network console, so there is no host to send a file to.")
  CompilerEndIf
EndProcedure
