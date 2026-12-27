; SPDX-License-Identifier: MIT
; ======================================================================
;  hwfile_beside.pbi - THE FILES FOR A SECOND USER, a step at a time.
;
;  While a program runs, a console may live on another core (RaspberryPi4/Board/console_core.pi4) and want
;  `ls`, `cat`, `rm`, a file put on the stick or fetched from it. WHO HAS THE MEDIUM THEN? The program's core, as before:
;
;    the USB controller, its rings and its events     the program's core. It is polled, never interrupt driven, and
;                                                     the same controller has the mouse and the keyboard
;    the mass storage driver, the block reader        the program's core
;    the mounted volume, its caches, its free space   the program's core: FAT, exFAT and ext have one of each
;    the open file and the listing                    ONE EACH FOR EVERY USER: a record, below
;    the clock that dates a change                    the console's core, which sends the date along
;    a request, its paths and its bytes               whoever the request's state says (console_core.pi4)
;
;  Another core for the medium would have had to take the USB controller with it, and with that the program's mouse and
;  keyboard, and every read of a program would have become a request, copied twice. The console is the rare user, so
;  the console asks. It is a request to a core and no lock: the program's core does the work between two calls of the
;  program's, on its own stack, and nobody else ever touches a sector buffer.
;
;  A STEP IS WHAT IS DONE AT ONE TIME, and the program stands still for it. ITS BOUND IS A TIME, #HWB_TARGET_US, well below a
;  refresh of the screen, and what is in it goes by that:
;
;    find a file or a folder by its path              the folders on the way are read
;    read, or read back what was written              #HWB_READ_PIECE at a time until #HWB_BUDGET_US have gone or
;                                                     #HWB_DATA_BYTES are there: the budget and one piece
;    list                                             entries until the budget is gone or the buffer is full
;    write data                                       one piece and nothing else. Its size goes by what the last ones took on
;                                                     this medium (hwa_SizeNext): down at once, up slowly, never under
;                                                     #HWB_PIECE_LEAST
;    ONE thing of the rest a change needs             a sector of the FAT in its copies, the free count, an entry, a flush of
;                                                     the device. fat32.pbi, THE LOOSE CHAIN, has them all and how few it is
;    mount another partition                          only when the program has nothing open on the one that is mounted
;
;  WHAT A MEDIUM TAKES LONG FOR IT DOES WITHOUT THE PROGRAM. A stick keeps a write or a flush for a tenth of a second and more now
;  and then, while it moves its flash about, and nobody can cut or foretell that. So a change's writes are left with the medium
;  (StorageLook, Anvil/Core/storage_owner.pbi): the step stays #HWB_PATIENCE_US for them, and what is not done by then the
;  program's next doors look after, at a look each (HwFileBesideMore). THE STEP IS ANSWERED WHEN ALL OF IT IS ON THE MEDIUM and
;  not before, so whoever asked knows what it always knew, and no other step begins meanwhile.
;
;  WHAT CAN STILL BE LONGER: a read that waits for the medium; an error of the medium's, whose recovery and second try are waited
;  for, a tenth of a second at least and as long as the driver's time limits at the worst; a step that reads behind its own write; a program that uses the files
;  itself while the medium is at such a write, because what it asks for comes behind; and on exFAT a change, which is one step
;  altogether and waited for (below). `console` lists every kind of step with its longest and how many were over the
;  target, and of the two longest what they were, how much of it the medium had, and at which door.
;
;  A STEP'S TIME IS WHAT THE PROGRAM LOST BY IT: the step itself, every later look, and what a use of the files by the program
;  had to wait for the step's writes.
;
;  A step runs on the program's stack. Its deepest way through the drivers, a USB error recovery inside an exFAT change
;  included, is under 5.5 KB (build of 2026-12-26, added up from the image), and that of SvcFileWriteAll is the same.
;
;  Between two steps the program has its core for three times as long as the step took at least (console_core.pi4), so
;  the console never has more than a quarter of it.
;
;  BETWEEN TWO STEPS THE VOLUME IS WHOLE and the program's to use as it likes: write files, change folders, mount
;  another partition. A long write or removal keeps nothing but a loose chain (fat32.pbi), which no entry names, and
;  the volume's dirty mark, which a power cut in the middle leaves for whoever checks the volume then.
;
;  THE STATE THERE IS ONE OF, and what became of it for two users:
;    fat_*, exfat_*, ext_* the open file, the listing    put aside at a step's start, back at its end (FsCursorKeep)
;    fs_error, fs_errorKind and the drivers' errors      with them
;    gHwFileOpen, gHwFileReadCont, gHwFileErr,
;      gHwFileFsText                                     the same, here
;    gSvcFhName, gSvcFhUsed, gSvcFhCurrent               the program's handles; read here, never changed
;    the sector caches, the free count, the hint         the volume's, right for both: one core, one driver
;    path scratch, the iterator, an entry set, the
;      stream cursor                                     live for one call, and a step begins between two calls
;    the block writer                                    armed in one step and disarmed at its end
;    fs_kind, fs_partition                               one: see the mount above
;    gName, gCatBuf, gLsName (Anvil/Core/fs_cmd.pbi)     the command's, and commands run on one core at a time
;
;  THAT IS SO ON FAT. ON EXFAT NOTHING IS LEFT BETWEEN TWO STEPS, because a cut while the volume is marked as being
;  changed would end every write to it until a computer has checked it, for the program as well. What one step cannot finish
;  is refused there by name: a file of more than #HWB_DATA_BYTES, and a change that gives back more than #HWB_FREE_CLUSTERS.
;  NOT CONVERTED, then: long writes and big removals on exFAT.
;
;  THE CONSOLE'S CHANGE GIVES WAY. A program's own save wants room for its new content beside the old one, and would
;  truncate the old one first where there is none. If it is a half-written file of the console's that takes the room, that is
;  given back first (FsLooseYield, called by hwfile_WriteAll), and the console is told so at its next step.
;
;  WHAT IS REFUSED, by name: a file the program has open is not removed, renamed or written; nor are the files the board
;  starts from (hwb_StartFiles, the one list of them), nor the file the running program came from or a folder it is in; a
;  folder the program is listing is not removed; and no folder is renamed while the program has any file open, because
;  it opens its handles again by their paths.
;
;  A STEP IS NEVER INSIDE ANOTHER USE OF THE FILES. Doors stand in front of a service's own work, and where
;  somebody puts one that does not: monDoorFile begins no step while a change is on (StorageWriting), while the
;  medium is at work (gStorageIo; the filesystem calls nobody else) or while a step is on (gHwbIn).
;
;  Include after Anvil/Hal/abi.pbi, Anvil/Core/pmfboot.pbi and Anvil/Core/bootfile_cmd.pbi.
; ======================================================================
#HWB_DATA_BYTES    = 32768
#HWB_READ_PIECE    = 8192
#HWB_WRITE_PIECE   = 32768              ; the most in one step, and what is written at the prompt
#HWB_PIECE_LEAST   = 4096               ; and the least: a page of flash. Its clusters are claimed before
#HWB_PIECE_FIRST   = 8192
#HWB_FREE_CLUSTERS = 256
#HWB_BUDGET_US     = 4000
#HWB_PATIENCE_US   = 2000               ; how long a step stays for the writes it leaves with the medium
#HWB_LOOK_US       = 100                ; and a later look, once something has happened: a data phase ends, its status follows at once
#HWB_TARGET_US     = 7000               ; a step that is longer is counted. A refresh of the screen is 16,667

#HWB_OPEN   = 1
#HWB_READ   = 2                         ; a: from where, b: how many
#HWB_LIST   = 3
#HWB_NEXT   = 4
#HWB_REMOVE = 5                         ; a: 1 for an empty folder and nothing else
#HWB_RENAME = 6
#HWB_MKDIR  = 7
#HWB_BEGIN  = 8                         ; a: how long the file will be
#HWB_WRITE  = 9                         ; a: how many bytes are in the buffer
#HWB_COMMIT = 10
#HWB_FREE   = 11
#HWB_SYNC   = 13                        ; the device's cache, before somebody is told that it is done
#HWB_KINDS  = 14
#HWB_CHECK  = 12                        ; what has been written, back from the medium: a: from where, b: how many

#HWB_FAILED = 0
#HWB_DONE   = 1
#HWB_AGAIN  = 2                         ; a part of it is done; ask the same again
#HWB_MOVED  = 3                         ; the partition is mounted now; ask the same again

