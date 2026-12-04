; ======================================================================
;  programs_cmd.pbi - WHAT CAN BE RUN FROM THE MEDIUM, AND RUNNING IT BY NAME.
;
;  `programs` lists every payload container (a file whose first eight bytes
;  are "PMFBOOT" and a zero) in the root of partition 2, in each folder of
;  that root, and in the root of partition 1. With a single partition it
;  searches that partition and its immediate folders. Typing a unique listed name
;  at the prompt - the file name without .pmf, in any case - runs it exactly
;  as `boot <path>` would: the container's own load address, its SHA-256
;  proved before the jump, the deadman if one is armed.
;
;  A NAME ONLY RUNS WHEN NO COMMAND HAS IT. The dispatcher asks this file
;  last, from its unknown-command arm, so a program called `ls` can never
;  take the place of the command.
;
;  NOTHING HERE STARTS ANYTHING BY ITSELF. Starting a program at power-up is
;  the boot.file setting's job and stays a separate decision.
;
;  INCLUDE ORDER: after Anvil/Core/pmfboot.pbi (PmfBootFile) and after the
;  storage seam (HwDir*, HwFile*).
; ======================================================================

#PRG_MAX  = 32             ; verified containers in a listing
#PRG_PATH = 1024           ; same storage path capacity as boot and load
#PRG_DIRS = 24             ; directory names per batch
#PRG_CAND = 64             ; candidate headers per search

