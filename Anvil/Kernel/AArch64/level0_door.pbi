; SPDX-License-Identifier: MIT
; ======================================================================
;  level0_door.pbi - WHAT A PROGRAM AT EXCEPTION LEVEL 0 MAY ASK THE MONITOR,
;                    AND HOW EACH ARGUMENT IS JUDGED BEFORE ANYTHING IS DONE.
;
;  Such a program calls a service as every program does: through the table it
;  got, with the arguments in x0 to x7. Its table points at stubs of two
;  instructions, svc and ret, and the number in the svc is the slot's. The board's
;  vectors (RaspberryPi4/Board/level0.pi4) bring the call here.
;
;  ONE ROW A SLOT (Level0Rows). A slot has one of these classes:
;    PLAIN     numbers alone, of which any value is good, and an answer. The vectors call it at once.
;    CHECKED   an argument has a kind, below; each is judged, and texts are
;              copied, before the service runs. Such a row may be l0Silent, for a service without an
;              answer: the program gets 0 and not what a register happened to hold; or l0Own, for one
;              that does something else at level 0 (level0_own.pbi).
;    ANSWER    a fixed answer that is true at level 0
;    REFUSED   not for a level-0 program in this monitor. It answers SVC_EPERM, and
;              SvcErrDetail names it.
;  A SLOT WITHOUT A ROW IS REFUSED: a service added to the table later is out of
;  reach until somebody has said what its arguments are. tools/level0_rows_check.py
;  fails until that is done.
;
;  WHAT COMES OF A BAD ARGUMENT. An empty pointer or a negative length is the
;  program's ordinary mistake: SVC_EARG. A pointer to memory that is not the program's,
;  or not its to write, ends the program: the same access from its own code would have.
;
;  A TEXT IS COPIED FIRST and judged in the copy; a service that keeps the pointer
;  keeps the copy's. Bulk data is not copied: the range is the program's, and the program
;  stands still while the monitor works for it.
;
;  AN ANSWER THAT IS A TEXT of the monitor's is copied to a page the program can read.
;  No address of the monitor's goes out.
;
;  Include after abi.pbi. The board supplies the regions and what ends a program.
; ======================================================================
#L0_NONE    = 0
#L0_PLAIN   = 1
#L0_CHECKED = 2
#L0_ANSWER  = 3
#L0_REFUSED = 4

; The kinds of an argument.
#L0A_ANY    = 0
#L0A_SMALL  = 1                        ; a coordinate or a size: -32768 to 32767. The drawing adds and multiplies them
#L0A_TEXT   = 2                        ; to a zero, 1023 bytes at most
#L0A_PATH   = 3                        ; a text that is a path. level0_own.pbi says where it may lead
#L0A_READS  = 4                        ; the service reads there; the length is the next argument
#L0A_WRITES = 5                        ; it writes there; the length is the next argument
#L0A_WRITE  = 6                        ; it writes a record there, of the row's size
#L0A_PIN    = 7                        ; a pin of the header the board does not use itself
#L0A_CAP    = 8                        ; a capability: only those with services at level 0 are there
#L0A_ONE    = 9                        ; 1 alone
#L0A_REQUEST = 10                      ; a record level0_kit.pbi judges

#L0_ARGS    = 6
#L0_TEXTMAX = 1024
#L0_PLACES  = 8                        ; of texts in the answer page, 512 bytes each
#L0_PLACE   = 512