; WHAT GOES OVER: the asking core writes it before it asks and reads it after the answer.
Global Dim gHwbPath.a[1024]
Global Dim gHwbPath2.a[1024]
Global Dim gHwbStamp.i[5]
Global Dim gHwbData.i[#HWB_DATA_BYTES / 8 + 2]
Global Dim gHwbAns.i[8]                 ; [0] how it went, [1] the error, [2] its sentence, [3] the file's length,
                                        ; [4] bytes in the buffer, [5] a listing: 0 there is more, 1 the end, -1 it broke,
                                        ; [6] how long the program stood still for the step, in ticks
; The counts, written by the medium's core.
Global gHwbIn.i                         ; a step is on. The medium's core reads and writes it
Global gHwbWaitMs.i                     ; the asking core's: how long to wait at a door, 0 as long as ever
Global gHwbSteps.i, gHwbLongest.i, gHwbLongestOp.i, gHwbOver.i
; The same for each kind of step (HwFileBesideKind), which is what it was about and not what had been asked for.
#HWK_FIND = 0
#HWK_READ = 1
#HWK_LIST = 2
#HWK_DATA = 3
#HWK_BACK = 4
#HWK_MARK = 5
#HWK_COUNT = 6
#HWK_CLAIM = 7
#HWK_FLUSH = 8
#HWK_ENTRY = 9
#HWK_FREE = 10
#HWK_WHOLE = 11
#HWK_MOUNT = 12
#HWK_KINDS = 13
Global Dim gHwbKindSteps.i[#HWK_KINDS]
Global Dim gHwbKindLongest.i[#HWK_KINDS]
Global Dim gHwbKindOver.i[#HWK_KINDS]
Global hwb_kindNow.i
; A step that is done but for what the medium has been left with. The medium's core reads and writes these.
Global gHwbHalf.i
Global gHwbLeft.i, gHwbLeftLongest.i, gHwbLeftKind.i      ; how many of them, the longest until the medium had done it, and what that was
Global hwb_from.i, hwb_bytesNow.i, hwb_ioNow.i, hwb_besideNow.i
Global gHwbWhere.i, gHwbWhereOp.i       ; the door, from whoever begins a step
; The two longest: [0] the kind, [1] microseconds, [2] bytes, [3] of [1] in the medium's driver, [4], [5] the door.
#HWB_WORST_WORDS = 6
Global Dim gHwbWorst.i[2 * #HWB_WORST_WORDS]
Global gHwbTicket.i                     ; the asking core's: goes up with every command, and stays while a step is asked again
Global hwb_ticket.i, hwb_phase.i        ; how far that command has come; 0 its first step

; ----------------------------------------------------------------------
;  ON THE CORE THAT HAS THE MEDIUM
; ----------------------------------------------------------------------
Global Dim hwb_prog.i[#FS_CURSOR_WORDS]  ; the program's cursor, for the length of a step
Global Dim hwb_own.i[#FS_CURSOR_WORDS]   ; the console's, between two
Global hwb_progOpen.i, hwb_progIs.i, hwb_progListing.i, hwb_progListingIs.i, hwb_progPartition.i
Global hwb_beside.i                      ; a program is running
Global hwb_kind.i                        ; what hwb_own has: 0 nothing, 1 a file, 2 a listing
Global hwb_size.i, hwb_is.i, hwb_start.i, hwb_changes.i, hwb_partition.i
Global Dim hwb_name.a[1024]
Global Dim hwb_store.a[1024]             ; the file that is being written
Global Dim hwb_folder.a[1024]
Global hwb_storePartition.i, hwb_storeTotal.i
Global hwb_come.i                      ; how much of it has come
Global Dim hwb_hold.i[#HWB_DATA_BYTES / 8 + 2]   ; all of it, for a volume where it is written at once

Procedure hwb_CopyPath(*dst, *src)
  Define i.i
  While i < 1023 And PeekA(*src + i) <> 0
    PokeA(*dst + i, PeekA(*src + i))
    i = i + 1
  Wend
  PokeA(*dst + i, 0)
EndProcedure
Procedure hwb_CopyBytes(*dst, *src, n.i)
  Define i.i
  If ((*dst | *src) & 7) = 0
    While i + 8 <= n
      PokeI(*dst + i, PeekI(*src + i))
      i = i + 8
    Wend
  EndIf
  While i < n
    PokeA(*dst + i, PeekA(*src + i))
    i = i + 1
  Wend
EndProcedure

; A refusal of this file's own, with its sentence; one of the filesystem's.
Procedure.i hwb_No(*sentence)
  gHwFileErr = #HW_FILE_IO
  gHwFileFsText = *sentence
  ProcedureReturn #HWB_FAILED
EndProcedure
Procedure.i hwb_FsNo()
  gHwFileErr = hwfile_MapFat()
  ProcedureReturn #HWB_FAILED
EndProcedure

; Has the program something open that goes with the partition that is mounted, or that is not on `wanted`?
Procedure.i hwb_ProgramHolds(wanted.i)
  Define i.i
  If hwb_beside = 0 : ProcedureReturn 0 : EndIf
  If hwb_progOpen <> 0 Or hwb_progListing <> 0 : ProcedureReturn 1 : EndIf
  For i = 0 To #SVC_FILEH_MAX - 1
    If gSvcFhUsed[i] <> 0
      If FsPathPartition(@gSvcFhName[i * #SVC_FILEH_NAME]) <> wanted : ProcedureReturn 1 : EndIf
    EndIf
  Next
  ProcedureReturn 0
EndProcedure
; #HWB_DONE when partition `p` is the mounted one, #HWB_MOVED when it has just been mounted, which is a step.
Procedure.i hwb_Mount(p.i)
  If p = 0 : ProcedureReturn hwb_FsNo() : EndIf
  If FsMountPending() <> 0
    ProcedureReturn hwb_No("the program is in the middle of mounting a partition; try again")
  EndIf
  If FsMountedPartition() = p : ProcedureReturn #HWB_DONE : EndIf
  If hwb_ProgramHolds(p) <> 0
    ProcedureReturn hwb_No("one partition is mounted at a time, and the program has a file or a folder open on another one than this path names")
  EndIf
  hwb_kindNow = #HWK_MOUNT
  If FsSelectPartition(p) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  ProcedureReturn #HWB_MOVED
EndProcedure

; A letter of a path, from its UTF-8, as the mounted volume compares it (FsFold); hwb_letterBytes is how long it was. A
; separator is 47 either way, and one that is no UTF-8 stands for its byte: the driver refuses such a path.
Global hwb_letterBytes.i
Procedure.i hwb_Letter(*p)
  Define c.i, d.i, e.i
  c = PeekA(*p)
  hwb_letterBytes = 1
  If c = 0 : ProcedureReturn 0 : EndIf
  If c = 92 : ProcedureReturn 47 : EndIf
  d = 0 : e = 0
  If c >= $C2 : d = PeekA(*p + 1) : EndIf
  If c >= $C2 And c <= $DF And (d & $C0) = $80
    hwb_letterBytes = 2
    c = ((c & $1F) << 6) | (d & $3F)
  ElseIf c >= $E0 And c <= $EF And (d & $C0) = $80
    e = PeekA(*p + 2)
    If (e & $C0) = $80
      hwb_letterBytes = 3
      c = ((c & $0F) << 12) | ((d & $3F) << 6) | (e & $3F)
    EndIf
  EndIf
  ProcedureReturn FsFold(c)
EndProcedure
; Behind the separators at *p.
Procedure.i hwb_Past(*p)
  While PeekA(*p) = 47 Or PeekA(*p) = 92 : *p = *p + 1 : Wend
  ProcedureReturn *p
EndProcedure

; Two paths of the mounted partition: do they name the same? Slashes either way and any number of them, one behind the
; last name or not, and letters as the volume compares them.
Procedure.i hwb_SamePath(*a, *b)
  Define c.i, d.i
  If FsPathPartition(*a) <> FsPathPartition(*b) : ProcedureReturn 0 : EndIf
  If PeekA(*a) <> 0
    If PeekA(*a + 1) = 58 : *a = *a + 2 : EndIf
  EndIf
  If PeekA(*b) <> 0
    If PeekA(*b + 1) = 58 : *b = *b + 2 : EndIf
  EndIf
  *a = hwb_Past(*a)
  *b = hwb_Past(*b)
  Repeat
    c = hwb_Letter(*a) : *a = *a + hwb_letterBytes
    If c = 47
      *a = hwb_Past(*a)
      If PeekA(*a) = 0 : c = 0 : EndIf
    EndIf
    d = hwb_Letter(*b) : *b = *b + hwb_letterBytes
    If d = 47
      *b = hwb_Past(*b)
      If PeekA(*b) = 0 : d = 0 : EndIf
    EndIf
    If c <> d : ProcedureReturn 0 : EndIf
    If c = 0 : ProcedureReturn 1 : EndIf
  ForEver
EndProcedure

; Is `*path` the folder `*folder`, or in it?
Procedure.i hwb_Within(*path, *folder)
  Define i.i, n.i, c.i
  hwb_CopyPath(@hwb_folder[0], *path)
  While PeekA(*path + n) <> 0 And n < 1023 : n = n + 1 : Wend
  For i = n To 0 Step -1
    c = hwb_folder[i]
    If c = 0 Or c = 47 Or c = 92
      hwb_folder[i] = 0
      If hwb_SamePath(@hwb_folder[0], *folder) <> 0 : ProcedureReturn 1 : EndIf
    EndIf
  Next
  ProcedureReturn 0
EndProcedure

; ----------------------------------------------------------------------
;  THE FILES THE BOARD STARTS FROM, in the root of the boot partition, which is partition 1: THE ONE LIST. The
;  firmware's own, what they load, the monitor's image and a copy kept of it, and the radio's files, without which a cold
;  start has no network. A star stands for anything. A folder in the list stands for all that is in it.
; ----------------------------------------------------------------------
Procedure.i hwb_StartFiles()
  ProcedureReturn "KERNEL*.* ANVIL*.IMG ANVIL*.BAK ARMSTUB*.BIN BOOTCODE.BIN RECOVERY.* START*.ELF FIXUP*.DAT CONFIG.* USERCFG.TXT CMDLINE.TXT AUTOBOOT.TXT TRYBOOT.TXT PIEEPROM.* VL805.* *.DTB OVERLAYS BRCM*"
EndProcedure
; Does the name in hwb_name1, `n` letters, match the pattern at *p, which ends at a blank or a 0?
Global Dim hwb_name1.i[256]
Procedure.i hwb_Matches(*p, n.i)
  Define i.i, at.i, star.i, back.i, c.i, d.i
  star = -1
  While i < n
    d = PeekA(*p + at)
    c = hwb_name1[i]
    If d = 42
      star = at : back = i
      at = at + 1
    ElseIf d = c And d <> 32 And d <> 0
      at = at + 1 : i = i + 1
    ElseIf star >= 0
      back = back + 1
      i = back : at = star + 1
    Else
      ProcedureReturn 0
    EndIf
  Wend
  While PeekA(*p + at) = 42 : at = at + 1 : Wend
  ProcedureReturn Bool(PeekA(*p + at) = 32 Or PeekA(*p + at) = 0)
EndProcedure
; May the console change what is at `*path`, by its name? Its partition is mounted, whose letters these are.
Procedure.i hwb_NameFree(*path)
  Define *p, *list, n.i, i.i
  If hwb_beside = 0 : ProcedureReturn 1 : EndIf
  *p = *path
  If PeekA(*p) <> 0
    If PeekA(*p + 1) = 58 : *p = *p + 2 : EndIf
  EndIf
  ; A long name on FAT has a short one as well, MYLONG~1.TXT, and nothing here would know it again.
  While PeekA(*p + i) <> 0
    If PeekA(*p + i) = 126 And PeekA(*p + i + 1) >= 48 And PeekA(*p + i + 1) <= 57
      ProcedureReturn hwb_No("beside a program a name with a ~ and a number is not changed, because it may be the short form of another. Write the name out")
    EndIf
    i = i + 1
  Wend
  If FsPathPartition(*path) <> 1 : ProcedureReturn 1 : EndIf
  *p = hwb_Past(*p)
  Repeat
    i = hwb_Letter(*p)
    If i = 0 Or i = 47 Or n >= 256 : Break : EndIf
    If i < 0 : ProcedureReturn hwb_No("the volume's table of letters would not read, so the name cannot be told from those the board starts from") : EndIf
    hwb_name1[n] = i
    n = n + 1
    *p = *p + hwb_letterBytes
  ForEver
  *list = hwb_StartFiles()
  While PeekA(*list) <> 0
    If hwb_Matches(*list, n) <> 0
      ProcedureReturn hwb_No("that is one of the files this board starts from. They are changed at the prompt, with no program running")
    EndIf
    While PeekA(*list) <> 0 And PeekA(*list) <> 32 : *list = *list + 1 : Wend
    While PeekA(*list) = 32 : *list = *list + 1 : Wend
  Wend
  ProcedureReturn 1
EndProcedure
Procedure.i hwb_RunFile()
  If gPmfAutoRuns <> 0 : ProcedureReturn @gPmfName[0] : EndIf
  ProcedureReturn @gPmfRunFile[0]
EndProcedure
; Is the file `is` of the mounted partition the one this path names?
Procedure.i hwb_IsAt(*path, is.i)
  Define same.i
  If FsPathPartition(*path) <> FsMountedPartition() : ProcedureReturn 0 : EndIf
  If FsOpen(*path) = 0 : ProcedureReturn 0 : EndIf
  same = Bool(FsFileIs() = is)
  FsClose()
  ProcedureReturn same
EndProcedure
; 1 when the console may change the file at `*path`, which is the file `is`, or 0 when there is none yet.
Procedure.i hwb_FileFree(*path, is.i)
  Define i.i, *run
  If hwb_beside = 0 : ProcedureReturn 1 : EndIf
  *run = hwb_RunFile()
  If PeekA(*run) <> 0
    i = hwb_SamePath(*path, *run)
    If i = 0 And is <> 0 : i = hwb_IsAt(*run, is) : EndIf
    If i <> 0
      ProcedureReturn hwb_No("the program that is running was started from that file. stop the program first")
    EndIf
  EndIf
  If is = 0 : ProcedureReturn 1 : EndIf
  i = Bool(hwb_progOpen <> 0 And hwb_progPartition = FsMountedPartition() And hwb_progIs = is)
  If i = 0
    For i = 0 To #SVC_FILEH_MAX - 1
      If gSvcFhUsed[i] <> 0
        If hwb_IsAt(@gSvcFhName[i * #SVC_FILEH_NAME], is) <> 0 : Break : EndIf
      EndIf
    Next
    i = Bool(i < #SVC_FILEH_MAX)
  EndIf
  If i <> 0
    ProcedureReturn hwb_No("the program has that file open")
  EndIf
  ProcedureReturn 1
EndProcedure

; Every change goes through these two, as in hwfile.pbi: the writer is armed for one step.
Procedure hwb_Arm()
  gStorageBehind = Bool(hwb_beside <> 0 And FsLooseAtOnce() = 0)
  StorageWriteMark(1)
  FsSetRangeWriter(gHwFileWriter)
  hwfile_StampSet(@gHwbStamp[0])
EndProcedure
; `flush`: the step has changed what an entry names.
Procedure.i hwb_Disarm(done.i, flush.i)
  If done = 0
    gHwFileErr = hwfile_MapFat()
    If flush <> 0 : hwfile_SettleAfterFailure() : EndIf
  ElseIf flush <> 0
    done = FsFlush()
    If done = 0 : gHwFileErr = hwfile_MapFat() : EndIf
  EndIf
  FsSetRangeWriter(0)
  StorageWriteMark(0)
  ProcedureReturn Bool(done <> 0)
EndProcedure

; One thing of a change on FAT: 1 or 0, with the reason.
Procedure.i hwb_One(done.i)
  If done = 0 : gHwFileErr = hwfile_MapFat() : EndIf
  FsLoosePark()
  FsSetRangeWriter(0)
  StorageWriteMark(0)
  gStorageBehind = 0
  ProcedureReturn Bool(done <> 0)
EndProcedure
; The first step of a change on FAT: the volume is marked, and the same is asked again.
Procedure.i hwb_Mark()
  hwb_kindNow = #HWK_MARK
  hwb_Arm()
  If hwb_One(FsLooseMark()) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  hwb_phase = 1
  ProcedureReturn #HWB_AGAIN
EndProcedure

; The end of a change on FAT, or what a cut-off one left: one thing of it at each step.
Procedure.i hwb_Free()
  Define r.i, p.i
  p = FsLoosePartition()
  If p = 0 : ProcedureReturn #HWB_DONE : EndIf
  r = hwb_Mount(p)
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  hwb_kindNow = FsLooseNext()
  hwb_Arm()
  r = FsLooseFinish()
  hwb_One(Bool(r >= 0))
  If r < 0 : ProcedureReturn #HWB_FAILED : EndIf
  If r > 0 : ProcedureReturn #HWB_AGAIN : EndIf
  ProcedureReturn #HWB_DONE
EndProcedure
; May the volume at `*path` be changed now?
Procedure.i hwb_Changeable(*path)
  Define r.i
  If gHwFileWritable = 0
    gHwFileErr = #HW_FILE_READONLY
    ProcedureReturn #HWB_FAILED
  EndIf
  ; Behind the first step a loose chain is this command's own.
  If FsLoosePartition() <> 0 And hwb_phase = 0
    r = hwb_Free()
    If r = #HWB_DONE : r = #HWB_AGAIN : EndIf
    ProcedureReturn r
  EndIf
  r = hwb_Mount(FsPathPartition(*path))
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If hwb_NameFree(*path) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If hwb_beside <> 0 And FsFreeUnknown() <> 0
    ProcedureReturn hwb_No("this volume does not say how much of it is free, and counting it would hold the program up for seconds. Write one file to it at the prompt first")
  EndIf
  ProcedureReturn #HWB_DONE
EndProcedure

; The file or folder at `*path`: 1 a file that may be changed, 2 a folder, 0 neither, with the reason. And its clusters.
Global hwb_targetClusters.i
Procedure.i hwb_Target(*path)
  Define is.i
  If FsOpen(*path) <> 0
    is = FsFileIs()
    hwb_targetClusters = FsSize() / FsBytesPerCluster() + 1
    FsClose()
    ProcedureReturn hwb_FileFree(*path, is)
  EndIf
  If FsErrorIsNotFound() <> 0 : ProcedureReturn hwb_FsNo() : EndIf
  If FsDirOpen(*path) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  hwb_targetClusters = FsListingBytes() / FsBytesPerCluster() + 1
  ProcedureReturn 2
EndProcedure
Procedure.i hwb_NoExfat()
  ProcedureReturn hwb_No("on an exFAT volume only what one step can finish is changed here: a file of 32768 bytes, and 256 clusters given back. A cut in the middle of more would end every write to the volume until a computer has checked it. At the prompt rm does it, and save writes a file from memory")
EndProcedure

Procedure.i hwb_DoOpen()
  Define r.i
  hwb_kind = 0
  r = hwb_Mount(FsPathPartition(@gHwbPath[0]))
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If FsOpen(@gHwbPath[0]) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  hwb_kind = 1
  hwb_size = FsSize() : hwb_is = FsFileIs() : hwb_start = FsFileStart()
  hwb_changes = gStorageChanges
  hwb_partition = FsMountedPartition()
  hwb_CopyPath(@hwb_name[0], @gHwbPath[0])
  FsCursorKeep(@hwb_own[0])
  gHwbAns[3] = hwb_size
  ProcedureReturn #HWB_DONE
EndProcedure

Procedure.i hwb_DoRead(offset.i, n.i)
  Define r.i, got.i, part.i, t0.i, again.i
  If hwb_kind <> 1
    gHwFileErr = #HW_FILE_NOTOPEN
    ProcedureReturn #HWB_FAILED
  EndIf
  r = hwb_Mount(hwb_partition)
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  hwb_kind = 0                          ; until it has gone well
  If n > #HWB_DATA_BYTES : n = #HWB_DATA_BYTES : EndIf
  FsCursorBack(@hwb_own[0])
  If hwb_changes <> gStorageChanges
    ; Something has been written since. The file is looked up again, and it has to be the same one.
    FsCursorNone()
    If FsOpen(@hwb_name[0]) = 0 : ProcedureReturn hwb_FsNo() : EndIf
    If FsFileIs() <> hwb_is Or FsFileStart() <> hwb_start Or FsSize() <> hwb_size
      ProcedureReturn hwb_No("the program has written the file while it was being read, so what came is not all of one piece. Read it again")
    EndIf
    hwb_changes = gStorageChanges
  EndIf
  If FsTell() <> offset
    If FsSeek(offset) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  EndIf
  t0 = Ticks()
  Repeat
    part = n - got
    If part > #HWB_READ_PIECE : part = #HWB_READ_PIECE : EndIf
    r = FsRead(@gHwbData[0] + got, part)
    If r < 0 : ProcedureReturn hwb_FsNo() : EndIf
    got = got + r
  Until r < part Or got >= n Or (Ticks() - t0) * 1000000 / TickHz() > #HWB_BUDGET_US
  FsCursorKeep(@hwb_own[0])
  hwb_kind = 1
  gHwbAns[4] = got
  ProcedureReturn #HWB_DONE
EndProcedure

Procedure.i hwb_DoList()
  Define r.i
  hwb_kind = 0
  r = hwb_Mount(FsPathPartition(@gHwbPath[0]))
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If FsDirOpen(@gHwbPath[0]) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  hwb_kind = 2
  hwb_partition = FsMountedPartition()
  hwb_is = FsListingIs()
  hwb_changes = gStorageChanges
  hwb_CopyPath(@hwb_name[0], @gHwbPath[0])
  FsCursorKeep(@hwb_own[0])
  ProcedureReturn #HWB_DONE
EndProcedure

; Into the buffer, for each entry: 1 for a folder, its length in eight bytes, its name and a 0.
Procedure.i hwb_DoNext()
  Define r.i, at.i, n.i, t0.i, k.i, bytes.i, *p
  If hwb_kind <> 2
    gHwFileErr = #HW_FILE_NOTOPEN
    ProcedureReturn #HWB_FAILED
  EndIf
  r = hwb_Mount(hwb_partition)
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If hwb_changes <> gStorageChanges
    ; Something has been changed since: is it the same folder still? The names in it may be others; a listing that goes
    ; on tells those it comes to.
    r = 0
    If FsDirOpen(@hwb_name[0]) <> 0 : r = Bool(FsListingIs() = hwb_is) : EndIf
    If r = 0
      hwb_kind = 0
      ProcedureReturn hwb_No("the folder is not there any more, so its listing ends here")
    EndIf
    hwb_changes = gStorageChanges
  EndIf
  FsCursorBack(@hwb_own[0])
  *p = @gHwbData[0]
  gHwbAns[5] = 0
  t0 = Ticks()
  Repeat
    r = FsDirNext()
    If r <> 1 : Break : EndIf
    PokeA(*p + at, Bool(FsDirIsDir() <> 0))
    bytes = FsDirSize()
    For k = 0 To 7 : PokeA(*p + at + 1 + k, (bytes >> (k * 8)) & $FF) : Next
    n = FsDirNameUtf8(*p + at + 9, #HW_DIR_UTF8_MAX)
    If n < 0
      n = 0
      PokeA(*p + at + 9, 0)             ; an empty name: the reader says that it could not be decoded
    EndIf
    at = at + 10 + n
  Until at + 10 + #HW_DIR_UTF8_MAX > #HWB_DATA_BYTES Or (Ticks() - t0) * 1000000 / TickHz() > #HWB_BUDGET_US
  If r = 0 : gHwbAns[5] = 1 : hwb_kind = 0 : EndIf
  If r < 0 : gHwbAns[5] = -1 : hwb_kind = 0 : hwb_FsNo() : EndIf
  FsCursorKeep(@hwb_own[0])
  gHwbAns[4] = at
  ProcedureReturn #HWB_DONE
EndProcedure

Procedure.i hwb_DoRemove(folder.i)
  Define r.i
  r = hwb_Changeable(@gHwbPath[0])
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  r = hwb_Target(@gHwbPath[0])
  If r = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If r = 1 And folder <> 0
    FsDirOpen(@gHwbPath[0])              ; refuses a file, in the driver's words
    ProcedureReturn hwb_FsNo()
  EndIf
  If r = 2 And hwb_progListing <> 0 And hwb_progPartition = FsMountedPartition() And hwb_progListingIs = FsListingIs()
    ProcedureReturn hwb_No("the program is listing that folder")
  EndIf
  If FsLooseAtOnce() <> 0
    If hwb_targetClusters > #HWB_FREE_CLUSTERS : ProcedureReturn hwb_NoExfat() : EndIf
    hwb_kindNow = #HWK_WHOLE
    hwb_Arm()
    ProcedureReturn hwb_Disarm(FsRemove(@gHwbPath[0]), 1)
  EndIf
  If hwb_phase = 0 Or FsLoosePartition() = 0 : ProcedureReturn hwb_Mark() : EndIf
  hwb_kindNow = #HWK_ENTRY
  hwb_Arm()
  ProcedureReturn hwb_One(FsLooseRemove(@gHwbPath[0]))
EndProcedure

Procedure.i hwb_DoRename()
  Define r.i
  r = hwb_Changeable(@gHwbPath[0])
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  r = hwb_Target(@gHwbPath[0])
  If r = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If r = 2 And hwb_beside <> 0
    If hwb_ProgramHolds(0) <> 0
      ProcedureReturn hwb_No("the program has a file or a folder open and finds it again by its path, so no folder is renamed now")
    EndIf
    If PeekA(hwb_RunFile()) <> 0
      If hwb_Within(hwb_RunFile(), @gHwbPath[0]) <> 0
        ProcedureReturn hwb_No("the program that is running was started from a file in that folder. stop the program first")
      EndIf
    EndIf
  EndIf
  If hwb_NameFree(@gHwbPath2[0]) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If hwb_FileFree(@gHwbPath2[0], 0) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If FsLooseAtOnce() = 0
    If hwb_phase = 0 Or FsLoosePartition() = 0 : ProcedureReturn hwb_Mark() : EndIf
    hwb_kindNow = #HWK_ENTRY
    hwb_Arm()
    ProcedureReturn hwb_One(FsRename(@gHwbPath[0], @gHwbPath2[0]))
  EndIf
  hwb_kindNow = #HWK_WHOLE
  hwb_Arm()
  ProcedureReturn hwb_Disarm(FsRename(@gHwbPath[0], @gHwbPath2[0]), 1)
EndProcedure

Procedure.i hwb_DoMkdir()
  Define r.i
  r = hwb_Changeable(@gHwbPath[0])
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If FsLooseAtOnce() = 0
    If hwb_phase = 0 Or FsLoosePartition() = 0 : ProcedureReturn hwb_Mark() : EndIf
    hwb_kindNow = #HWK_ENTRY
    hwb_Arm()
    ProcedureReturn hwb_One(FsMkdir(@gHwbPath[0]))
  EndIf
  hwb_kindNow = #HWK_WHOLE
  hwb_Arm()
  ProcedureReturn hwb_Disarm(FsMkdir(@gHwbPath[0]), 1)
EndProcedure

; A file is about to be written: everything that can be refused is refused here, before a byte has come.
Procedure.i hwb_DoBegin(total.i)
  Define r.i, i.i, cut.i
  If hwb_phase = 2
    ; The mark and the lowered count are to be on the medium before the first cluster is claimed.
    r = hwb_Mount(hwb_storePartition)
    If r <> #HWB_DONE : ProcedureReturn r : EndIf
    hwb_kindNow = #HWK_FLUSH
    hwb_Arm()
    ProcedureReturn hwb_One(FsLooseSync())
  EndIf
  r = hwb_Changeable(@gHwbPath[0])
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If FsOpen(@gHwbPath[0]) <> 0
    r = FsFileIs()
    FsClose()
    If hwb_FileFree(@gHwbPath[0], r) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  Else
    If FsErrorIsNotFound() = 0 : ProcedureReturn hwb_FsNo() : EndIf
    If hwb_FileFree(@gHwbPath[0], 0) = 0 : ProcedureReturn #HWB_FAILED : EndIf
    ; The folder it goes into has to be there.
    hwb_CopyPath(@hwb_folder[0], @gHwbPath[0])
    cut = -1
    While hwb_folder[i] <> 0
      If hwb_folder[i] = 47 Or hwb_folder[i] = 92 : cut = i : EndIf
      i = i + 1
    Wend
    If cut > 0
      hwb_folder[cut] = 0
      If FsDirOpen(@hwb_folder[0]) = 0 : ProcedureReturn hwb_FsNo() : EndIf
    EndIf
  EndIf
  If FsLooseAtOnce() <> 0 And total > #HWB_DATA_BYTES : ProcedureReturn hwb_NoExfat() : EndIf
  FsSetRangeWriter(gHwFileWriter)
  r = FsLooseCheck(total)
  If r = 0 : hwb_FsNo() : EndIf
  FsSetRangeWriter(0)
  If r = 0 : ProcedureReturn #HWB_FAILED : EndIf
  If FsLooseAtOnce() = 0
    If hwb_phase = 0 Or FsLoosePartition() = 0 : ProcedureReturn hwb_Mark() : EndIf
  EndIf
  hwb_kindNow = #HWK_COUNT
  hwb_Arm()
  If hwb_One(FsLooseBegin(total)) = 0 : ProcedureReturn #HWB_FAILED : EndIf
  hwb_CopyPath(@hwb_store[0], @gHwbPath[0])
  hwb_storePartition = FsMountedPartition()
  hwb_storeTotal = total
  hwb_come = 0
  If FsLooseAtOnce() = 0
    hwb_phase = 2
    ProcedureReturn #HWB_AGAIN
  EndIf
  ProcedureReturn #HWB_DONE
EndProcedure

; Is what has been written so far still there, on the partition that is mounted now?
Procedure.i hwb_Stored()
  Define r.i
  If hwb_storePartition = 0
    ProcedureReturn hwb_No("no file is being written, which is a fault in this monitor and not in the medium")
  EndIf
  r = hwb_Mount(hwb_storePartition)
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If FsLooseAtOnce() = 0
    If FsLooseBytes() <> hwb_come
      hwb_storePartition = 0
      ProcedureReturn hwb_No("the program needed the space that had been written so far, or the volume has changed, so this was given up and the file is what it was")
    EndIf
  EndIf
  ProcedureReturn #HWB_DONE
EndProcedure

Procedure.i hwb_DoWrite(n.i)
  Define r.i
  r = hwb_Stored()
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If n < 1 Or n > #HWB_DATA_BYTES Or hwb_come + n > hwb_storeTotal
    ProcedureReturn hwb_No("more has come than the file was to have, so it was not taken")
  EndIf
  If FsLooseAtOnce() <> 0
    hwb_CopyBytes(@hwb_hold[0] + hwb_come, @gHwbData[0], n)
    hwb_come = hwb_come + n
    ProcedureReturn #HWB_DONE
  EndIf
  If FsLooseRoom(n) = 0
    ; Its clusters first, or a part of them. The bytes stay in the buffer, and the same is asked again.
    hwb_kindNow = #HWK_CLAIM
    hwb_Arm()
    If hwb_One(FsLooseClaim()) <> 0 : ProcedureReturn #HWB_AGAIN : EndIf
    hwb_storePartition = 0
    ProcedureReturn #HWB_FAILED
  EndIf
  hwb_kindNow = #HWK_DATA
  hwb_Arm()
  r = hwb_One(FsLooseWrite(@gHwbData[0], n))
  If r <> 0
    hwb_come = hwb_come + n
  Else
    hwb_storePartition = 0
  EndIf
  ProcedureReturn r
EndProcedure

; A part of it, back from the medium, for a checksum of what is there. Where it is written at once it is
; compared then, and this is what will be.
Procedure.i hwb_DoCheck(offset.i, n.i)
  Define r.i, got.i, part.i, t0.i
  r = hwb_Stored()
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If n > #HWB_DATA_BYTES : n = #HWB_DATA_BYTES : EndIf
  If n > hwb_come - offset : n = hwb_come - offset : EndIf
  If FsLooseAtOnce() <> 0
    If n > 0 : hwb_CopyBytes(@gHwbData[0], @hwb_hold[0] + offset, n) : EndIf
    gHwbAns[4] = n
    ProcedureReturn #HWB_DONE
  EndIf
  hwb_kindNow = #HWK_BACK
  FsSetRangeWriter(gHwFileWriter)        ; not to write: a chain is touched only where a change may be made
  t0 = Ticks()
  While got < n And (Ticks() - t0) * 1000000 / TickHz() <= #HWB_BUDGET_US
    part = n - got
    If part > #HWB_READ_PIECE : part = #HWB_READ_PIECE : EndIf
    r = FsLooseRead(offset + got, @gHwbData[0] + got, part)
    If r <> part
      hwb_FsNo()
      FsSetRangeWriter(0)
      ProcedureReturn #HWB_FAILED
    EndIf
    got = got + r
  Wend
  FsSetRangeWriter(0)
  gHwbAns[4] = got
  ProcedureReturn #HWB_DONE
EndProcedure

; All of it in this one step: written to free clusters, read back and compared, given to the name, and what the file
; had given back. The writer is armed. 1, or 0 with the reason in gHwFileErr and what was claimed given back.
Procedure.i hwb_AtOnce(there.i)
  Define ok.i, i.i, got.i
  ok = 1
  If hwb_storeTotal > 0 : ok = FsLooseWrite(@hwb_hold[0], hwb_storeTotal) : EndIf
  If ok <> 0 And hwb_storeTotal > 0
    got = FsLooseRead(0, @gHwbData[0], hwb_storeTotal)
    If got <> hwb_storeTotal
      ok = 0
    Else
      For i = 0 To hwb_storeTotal - 1
        If PeekA(@gHwbData[0] + i) <> PeekA(@hwb_hold[0] + i) : ok = -1 : Break : EndIf
      Next
    EndIf
  EndIf
  If ok > 0
    If there <> 0 : ok = FsOpen(@hwb_store[0]) : Else : ok = FsCreate(@hwb_store[0]) : EndIf
  EndIf
  If ok > 0 : ok = FsLooseSwap() : EndIf
  If ok = 0 : hwb_FsNo() : EndIf
  If ok < 0 : hwb_No("what was written does not read back as it was, so the file was not changed. The medium may be failing") : EndIf
  If FsLoosePartition() <> 0
    If FsLooseFree() = 0 And ok > 0 : ok = 0 : hwb_FsNo() : EndIf
  EndIf
  ProcedureReturn Bool(ok > 0)
EndProcedure

; The file gets its new content, in one write of its entry. Until here it was the old one.
Procedure.i hwb_DoCommit()
  Define r.i, there.i
  r = hwb_Stored()
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  If hwb_come <> hwb_storeTotal
    hwb_storePartition = 0
    ProcedureReturn hwb_No("only a part of the file has come, so it was not put in place and the file is what it was")
  EndIf
  there = FsOpen(@hwb_store[0])
  If there = 0 And FsErrorIsNotFound() = 0 : ProcedureReturn hwb_FsNo() : EndIf
  If there <> 0
    ; The program may have opened it since.
    r = FsFileIs()
    hwb_targetClusters = FsSize() / FsBytesPerCluster() + 1
    If hwb_FileFree(@hwb_store[0], r) = 0 : ProcedureReturn #HWB_FAILED : EndIf
    If FsLooseAtOnce() <> 0 And hwb_targetClusters > #HWB_FREE_CLUSTERS : ProcedureReturn hwb_NoExfat() : EndIf
  EndIf
  If FsLooseAtOnce() = 0 And hwb_phase = 0
    ; What an entry is about to name goes to the medium before the entry, whatever order the device likes.
    FsClose()
    hwb_kindNow = #HWK_FLUSH
    hwb_Arm()
    If hwb_One(FsLooseSync()) = 0 : ProcedureReturn #HWB_FAILED : EndIf
    hwb_phase = 1
    ProcedureReturn #HWB_AGAIN
  EndIf
  hwb_storePartition = 0
  If FsLooseAtOnce() <> 0
    FsClose()
    hwb_kindNow = #HWK_WHOLE
    hwb_Arm()
    If hwb_AtOnce(there) = 0
      hwfile_SettleAfterFailure()
      FsSetRangeWriter(0)
      StorageWriteMark(0)
      ProcedureReturn #HWB_FAILED
    EndIf
    ProcedureReturn hwb_Disarm(1, 1)
  EndIf
  If there <> 0
    If FsOpen(@hwb_store[0]) = 0 : ProcedureReturn hwb_FsNo() : EndIf
  EndIf
  hwb_kindNow = #HWK_ENTRY
  hwb_Arm()
  If there <> 0 : r = FsLooseSwap() : Else : r = FsLooseCreate(@hwb_store[0]) : EndIf
  ProcedureReturn hwb_One(r)
EndProcedure

Procedure.i hwb_DoSync()
  Define r.i
  If FsLoosePartition() = 0 : ProcedureReturn #HWB_DONE : EndIf
  r = hwb_Mount(FsLoosePartition())
  If r <> #HWB_DONE : ProcedureReturn r : EndIf
  hwb_kindNow = #HWK_FLUSH
  hwb_Arm()
  ProcedureReturn hwb_One(FsLooseSync())
EndProcedure

Procedure.i hwb_Do(op.i, a.i, b.i)
  Select op
    Case #HWB_OPEN   : ProcedureReturn hwb_DoOpen()
    Case #HWB_READ   : ProcedureReturn hwb_DoRead(a, b)
    Case #HWB_LIST   : ProcedureReturn hwb_DoList()
    Case #HWB_NEXT   : ProcedureReturn hwb_DoNext()
    Case #HWB_REMOVE : ProcedureReturn hwb_DoRemove(a)
    Case #HWB_RENAME : ProcedureReturn hwb_DoRename()
    Case #HWB_MKDIR  : ProcedureReturn hwb_DoMkdir()
    Case #HWB_BEGIN  : ProcedureReturn hwb_DoBegin(a)
    Case #HWB_WRITE  : ProcedureReturn hwb_DoWrite(a)
    Case #HWB_COMMIT : ProcedureReturn hwb_DoCommit()
    Case #HWB_FREE   : ProcedureReturn hwb_Free()
    Case #HWB_CHECK  : ProcedureReturn hwb_DoCheck(a, b)
    Case #HWB_SYNC   : ProcedureReturn hwb_DoSync()
  EndSelect
  ProcedureReturn hwb_No("the files were asked for something they do not know, which is a defect worth reporting")
EndProcedure

; The step is over, and on the medium: the answer and the counts.
Procedure hwb_StepOver()
  Define us.i, i.i, k.i
  gHwbHalf = 0
  gHwbAns[6] = gHwbAns[6] + gStorageLost
  gStorageLost = 0
  If gStorageLate <> 0
    ; What had been left with the medium failed for good. The filesystem knows.
    gStorageLate = 0
    hwb_storePartition = 0
    If gHwbAns[0] <> #HWB_FAILED
      gHwbAns[0] = #HWB_FAILED
      gHwbAns[1] = #HW_FILE_IO
      gHwbAns[2] = gStorageLateText
      If gHwbAns[2] = 0 : gHwbAns[2] = "the medium took what was written and then failed at it, so it was given up. Check the volume on a computer" : EndIf
    EndIf
  EndIf
  StorageLooseMark(FsLoosePartition())
  If hwb_besideNow = 0 : ProcedureReturn : EndIf
  us = gHwbAns[6] * 1000000 / TickHz()
  gHwbSteps = gHwbSteps + 1
  If us > gHwbLongest : gHwbLongest = us : gHwbLongestOp = hwb_kindNow : EndIf
  gHwbKindSteps[hwb_kindNow] = gHwbKindSteps[hwb_kindNow] + 1
  If us > gHwbKindLongest[hwb_kindNow] : gHwbKindLongest[hwb_kindNow] = us : EndIf
  If us > #HWB_TARGET_US
    gHwbOver = gHwbOver + 1
    gHwbKindOver[hwb_kindNow] = gHwbKindOver[hwb_kindNow] + 1
  EndIf
  If us <= gHwbWorst[#HWB_WORST_WORDS + 1] : ProcedureReturn : EndIf
  k = #HWB_WORST_WORDS
  If us > gHwbWorst[1]
    For i = 0 To #HWB_WORST_WORDS - 1 : gHwbWorst[k + i] = gHwbWorst[i] : Next
    k = 0
  EndIf
  gHwbWorst[k] = hwb_kindNow
  gHwbWorst[k + 1] = us
  gHwbWorst[k + 2] = hwb_bytesNow
  gHwbWorst[k + 3] = hwb_ioNow * 1000000 / TickHz()
  gHwbWorst[k + 4] = gHwbWhere
  gHwbWorst[k + 5] = gHwbWhereOp
EndProcedure
; At a later door, while gHwbHalf is set: a look at what the medium has been left with. 1 there is some still.
Procedure.i HwFileBesideMore()
  Define t0.i, more.i, us.i
  t0 = Ticks()
  gStorageIoTicks = 0
  more = StorageLook(0, #HWB_LOOK_US)
  hwb_ioNow = hwb_ioNow + gStorageIoTicks
  gHwbAns[6] = gHwbAns[6] + Ticks() - t0
  If more <> 0 : ProcedureReturn 1 : EndIf
  us = (Ticks() - hwb_from) * 1000000 / TickHz()
  If us > gHwbLeftLongest : gHwbLeftLongest = us : gHwbLeftKind = hwb_kindNow : EndIf
  hwb_StepOver()
  ProcedureReturn 0
EndProcedure

; ONE STEP. Between two calls of whoever uses the files on this core, whose file, listing and last error are as
; they were when it comes back. With gHwbHalf set behind it the answer is not there yet: HwFileBesideMore until it is 0.
Procedure HwFileBesideStep(op.i, a.i, b.i, beside.i)
  Define open.i, cont.i, err.i, text.i, t0.i, more.i, links.i
  t0 = Ticks()
  If gHwbHalf <> 0
    StorageLookAll()                    ; somebody has gone away in the middle of one
    gHwbHalf = 0
  EndIf
  gStorageLate = 0 : gStorageLateText = 0
  gStorageIoTicks = 0
  hwb_beside = beside
  open = gHwFileOpen
  ; The seam's word stays up behind a write of another file, which closes the driver's: both have to say so.
  hwb_progOpen = Bool(open <> 0 And FsIsOpen() <> 0)
  cont = gHwFileReadCont : err = gHwFileErr : text = gHwFileFsText
  hwb_progPartition = FsMountedPartition()
  hwb_progIs = 0
  If hwb_progOpen <> 0 : hwb_progIs = FsFileIs() : EndIf
  hwb_progListing = Bool(beside <> 0 And FsListing() <> 0)
  hwb_progListingIs = FsListingIs()
  FsCursorKeep(@hwb_prog[0])
  FsCursorNone()
  gHwFileOpen = 0 : gHwFileErr = #HW_FILE_OK : gHwFileFsText = 0
  gHwbAns[4] = 0
  gHwbIn = 1
  If gHwbTicket <> hwb_ticket : hwb_ticket = gHwbTicket : hwb_phase = 0 : EndIf
  hwb_kindNow = #HWK_FIND
  If op = #HWB_READ : hwb_kindNow = #HWK_READ : EndIf
  If op = #HWB_NEXT : hwb_kindNow = #HWK_LIST : EndIf

  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  links = ext_linksClosed : ext_linksClosed = 0           ; that is the program's limit and not the console's
  CompilerEndIf
  gHwbAns[0] = hwb_Do(op, a, b)
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ext_linksClosed = links
  CompilerEndIf

  gStorageBehind = 0
  gHwbAns[1] = gHwFileErr
  gHwbAns[2] = HwFileErrorText()        ; a literal of the monitor's, so either core may read it
  FsCursorBack(@hwb_prog[0])
  gHwFileOpen = open
  gHwFileReadCont = cont : gHwFileErr = err : gHwFileFsText = text
  more = StorageLook(#HWB_PATIENCE_US, #HWB_PATIENCE_US)
  gHwbIn = 0
  hwb_from = t0
  hwb_besideNow = beside
  hwb_bytesNow = gHwbAns[4]
  If hwb_kindNow = #HWK_DATA : hwb_bytesNow = a : EndIf
  hwb_ioNow = gStorageIoTicks
  gStorageLost = 0
  gHwbAns[6] = Ticks() - t0
  If more = 0
    hwb_StepOver()
    ProcedureReturn
  EndIf
  gHwbHalf = 1
  gHwbLeft = gHwbLeft + 1
  StorageLooseMark(1)                   ; a restart waits for it
EndProcedure
Procedure.i HwFileBesideKind(kind.i)
  Select kind
    Case #HWK_FIND  : ProcedureReturn "finding a file or folder"
    Case #HWK_READ  : ProcedureReturn "reading"
    Case #HWK_LIST  : ProcedureReturn "listing"
    Case #HWK_DATA  : ProcedureReturn "writing data"
    Case #HWK_BACK  : ProcedureReturn "reading back what was written"
    Case #HWK_MARK  : ProcedureReturn "marking the volume"
    Case #HWK_COUNT : ProcedureReturn "the free count"
    Case #HWK_CLAIM : ProcedureReturn "claiming clusters"
    Case #HWK_FLUSH : ProcedureReturn "flushing the device"
    Case #HWK_ENTRY : ProcedureReturn "changing a folder"
    Case #HWK_FREE  : ProcedureReturn "giving back clusters"
    Case #HWK_WHOLE : ProcedureReturn "a whole change, on exFAT"
    Case #HWK_MOUNT : ProcedureReturn "mounting a partition"
  EndSelect
  ProcedureReturn "nothing"
EndProcedure
Procedure HwFileBesideCountsZero()
  Define i.i
  gHwbSteps = 0 : gHwbLongest = 0 : gHwbLongestOp = 0 : gHwbOver = 0
  gHwbLeft = 0 : gHwbLeftLongest = 0 : gHwbLeftKind = 0
  For i = 0 To 2 * #HWB_WORST_WORDS - 1 : gHwbWorst[i] = 0 : Next
  For i = 0 To #HWK_KINDS - 1
    gHwbKindSteps[i] = 0 : gHwbKindLongest[i] = 0 : gHwbKindOver[i] = 0
  Next
EndProcedure

; Nobody is beside this core any more: what a cut-off write or removal has left goes back, and nothing of
; the other user's is remembered. From SvcFileHReset, when a program is entered and when it has ended.
Procedure HwFileBesideEnd()
  If StorageElsewhere() <> 0 : ProcedureReturn : EndIf
  StorageLookAll()
  gHwbHalf = 0
  hwb_kind = 0
  hwb_storePartition = 0
  If FsLoosePartition() = 0 Or gHwFileMounted = 0 : ProcedureReturn : EndIf
  hwfile_StampOf(@gHwbStamp[0])
  ; As long as it takes. Every step gives back a cluster at least or is one of the few behind that, a chain that runs in a
  ; circle ends at its first cluster that is free again, and a failure ends it: so this ends with the chain. The board feeds
  ; its watchdog at every read and write of the medium.
  Repeat
    HwFileBesideStep(#HWB_FREE, 0, 0, 0)
  Until gHwbAns[0] < #HWB_AGAIN
EndProcedure

; Before a restart (StorageSettle): the same from either core, for `ms` at most. A program that comes to no door is waited for
; half a second.
Declare.i hwa_Settle(ms.i)
Procedure HwFileBesideSettle(ms.i)
  Define t0.i
  If StorageElsewhere() <> 0
    hwa_Settle(ms)
    ProcedureReturn
  EndIf
  If gHwbIn = 0 And gStorageIo = 0 : StorageLookAll() : EndIf
  If FsLoosePartition() = 0 Or gHwbIn <> 0 Or gStorageIo <> 0 Or StorageWriting() <> 0 : ProcedureReturn : EndIf
  hwfile_StampOf(@gHwbStamp[0])
  t0 = Ticks()
  Repeat
    HwFileBesideStep(#HWB_FREE, 0, 0, 0)
  Until gHwbAns[0] < #HWB_AGAIN Or (Ticks() - t0) * 1000 / TickHz() > ms
EndProcedure

; ----------------------------------------------------------------------
;  ON THE CORE THAT ASKS. gHwbCross takes one step over and waits for its answer: 1, or 0 when there is none,
;  with the error and its sentence set. On the medium's own core a step is a call.
; ----------------------------------------------------------------------
Procedure.i HwFileBesideNobody(op.i, a.i, b.i)
  gHwFileAwayErr = #HW_FILE_IO
  gHwFileAwayText = "nobody carries requests to the core that has the storage medium"
  ProcedureReturn 0
EndProcedure
Global *gHwbCross = @HwFileBesideNobody

Procedure.i hwa_Settle(ms.i)
  Define t0.i
  If StorageUnfinished() = 0 : ProcedureReturn 1 : EndIf
  hwfile_StampOf(@gHwbStamp[0])
  gHwbWaitMs = 500
  t0 = Ticks()
  Repeat
    If gHwbCross(#HWB_FREE, 0, 0) = 0 : Break : EndIf
  Until gHwbAns[0] < #HWB_AGAIN Or (Ticks() - t0) * 1000 / TickHz() > ms
  gHwbWaitMs = 0
  ProcedureReturn 1
EndProcedure

Global hwa_open.i, hwa_size.i
; What was read last, so that a command that takes a file in small pieces asks once for many of them.
Global hwa_aheadAt.i, hwa_aheadBytes.i
Global Dim hwa_ahead.i[#HWB_DATA_BYTES / 8 + 2]
Global hwa_at.i, hwa_bytes.i, hwa_state.i    ; the listing's part that is here: where in it, how long, and what follows
Global hwa_dir.i, hwa_dirBytes.i, hwa_nameAt.i
Global Dim hwa_part.i[#HWB_DATA_BYTES / 8 + 2]

Procedure hwa_Say(err.i, *sentence)
  If StorageElsewhere() <> 0
    gHwFileAwayErr = err : gHwFileAwayText = *sentence
  Else
    gHwFileErr = err : gHwFileFsText = *sentence
  EndIf
EndProcedure
Procedure.i hwa_Ask(op.i, a.i, b.i)
  Define moved.i
  gHwbTicket = gHwbTicket + 1
  hwfile_StampOf(@gHwbStamp[0])
  Repeat
    If StorageElsewhere() <> 0
      If gHwbCross(op, a, b) = 0 : ProcedureReturn 0 : EndIf
    Else
      HwFileBesideStep(op, a, b, 0)
    EndIf
    If gHwbAns[0] = #HWB_MOVED
      moved = moved + 1
      If moved > 8
        hwa_Say(#HW_FILE_IO, "the program goes from one partition to another all the time, and the one this path names is never there for long enough")
        ProcedureReturn 0
      EndIf
    EndIf
  Until gHwbAns[0] < #HWB_AGAIN
  hwa_Say(gHwbAns[1], gHwbAns[2])
  ProcedureReturn gHwbAns[0]
EndProcedure
Procedure.i hwa_Path(*dst, *path)
  Define i.i
  If *path <> 0
    While i < 1023 And PeekA(*path + i) <> 0 : i = i + 1 : Wend
  EndIf
  If *path = 0 Or i >= 1023
    hwa_Say(#HW_FILE_BADNAME, "that name is not one this medium can express: a path is at most 1022 bytes")
    ProcedureReturn 0
  EndIf
  hwb_CopyPath(*dst, *path)
  ProcedureReturn 1
EndProcedure
; A change on FAT is ended: what it has set free goes back, and the volume is marked as it was. The change itself is made, so a
; failure here is not the command's: it is ended at the next change, or the volume stays marked until it is checked.
Procedure hwa_GiveBack()
  Define err.i, text.i
  err = HwFileLastError()
  If StorageElsewhere() <> 0 : text = gHwFileAwayText : Else : text = gHwFileFsText : EndIf
  hwa_Ask(#HWB_FREE, 0, 0)
  hwa_Say(err, text)
EndProcedure

; A WHOLE FILE IN PIECES: Begin with its length, Part as often as it takes, and End, which gives the name its new
; content in one write. Until End the file is what it was; Drop leaves it so. 1, or 0 with HwFileErrorText.
Procedure HwFileStoreDrop()
  hwa_GiveBack()
EndProcedure
Global hwa_sentCrc.i                    ; of the bytes as they went over: what they came from may change meanwhile
Procedure.i HwFileStoreBegin(*path, total.i)
  hwa_sentCrc = $FFFFFFFF
  If hwa_Path(@gHwbPath[0], *path) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn hwa_Ask(#HWB_BEGIN, total, 0)
EndProcedure
; HOW MUCH IN THE NEXT STEP. What a piece took says what this medium does in that time. Over the target the next one is
; as much smaller, at once; under three quarters of it eight times running, a page more. It goes by what the program lost: what
; the medium did while the program went on is no reason for small pieces, of which a stick needs longer for the same bytes.
Global hwa_piece.i = #HWB_PIECE_FIRST
Global hwa_easy.i
Procedure hwa_SizeNext(part.i, us.i)
  If us > #HWB_TARGET_US
    hwa_easy = 0
    part = part * #HWB_TARGET_US / us / #HWB_PIECE_LEAST * #HWB_PIECE_LEAST
    If part < #HWB_PIECE_LEAST : part = #HWB_PIECE_LEAST : EndIf
    If part < hwa_piece : hwa_piece = part : EndIf
  ElseIf part >= hwa_piece And us * 4 < #HWB_TARGET_US * 3
    hwa_easy = hwa_easy + 1
    If hwa_easy >= 8
      hwa_easy = 0
      If hwa_piece < #HWB_WRITE_PIECE : hwa_piece = hwa_piece + #HWB_PIECE_LEAST : EndIf
    EndIf
  EndIf
EndProcedure
Procedure.i HwFileStorePart(src.i, n.i)
  Define at.i, part.i
  While at < n
    part = n - at
    ; At the prompt nobody waits for a refresh.
    If StorageElsewhere() <> 0
      If part > hwa_piece : part = hwa_piece : EndIf
    ElseIf part > #HWB_WRITE_PIECE
      part = #HWB_WRITE_PIECE
    EndIf
    hwb_CopyBytes(@gHwbData[0], src + at, part)
    hwa_sentCrc = Crc32Part(hwa_sentCrc, @gHwbData[0], part)
    If hwa_Ask(#HWB_WRITE, part, 0) = 0 : ProcedureReturn 0 : EndIf
    If StorageElsewhere() <> 0 : hwa_SizeNext(part, gHwbAns[6] * 1000000 / TickHz()) : EndIf
    at = at + part
  Wend
  ProcedureReturn 1
EndProcedure
; What is on the medium of it, read back: BackBegin, then Back until all of it has been looked at, one step each time and
; the answer how many bytes that was, 0 when it could not be read. BackIs says whether it had the CRC-32 `want`.
Global hwa_backAt.i, hwa_backCrc.i
Procedure HwFileStoreBackBegin()
  hwa_backAt = 0
  hwa_backCrc = $FFFFFFFF
EndProcedure
Procedure.i HwFileStoreBack()
  If hwa_Ask(#HWB_CHECK, hwa_backAt, #HWB_DATA_BYTES) = 0 : ProcedureReturn 0 : EndIf
  If gHwbAns[4] > 0
    hwa_backCrc = Crc32Part(hwa_backCrc, @gHwbData[0], gHwbAns[4])
    hwa_backAt = hwa_backAt + gHwbAns[4]
  EndIf
  ProcedureReturn gHwbAns[4]
EndProcedure
Procedure.i HwFileStoreBackIs(want.i)
  ProcedureReturn Bool(((hwa_backCrc ! $FFFFFFFF) & $FFFFFFFF) = (want & $FFFFFFFF))
EndProcedure
; The new content is the file's. HwFileStoreDrop gives back what the old one had, and the answer need not wait for that.
Procedure.i HwFileStoreSync()
  ProcedureReturn hwa_Ask(#HWB_SYNC, 0, 0)
EndProcedure
Procedure.i HwFileStoreEnd()
  ProcedureReturn hwa_Ask(#HWB_COMMIT, 0, 0)
EndProcedure

Procedure.i hwa_Next()
  Define *p, k.i
  Repeat
    If hwa_at < hwa_bytes
      *p = @hwa_part[0] + hwa_at
      hwa_dir = PeekA(*p)
      hwa_dirBytes = 0
      For k = 7 To 0 Step -1 : hwa_dirBytes = (hwa_dirBytes << 8) | PeekA(*p + 1 + k) : Next
      hwa_nameAt = *p + 9
      k = 0
      While PeekA(hwa_nameAt + k) <> 0 : k = k + 1 : Wend
      hwa_at = hwa_at + 10 + k
      ProcedureReturn 1
    EndIf
    If hwa_state = 1 : ProcedureReturn 0 : EndIf
    If hwa_state < 0 : ProcedureReturn -1 : EndIf
    If hwa_Ask(#HWB_NEXT, 0, 0) = 0
      hwa_state = -1
      ProcedureReturn -1
    EndIf
    hwa_bytes = gHwbAns[4]
    hwa_state = gHwbAns[5]
    hwa_at = 0
    hwb_CopyBytes(@hwa_part[0], @gHwbData[0], hwa_bytes)
  ForEver
EndProcedure

; The seam's calls on a core that has not the medium (hwfile.pbi, gHwFileAway).
Procedure.i HwFileBesideAsk(op.i, a.i, b.i, n.i)
  Define at.i, got.i, part.i
  Select op
    Case #HWF_ASK_OPEN
      hwa_open = 0
      If hwa_Path(@gHwbPath[0], a) = 0 : ProcedureReturn 0 : EndIf
      If hwa_Ask(#HWB_OPEN, 0, 0) = 0 : ProcedureReturn 0 : EndIf
      hwa_open = 1
      hwa_size = gHwbAns[3]
      hwa_aheadBytes = 0
      ProcedureReturn 1
    Case #HWF_ASK_SIZE
      If hwa_open = 0 : ProcedureReturn 0 : EndIf
      ProcedureReturn hwa_size
    Case #HWF_ASK_CLOSE
      hwa_open = 0
      ProcedureReturn 0
    Case #HWF_ASK_READ
      If hwa_open = 0
        hwa_Say(#HW_FILE_NOTOPEN, "no file was open when one was read from, which is a fault in this monitor and not in the medium")
        ProcedureReturn -1
      EndIf
      If n > hwa_size - a : n = hwa_size - a : EndIf
      While at < n
        If a + at < hwa_aheadAt Or a + at >= hwa_aheadAt + hwa_aheadBytes
          hwa_aheadBytes = 0
          part = hwa_size - a - at
          If part > #HWB_DATA_BYTES : part = #HWB_DATA_BYTES : EndIf
          If hwa_Ask(#HWB_READ, a + at, part) = 0
            hwa_open = 0
            ProcedureReturn -1
          EndIf
          got = gHwbAns[4]
          If got <= 0 : Break : EndIf
          hwb_CopyBytes(@hwa_ahead[0], @gHwbData[0], got)
          hwa_aheadAt = a + at
          hwa_aheadBytes = got
        EndIf
        got = hwa_aheadAt + hwa_aheadBytes - a - at
        If got > n - at : got = n - at : EndIf
        hwb_CopyBytes(b + at, @hwa_ahead[0] + a + at - hwa_aheadAt, got)
        at = at + got
      Wend
      ProcedureReturn at
    Case #HWF_ASK_WRITE
      If HwFileStoreBegin(a, n) = 0
        HwFileStoreDrop()
        ProcedureReturn 0
      EndIf
      got = HwFileStorePart(b, n)
      If got <> 0
        HwFileStoreBackBegin()
        While got <> 0 And hwa_backAt < n
          If HwFileStoreBack() <= 0 : got = 0 : EndIf
        Wend
        If got <> 0 And HwFileStoreBackIs(hwa_sentCrc ! $FFFFFFFF) = 0
          got = 0
          hwa_Say(#HW_FILE_IO, "what was written does not read back as it was, so the file was not changed. The medium may be failing")
        EndIf
      EndIf
      If got <> 0 : got = HwFileStoreEnd() : EndIf
      HwFileStoreDrop()
      ProcedureReturn got
    Case #HWF_ASK_REMOVE, #HWF_ASK_RMDIR
      If hwa_Path(@gHwbPath[0], a) = 0 : ProcedureReturn 0 : EndIf
      got = hwa_Ask(#HWB_REMOVE, Bool(op = #HWF_ASK_RMDIR), 0)
      hwa_GiveBack()
      ProcedureReturn got
    Case #HWF_ASK_RENAME
      If hwa_Path(@gHwbPath[0], a) = 0 : ProcedureReturn 0 : EndIf
      If hwa_Path(@gHwbPath2[0], b) = 0 : ProcedureReturn 0 : EndIf
      got = hwa_Ask(#HWB_RENAME, 0, 0)
      hwa_GiveBack()
      ProcedureReturn got
    Case #HWF_ASK_MKDIR
      If hwa_Path(@gHwbPath[0], a) = 0 : ProcedureReturn 0 : EndIf
      got = hwa_Ask(#HWB_MKDIR, 0, 0)
      hwa_GiveBack()
      ProcedureReturn got
    Case #HWF_ASK_LIST
      hwa_at = 0 : hwa_bytes = 0 : hwa_state = 1
      If a = 0 : a = "/" : EndIf
      If hwa_Path(@gHwbPath[0], a) = 0 : ProcedureReturn 0 : EndIf
      If hwa_Ask(#HWB_LIST, 0, 0) = 0 : ProcedureReturn 0 : EndIf
      hwa_state = 0
      ProcedureReturn 1
    Case #HWF_ASK_NEXT
      ProcedureReturn hwa_Next()
    Case #HWF_ASK_NAME
      While PeekA(hwa_nameAt + at) <> 0 : at = at + 1 : Wend
      If at = 0 Or at >= n : ProcedureReturn -1 : EndIf
      hwb_CopyPath(a, hwa_nameAt)
      ProcedureReturn at
    Case #HWF_ASK_ISDIR
      ProcedureReturn hwa_dir
    Case #HWF_ASK_DIRSIZE
      ProcedureReturn hwa_dirBytes
  EndSelect
  ProcedureReturn 0
EndProcedure
