; SPDX-License-Identifier: MIT
; Who has the boot medium, and with it the files, USB and the firmware's mailbox?
;
; One core, always. On most boards there is only one at work. Where the network lives
; on a core of its own while a program runs, these stay with the program's core: it may
; be in the middle of a file, and there is one open file, one sector buffer and one USB
; controller. The network's own needs for them - an incident to write down, a key to
; keep, the radio's firmware to load again - then wait until both are on one core
; again, and each place that waits says what it is waiting with.
;
; StorageElsewhere is 1 on a core that must not touch them. The board binds the answer;
; unbound it is 0.
Procedure.i StorageIsHere()
  ProcedureReturn 0
EndProcedure
Global *gStorageElsewhere = @StorageIsHere
Procedure StorageOwnerBind(*fn)
  *gStorageElsewhere = *fn
EndProcedure
Procedure.i StorageElsewhere()
  ProcedureReturn gStorageElsewhere()
EndProcedure

; IS A CHANGE OF THE MEDIUM IN PROGRESS? The file seam (Anvil/Storage/hwfile.pbi), which every
; file, folder and settings change of a program and of the prompt goes through, says so before
; it lets the block writer in, and takes it back when the volume is flushed or the change was
; refused. One core writes the word, the medium's owner, and any core may read it: `reset`
; beside a program does, to say what it cuts off.
Global gStorageWriting.i
Procedure StorageWriteMark(on.i)
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  AnvilStore(@gStorageWriting, on)
  CompilerElse
  gStorageWriting = on
  CompilerEndIf
EndProcedure
Procedure.i StorageWriting()
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  ProcedureReturn AnvilLoad(@gStorageWriting)
  CompilerElse
  ProcedureReturn gStorageWriting
  CompilerEndIf
EndProcedure