; A verified entry refers to the original directory path. No second name
; buffer can truncate a launch alias or disagree with the printed path.
; Pack paths into a byte pool. Reserving a 1 KiB slot per entry would
; move the monitor's end into the load addresses of existing guest PMFs.
#PRG_CAND_BYTES = 16384
#PRG_DIR_BYTES  = 2048
Global Dim gPrgPaths.a[#PRG_CAND_BYTES]
Global Dim gPrgCand.i[#PRG_CAND]
Global gPrgPathBytes.i
Global Dim gPrgCandSize.i[#PRG_CAND]
Global Dim gPrgIndex.i[#PRG_MAX]
Global gPrgCandN.i, gPrgCount.i, gPrgIncomplete.i
Global Dim gPrgFolders.a[#PRG_DIR_BYTES]
Global Dim gPrgDir.i[#PRG_DIRS]
Global gPrgFolderBytes.i
Global gPrgDirN.i, gPrgMoreDirs.i
Global Dim gPrgEnt.a[#PRG_PATH]
Global Dim gPrgHead.a[16]

; Copies the NUL-terminated text at *src onto dst + at; answers the new end, or -1 when it would not fit.
Procedure.i prg_Put(dst.i, at.i, cap.i, *src)
  Define i.i, c.i
  i = 0
  c = PeekA(*src)
  While c <> 0
    If at + i >= cap - 1
      ProcedureReturn -1
    EndIf
    PokeA(dst + at + i, c)
    i = i + 1
    c = PeekA(*src + i)
  Wend
  PokeA(dst + at + i, 0)
  ProcedureReturn at + i
EndProcedure

Procedure.i prg_Len(*s)
  Define i.i
  i = 0
  While PeekA(*s + i) <> 0
    i = i + 1
  Wend
  ProcedureReturn i
EndProcedure

Procedure.i prg_Lower(c.i)
  If c >= 65 And c <= 90
    ProcedureReturn c + 32
  EndIf
  ProcedureReturn c
EndProcedure

; 1 when the name ends in .pmf, in any case.
Procedure.i prg_EndsPmf(*s)
  Define n.i
  n = prg_Len(*s)
  If n < 5
    ProcedureReturn 0
  EndIf
  If PeekA(*s + n - 4) <> 46 : ProcedureReturn 0 : EndIf                  ; .
  If prg_Lower(PeekA(*s + n - 3)) <> 112 : ProcedureReturn 0 : EndIf      ; p
  If prg_Lower(PeekA(*s + n - 2)) <> 109 : ProcedureReturn 0 : EndIf      ; m
  If prg_Lower(PeekA(*s + n - 1)) <> 102 : ProcedureReturn 0 : EndIf      ; f
  ProcedureReturn 1
EndProcedure

; 1 when the file at *path begins "PMFBOOT" and a zero byte.
Procedure.i prg_IsContainer(*path)
  Define got.i, ok.i
  If HwFileOpen(*path) = 0
    ProcedureReturn -1
  EndIf
  got = HwFileReadAt(0, @gPrgHead[0], 8)
  HwFileClose()
  If got < 0 : ProcedureReturn -1 : EndIf
  If got <> 8
    ProcedureReturn 0
  EndIf
  ok = Bool(gPrgHead[0] = 80 And gPrgHead[1] = 77 And gPrgHead[2] = 70 And gPrgHead[3] = 66)   ; PMFB
  ok = ok & Bool(gPrgHead[4] = 79 And gPrgHead[5] = 79 And gPrgHead[6] = 84 And gPrgHead[7] = 0) ; OOT, 0
  ProcedureReturn ok
EndProcedure

Procedure.i prg_Matches(*name, length.i, *wanted, wantedLen.i)
  Define i.i
  If length <> wantedLen : ProcedureReturn 0 : EndIf
  For i = 0 To length - 1
    If prg_Lower(PeekA(*name + i)) <> prg_Lower(PeekA(*wanted + i))
      ProcedureReturn 0
    EndIf
  Next
  ProcedureReturn 1
EndProcedure

; The directory cursor and file reader share one storage engine. Collect
; full paths during enumeration and read the matching headers afterwards.
Procedure.i prg_ScanDir(*dir, keepDirs.i, *wanted, wantedLen.i, skipDirs.i)
  Define r.i, n.i, at.i, seenDirs.i, path.i, capacity.i
  If HwDirOpen(*dir) = 0 : ProcedureReturn 0 : EndIf
  Repeat
    r = HwDirNext()
    If r <> 1
      If r < 0 : gPrgIncomplete = 1 : EndIf
      Break
    EndIf
    n = HwDirNameUtf8(@gPrgEnt[0], #PRG_PATH)
    If n <= 0 Or n >= #PRG_PATH
      gPrgIncomplete = 1 : Continue
    EndIf
    gPrgEnt[n] = 0
    If gPrgEnt[0] = 46 : Continue : EndIf
    If HwDirIsDir() <> 0
      If keepDirs <> 0
        seenDirs = seenDirs + 1
        If seenDirs <= skipDirs : Continue : EndIf
        If gPrgMoreDirs = 0 And gPrgDirN < #PRG_DIRS And n + 1 <= #PRG_DIR_BYTES - gPrgFolderBytes
          gPrgDir[gPrgDirN] = @gPrgFolders[gPrgFolderBytes]
          prg_Put(gPrgDir[gPrgDirN], 0, n + 1, @gPrgEnt[0])
          gPrgFolderBytes = gPrgFolderBytes + n + 1
          gPrgDirN = gPrgDirN + 1
        Else
          gPrgMoreDirs = 1
        EndIf
      EndIf
      Continue
    EndIf
    If skipDirs <> 0 : Continue : EndIf
    If prg_EndsPmf(@gPrgEnt[0]) = 0 : Continue : EndIf
    If *wanted <> 0
      If prg_Matches(@gPrgEnt[0], n - 4, *wanted, wantedLen) = 0 : Continue : EndIf
    EndIf
    If gPrgCandN >= #PRG_CAND
      gPrgIncomplete = 1 : Continue
    EndIf
    capacity = #PRG_CAND_BYTES - gPrgPathBytes
    If capacity > #PRG_PATH : capacity = #PRG_PATH : EndIf
    If capacity < 2 : gPrgIncomplete = 1 : Continue : EndIf
    path = @gPrgPaths[gPrgPathBytes]
    at = prg_Put(path, 0, capacity, *dir)
    If at >= 0
      at = prg_Put(path, at, capacity, @gPrgEnt[0])
    EndIf
    If at < 0
      gPrgIncomplete = 1 : Continue
    EndIf
    gPrgCand[gPrgCandN] = path : gPrgPathBytes = gPrgPathBytes + at + 1
    gPrgCandSize[gPrgCandN] = HwDirSize()
    gPrgCandN = gPrgCandN + 1
  ForEver
  ProcedureReturn 1
EndProcedure

Procedure prg_Scan(*wanted, wantedLen.i)
  Define i.i, at.i, valid.i, second.i, root.i, skipped.i
  Define Dim folder.a[#PRG_PATH]
  gPrgCount = 0 : gPrgCandN = 0 : gPrgDirN = 0 : gPrgIncomplete = 0 : gPrgMoreDirs = 0
  gPrgPathBytes = 0 : gPrgFolderBytes = 0
  If HwStorageUp() = 0 : ProcedureReturn : EndIf
  root = "2:/"
  second = prg_ScanDir(root, 1, *wanted, wantedLen, 0)
  If second = 0
    root = "1:/"
    If prg_ScanDir(root, 1, *wanted, wantedLen, 0) = 0
      gPrgIncomplete = 1 : ProcedureReturn
    EndIf
  EndIf
  ; Opening a child consumes the root cursor. Reopen the root only when
  ; another batch exists, skipping directories already visited and never
  ; adding root files to the candidates twice.
  Repeat
    For i = 0 To gPrgDirN - 1
      at = prg_Put(@folder[0], 0, #PRG_PATH, root)
      at = prg_Put(@folder[0], at, #PRG_PATH, gPrgDir[i])
      If at >= 0 : at = prg_Put(@folder[0], at, #PRG_PATH, "/") : EndIf
      If at < 0
        gPrgIncomplete = 1
      ElseIf prg_ScanDir(@folder[0], 0, *wanted, wantedLen, 0) = 0
        gPrgIncomplete = 1
      EndIf
    Next
    If gPrgMoreDirs = 0 : Break : EndIf
    skipped = skipped + gPrgDirN : gPrgDirN = 0 : gPrgMoreDirs = 0 : gPrgFolderBytes = 0
    If prg_ScanDir(root, 1, *wanted, wantedLen, skipped) = 0
      gPrgIncomplete = 1 : Break
    EndIf
  ForEver
  If second <> 0
    If prg_ScanDir("1:/", 0, *wanted, wantedLen, 0) = 0 : gPrgIncomplete = 1 : EndIf
  EndIf
  For i = 0 To gPrgCandN - 1
    valid = prg_IsContainer(gPrgCand[i])
    If valid < 0
      gPrgIncomplete = 1
    ElseIf valid <> 0
      If gPrgCount >= #PRG_MAX
        gPrgIncomplete = 1 : Break
      EndIf
      gPrgIndex[gPrgCount] = i
      gPrgCount = gPrgCount + 1
    EndIf
  Next
EndProcedure

Procedure CmdPrograms()
  Define i.i, slot.i, path.i, start.i, endAt.i, k.i, width.i
  If RequireCap(#CAP_STORAGE, "programs", "this board has no block storage medium Anvil can read") = 0
    ProcedureReturn
  EndIf
  prg_Scan(0, 0)
  If gPrgCount = 0
    PrintN("No programs were found in the searched roots and program folders.")
  Else
    PrintN("Programs on the boot medium - type a name to run it:")
    For i = 0 To gPrgCount - 1
      slot = gPrgIndex[i] : path = gPrgCand[slot]
      endAt = prg_Len(path) - 4
      start = endAt
      While start > 0 And PeekA(path + start - 1) <> 47
        start = start - 1
      Wend
      Print("  ")
      For k = start To endAt - 1 : UartWrite(PeekA(path + k)) : Next
      width = endAt - start
      While width < 18 : Print(" ") : width = width + 1 : Wend
      PrintDec(gPrgCandSize[slot]) : Print(" bytes   ") : UartWriteStr(path) : PrintNl()
    Next
    PrintN("  A command of the same name wins. Use boot with the full path for duplicates.")
  EndIf
  If gPrgIncomplete <> 0 : PrintN("  Program search incomplete. Use boot with the full path for unlisted files.") : EndIf
EndProcedure

Procedure.i ProgramsTryRun()
  Define start.i, finish.i, i.i, path.i, c.i
  If #CAP_STORAGE = 0 Or gWordLen < 1 : ProcedureReturn 0 : EndIf
  ; The dispatcher consumes its first word (and can strip a width suffix).
  ; Use the original line so the exact name, including spaces and dots,
  ; reaches lookup. Built-in commands have already had first refusal.
  start = gWordAt : finish = start + prg_Len(@gLine[start])
  While finish > start
    c = gLine[finish - 1] & $FF
    If c <> 32 And c <> 9 : Break : EndIf
    finish = finish - 1
  Wend
  If gLine[start] = 34
    If finish - start < 3 Or gLine[finish - 1] <> 34 : ProcedureReturn 0 : EndIf
    start = start + 1 : finish = finish - 1
  EndIf
  If finish <= start : ProcedureReturn 0 : EndIf
  prg_Scan(@gLine[start], finish - start)
  If gPrgCount = 0
    If gPrgIncomplete = 0 : ProcedureReturn 0 : EndIf
    PrintN("The program search was incomplete. Use boot with the full path.") : ProcedureReturn 1
  EndIf
  If gPrgCount > 1 Or gPrgIncomplete <> 0
    If gPrgCount > 1
      PrintN("Multiple programs match that name. Use boot with the full path:")
    Else
      PrintN("The search was incomplete. Use boot with the full path:")
    EndIf
    For i = 0 To gPrgCount - 1
      Print("  boot ") : UartWrite(34) : UartWriteStr(gPrgCand[gPrgIndex[i]]) : UartWrite(34) : PrintNl()
    Next
    ProcedureReturn 1
  EndIf
  path = gPrgCand[gPrgIndex[0]]
  Print("Running ") : UartWriteStr(path) : PrintNl()
  PmfBootFile(path)
  ProcedureReturn 1
EndProcedure
