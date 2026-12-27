; SPDX-License-Identifier: MIT
; ======================================================================
;  level0_own.pbi - THE SERVICES THAT ARE NARROWER FOR A PROGRAM AT EXCEPTION LEVEL 0.
;
;  level0_door.pbi judges the arguments; for most services that is all there is. The ones here keep
;  something from the program that the same service gives every other one, or cut long work into pieces:
;
;    files, folders   ONE FOLDER, the program's root. Below
;    SvcPrint         whole lines, each with a mark in front that no line of the monitor's has
;    SHA-256, reads   a piece at a time, so that `stop now` ends them too
;    SvcBootOk        counts once the program has run a while, and is written once
;    SvcReboot        inside ten minutes it takes back what SvcBootOk had cleared
;    SvcStorageUp     without a medium, one try in thirty seconds
;    GPIO             a pin is as it was when the program has ended (the board's l0Pin...)
;
;  THE PROGRAM'S ROOT is the folder its container was started from. One that did not come from a file has the
;  folder the setting level0.folder names; without that setting it has no files. Every path starts there, a
;  leading separator or not. A path is taken apart here and put together again: no partition, no `..`, no
;  control bytes. What is left can only lead down, and on a volume with symbolic links none is followed.
;  The folder is known by its identity, not by its name: one that has been put in its place is not it.
;
;  THE MONITOR'S OWN FILES are not opened for it, whatever they are called: the settings with the networks'
;  keys, the message log with addresses, and the radio's two. The file that WAS opened is compared with
;  each of them, by its directory entry and by its first cluster. No name is compared.
;
;  Include after level0_door.pbi. The board supplies Level0Over() and the pins.
; ======================================================================
Declare Level0Over()                   ; ends the program here when the console has said so
Declare.i Level0Ms()                   ; how long it has run
Declare l0PinKeep(pin.i)
Declare.i l0KitGraphics(op.i, context.i, request.i, bytes.i)       ; level0_kit.pbi
Declare.i l0KitInput(op.i, context.i, request.i, bytes.i)

; ----------------------------------------------------------------------
;  FILES
; ----------------------------------------------------------------------
#L0_PATHMAX = 1000
#L0_PIECE   = 65536
Global Dim l0_root.a[1024]
Global Dim l0_path.a[1024 + #L0_TEXTMAX]
Global l0_rootLen.i, l0_rootIs.i, l0_rootPartition.i
Global l0_rootState.i                  ; 0 no files, 1 named and not looked at, 2 known
Global l0_listing.i
Global Dim l0_cursor.i[#FS_CURSOR_WORDS]

Procedure.i Level0FolderKey()
  ProcedureReturn "level0.folder"
EndProcedure

; Before a start. *file is where the container came from, 0 or empty for one that was in memory.
Procedure Level0Root(*file)
  Define *p, i.i, cut.i, c.i
  l0_rootState = 0 : l0_rootLen = 0 : l0_rootIs = 0 : l0_listing = 0
  *p = *file
  If *p <> 0 : If PeekA(*p) = 0 : *p = 0 : EndIf : EndIf
  cut = Bool(*p <> 0)
  If *p = 0 : *p = SettingsGet(Level0FolderKey()) : EndIf
  If *p = 0 : ProcedureReturn : EndIf
  l0_rootPartition = FsPathPartition(*p)
  If l0_rootPartition = 0 : ProcedureReturn : EndIf
  If PeekA(*p) <> 0
    If PeekA(*p + 1) = 58 : *p = *p + 2 : EndIf
  EndIf
  l0_root[0] = 48 + l0_rootPartition : l0_root[1] = 58 : l0_root[2] = 47
  i = 0
  While i < #L0_PATHMAX - 4 And PeekA(*p + i) <> 0
    l0_root[3 + i] = PeekA(*p + i) : i = i + 1
  Wend
  If PeekA(*p + i) <> 0 : ProcedureReturn : EndIf
  i = 3 + i
  If cut <> 0
    ; What is behind the last separator is the container.
    While i > 3 And l0_root[i - 1] <> 47 And l0_root[i - 1] <> 92 : i = i - 1 : Wend
  EndIf
  While i > 3 And (l0_root[i - 1] = 47 Or l0_root[i - 1] = 92) : i = i - 1 : Wend
  l0_root[i] = 0
  l0_rootLen = i : l0_rootState = 1
EndProcedure

Procedure.i l0Deny(slot.i, *words)
  l0_refused = l0_refused + 1 : l0_refusedLast = slot
  gSvcDetail = *words
  ProcedureReturn 0
EndProcedure

; What the program calls *from, as a path of the volume in l0_path. 0 and the reason when it is none of its own.
Procedure.i l0PathOf(slot.i, *from)
  Define i.i, at.i, c.i, k.i, n.i, odd.i
  If l0_rootState = 0
    ProcedureReturn l0Deny(slot, "this program has no files: it was not started from one, and no setting level0.folder names a folder for it")
  EndIf
  For i = 0 To l0_rootLen - 1 : l0_path[i] = l0_root[i] : Next
  at = l0_rootLen
  i = 0
  Repeat
    While PeekA(*from + i) = 47 Or PeekA(*from + i) = 92 : i = i + 1 : Wend
    If PeekA(*from + i) = 0 : Break : EndIf
    n = 0 : odd = 1                    ; a name of dots and blanks alone
    Repeat
      c = PeekA(*from + i + n)
      If c = 0 Or c = 47 Or c = 92 : Break : EndIf
      If c < 32 Or c = 58
        ProcedureReturn l0Deny(slot, "a path at exception level 0 begins in the program's own folder and names no partition")
      EndIf
      If c <> 46 And c <> 32 : odd = 0 : EndIf
      n = n + 1
    ForEver
    If odd <> 0
      If n > 1 Or PeekA(*from + i) <> 46
        ProcedureReturn l0Deny(slot, "a path at exception level 0 does not lead up out of the program's own folder")
      EndIf
    Else
      If at + n + 2 > #L0_PATHMAX
        gSvcDetail = "the path is too long"
        ProcedureReturn 0
      EndIf
      If at > 3 : l0_path[at] = 47 : at = at + 1 : EndIf
      For k = 0 To n - 1 : l0_path[at + k] = PeekA(*from + i + k) : Next
      at = at + n
    EndIf
    i = i + n
  ForEver
  l0_path[at] = 0
  ProcedureReturn 1
EndProcedure

; Puts the program's own open file and listing aside, and back: both are the driver's one of each.
Global l0_asideOpen.i, l0_asideCont.i, l0_asideOn.i
Procedure l0Aside()
  l0_asideOn = Bool(FsMountedPartition() = l0_rootPartition)
  l0_asideOpen = gHwFileOpen : l0_asideCont = gHwFileReadCont
  If l0_asideOn <> 0 : FsCursorKeep(@l0_cursor[0]) : EndIf
  FsCursorNone()
EndProcedure
Procedure l0AsideBack()
  If l0_asideOn <> 0 And FsMountedPartition() = l0_rootPartition : FsCursorBack(@l0_cursor[0]) : Else : FsCursorNone() : EndIf
  gHwFileOpen = l0_asideOpen : gHwFileReadCont = l0_asideCont
EndProcedure

; Is the folder still the one it was?
Procedure.i l0RootHolds(slot.i)
  Define is.i
  If gHwFileMounted = 0 : ProcedureReturn 1 : EndIf        ; the service says that nothing is mounted
  l0Aside()
  is = -1
  If FsDirOpen(@l0_root[0]) <> 0 : is = FsListingIs() : EndIf
  l0AsideBack()
  If is = -1 : ProcedureReturn l0Deny(slot, "the program's own folder is not on the medium") : EndIf
  If l0_rootState = 1 : l0_rootIs = is : l0_rootState = 2 : EndIf
  If is <> l0_rootIs : ProcedureReturn l0Deny(slot, "another folder is in the place of the program's own") : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i l0OwnFile(i.i)
  Select i
    Case 0 : ProcedureReturn SettingsFileName()
    Case 1 : ProcedureReturn "MSGLOG.TXT"
    Case 2 : ProcedureReturn "WIFILOG.TXT"
    Case 3 : ProcedureReturn "WIFIPREF.TXT"
  EndSelect
  ProcedureReturn 0
EndProcedure
; The file that has just been opened: 1 when it is the program's to read. Otherwise it is closed again.
Procedure.i l0Judge(slot.i)
  Define i.i, is.i, start.i, same.i, *own
  is = FsFileIs() : start = FsFileStart()
  l0Aside()
  For i = 0 To 3
    *own = l0OwnFile(i)
    If FsPathPartition(*own) <> l0_rootPartition : Continue : EndIf
    If FsOpen(*own) <> 0
      If FsFileIs() = is Or (start <> 0 And FsFileStart() = start) : same = 1 : EndIf
      FsClose()
    ElseIf FsErrorIsNotFound() = 0
      same = 2                         ; it cannot be told, so it is not allowed
    EndIf
  Next
  l0AsideBack()
  If same = 0 : ProcedureReturn 1 : EndIf
  HwFileClose()
  gSvcFhCurrent = 0
  If same = 2 : ProcedureReturn l0Deny(slot, "the medium could not be read to tell whether that is one of the monitor's own files") : EndIf
  ProcedureReturn l0Deny(slot, "that is one of the monitor's own files, and a program at exception level 0 does not get them")
EndProcedure

Procedure.i l0FileOpen(*name)
  Define r.i, slot.i = #SVC_BASE_FILE + 1
  SvcDoor("SvcFileOpen")
  gSvcDetail = 0
  If l0PathOf(slot, *name) = 0 Or l0RootHolds(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf
  r = SvcFileOpen(@l0_path[0])
  If r = 1 : If l0Judge(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf : EndIf
  ProcedureReturn r
EndProcedure
Procedure.i l0FileHOpen(*name)
  Define r.i, slot.i = #SVC_BASE_FILEH + 0
  SvcDoor("SvcFileHOpen")
  gSvcDetail = 0
  If l0PathOf(slot, *name) = 0 Or l0RootHolds(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf
  r = SvcFileHOpen(@l0_path[0])
  If r > 0
    If l0Judge(slot) = 0 : gSvcFhUsed[r - 1] = 0 : ProcedureReturn #SVC_EPERM : EndIf
  EndIf
  ProcedureReturn r
EndProcedure
Procedure.i l0DirHOpen(*path)
  Define r.i, slot.i = #SVC_BASE_FILEH + 4
  SvcDoor("SvcDirHOpen")
  gSvcDetail = 0 : l0_listing = 0
  If l0PathOf(slot, *path) = 0 Or l0RootHolds(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf
  r = SvcDirHOpen(@l0_path[0])
  If r = #SVC_OK : l0_listing = 1 : EndIf
  ProcedureReturn r
EndProcedure
; The older listing is of the medium's root for every other program, and of its own folder for this one.
Procedure.i l0DirOpen()
  Define r.i
  r = l0DirHOpen("")
  If r = #SVC_OK : ProcedureReturn 1 : EndIf
  If r = #SVC_EIO : ProcedureReturn 0 : EndIf
  ProcedureReturn r
EndProcedure
Procedure.i l0DirNext(*name11)
  If l0_listing = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn SvcDirNext(*name11)
EndProcedure
Procedure.i l0DirHNext(*name, cap.i)
  If l0_listing = 0 : gSvcDetail = "no folder has been opened" : ProcedureReturn #SVC_ESTATE : EndIf
  ProcedureReturn SvcDirHNext(*name, cap)
EndProcedure

Procedure.i l0ReadIn(h.i, off.i, dst.i, n.i)
  Define done.i, part.i, got.i
  If off < 0 Or off > $4000000000000000 : gSvcDetail = "a negative offset, or one past any file" : ProcedureReturn #SVC_EARG : EndIf
  Repeat
    part = n - done
    If part > #L0_PIECE : part = #L0_PIECE : EndIf
    If h = 0 : got = SvcFileReadAt(off + done, dst + done, part) : Else : got = SvcFileHReadAt(h, off + done, dst + done, part) : EndIf
    If got < 0 : ProcedureReturn got : EndIf
    done = done + got
    If got < part Or done >= n : ProcedureReturn done : EndIf
    Level0Over()
  ForEver
EndProcedure
Procedure.i l0FileHReadAt(h.i, off.i, dst.i, n.i)
  Define slot.i = #SVC_BASE_FILEH + 2
  If h >= 1 And h <= #SVC_FILEH_MAX And off >= 0
    If gSvcFhUsed[h - 1] <> 0 And gSvcFhCurrent <> h
      ; The engine opens it by its path again, and somebody may have put another file there.
      SvcDoor("SvcFileHReadAt")
      If l0RootHolds(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf
      HwFileClose()
      If HwFileOpen(@gSvcFhName[(h - 1) * #SVC_FILEH_NAME]) <> 0
        If l0Judge(slot) = 0 : ProcedureReturn #SVC_EPERM : EndIf
        gSvcFhCurrent = h
      Else
        gSvcDetail = "the file behind this handle could not be opened again"
        ProcedureReturn #SVC_EIO
      EndIf
    EndIf
  EndIf
  ProcedureReturn l0ReadIn(h, off, dst, n)
EndProcedure

#L0_STORAGE_MS = 30000
Global l0_storageAt.i, l0_storageTried.i
Procedure.i l0StorageUp()
  Define r.i
  If gHwFileMounted = 0 And l0_storageTried <> 0
    If Level0Ms() - l0_storageAt < #L0_STORAGE_MS
      SvcDoor("SvcStorageUp")
      gSvcDetail = "no medium came up at the last try; the next one is made half a minute after it"
      ProcedureReturn 0
    EndIf
  EndIf
  r = SvcStorageUp()
  l0_storageTried = 1 : l0_storageAt = Level0Ms()
  ProcedureReturn r
EndProcedure

; ----------------------------------------------------------------------
;  SHA-256
; ----------------------------------------------------------------------
; The engine has one state. Where another core has it the bytes go there in pieces already, and the console's core
; looks between them for the end (console_core.pi4, monAskSha).
Procedure.i l0Sha(*in, n.i, *out)
  Define at.i, part.i
  If SvcAway() <> 0 : ProcedureReturn SvcSha256(*in, n, *out) : EndIf
  Sha256Begin()
  While at < n
    part = n - at
    If part > #L0_PIECE : part = #L0_PIECE : EndIf
    Sha256Update(*in + at, part)
    at = at + part
    Level0Over()
  Wend
  Sha256End(*out)
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; ----------------------------------------------------------------------
;  WHAT IT PRINTS
; ----------------------------------------------------------------------
; "program| " stands in front of every line, and a line is shown when it is whole: at its end, at 240 bytes, and
; what is left when the program has ended. So nothing the monitor says ever stands behind a piece of the program's text
; in one line, and a host tool that reads the monitor's lines leaves out the ones with the mark (tools/board_run.py).
; Tab and whole letters of UTF-8 stay; every other control code, and a byte that belongs to no letter, is a dot. The four letters of the prompt are not shown as such.
#L0_LINE = 240
#L0_LOG_BURST  = 8192                  ; on a deployed board it all goes into the message log, which is on the medium:
#L0_LOG_MINUTE = 2048                  ; so many bytes at once, and so many a minute after that
Global Dim l0_line.a[#L0_LINE + 8]
Global l0_lineLen.i, l0_utfLeft.i, l0_utfLeast.i, l0_utfMost.i, l0_utf.i, l0_utfN.i, l0_linesLost.i
Global l0_logUsed.i, l0_logAt.i

Procedure.i l0Mark()
  ProcedureReturn "program| "
EndProcedure
Procedure.i l0LineMay(n.i)
  Define t0.i, back.i
  If AnvilDeployed() <> 0
    back = (Level0Ms() - l0_logAt) * #L0_LOG_MINUTE / 60000
    If back > 0
      l0_logUsed = l0_logUsed - back : l0_logAt = Level0Ms()
      If l0_logUsed < 0 : l0_logUsed = 0 : EndIf
    EndIf
    If l0_logUsed + n > #L0_LOG_BURST : ProcedureReturn 0 : EndIf
    l0_logUsed = l0_logUsed + n
  EndIf
  ; A line goes over to the console's core whole or not at all: half of one would be a line without its mark.
  If UartTapElsewhere() <> 0
    t0 = Ticks()
    While UartCrossRoom() < n
      If Ticks() - t0 > TickHz() / 20 : ProcedureReturn 0 : EndIf
    Wend
  EndIf
  ProcedureReturn 1
EndProcedure
Procedure l0LineOut()
  Define i.i, *m
  If l0LineMay(l0_lineLen + 16) = 0
    l0_linesLost = l0_linesLost + 1
  Else
    *m = l0Mark()
    While PeekA(*m) <> 0 : UartWrite(PeekA(*m)) : *m = *m + 1 : Wend
    For i = 0 To l0_lineLen - 1 : UartWrite(l0_line[i]) : Next
    UartWrite(13) : UartWrite(10)
  EndIf
  l0_lineLen = 0 : l0_utfLeft = 0
EndProcedure
Procedure l0Dot()
  l0_line[l0_lineLen] = 46 : l0_lineLen = l0_lineLen + 1 : l0_utfLeft = 0
  If l0_lineLen >= #L0_LINE : l0LineOut() : EndIf
EndProcedure
Procedure Level0PrintEnd()
  If l0_utfLeft > 0 : l0Dot() : EndIf
  If l0_lineLen > 0 : l0LineOut() : EndIf
EndProcedure
Procedure.i l0Print(*text)
  Define i.i, c.i, k.i
  SvcDoor("SvcPrint")
  Repeat
    c = PeekA(*text + i) : i = i + 1
    If c = 0 : Break : EndIf
    ; A letter of more than one byte is kept back until all of it is there. What turns out to be none is one dot.
    If l0_utfLeft > 0
      If c >= l0_utfLeast And c <= l0_utfMost
        l0_utf = l0_utf | (c << (l0_utfN * 8)) : l0_utfN = l0_utfN + 1
        l0_utfLeft = l0_utfLeft - 1 : l0_utfLeast = $80 : l0_utfMost = $BF
        If l0_utfLeft = 0
          For k = 0 To l0_utfN - 1 : l0_line[l0_lineLen + k] = (l0_utf >> (k * 8)) & 255 : Next
          l0_lineLen = l0_lineLen + l0_utfN
          If l0_lineLen >= #L0_LINE : l0LineOut() : EndIf
        EndIf
        Continue
      EndIf
      l0Dot()
    EndIf
    If c = 13 : Continue : EndIf
    If c = 10 : l0LineOut() : Continue : EndIf
    If c >= $C2 And c <= $F4
      l0_utf = c : l0_utfN = 1 : l0_utfLeast = $80 : l0_utfMost = $BF
      If c = $C2 Or c = $E0 : l0_utfLeast = $A0 : EndIf      ; C2 80 to C2 9F are control codes; E0 80 is a long way to write one
      If c = $F0 : l0_utfLeast = $90 : EndIf
      If c = $ED : l0_utfMost = $9F : EndIf                  ; halves of a pair, which are no letters
      If c = $F4 : l0_utfMost = $8F : EndIf
      l0_utfLeft = 1
      If c >= $E0 : l0_utfLeft = 2 : EndIf
      If c >= $F0 : l0_utfLeft = 3 : EndIf
      Continue
    EndIf
    If (c < 32 And c <> 9) Or c > 126 : c = 46 : EndIf
    If c = 62 And l0_lineLen >= 3
      k = l0_lineLen
      If l0_line[k - 3] = 112 And l0_line[k - 2] = 109 And l0_line[k - 1] = 102 : c = 41 : EndIf
    EndIf
    l0_line[l0_lineLen] = c : l0_lineLen = l0_lineLen + 1
    If l0_lineLen >= #L0_LINE : l0LineOut() : EndIf
  ForEver
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure

; ----------------------------------------------------------------------
;  "I AM UP", AND A RESTART
; ----------------------------------------------------------------------
; SvcBootOk ends the row of failed starts, so a program that says it at once and restarts the board would go round for
; ever and never be counted. At level 0 it counts from the end of its first minute on, and on a deployed board from the
; tenth: the same ten minutes that end the row without it. Said earlier, it is kept and takes effect then. It is written once.
; And a restart the program asks for before it has run ten minutes puts the count back that it found.
#L0_OK_MS   = 60000
#L0_LONG_MS = 600000
Global l0_kitN.i, l0_kitFrames.i, l0_kitTicks.i, l0_kitFull.i, l0_kitFullNow.i           ; level0_kit.pbi counts
Global l0_okAsked.i, l0_okDone.i, l0_failsWas.i
Procedure Level0OkLook()
  Define least.i
  If l0_okAsked = 0 Or l0_okDone <> 0 : ProcedureReturn : EndIf
  least = #L0_OK_MS
  If AnvilDeployed() <> 0 : least = #L0_LONG_MS : EndIf
  If Level0Ms() < least : ProcedureReturn : EndIf
  l0_okDone = 1
  ; By hand there is no count to clear, and then nothing is written.
  If AnvilDeployed() <> 0 Or l0_failsWas > 0 : SvcBootOk() : EndIf
EndProcedure
Procedure.i l0BootOk()
  l0_okAsked = 1
  Level0OkLook()
  gSvcDetail = 0
  ProcedureReturn #SVC_OK
EndProcedure
Procedure.i l0Reboot()
  If l0_okDone <> 0 And l0_failsWas > 0 And AnvilDeployed() = 0 And Level0Ms() < #L0_LONG_MS
    If svcFailsPut(l0_failsWas) <> 0 : svcSettingsWrite() : EndIf
  EndIf
  Level0PrintEnd()
  UartDrain()
  ProcedureReturn SvcReboot()
EndProcedure

; ----------------------------------------------------------------------
;  Everything one run leaves behind here, forgotten before the next.
Procedure Level0OwnForget()
  l0_lineLen = 0 : l0_utfLeft = 0 : l0_linesLost = 0 : l0_logUsed = 0 : l0_logAt = 0
  l0_okAsked = 0 : l0_okDone = 0
  l0_storageAt = 0 : l0_storageTried = 0
  l0_kitN = 0 : l0_kitFrames = 0 : l0_kitTicks = 0 : l0_kitFull = 0 : l0_kitFullNow = 0
EndProcedure

; The rows of level0_door.pbi that are l0Own. The arguments have been judged and are the monitor's addresses.
Procedure.i l0OwnDoes(slot.i)
  Select slot
    Case #SVC_BASE_CORE + 6
      SvcPet() : Level0OkLook()
      ProcedureReturn 0
    Case #SVC_BASE_CORE + 7   : ProcedureReturn l0BootOk()
    Case #SVC_BASE_CORE + 9   : ProcedureReturn l0Reboot()
    Case #NEON_SERVICE_SLOT   : ProcedureReturn l0KitGraphics(l0_arg[0], l0_arg[1], l0_arg[2], l0_arg[3])
    Case #NUI_SERVICE_SLOT    : ProcedureReturn l0KitInput(l0_arg[0], l0_arg[1], l0_arg[2], l0_arg[3])
    Case #SVC_BASE_FILE + 0   : ProcedureReturn l0StorageUp()
    Case #SVC_BASE_FILE + 1   : ProcedureReturn l0FileOpen(l0_arg[0])
    Case #SVC_BASE_FILE + 3   : ProcedureReturn l0ReadIn(0, l0_arg[0], l0_arg[1], l0_arg[2])
    Case #SVC_BASE_FILE + 11  : ProcedureReturn l0DirOpen()
    Case #SVC_BASE_FILE + 12  : ProcedureReturn l0DirNext(l0_arg[0])
    Case #SVC_BASE_FILEH + 0  : ProcedureReturn l0FileHOpen(l0_arg[0])
    Case #SVC_BASE_FILEH + 2  : ProcedureReturn l0FileHReadAt(l0_arg[0], l0_arg[1], l0_arg[2], l0_arg[3])
    Case #SVC_BASE_FILEH + 4  : ProcedureReturn l0DirHOpen(l0_arg[0])
    Case #SVC_BASE_FILEH + 5  : ProcedureReturn l0DirHNext(l0_arg[0], l0_arg[1])
    Case #SVC_BASE_GPIO + 4   : l0PinKeep(l0_arg[0]) : ProcedureReturn SvcGpioMode(l0_arg[0], l0_arg[1])
    Case #SVC_BASE_GPIO + 5   : l0PinKeep(l0_arg[0]) : ProcedureReturn SvcGpioWrite(l0_arg[0], l0_arg[1])
    Case #SVC_BASE_CRYPTO + 0 : ProcedureReturn l0Sha(l0_arg[0], l0_arg[1], l0_arg[2])
    Case #SVC_BASE_PAR + 5    : ProcedureReturn l0Print(l0_arg[0])
  EndSelect
  gSvcDetail = 0
  ProcedureReturn #SVC_ENOSYS
EndProcedure
; Followed links are the one way a name can lead out of a folder on a Linux volume.
Procedure.i l0OwnServe(slot.i)
  Define r.i
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ext_linksClosed = 1
  CompilerEndIf
  r = l0OwnDoes(slot)
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ext_linksClosed = 0
  CompilerEndIf
  ProcedureReturn r
EndProcedure
