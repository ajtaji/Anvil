; SPDX-License-Identifier: MIT
; Who has the boot medium, and with it the files, USB and the firmware's mailbox?
;
; One core, always. On most boards there is only one at work. Where the network lives
; on a core of its own while a program runs, these stay with the program's core: it may
; be in the middle of a file, and there is one open file, one sector buffer and one USB
; controller. What the console asks of the files there is done by that same core, a step at a time
; between two calls of the program (Anvil/Storage/hwfile_beside.pbi). The network's own needs for them - an incident to write down, a key to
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
;
; gStorageChanges counts them. A reader that comes back after others were at work compares it.
Global gStorageWriting.i
Global gStorageChanges.i
Procedure StorageWriteMark(on.i)
  If on <> 0 : gStorageChanges = gStorageChanges + 1 : EndIf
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
; IS A CHANGE HALF DONE, WITH NOBODY AT IT JUST NOW? A long write or removal of a console's is done in steps
; (Anvil/Storage/hwfile_beside.pbi), and between two of them StorageWriting is 0 while the volume is marked as being
; changed. A restart cuts that off as well. StorageUnfinished asks for both; StorageSettle first gives the half
; done change back, where a board can, for so many milliseconds at most.
Global gStorageLoose.i
Procedure StorageLooseMark(on.i)
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  AnvilStore(@gStorageLoose, on)
  CompilerElse
  gStorageLoose = on
  CompilerEndIf
EndProcedure
Procedure.i StorageUnfinished()
  If StorageWriting() <> 0 : ProcedureReturn 1 : EndIf
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  ProcedureReturn Bool(AnvilLoad(@gStorageLoose) <> 0)
  CompilerElse
  ProcedureReturn Bool(gStorageLoose <> 0)
  CompilerEndIf
EndProcedure
Procedure StorageSettleNobody(ms.i)
EndProcedure
Global *gStorageSettle = @StorageSettleNobody
Procedure StorageSettle(ms.i)
  gStorageSettle(ms)
EndProcedure

; IS THE MEDIUM AT WORK THIS MOMENT? The filesystem leaves its own code only through the block reader, the writer and
; the flush, and the board's say so here. So what is asked of the files from inside any of them, by whatever
; way, is not begun (monDoorFile). One core reads and writes it.
Global gStorageIo.i
Global gStorageIoTicks.i, gStorageIoAt.i   ; how long it has been at work, for whoever sets that to 0
Procedure StorageIoMark(on.i)
  gStorageIo = on
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  If on <> 0
    gStorageIoAt = Ticks()
  Else
    gStorageIoTicks = gStorageIoTicks + Ticks() - gStorageIoAt
  EndIf
  CompilerEndIf
EndProcedure

; WHAT THE MEDIUM IS LEFT WITH. A medium may keep a write for a tenth of a second and more, now and then, and a console's step
; is not to hold a program up for that. While gStorageBehind is 1 the board's writer and flush may take a copy, answer 1
; and come back; StorageLook carries on what they took. Whatever is asked of the medium next, by whomever, waits until
; it is done, so nobody sees a medium on which it is not. gStorageLate is set when one of them failed for good; the
; filesystem has been told by then (FsLooseLate). gStorageLost: ticks that somebody else had to wait for them.
; A board that binds nothing waits for each write, as ever.
Global gStorageBehind.i
Global gStorageLate.i, gStorageLateText.i, gStorageLost.i    ; the text: why, in the board's words, or 0
Procedure.i StorageLookNobody(first.i, next_.i)
  ProcedureReturn 0
EndProcedure
Global *gStorageLook = @StorageLookNobody
; It stays `first` microseconds for something to happen and `next_` each time something has. 1: there is some left.
Procedure.i StorageLook(first.i, next_.i)
  ProcedureReturn gStorageLook(first, next_)
EndProcedure
Procedure StorageLookAll()
  While StorageLook(1000, 1000) <> 0 : Wend
EndProcedure