Global Dim l0_direct.i[#SVC_SLOT_COUNT]       ; the procedure of a PLAIN slot; the vectors read it
Global Dim l0_class.a[#SVC_SLOT_COUNT]
Global Dim l0_kinds.i[#SVC_SLOT_COUNT]        ; four bits an argument, the first lowest
Global Dim l0_size.i[#SVC_SLOT_COUNT]         ; the record's bytes, or the fixed answer
Global Dim l0_place.a[#SVC_SLOT_COUNT]        ; 1 to 8: the answer is a text, and this is its place
Global Dim l0_name.i[#SVC_SLOT_COUNT]
Global Dim l0_own.a[#SVC_SLOT_COUNT]           ; 1: level0_own.pbi does it. 2: it has no answer
Global Dim l0_arg.i[8]
Global l0_fn.i
Global Dim l0_text.a[2 * #L0_TEXTMAX]
Global Dim l0_kept.a[#L0_TEXTMAX]             ; the reason a program gives to SvcRequireCap outlives the call
Global Dim l0_detail.a[256]
Global l0_calls.i, l0_refused.i, l0_refusedLast.i
Global l0_last.i                              ; the last service asked for; the vectors write it
Global l0_answers.i, l0_answersAt.i           ; the answer page, as the monitor and as the program sees it

; The memory a program has. Both ends inclusive; `add` leads from its address to the monitor's.
#L0_REGIONS = 8
Global Dim l0_lo.i[#L0_REGIONS]
Global Dim l0_hi.i[#L0_REGIONS]
Global Dim l0_mayWrite.i[#L0_REGIONS]
Global Dim l0_add.i[#L0_REGIONS]
Global l0_regions.i

Declare.i l0OwnServe(slot.i)
Declare Level0BadPointer(slot.i, argument.i, p.i, bytes.i, writes.i)     ; ends the program, and does not come back

Procedure Level0Region(lo.i, bytes.i, writes.i, add.i)
  If l0_regions >= #L0_REGIONS Or bytes < 1 : ProcedureReturn : EndIf
  l0_lo[l0_regions] = lo : l0_hi[l0_regions] = lo + bytes - 1
  l0_mayWrite[l0_regions] = writes : l0_add[l0_regions] = add
  l0_regions = l0_regions + 1
EndProcedure

; Where the monitor finds [p, p + bytes) when all of it is in one region of the program's with the right asked for; 0
; when it is not. `room` in l0_room: what is left of that region from p on.
;
; AND CAN THE MONITOR ITSELF GO THERE? What is found here is read or written at exception level 2, and an address its own
; tables do not have would stop the board, not the program. So the processor is asked before anything is touched, page by page:
; `at` walks the tables as the access would and answers without a fault. (at s1e2r or s1e2w; isb; mrs x0, par_el1. Bit 0: it would fault.)
Global l0_room.i, l0_unseen.i          ; how often that was so: a mistake of the monitor's, and still only the program ends
ProcedureNaked.i l0AskRead(at.i)
  ASM
    .word 0xD50C7800
    isb
    .word 0xD5387400
    ret
  EndASM
EndProcedure
ProcedureNaked.i l0AskWrite(at.i)
  ASM
    .word 0xD50C7820
    isb
    .word 0xD5387400
    ret
  EndASM
EndProcedure
Procedure.i l0Seen(at.i, bytes.i, writes.i)
  Define q.i, no.i
  q = at & -4096
  While q < at + bytes And no = 0
    If writes <> 0 : no = l0AskWrite(q) & 1 : Else : no = l0AskRead(q) & 1 : EndIf
    q = q + 4096
  Wend
  l0_unseen = l0_unseen + no
  ProcedureReturn 1 - no
EndProcedure
Procedure.i Level0Where(p.i, bytes.i, writes.i)
  Define k.i
  l0_room = 0
  If bytes < 1 : bytes = 1 : EndIf
  For k = 0 To l0_regions - 1
    If p >= l0_lo[k] And p <= l0_hi[k]
      l0_room = l0_hi[k] - p + 1
      If bytes > l0_room : ProcedureReturn 0 : EndIf
      If writes <> 0 And l0_mayWrite[k] = 0 : ProcedureReturn 0 : EndIf
      If l0Seen(p + l0_add[k], bytes, writes) = 0 : ProcedureReturn 0 : EndIf
      ProcedureReturn p + l0_add[k]
    EndIf
  Next
  ProcedureReturn 0
EndProcedure

; ----------------------------------------------------------------------
;  THE ROWS
; ----------------------------------------------------------------------
Procedure l0Plain(slot.i, *name)
  l0_class[slot] = #L0_PLAIN : l0_name[slot] = *name
  l0_direct[slot] = gSvcTab[#SVC_HDR_WORDS + slot]
EndProcedure
Procedure l0Checked(slot.i, *name, kinds.i, size.i)
  l0_class[slot] = #L0_CHECKED : l0_name[slot] = *name : l0_kinds[slot] = kinds : l0_size[slot] = size
EndProcedure
Procedure l0Silent(slot.i, *name, kinds.i)
  l0Checked(slot, *name, kinds, 0)
  l0_own[slot] = 2
EndProcedure
Procedure l0Own(slot.i, *name, kinds.i, size.i)
  l0Checked(slot, *name, kinds, size)
  l0_own[slot] = 1
EndProcedure
Procedure l0Texts(slot.i, *name, place.i)
  l0_class[slot] = #L0_CHECKED : l0_name[slot] = *name : l0_place[slot] = place
EndProcedure
Procedure l0Answer(slot.i, *name, answer.i)
  l0_class[slot] = #L0_ANSWER : l0_name[slot] = *name : l0_size[slot] = answer
EndProcedure
Procedure l0Refuse(slot.i, *name)
  l0_class[slot] = #L0_REFUSED : l0_name[slot] = *name
EndProcedure

; Before every start of a level-0 program, after BuildServiceTable.
Procedure Level0Rows()
  Define i.i
  For i = 0 To #SVC_SLOT_COUNT - 1
    l0_class[i] = #L0_NONE : l0_direct[i] = 0 : l0_kinds[i] = 0 : l0_size[i] = 0 : l0_place[i] = 0 : l0_name[i] = 0 : l0_own[i] = 0
  Next
  l0_calls = 0 : l0_refused = 0 : l0_refusedLast = -1 : l0_last = -1
  l0_detail[0] = 0 : l0_kept[0] = 0

  l0Plain(#SVC_BASE_CORE + 0, "SvcAbiMajor")
  l0Plain(#SVC_BASE_CORE + 1, "SvcAbiMinor")
  l0Plain(#SVC_BASE_CORE + 2, "SvcBoardId")
  l0Texts(#SVC_BASE_CORE + 3, "SvcBoardName", 1)
  l0Checked(#SVC_BASE_CORE + 4, "SvcCapGet", #L0A_CAP, 0)
  l0Checked(#SVC_BASE_CORE + 5, "SvcRequireCap", (#L0A_TEXT << 4) | (#L0A_TEXT << 8), 0)
  l0Own(#SVC_BASE_CORE + 6, "SvcPet", 0, 0)
  l0Own(#SVC_BASE_CORE + 7, "SvcBootOk", 0, 0)
  l0Plain(#SVC_BASE_CORE + 8, "SvcReturn")
  l0Own(#SVC_BASE_CORE + 9, "SvcReboot", 0, 0)
  l0Plain(#SVC_BASE_CORE + 10, "SvcMmuState")
  l0Plain(#SVC_BASE_CORE + 11, "SvcUptimeUs")
  l0Texts(#SVC_BASE_CORE + 12, "SvcErrText", 2)
  l0Texts(#SVC_BASE_CORE + 13, "SvcErrDetail", 3)
  l0Refuse(#SVC_BASE_CORE + #SVC_SEAM_SLOT_FILL, "SvcSeamFill")
  l0Refuse(#SVC_BASE_CORE + #SVC_SEAM_SLOT_GET, "SvcSeamGet")

  l0Plain(#SVC_BASE_CLOCK + 0, "SvcTicks")
  l0Checked(#SVC_BASE_CLOCK + 1, "SvcUtc", #L0A_WRITE, 28)
  l0Plain(#SVC_BASE_CLOCK + 2, "SvcClockProvenance")
  l0Plain(#SVC_BASE_CLOCK + 3, "SvcClockUncertaintyMs")
  l0Plain(#SVC_BASE_CLOCK + 4, "SvcUtcLastSyncTicks")

  l0Plain(#SVC_BASE_CONSOLE + 0, "SvcScreenWidth")
  l0Plain(#SVC_BASE_CONSOLE + 1, "SvcScreenHeight")
  l0Plain(#SVC_BASE_CONSOLE + 2, "SvcScreenTier")
  l0Plain(#SVC_BASE_CONSOLE + 3, "SvcFrameBegin")
  l0Plain(#SVC_BASE_CONSOLE + 4, "SvcFrameEnd")
  l0Silent(#SVC_BASE_CONSOLE + 5, "SvcRect", $1111)
  l0Checked(#SVC_BASE_CONSOLE + 6, "SvcText", $211, 0)
  l0Checked(#SVC_BASE_CONSOLE + 7, "SvcTextWidth", #L0A_TEXT, 0)
  l0Silent(#SVC_BASE_CONSOLE + 8, "SvcClip", $1111)
  l0Silent(#SVC_BASE_CONSOLE + 9, "SvcLine", $101111)
  l0Plain(#SVC_BASE_CONSOLE + 10, "SvcFrameCostUs")
  l0Plain(#SVC_BASE_CONSOLE + 11, "SvcBacklight")
  l0Plain(#SVC_BASE_CONSOLE + 12, "SvcTextHeight")
  l0Plain(#SVC_BASE_CONSOLE + 13, "SvcScreenCapture")
  l0Own(#NEON_SERVICE_SLOT, "SvcNeonGraphics", #L0A_REQUEST << 8, 0)
  l0Own(#NUI_SERVICE_SLOT, "SvcNativeInput", #L0A_REQUEST << 8, 0)
  l0Refuse(#NTX_SERVICE_SLOT, "SvcNativeText")

  l0Checked(#SVC_BASE_TOUCH + 0, "SvcTouchPoll", #L0A_WRITE, 32)
  l0Plain(#SVC_BASE_TOUCH + 1, "SvcTouchQueued")
  l0Plain(#SVC_BASE_TOUCH + 2, "SvcTouchFlush")
  l0Plain(#SVC_BASE_TOUCH + 3, "SvcTouchMaxPoints")

  l0Own(#SVC_BASE_FILE + 0, "SvcStorageUp", 0, 0)
  l0Own(#SVC_BASE_FILE + 1, "SvcFileOpen", #L0A_PATH, 0)
  l0Plain(#SVC_BASE_FILE + 2, "SvcFileSize")
  l0Own(#SVC_BASE_FILE + 3, "SvcFileReadAt", #L0A_WRITES << 4, 0)
  l0Plain(#SVC_BASE_FILE + 4, "SvcFileClose")
  l0Answer(#SVC_BASE_FILE + 5, "SvcFileWritable", 0)
  l0Refuse(#SVC_BASE_FILE + 6, "SvcFileWriteAll")
  l0Refuse(#SVC_BASE_FILE + 7, "SvcFileAppend")
  l0Plain(#SVC_BASE_FILE + 8, "SvcFileLastError")
  l0Texts(#SVC_BASE_FILE + 9, "SvcFileErrText", 4)
  l0Plain(#SVC_BASE_FILE + 10, "SvcFileCanList")
  l0Own(#SVC_BASE_FILE + 11, "SvcDirOpen", 0, 0)
  l0Own(#SVC_BASE_FILE + 12, "SvcDirNext", #L0A_WRITE, 16)
  l0Plain(#SVC_BASE_FILE + 13, "SvcDirClose")
  l0Own(#SVC_BASE_FILEH + 0, "SvcFileHOpen", #L0A_PATH, 0)
  l0Plain(#SVC_BASE_FILEH + 1, "SvcFileHSize")
  l0Own(#SVC_BASE_FILEH + 2, "SvcFileHReadAt", #L0A_WRITES << 8, 0)
  l0Plain(#SVC_BASE_FILEH + 3, "SvcFileHClose")
  l0Own(#SVC_BASE_FILEH + 4, "SvcDirHOpen", #L0A_PATH, 0)
  l0Own(#SVC_BASE_FILEH + 5, "SvcDirHNext", #L0A_WRITES, 0)

  ; The settings hold the keys of the wireless networks, and what the board starts with.
  l0Refuse(#SVC_BASE_SETTING + 0, "SvcSettingGet")
  l0Refuse(#SVC_BASE_SETTING + 1, "SvcSettingSet")
  l0Refuse(#SVC_BASE_SETTING + 2, "SvcSettingSave")
  l0Refuse(#SVC_BASE_SETTING + 3, "SvcSettingDel")

  l0Refuse(#SVC_BASE_NET + 0, "SvcNetUp")
  l0Refuse(#SVC_BASE_NET + 1, "SvcNetLink")
  l0Refuse(#SVC_BASE_NET + 2, "SvcNetAddr")
  l0Refuse(#SVC_BASE_NET + 3, "SvcDnsResolve")
  l0Refuse(#SVC_BASE_NET + 4, "SvcTcpOpen")
  l0Refuse(#SVC_BASE_NET + 5, "SvcTcpSend")
  l0Refuse(#SVC_BASE_NET + 6, "SvcTcpRecv")
  l0Refuse(#SVC_BASE_NET + 7, "SvcTcpClose")
  l0Refuse(#SVC_BASE_NET + 8, "SvcTlsOpen")
  l0Refuse(#SVC_BASE_NET + 9, "SvcTlsSend")
  l0Refuse(#SVC_BASE_NET + 10, "SvcTlsRecv")
  l0Refuse(#SVC_BASE_NET + 11, "SvcTlsClose")
  l0Plain(#SVC_BASE_NET + 13, "SvcNetService")
  l0Refuse(#SVC_BASE_NET + 14, "SvcTcpState")
  l0Refuse(#SVC_BASE_NET + 15, "SvcTlsState")
  l0Refuse(#SVC_BASE_NET + 16, "SvcTcpOpen6")
  l0Refuse(#SVC_BASE_NET + 17, "SvcDnsResolve6")
  l0Refuse(#SVC_BASE_NET + 18, "SvcTlsOpenAlpn")
  l0Refuse(#SVC_BASE_NET + 19, "SvcTlsAlpn")
  l0Refuse(#SVC_BASE_NET + 20, "SvcTlsDrain")
  l0Refuse(#SVC_BASE_UDP + 0, "SvcUdpOpen")
  l0Refuse(#SVC_BASE_UDP + 1, "SvcUdpSendTo")
  l0Refuse(#SVC_BASE_UDP + 2, "SvcUdpReceive")
  l0Refuse(#SVC_BASE_UDP + 3, "SvcUdpPeek")
  l0Refuse(#SVC_BASE_UDP + 4, "SvcUdpStatus")
  l0Refuse(#SVC_BASE_UDP + 5, "SvcUdpClose")
  l0Refuse(#SVC_BASE_UDP + 6, "SvcUdpService")
  l0Refuse(#SVC_BASE_UDP + 7, "SvcUdpDiscard")

  l0Refuse(#SVC_BASE_USB + 0, "SvcUsbEnumerate")
  l0Refuse(#SVC_BASE_USB + 1, "SvcUsbDevCount")
  l0Refuse(#SVC_BASE_USB + 2, "SvcUsbDevKind")
  l0Refuse(#SVC_BASE_USB + 3, "SvcUsbStorageReady")
  l0Refuse(#SVC_BASE_USB + 4, "SvcUsbReadBlock")
  l0Refuse(#SVC_BASE_USB + 5, "SvcUsbWriteBlock")
  l0Plain(#SVC_BASE_GPIO + 0, "SvcGpioCount")
  l0Checked(#SVC_BASE_GPIO + 1, "SvcGpioModeGet", #L0A_PIN, 0)
  l0Checked(#SVC_BASE_GPIO + 2, "SvcGpioLevelGet", #L0A_PIN, 0)
  l0Checked(#SVC_BASE_GPIO + 3, "SvcGpioPullGet", #L0A_PIN, 0)
  l0Own(#SVC_BASE_GPIO + 4, "SvcGpioMode", #L0A_PIN, 0)
  l0Own(#SVC_BASE_GPIO + 5, "SvcGpioWrite", #L0A_PIN, 0)
  l0Refuse(#SVC_BASE_I2C + 0, "SvcI2cDefaultBus")
  l0Refuse(#SVC_BASE_I2C + 1, "SvcI2cUp")
  l0Refuse(#SVC_BASE_I2C + 2, "SvcI2cProbe")
  l0Refuse(#SVC_BASE_I2C + 3, "SvcI2cRead")
  l0Refuse(#SVC_BASE_I2C + 4, "SvcI2cWrite")
  l0Refuse(#SVC_BASE_I2C + 5, "SvcI2cSetSpeed")
  l0Refuse(#SVC_BASE_I2C + 6, "SvcI2cGetSpeed")
  l0Refuse(#SVC_BASE_I2C + 7, "SvcI2cPin")
  l0Refuse(#SVC_BASE_SPI + 0, "SvcSpiUp")
  l0Refuse(#SVC_BASE_SPI + 1, "SvcSpiSetSpeed")
  l0Refuse(#SVC_BASE_SPI + 2, "SvcSpiGetSpeed")
  l0Refuse(#SVC_BASE_SPI + 3, "SvcSpiXfer")
  l0Refuse(#SVC_BASE_SPI + 4, "SvcSpiPin")
  l0Refuse(#SVC_BASE_UART + 0, "SvcUartCount")
  l0Refuse(#SVC_BASE_UART + 1, "SvcUartOpen")
  l0Refuse(#SVC_BASE_UART + 2, "SvcUartRead")
  l0Refuse(#SVC_BASE_UART + 3, "SvcUartWrite")
  l0Refuse(#SVC_BASE_UART + 4, "SvcUartRxOverrun")
  l0Refuse(#SVC_BASE_UART + 5, "SvcUartClose")
  l0Refuse(#SVC_BASE_VEH + 0, "SvcVehUp")
  l0Refuse(#SVC_BASE_VEH + 1, "SvcVehDown")
  l0Refuse(#SVC_BASE_VEH + 2, "SvcVehState")
  l0Refuse(#SVC_BASE_VEH + 3, "SvcVehTransport")
  l0Refuse(#SVC_BASE_VEH + 4, "SvcVehPoll")
  l0Refuse(#SVC_BASE_VEH + 5, "SvcVehData")
  l0Refuse(#SVC_BASE_VEH + 6, "SvcVehLastHeardMs")
  l0Refuse(#SVC_BASE_VEH + 7, "SvcVehLossState")
  l0Refuse(#SVC_BASE_VEH + 8, "SvcVehEngineLostMs")
  l0Refuse(#SVC_BASE_VEH + 9, "SvcVehDiag")
  l0Refuse(#SVC_BASE_VEH + 10, "SvcVehUnitId")
  l0Refuse(#SVC_BASE_GNSS + 0, "SvcGnssUp")
  l0Refuse(#SVC_BASE_GNSS + 1, "SvcGnssPoll")
  l0Refuse(#SVC_BASE_GNSS + 2, "SvcGnssFix")
  l0Refuse(#SVC_BASE_GNSS + 3, "SvcGnssAgeMs")
  l0Refuse(#SVC_BASE_GNSS + 4, "SvcGnssPpsTicks")
  l0Refuse(#SVC_BASE_GNSS + 5, "SvcGnssSatsUsed")
  l0Refuse(#SVC_BASE_GNSS + 6, "SvcGnssErrText")

  l0Own(#SVC_BASE_CRYPTO + 0, "SvcSha256", #L0A_READS | (#L0A_WRITE << 8), 32)
  l0Checked(#SVC_BASE_CRYPTO + 7, "SvcRandom", #L0A_WRITES, 0)
  l0Plain(#SVC_BASE_CRYPTO + 8, "SvcRandomReady")

  l0Answer(#SVC_BASE_PAR + 0, "SvcParallelCores", 1)
  l0Refuse(#SVC_BASE_PAR + 1, "SvcParallelRun")
  l0Refuse(#SVC_BASE_PAR + 2, "SvcParallelStatus")
  l0Checked(#SVC_BASE_PAR + 3, "SvcCaches", #L0A_ONE, 0)
  l0Plain(#SVC_BASE_PAR + 4, "SvcStopAsked")
  l0Own(#SVC_BASE_PAR + 5, "SvcPrint", #L0A_TEXT, 0)
EndProcedure

; ----------------------------------------------------------------------
;  THE JUDGING
; ----------------------------------------------------------------------
Procedure l0Say(*words)
  Define i.i, k.i
  i = 0
  While l0_detail[i] <> 0 And i < 255 : i = i + 1 : Wend
  k = 0
  While PeekA(*words + k) <> 0 And i < 255
    l0_detail[i] = PeekA(*words + k) : i = i + 1 : k = k + 1
  Wend
  l0_detail[i] = 0
EndProcedure

Procedure.i l0Not(slot.i)
  l0_refused = l0_refused + 1 : l0_refusedLast = slot
  l0_detail[0] = 0
  If l0_name[slot] <> 0 : l0Say(l0_name[slot]) : Else : l0Say("this service") : EndIf
  l0Say(" is not for a program at exception level 0 in this monitor")
  gSvcDetail = @l0_detail[0]
  ProcedureReturn #SVC_EPERM
EndProcedure

; The text at p into the monitor's own memory: its address there, 0 for one that is too long. A text that runs out of
; the program's memory ends the program.
Procedure.i l0Copy(slot.i, argument.i, p.i, which.i)
  Define *from, *into, i.i, most.i, c.i
  *from = Level0Where(p, 1, 0)
  If *from = 0 : Level0BadPointer(slot, argument, p, 1, 0) : EndIf
  *into = @l0_text[which * #L0_TEXTMAX]
  most = #L0_TEXTMAX : If l0_room < most : most = l0_room : EndIf
  For i = 0 To most - 1
    c = PeekA(*from + i)
    PokeA(*into + i, c)
    If c = 0 : ProcedureReturn *into : EndIf
  Next
  If most < #L0_TEXTMAX : Level0BadPointer(slot, argument, p, most + 1, 0) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure l0Call()
  ASM
    adrp x9, global_l0_arg
    add  x9, x9, #:lo12:global_l0_arg
    ldp  x0, x1, [x9]
    ldp  x2, x3, [x9, #16]
    ldp  x4, x5, [x9, #32]
    ldp  x6, x7, [x9, #48]
    adrp x10, global_l0_fn
    add  x10, x10, #:lo12:global_l0_fn
    ldr  x10, [x10]
    blr  x10
    adrp x9, global_l0_arg
    add  x9, x9, #:lo12:global_l0_arg
    str  x0, [x9]
  EndASM
EndProcedure

; Every slot but the PLAIN ones. `*f` holds the program's x0 to x7. The answer is the program's x0.
Procedure.i Level0Serve(*f, slot.i)
  Define k.i, kind.i, v.i, n.i, texts.i, *p, i.i, c.i
  Select l0_class[slot]
    Case #L0_ANSWER
      gSvcDetail = 0
      ProcedureReturn l0_size[slot]
    Case #L0_CHECKED
    Case #L0_REFUSED
      ProcedureReturn l0Not(slot)
    Default
      If gSvcTab[#SVC_HDR_WORDS + slot] = @SvcUnimplemented
        gSvcDetail = 0
        ProcedureReturn #SVC_ENOSYS
      EndIf
      ProcedureReturn l0Not(slot)
  EndSelect
  l0_fn = gSvcTab[#SVC_HDR_WORDS + slot]
  If l0_fn = @SvcUnimplemented : gSvcDetail = 0 : ProcedureReturn #SVC_ENOSYS : EndIf
  For k = 0 To 7 : l0_arg[k] = PeekI(*f + k * 8) : Next
  texts = 0
  For k = 0 To #L0_ARGS - 1
    kind = (l0_kinds[slot] >> (k * 4)) & 15
    v = l0_arg[k]
    Select kind
      Case #L0A_ANY, #L0A_REQUEST
      Case #L0A_SMALL
        If v < -32768 Or v > 32767
          gSvcDetail = "a coordinate or a size outside -32768 to 32767"
          ProcedureReturn #SVC_EARG
        EndIf
      Case #L0A_TEXT, #L0A_PATH
        If v = 0 : gSvcDetail = "an empty pointer where a text belongs" : ProcedureReturn #SVC_EARG : EndIf
        *p = l0Copy(slot, k, v, texts) : texts = texts + 1
        If *p = 0 : gSvcDetail = "a text of more than 1023 bytes" : ProcedureReturn #SVC_EARG : EndIf
        l0_arg[k] = *p
      Case #L0A_READS, #L0A_WRITES, #L0A_WRITE
        n = l0_size[slot]
        If kind <> #L0A_WRITE : n = l0_arg[k + 1] : EndIf
        If v = 0 Or n < 0 : gSvcDetail = "an empty pointer or a negative length" : ProcedureReturn #SVC_EARG : EndIf
        *p = Level0Where(v, n, Bool(kind <> #L0A_READS))
        If *p = 0 : Level0BadPointer(slot, k, v, n, Bool(kind <> #L0A_READS)) : EndIf
        l0_arg[k] = *p
      Case #L0A_PIN
        If v < 0 Or v > HwGpioUserMax() : gSvcDetail = "not a pin of the board's header" : ProcedureReturn #SVC_EARG : EndIf
        If HwGpioReservedReason(v) <> 0
          gSvcDetail = "the board uses that pin itself"
          ProcedureReturn #SVC_EPERM
        EndIf
      Case #L0A_CAP
        If v <> #SVCCAP_STORAGE And v <> #SVCCAP_GPIO And v <> #SVCCAP_CONSOLE And v <> #SVCCAP_TOUCH And v <> #SVCCAP_RTC
          ProcedureReturn 0
        EndIf
      Case #L0A_ONE
        If v = 0
          gSvcDetail = "the caches stay on under a program at exception level 0"
          ProcedureReturn #SVC_EPERM
        EndIf
      Default
        ProcedureReturn l0Not(slot)
    EndSelect
  Next
  ; SvcRequireCap keeps the reason for SvcErrDetail, so it is given one that stays.
  If slot = #SVC_BASE_CORE + 5
    For i = 0 To #L0_TEXTMAX - 1 : l0_kept[i] = PeekA(l0_arg[2] + i) : Next
    l0_arg[2] = @l0_kept[0]
  EndIf
  If l0_own[slot] = 1 : l0_arg[0] = l0OwnServe(slot) : Else : l0Call() : EndIf
  If l0_own[slot] = 2 : l0_arg[0] = 0 : EndIf
  If l0_place[slot] = 0 Or l0_arg[0] = 0 : ProcedureReturn l0_arg[0] : EndIf
  ; A text of the monitor's: into its place of the answer page.
  *p = l0_answers + (l0_place[slot] - 1) * #L0_PLACE
  i = 0
  Repeat
    c = PeekA(l0_arg[0] + i)
    If i = #L0_PLACE - 1 : c = 0 : EndIf
    PokeA(*p + i, c) : i = i + 1
  Until c = 0
  ProcedureReturn l0_answersAt + (l0_place[slot] - 1) * #L0_PLACE
EndProcedure
