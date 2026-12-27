; Filesystem dispatch for block-backed Anvil boards. FAT32 and exFAT remain
; independent format owners; this is the only layer allowed to select one.
;
; ======================================================================
;  VOLUMES AND THE PATH FORM
; ======================================================================
;  A medium can carry up to four MBR partitions, and each FAT32 or exFAT
;  one is a volume a path can reach. A path names its partition with a
;  one-digit prefix and a colon:
;
;      2:/exfat test/random-1MiB.bin      partition 2
;      2:hello.txt                        the same as 2:/hello.txt
;      KERNEL8.IMG                        no prefix: partition 1
;
;  The digit is the MBR slot, 1 to 4, counted the way U-Boot's "usb 0:N"
;  counts it; on a GPT disk it is the Nth Microsoft Basic Data entry, which
;  the exFAT driver resolves. A path with no prefix ALWAYS means partition
;  1 - the boot partition - and never "whichever was used last". A stateful
;  default would let `ls 2:/` quietly redirect a later `save KERNEL8.IMG`
;  onto a data partition; a stateless one cannot. The colon cannot appear
;  in a FAT or exFAT name, so the prefix never collides with a real file.
;
;  ONE VOLUME IS MOUNTED AT A TIME, because each driver keeps one volume's
;  state. A path on another partition unmounts the current one cleanly and
;  mounts its own before the operation; a file left open refuses the switch
;  rather than having its volume taken away underneath it. Mounting a
;  journaled volume can replay a committed transaction.
;
;  BOTH FORMATS TAKE THE SAME PATHS. Since 2026-09-17 a FAT32 volume has
;  folders at any depth, long names, mkdir, rmdir and rename exactly as an
;  exFAT volume does (forum 898); until then it was root-only and 8.3-only
;  and this layer refused the rest with volume errors 3 and 4. Those two
;  numbers stay defined, and their sentences stay, so a caller written
;  against the old refusal still reads a meaningful text - nothing raises
;  them any more.
;
;  TIMESTAMPS come from the caller through FsSetTimestamp, once per change;
;  this layer and both drivers have no clock of their own (forum 911).
; ======================================================================
#FS_NONE = 0
#FS_FAT = 1
#FS_EXFAT = 2
#FS_FACADE = 3                  ; error kind only: this layer refused
#FS_JOURNAL = 4
#FS_EXT = 5                     ; ext2, ext3, ext4: read only

CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
XIncludeFile "Anvil/Storage/journal_fs.pbi"
Global fs_journalCapacity.i,fs_journalWriter.i
CompilerEndIf

; A board that wants to read what a Linux computer wrote says so with
; `#ANVIL_LINUX_FS = 1` in front of this file.
CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
XIncludeFile "Anvil/Storage/ext4.pbi"
CompilerEndIf

#FS_MAX_PARTITION = 4
#FS_DEFAULT_PARTITION = 1

; Errors this layer raises itself. Reported through FsLastError() only
; when FsErrorKind() says #FS_FACADE, so they never collide with a
; driver's numbering.
#FS_E_PARTITION = 1             ; N: names a partition outside 1..4
#FS_E_CROSS_VOLUME = 2          ; rename between two partitions
#FS_E_FAT_SUBDIR = 3            ; RETIRED 2026-09-17: FAT has folders now
#FS_E_FAT_UNSUPPORTED = 4       ; RETIRED 2026-09-17: FAT has mkdir/rename now
#FS_E_BUSY = 5                  ; a file is open on the mounted volume
#FS_E_NO_READER = 6             ; no block reader installed
#FS_E_ALLOCATION_UNSUPPORTED = 8 ; allocation ownership walk requires FAT32
#FS_E_MOUNT_HANDLE = 9          ; stale or foreign staged mount handle
#FS_E_TABLE_READ = 7            ; sector 0 would not read
#FS_E_STEPS = 10                ; a change in steps, on a volume that has none

Global fs_kind.i
Global fs_error.i
Global fs_errorKind.i
Global fs_partition.i           ; the partition fs_kind describes, 0 none
Global fs_pathPartition.i       ; set by fs_SplitPath
Global fs_rest.i                ; the path after its prefix and separators
Global *fs_reader
Global *fs_writer
Global *fs_flusher
Global fs_mountHandle.i
Global fs_mountNext.i
Global fs_mountDriver.i
Global fs_mountTarget.i
Global fs_mountPhase.i
Global fs_mountRunning.i

Procedure.i FsMountPending()
  ProcedureReturn Bool(fs_mountHandle<>0 Or fs_mountRunning<>0 Or ExFatMountPending()<>0)
EndProcedure

; THE BLOCK-RANGE SEAM. Reader(lba, count, *buf) and Writer(lba, count,
; *buf) move count 512-byte blocks per call, at any buffer address, and
; answer 1 or 0. Until 2026-09-17 they moved one block per call, and that
; shape set the speed of both filesystems (forum 895). The setters were
; renamed with the contract: an indirect call's arity is not checked, so a
; one-block procedure left installed under the old name would have been
; called with its buffer where its count belongs.
Procedure FsSetRangeReader(address.i)
  ; Rebinding cancels a driver's unpublished mount. Do not leave the facade
  ; claiming that its previous partition is still mounted afterward.
  If FsMountPending()<>0 : fs_mountHandle=0 : fs_mountDriver=0 : fs_kind=#FS_NONE : fs_partition=0 : EndIf
  *fs_reader = address
  FatSetRangeReader(address)
  ExFatSetRangeReader(address)
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ExtSetRangeReader(address)
  CompilerEndIf
EndProcedure

Procedure FsSetRangeWriter(address.i)
  *fs_writer = address
  FatSetRangeWriter(address)
  ExFatSetRangeWriter(address)
EndProcedure

CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
Procedure FsSetJournalDevice(capacity.i,writer.i)
 fs_journalCapacity=capacity : fs_journalWriter=writer
EndProcedure

Procedure.i fs_TryJournal(partition.i)
 Protected flusher.i
 If fs_journalWriter<>0 : flusher=*fs_flusher : EndIf
 ProcedureReturn JfTryMount(partition,fs_journalCapacity,*fs_reader,fs_journalWriter,flusher)
EndProcedure
CompilerEndIf

Procedure FsSetBlockFlusher(address.i)
  *fs_flusher = address
  FatSetBlockFlusher(address)
  ExFatSetBlockFlusher(address)
EndProcedure

; ----------------------------------------------------------------------
;  FsSetTimestamp - the time every entry created or changed from now on
;  carries, on both formats.
;
;    date, time   the packed FAT words: date = ((year - 1980) << 9) |
;                 (month << 5) | day, time = (hour << 11) | (minute << 5)
;                 | (second / 2), in LOCAL time
;    hundredths   0..199: the 10-millisecond part, odd second included
;    utcOffset    seconds east of UTC that local time is at
;    valid        1 when the time really is known. 0 stores the format's
;                 first instant, 1980-01-01 00:00:00, and on exFAT marks
;                 the zone field not valid
;
;  WHICH FIELDS: FAT32 - DIR_CrtDate/Time/TimeTenth and the LstAccDate on
;  creation, DIR_WrtDate/Time and LstAccDate on every write. exFAT - the
;  Create, LastModified and LastAccessed timestamps, their 10 ms fields and
;  UtcOffset fields on creation; LastModified and LastAccessed on every
;  write. A rename keeps the times the entry had.
; ----------------------------------------------------------------------
Procedure FsSetTimestamp(date.i, time.i, hundredths.i, utcOffset.i, valid.i)
  Define quarter.i
  If valid = 0 Or FatSetTimestamp(date, time) = 0
    FatSetTimestamp($0021, 0)
    FatSetTimestampHundredths(0)
    ExFatSetTimestamp($0021, 0, 0, 0)
    ProcedureReturn
  EndIf
  If FatSetTimestampHundredths(hundredths) = 0
    FatSetTimestampHundredths(0)
    hundredths = 0
  EndIf
  ; exFAT 7.4.10: bit 7 OffsetValid, bits 6-0 a signed count of 15-minute
  ; steps, -48 to +56.
  quarter = utcOffset / 900
  If quarter < -48 Or quarter > 56
    ExFatSetTimestamp(date, time, hundredths, 0)
  Else
    ExFatSetTimestamp(date, time, hundredths, $80 | (quarter & $7F))
  EndIf
EndProcedure

Procedure.i fs_Fail(code.i)
  fs_error = code
  fs_errorKind = #FS_FACADE
  ProcedureReturn 0
EndProcedure

; Every public operation starts here, so a failure is always reported by
; whichever layer produced THIS failure and never by a stale earlier one.
Procedure fs_Begin()
  fs_error = 0
  fs_errorKind = #FS_NONE
EndProcedure

CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
; The FAT driver has just refused the partition. 1 when it is a Linux volume,
; mounted or refused by its own driver; 0 when it is none and the FAT
; driver's reason stands.
Procedure.i fs_TryLinux(partition.i)
  If FatLastError() = #FAT_ERR_READ_FAIL
    ProcedureReturn 0
  EndIf
  If ExtMount(partition) <> 0
    fs_kind = #FS_EXT
    ProcedureReturn 1
  EndIf
  Select ExtLastError()
    Case #EXT_E_NOT_EXT, #EXT_E_NO_TABLE, #EXT_E_PARTITION, #EXT_E_READ
      ProcedureReturn 0
  EndSelect
  fs_errorKind = #FS_EXT
  ProcedureReturn 1
EndProcedure
CompilerEndIf

Procedure.i fs_Mount(partition.i)
  fs_Begin()
  fs_kind = #FS_NONE
  fs_partition = 0
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  Define journalResult.i=fs_TryJournal(partition)
  If journalResult>0
   fs_kind=#FS_JOURNAL : fs_partition=partition
   ProcedureReturn 1
  ElseIf journalResult<0
   fs_errorKind=#FS_JOURNAL
   ProcedureReturn 0
  EndIf
  CompilerEndIf
  If ExFatMount(partition) <> 0
    fs_kind = #FS_EXFAT
    fs_partition = partition
    ProcedureReturn 1
  EndIf
  ; Only a positive "not exFAT" classification may fall through. Corrupt
  ; exFAT metadata is never reinterpreted as another filesystem.
  If ExFatLastError() <> #EXFAT_E_NOT_EXFAT And ExFatLastError() <> #EXFAT_E_NO_MBR
    fs_errorKind = #FS_EXFAT
    ProcedureReturn 0
  EndIf
  If FatMount(partition) <> 0
    fs_kind = #FS_FAT
    fs_partition = partition
    ProcedureReturn 1
  EndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_TryLinux(partition) <> 0
    If fs_kind = #FS_EXT : fs_partition = partition : EndIf
    ProcedureReturn Bool(fs_kind = #FS_EXT)
  EndIf
  CompilerEndIf
  fs_errorKind = #FS_FAT
  ProcedureReturn 0
EndProcedure

Procedure.i FsMount(partition.i)
  If FsMountPending()<>0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL
   If jfFile<>0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
   If JfFlush()=0 : fs_errorKind=#FS_JOURNAL : ProcedureReturn 0 : EndIf
   jfReset()
  EndIf
  CompilerEndIf
  ProcedureReturn fs_Mount(partition)
EndProcedure

Procedure.i FsIsOpen()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn Bool(jfFile<>0) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtIsOpen() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn exfat_open
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatIsOpen()
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i fs_Unmount()
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL
   If jfFile<>0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
   If JfFlush()=0 : fs_errorKind=#FS_JOURNAL : ProcedureReturn 0 : EndIf
   jfReset() : fs_kind=#FS_NONE : fs_partition=0
   ProcedureReturn 1
  EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ExtUnmount() : fs_kind = #FS_NONE : fs_partition = 0 : ProcedureReturn 1 : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    If ExFatUnmount() = 0
      fs_errorKind = #FS_EXFAT
      ProcedureReturn 0
    EndIf
  ElseIf fs_kind = #FS_FAT
    FatClose()
    ; Only what was changed and not flushed yet can still be lost here.
    If fat_changeBegun <> 0
      If FatFlush() = 0
        fs_kind = #FS_NONE : fs_partition = 0
        fs_errorKind = #FS_FAT
        ProcedureReturn 0
      EndIf
    EndIf
  EndIf
  fs_kind = #FS_NONE
  fs_partition = 0
  ProcedureReturn 1
EndProcedure

Procedure.i FsUnmount()
  If FsMountPending()<>0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  ProcedureReturn fs_Unmount()
EndProcedure

; Make `partition` the mounted volume. 1, or 0 with the reason recorded.
;
; A VOLUME THAT WILL NOT UNMOUNT CLEANLY IS STILL LEFT. ExFatUnmount fails
; only when a failed write left the volume marked dirty and it cannot be
; flushed - the writer is disarmed by then. The dirty mark is already on
; the medium, which is the truthful state: the next mount of that volume
; sees it and refuses to change anything. Refusing the switch for good
; would strand every other partition behind one failed write. So the volume
; is left and this returns 0 with that volume's reason, ONCE: the caller
; learns that what it wrote there did not all arrive, and asking again
; mounts the partition it wanted.
Procedure.i FsSelectPartition(partition.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  If partition < 1 Or partition > #FS_MAX_PARTITION
    ProcedureReturn fs_Fail(#FS_E_PARTITION)
  EndIf
  If fs_kind <> #FS_NONE And fs_partition = partition
    fs_Begin()
    ProcedureReturn 1
  EndIf
  If FsIsOpen() <> 0
    ProcedureReturn fs_Fail(#FS_E_BUSY)
  EndIf
  If *fs_reader = 0
    ProcedureReturn fs_Fail(#FS_E_NO_READER)
  EndIf
  If fs_kind <> #FS_NONE
    If FsUnmount()=0
      CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
      If fs_kind=#FS_JOURNAL : ProcedureReturn 0 : EndIf
      CompilerEndIf
      fs_kind = #FS_NONE
      fs_partition = 0
      ProcedureReturn 0
    EndIf
    fs_kind = #FS_NONE
    fs_partition = 0
  EndIf
  ProcedureReturn FsMount(partition)
EndProcedure

; Staged facade mount. Begin has no I/O; each Step owns one preparation,
; exFAT validation, or FAT fallback stage. A device callback is synchronous.
; The original synchronous entry points remain available when no job owns it.
Procedure.i FsMountBegin(partition.i)
  If FsMountPending()<>0 Or FsIsOpen()<>0 Or fs_mountNext=$7FFFFFFF : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  If partition<1 Or partition>#FS_MAX_PARTITION : ProcedureReturn fs_Fail(#FS_E_PARTITION) : EndIf
  If *fs_reader=0 : ProcedureReturn fs_Fail(#FS_E_NO_READER) : EndIf
  fs_Begin()
  fs_mountNext=fs_mountNext+1 : fs_mountHandle=fs_mountNext
  fs_mountTarget=partition : fs_mountDriver=0 : fs_mountPhase=0
  If fs_kind<>#FS_NONE And fs_partition=partition : fs_mountPhase=3 : EndIf
  ProcedureReturn fs_mountHandle
EndProcedure

Procedure.i FsMountCancel(handle.i)
  If handle<=0 Or handle<>fs_mountHandle : ProcedureReturn fs_Fail(#FS_E_MOUNT_HANDLE) : EndIf
  If fs_mountDriver<>0 : ExFatMountCancel(fs_mountDriver) : EndIf
  If fs_mountPhase=1 Or fs_mountPhase=2 Or fs_mountRunning<>0
    fs_kind=#FS_NONE : fs_partition=0
  EndIf
  fs_mountDriver=0 : fs_mountHandle=0 : fs_Begin()
  ProcedureReturn 1
EndProcedure

Procedure.i FsMountStep(handle.i)
  Define rc.i,kind.i
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  Define journalResult.i
  CompilerEndIf
  If fs_mountRunning<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn -1 : EndIf
  If handle<=0 Or handle<>fs_mountHandle : fs_Fail(#FS_E_MOUNT_HANDLE) : ProcedureReturn -1 : EndIf
  fs_Begin() : fs_mountRunning=1 : rc=0 : kind=#FS_NONE
  Select fs_mountPhase
    Case 0
      If fs_kind<>#FS_NONE
        If fs_Unmount()=0
          CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
          If fs_kind=#FS_JOURNAL
            fs_mountRunning=0 : fs_mountHandle=0
            ProcedureReturn -1
          EndIf
          CompilerEndIf
          rc=-1
        EndIf
      EndIf
      ; Cancellation from a provider callback must stop before starting a
      ; replacement driver job or the synchronous recovery fallback.
      If handle=fs_mountHandle
        If rc<0
          rc=fs_Mount(fs_mountTarget)
          If rc<>0 : kind=fs_kind : Else : rc=-1 : EndIf
        Else
          fs_kind=#FS_NONE : fs_partition=0
          CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
          journalResult=fs_TryJournal(fs_mountTarget)
          If journalResult>0
           rc=1 : kind=#FS_JOURNAL
          ElseIf journalResult<0
           rc=-1 : fs_errorKind=#FS_JOURNAL
          EndIf
          CompilerEndIf
          If rc=0 And handle=fs_mountHandle
            fs_mountDriver=ExFatMountBegin(fs_mountTarget)
            If fs_mountDriver=0
              fs_errorKind=#FS_EXFAT : rc=-1
            Else
              fs_mountPhase=1
            EndIf
          EndIf
        EndIf
      EndIf
    Case 1
      rc=ExFatMountStep(fs_mountDriver)
      If rc=1
        kind=#FS_EXFAT
      ElseIf rc<0
        If ExFatLastError()=#EXFAT_E_NOT_EXFAT Or ExFatLastError()=#EXFAT_E_NO_MBR
          fs_mountDriver=0 : fs_mountPhase=2 : rc=0
        Else
          fs_errorKind=#FS_EXFAT
        EndIf
      EndIf
    Case 2
      If FatMount(fs_mountTarget)<>0
        rc=1 : kind=#FS_FAT
      Else
        rc=-1 : fs_errorKind=#FS_FAT
        CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
        If fs_TryLinux(fs_mountTarget)<>0
          If fs_kind=#FS_EXT : rc=1 : kind=#FS_EXT : fs_errorKind=#FS_NONE : EndIf
        EndIf
        CompilerEndIf
      EndIf
    Case 3
      rc=1 : kind=fs_kind
  EndSelect
  fs_mountRunning=0
  If handle<>fs_mountHandle
    CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
    If kind=#FS_JOURNAL : jfReset() : EndIf
    CompilerEndIf
    fs_kind=#FS_NONE : fs_partition=0
    fs_Fail(#FS_E_MOUNT_HANDLE) : ProcedureReturn -1
  EndIf
  If rc<>0
    fs_mountHandle=0 : fs_mountDriver=0
    If rc>0
      fs_kind=kind : fs_partition=fs_mountTarget : fs_Begin()
    Else
      fs_kind=#FS_NONE : fs_partition=0
    EndIf
  EndIf
  ProcedureReturn rc
EndProcedure

; Split a path into its partition and the rest. Sets fs_pathPartition and
; fs_rest. A null path is the default partition's root. 0 for a prefix
; naming a partition that cannot exist.
Procedure.i fs_SplitPath(*path)
  Define c.i
  fs_pathPartition = #FS_DEFAULT_PARTITION
  fs_rest = *path
  If *path = 0
    ProcedureReturn 1
  EndIf
  c = PeekA(*path)
  If c >= 48 And c <= 57 And PeekA(*path + 1) = 58
    If c < 49 Or c > 48 + #FS_MAX_PARTITION
      ProcedureReturn fs_Fail(#FS_E_PARTITION)
    EndIf
    fs_pathPartition = c - 48
    fs_rest = *path + 2
  EndIf
  While PeekA(fs_rest) = 47 Or PeekA(fs_rest) = 92
    fs_rest = fs_rest + 1
  Wend
  ProcedureReturn 1
EndProcedure

; Split and mount. On success fs_rest is the in-volume path.
Procedure.i fs_Volume(*path)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  If fs_SplitPath(*path) = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn FsSelectPartition(fs_pathPartition)
EndProcedure


Procedure.i FsMountPathBegin(*path)
  If FsMountPending()<>0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  fs_Begin()
  If fs_SplitPath(*path)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn FsMountBegin(fs_pathPartition)
EndProcedure

Procedure.i FsOpen(*path)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfOpen(fs_rest) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtOpen(fs_rest) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatOpen(fs_rest)
  EndIf
  ProcedureReturn FatOpen(fs_rest)
EndProcedure

Procedure.i FsCreate(*path)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfCreate(fs_rest,#JF_FILE,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatCreate(fs_rest)
  EndIf
  ProcedureReturn FatCreate(fs_rest)
EndProcedure

Procedure.i FsRead(*dst, count.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn -1 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfRead(*dst,count) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRead(*dst, count) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatRead(*dst, count)
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatRead(*dst, count)
  EndIf
  ProcedureReturn -1
EndProcedure

Procedure.i FsWrite(*src, count.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn -1 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfWrite(*src,count,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ExtRefuseWrite() : ProcedureReturn -1 : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatWrite(*src, count)
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatWrite(*src, count)
  EndIf
  ProcedureReturn -1
EndProcedure

Procedure.i FsSeek(position.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfSeek(position) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtSeek(position) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatSeek(position)
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatSeek(position)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsTruncate(length.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfTruncate(length,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : fs_Begin() : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatTruncate(length)
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatTruncate(length)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsOverwrite(*src, length.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL
   fs_Begin()
   ProcedureReturn JfOverwrite(*src,length,*fs_writer)
  EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : fs_Begin() : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  fs_Begin()
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatReplace(*src, length)
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatReplace(*src, length)
  EndIf
  ProcedureReturn 0
EndProcedure

; Replace the contents of an existing, contiguous FAT32 file without leaving
; a file cursor open and without touching its FAT or directory entry. This is the
; only overwrite primitive suitable for boot control records: the caller
; supplies an exact 512-byte record (or another sector-aligned size), and the
; installed range writer receives precisely the file's extent. exFAT remains
; refused until it has the same fixed extent proof.
Procedure.i FsOverwriteFixed(*path, *src, length.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  Protected first.i
  Protected blocks.i
  Protected bytes.i
  Protected ok.i
  If *path = 0 Or *src = 0 Or length < 1 Or (length & 511) <> 0
    ProcedureReturn fs_Fail(#FS_E_ALLOCATION_UNSUPPORTED)
  EndIf
  If FsExtentOf(*path, @first, @blocks, @bytes) = 0
    ProcedureReturn 0
  EndIf
  ; FsExtentOf selects the filesystem named by the explicit path. Check the
  ; resulting kind after that selection so a prior FAT mount cannot authorize
  ; an exFAT path.
  If fs_kind <> #FS_FAT Or *fs_writer = 0
    ProcedureReturn fs_Fail(#FS_E_ALLOCATION_UNSUPPORTED)
  EndIf
  If bytes <> length Or blocks < (length / 512) Or blocks < 1
    ProcedureReturn fs_Fail(#FS_E_ALLOCATION_UNSUPPORTED)
  EndIf
  ; Only the logical file bytes are written. The final allocated cluster may
  ; be larger than the directory size and is deliberately left untouched.
  ok = fs_writer(first, length / 512, *src)
  ProcedureReturn Bool(ok = 1)
EndProcedure

Procedure FsClose()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : jfFile=0 : jfPosition=0 : ProcedureReturn : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ExtClose() : ProcedureReturn : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ExFatClose()
  ElseIf fs_kind = #FS_FAT
    FatClose()
  EndIf
EndProcedure

Procedure.i FsSize()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfSize() : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtSize() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatSize()
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatSize()
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsTell()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn jfPosition : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtTell() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatTell()
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatTell()
  EndIf
  ProcedureReturn 0
EndProcedure

; Which layer owns the last failure: #FS_FACADE, #FS_EXFAT or #FS_FAT.
Procedure.i FsErrorKind()
  If fs_errorKind <> #FS_NONE
    ProcedureReturn fs_errorKind
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn #FS_JOURNAL : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn #FS_EXT : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn #FS_EXFAT
  EndIf
  ProcedureReturn #FS_FAT
EndProcedure

; The numeric code, meaningful only together with FsErrorKind(). The two
; drivers number independently - FAT's 29 is "a directory" where exFAT's 29
; is "no writer" - so a caller asks the predicates below, never a number.
Procedure.i FsLastError()
  Define k.i
  k = FsErrorKind()
  If k = #FS_FACADE
    ProcedureReturn fs_error
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If k=#FS_JOURNAL : ProcedureReturn jfError : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If k = #FS_EXT : ProcedureReturn ExtLastError() : EndIf
  CompilerEndIf
  If k = #FS_EXFAT
    ProcedureReturn ExFatLastError()
  EndIf
  ProcedureReturn FatLastError()
EndProcedure

Procedure.i FsErrorIsNotFound()
  Define k.i
  k = FsErrorKind()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If k=#FS_JOURNAL : ProcedureReturn Bool(jfError=#JF_E_MISSING) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If k = #FS_EXT : ProcedureReturn Bool(ExtLastError() = #EXT_E_NOT_FOUND) : EndIf
  CompilerEndIf
  If k = #FS_EXFAT
    ProcedureReturn Bool(ExFatLastError() = #EXFAT_E_NOT_FOUND)
  EndIf
  If k = #FS_FAT
    ProcedureReturn Bool(FatLastError() = #FAT_ERR_NOTFOUND)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsErrorIsNoWriter()
  Define k.i
  k = FsErrorKind()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If k=#FS_JOURNAL : ProcedureReturn Bool(jfError=#JF_E_RO) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If k = #FS_EXT : ProcedureReturn Bool(ExtLastError() = #EXT_E_READ_ONLY) : EndIf
  CompilerEndIf
  If k = #FS_EXFAT
    ProcedureReturn Bool(ExFatLastError() = #EXFAT_E_NO_WRITER)
  EndIf
  If k = #FS_FAT
    ProcedureReturn Bool(FatLastError() = #FAT_ERR_NO_WRITER)
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsErrorText()
  Define k.i
  k = FsErrorKind()
  If k = #FS_FACADE
    Select fs_error
      Case #FS_E_MOUNT_HANDLE : ProcedureReturn "volume error 9: the staged mount handle is stale or belongs to another operation"
      Case #FS_E_PARTITION : ProcedureReturn "volume error 1: a path may name partition 1, 2, 3 or 4 only, as 2:/name; check the digit before the colon"
      Case #FS_E_CROSS_VOLUME : ProcedureReturn "volume error 2: a rename cannot move an entry to another partition; give both paths the same N: prefix, and remember a path with no prefix means partition 1"
      Case #FS_E_FAT_SUBDIR : ProcedureReturn "volume error 3: retired - FAT partitions have folders since 2026-09-17; if this appears, the monitor is older than its documentation"
      Case #FS_E_FAT_UNSUPPORTED : ProcedureReturn "volume error 4: retired - FAT partitions have mkdir and rename since 2026-09-17; if this appears, the monitor is older than its documentation"
      Case #FS_E_BUSY : ProcedureReturn "volume error 5: an open file, pending mount or exhausted mount handles prevents this filesystem operation"
      Case #FS_E_NO_READER : ProcedureReturn "volume error 6: no block reader is installed, so no partition can be mounted; bring the storage medium up first"
      Case #FS_E_ALLOCATION_UNSUPPORTED : ProcedureReturn "volume error 8: bounded allocation ownership checks require a FAT32 volume; this format has no verified allocation walker"
      Case #FS_E_STEPS : ProcedureReturn "volume error 10: no FAT or exFAT volume is mounted there, and no other kind can be changed in steps"
      Case #FS_E_TABLE_READ : ProcedureReturn "volume error 7: sector 0, which holds the partition table, would not read; check that the medium is still connected"
    EndSelect
    ProcedureReturn "volume error: an unknown internal refusal; record the number and stop using the medium"
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If k=#FS_JOURNAL : ProcedureReturn JfErrorText() : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If k = #FS_EXT : ProcedureReturn ExtErrorText() : EndIf
  CompilerEndIf
  If k = #FS_EXFAT
    ProcedureReturn ExFatErrorText()
  EndIf
  ProcedureReturn FatErrorText()
EndProcedure

Procedure.i FsDirOpen(*path)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfDirOpen(fs_rest) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirOpen(fs_rest) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirOpen(fs_rest)
  EndIf
  ProcedureReturn FatDirOpen(fs_rest)
EndProcedure

Procedure.i FsDirRewind()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfDirRewind() : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirRewind() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirRewind()
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatDirRewind()
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsDirNext()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn -1 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfDirNext() : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirNext() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirNext()
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatDirNext()
  EndIf
  ProcedureReturn -1
EndProcedure

Procedure.i FsDirNameUtf8(*dst, capacity.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfDirName(*dst,capacity) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirNameUtf8(*dst, capacity) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirNameUtf8(*dst, capacity)
  EndIf
  If fs_kind <> #FS_FAT
    ProcedureReturn -1
  EndIf
  ProcedureReturn FatDirNameUtf8(*dst, capacity)
EndProcedure

Procedure.i FsDirIsDir()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL
   If jfCurrent=0 : ProcedureReturn 0 : EndIf
   ProcedureReturn Bool(PeekA(jfCurrent)=#JF_DIR)
  EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirIsDir() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirIsDir()
  EndIf
  ProcedureReturn FatDirIsDir()
EndProcedure

Procedure.i FsDirSize()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL
   If jfCurrent=0 : ProcedureReturn 0 : EndIf
   ProcedureReturn PeekQ(jfCurrent+16)
  EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirSize() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatDirSize()
  EndIf
  ProcedureReturn FatDirSize()
EndProcedure

Procedure.i FsMkdir(*path)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfCreate(fs_rest,#JF_DIR,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatMkdir(fs_rest)
  EndIf
  ProcedureReturn FatMkdir(fs_rest)
EndProcedure

Procedure.i FsRemove(*path)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfRemove(fs_rest,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatRemove(fs_rest)
  EndIf
  ProcedureReturn FatDelete(fs_rest)
EndProcedure

; Remove a FOLDER, and only a folder: a file of that name is refused with
; the driver's "not a directory" sentence and nothing is written. The folder
; must be empty; both drivers check that before anything changes.
Procedure.i FsRmdir(*path)
  If FsDirOpen(*path) = 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn FsRemove(*path)
EndProcedure

Procedure.i FsRename(*oldPath, *newPath)
  Define oldPartition.i
  Define oldRest.i
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  If fs_SplitPath(*newPath) = 0
    ProcedureReturn 0
  EndIf
  If fs_SplitPath(*oldPath) = 0
    ProcedureReturn 0
  EndIf
  oldPartition = fs_pathPartition
  oldRest = fs_rest
  fs_SplitPath(*newPath)
  If fs_pathPartition <> oldPartition
    ProcedureReturn fs_Fail(#FS_E_CROSS_VOLUME)
  EndIf
  If FsSelectPartition(oldPartition) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfRename(oldRest,fs_rest,*fs_writer) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatRename(oldRest, fs_rest)
  EndIf
  ProcedureReturn FatRename(oldRest, fs_rest)
EndProcedure

Procedure.i FsFlush()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfFlush() : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn 1 : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatFlush()
  EndIf
  If fs_kind = #FS_FAT
    ProcedureReturn FatFlush()
  EndIf
  ProcedureReturn 0
EndProcedure

; What the mounted volume calls itself, for a report.
Procedure.i FsFormatName()
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn "AnvilFS" : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn "ext4" : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn "exFAT"
  EndIf
  Select FatType()
    Case 12 : ProcedureReturn "FAT12"
    Case 16 : ProcedureReturn "FAT16"
  EndSelect
  ProcedureReturn "FAT32"
EndProcedure

Procedure.i FsType()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  ProcedureReturn fs_kind
EndProcedure

; The partition the mounted volume lives on, 0 when nothing is mounted.
Procedure.i FsPartition()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  ProcedureReturn fs_partition
EndProcedure

Procedure.i FsBytesPerCluster()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn #FSJ_BYTES : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtBytesPerCluster() : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatBytesPerCluster()
  EndIf
  ProcedureReturn FatBytesPerCluster()
EndProcedure

; Where a file's data starts, how many 512-byte blocks it occupies, and how
; long it really is - but ONLY when that data is one unbroken run of clusters.
;
; This exists for callers that must hand a file to something which speaks in
; block ranges and cannot follow a chain: a boot loader copying a slot, a DMA
; engine, a verifier that hashes an extent. Working it out from outside means
; reaching into a driver's private cluster arithmetic and re-deciding what a
; directory entry means, which is how a second reader of this format ends up
; in a boot chain.
;
; It REFUSES rather than half-answering. Fragmented, missing, a directory or
; empty all return 0 with the reason in FsLastError(); the out parameters are
; not touched. A fragmented file is not a fault - most files are fragmented -
; it means only that this caller cannot be served from it.
;
; Read-only. Nothing here writes, and it leaves no file open behind it.
Procedure.i FsExtentOf(*path, *firstLba, *blocks, *bytes)
  If fs_Volume(*path) = 0
    ProcedureReturn 0
  EndIf
  CompilerIf Defined(ANVIL_JOURNAL_FS, #PB_Constant)
  If fs_kind=#FS_JOURNAL : ProcedureReturn JfExtent(fs_rest,*firstLba,*blocks,*bytes) : EndIf
  CompilerEndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtExtentOf(fs_rest, *firstLba, *blocks, *bytes) : EndIf
  CompilerEndIf
  If fs_kind = #FS_EXFAT
    ProcedureReturn ExFatExtentOf(fs_rest, *firstLba, *blocks, *bytes)
  EndIf
  ProcedureReturn FatExtentOf(fs_rest, *firstLba, *blocks, *bytes)
EndProcedure

; Walk every allocated run in the mounted volume. The FAT32 owner supplies
; the bounded tree walk; exFAT remains deliberately unsupported here until a
; format-specific walker has the same corruption checks.
Procedure.i FsWalkAllocations(*entryVisitor, *rangeVisitor, context.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  If fs_kind <> #FS_FAT
    ProcedureReturn fs_Fail(#FS_E_ALLOCATION_UNSUPPORTED)
  EndIf
  ProcedureReturn FatWalkAllocations(*entryVisitor, *rangeVisitor, context)
EndProcedure

Procedure.i FsWalkRoot(*rangeVisitor, context.i)
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  If fs_kind <> #FS_FAT : ProcedureReturn fs_Fail(#FS_E_ALLOCATION_UNSUPPORTED) : EndIf
  ProcedureReturn FatWalkRoot(*rangeVisitor, context)
EndProcedure

Procedure.i FsDataLba()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT : ProcedureReturn FatDataLba() : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i FsDataEnd()
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT : ProcedureReturn FatDataEnd() : EndIf
  ProcedureReturn 0
EndProcedure

; ----------------------------------------------------------------------
;  THE PARTITION TABLE, as the storage report needs it.
;
;  FsTableRead() reads sector 0 once through the installed reader. The
;  slot accessors then answer from that copy: the MBR type byte, the start
;  and the length in 512-byte blocks. A GPT disk (a protective $EE entry)
;  or a volume written straight onto the medium with no table answers
;  FsTableIsMbr() = 0, and the report falls back to trying each ordinal.
; ----------------------------------------------------------------------
Global Dim fs_table.a[512]
Global fs_tableMbr.i

Procedure.i FsTableRead()
  Define i.i
  If FsMountPending()<>0 : fs_Fail(#FS_E_BUSY) : ProcedureReturn 0 : EndIf
  fs_Begin()
  fs_tableMbr = 0
  If *fs_reader = 0
    ProcedureReturn fs_Fail(#FS_E_NO_READER)
  EndIf
  If FsIsOpen() <> 0
    ProcedureReturn fs_Fail(#FS_E_BUSY)
  EndIf
  ; Straight through the reader, not through a driver: a driver bounds its
  ; reads to the partition it has mounted, and sector 0 is outside all of
  ; them.
  If fs_reader(0, 1, @fs_table[0]) = 0
    ProcedureReturn fs_Fail(#FS_E_TABLE_READ)
  EndIf
  If fs_table[510] <> $55 Or fs_table[511] <> $AA
    ProcedureReturn 1
  EndIf
  i = 0
  While i < 4
    If fs_table[$1BE + i * 16 + 4] = $EE
      ProcedureReturn 1
    EndIf
    If fs_table[$1BE + i * 16] <> 0 And fs_table[$1BE + i * 16] <> $80
      ProcedureReturn 1
    EndIf
    i = i + 1
  Wend
  fs_tableMbr = 1
  ProcedureReturn 1
EndProcedure

Procedure.i FsTableIsMbr()
  ProcedureReturn fs_tableMbr
EndProcedure

Procedure.i FsTableType(partition.i)
  If fs_tableMbr = 0 Or partition < 1 Or partition > 4
    ProcedureReturn -1
  EndIf
  ProcedureReturn fs_table[$1BE + (partition - 1) * 16 + 4]
EndProcedure

Procedure.i FsTableBlocks(partition.i)
  If fs_tableMbr = 0 Or partition < 1 Or partition > 4
    ProcedureReturn 0
  EndIf
  ProcedureReturn exfat_U32(@fs_table[0], $1BE + (partition - 1) * 16 + 12) & $FFFFFFFF
EndProcedure

Procedure.i FsTableStart(partition.i)
  If fs_tableMbr = 0 Or partition < 1 Or partition > 4
    ProcedureReturn 0
  EndIf
  ProcedureReturn exfat_U32(@fs_table[0], $1BE + (partition - 1) * 16 + 8) & $FFFFFFFF
EndProcedure

; ----------------------------------------------------------------------
;  TWO USERS OF ONE FILE LAYER, taking turns on one core (Anvil/Storage/hwfile_beside.pbi).
;
;  What a user has between two calls is the open file with its place in it, the listing with its place, and
;  what the last failure said. That is the cursor, and each user keeps its own: FsCursorKeep puts the live one
;  into a record, FsCursorBack makes a record the live one. A record belongs to the partition that was mounted
;  when it was made; FsCursorBusy says whether it would miss that partition.
; ----------------------------------------------------------------------
#FS_CURSOR_AT_FAT   = 4
#FS_CURSOR_AT_EXFAT = #FS_CURSOR_AT_FAT + #FAT_CURSOR_WORDS
#FS_CURSOR_AT_EXT   = #FS_CURSOR_AT_EXFAT + #EXFAT_CURSOR_WORDS
#FS_CURSOR_WORDS    = #FS_CURSOR_AT_EXT + 80
Procedure FsCursorKeep(*r)
  PokeI(*r, fs_partition) : PokeI(*r + 8, fs_error) : PokeI(*r + 16, fs_errorKind) : PokeI(*r + 24, 0)
  FatCursorKeep(*r + #FS_CURSOR_AT_FAT * 8)
  ExFatCursorKeep(*r + #FS_CURSOR_AT_EXFAT * 8)
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ExtCursorKeep(*r + #FS_CURSOR_AT_EXT * 8)
  CompilerEndIf
EndProcedure
Procedure FsCursorBack(*r)
  fs_error = PeekI(*r + 8) : fs_errorKind = PeekI(*r + 16)
  FatCursorBack(*r + #FS_CURSOR_AT_FAT * 8)
  ExFatCursorBack(*r + #FS_CURSOR_AT_EXFAT * 8)
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ExtCursorBack(*r + #FS_CURSOR_AT_EXT * 8)
  CompilerEndIf
EndProcedure
; No file and no listing: what a user has who has just come.
Procedure FsCursorNone()
  fat_open = 0 : fat_lsEnd = 1
  exfat_open = 0 : exfat_dirEnd = 1
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  ext_open = 0 : ext_dirOpen = 0
  CompilerEndIf
EndProcedure
; Is the live cursor in the middle of a listing? One that was left before its end counts until the next is
; opened: nothing tells the two apart.
Procedure.i FsListing()
  If fs_kind = #FS_FAT : ProcedureReturn Bool(fat_lsEnd = 0) : EndIf
  If fs_kind = #FS_EXFAT : ProcedureReturn Bool(exfat_dirEnd = 0) : EndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ext_dirOpen : EndIf
  CompilerEndIf
  ProcedureReturn 0
EndProcedure
; WHICH FILE IS OPEN, and which folder is being listed: a number that is another one for every other file of the
; volume, and the same however the path was written. A FAT file is its directory entry, because an empty one has no
; cluster; an exFAT file is its folder and its place there; a folder is its first cluster.
Procedure.i FsFileIs()
  If fs_kind = #FS_FAT : ProcedureReturn fat_entLba * 16 + fat_entOff / 32 + 1 : EndIf
  If fs_kind = #FS_EXFAT : ProcedureReturn (exfat_fileParent << 24) + exfat_fileSetIndex + 1 : EndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtFileIs() : EndIf
  CompilerEndIf
  ProcedureReturn 0
EndProcedure
; Where its content begins: another number when the file has been written anew.
Procedure.i FsFileStart()
  If fs_kind = #FS_FAT : ProcedureReturn fat_firstClus : EndIf
  If fs_kind = #FS_EXFAT : ProcedureReturn exfat_fileFirst : EndIf
  ProcedureReturn FsFileIs()
EndProcedure
Procedure.i FsListingIs()
  If fs_kind = #FS_FAT : ProcedureReturn fat_lsFirstClus : EndIf
  If fs_kind = #FS_EXFAT : ProcedureReturn exfat_dirFirst : EndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtDirIs() : EndIf
  CompilerEndIf
  ProcedureReturn 0
EndProcedure

; ONE FOLD, THE DRIVER'S. What the mounted volume takes for the same letter as `c`, a UTF-16 unit; -1 when its table
; would not read. A Linux volume tells every letter from every other.
Procedure.i FsFold(c.i)
  If fs_kind = #FS_FAT : ProcedureReturn FatFoldUnit(c) : EndIf
  If fs_kind = #FS_EXFAT : ProcedureReturn ExFatFoldUnit(c) : EndIf
  ProcedureReturn c
EndProcedure

; How long the listed folder is, where its format says so.
Procedure.i FsListingBytes()
  If fs_kind = #FS_EXFAT : ProcedureReturn exfat_dirLength : EndIf
  ProcedureReturn 0
EndProcedure

; ----------------------------------------------------------------------
;  A CHANGE IN STEPS: the loose chain of fat32.pbi, which says what it is, what each step asks of the medium and why
;  the order is safe. These find the driver and keep the partition it is on.
;
;  ONLY A FAT VOLUME IS LEFT WITH ONE between two steps. On exFAT everything from the first write to the last cluster given back is one
;  step (FsLooseAtOnce), because a cut in between would end every write to that volume; see exfat.pbi. There the
;  order is FsLooseBegin, FsLooseWrite, FsLooseRead, FsLooseSwap, FsLooseFree, and the others are not for it.
; ----------------------------------------------------------------------
Global fs_loosePartition.i             ; 0: there is none
Procedure.i FsLoosePartition()
  ProcedureReturn fs_loosePartition
EndProcedure
Procedure.i FsLooseAtOnce()
  ProcedureReturn Bool(fs_kind = #FS_EXFAT)
EndProcedure
; What it holds; -1 when it is on its way back, or gone.
Procedure.i FsLooseBytes()
  If fs_kind = #FS_FAT
    If fs_loosePartition = 0 Or fat_looseEnding <> 0 : ProcedureReturn -1 : EndIf
    ProcedureReturn fat_looseBytes
  EndIf
  If fs_loosePartition = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn exfat_looseBytes
EndProcedure
Procedure fs_LooseLook()
  fs_loosePartition = 0
  If fs_kind = #FS_FAT And FatLooseIsOn() <> 0 : fs_loosePartition = fs_partition : EndIf
  If fs_kind = #FS_EXFAT And exfat_looseFirst <> 0 : fs_loosePartition = fs_partition : EndIf
EndProcedure
Procedure.i fs_LooseVolume()
  If FsMountPending() <> 0 : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  fs_Begin()
  If fs_loosePartition <> 0 And fs_loosePartition <> fs_partition : ProcedureReturn fs_Fail(#FS_E_BUSY) : EndIf
  If fs_kind = #FS_FAT Or fs_kind = #FS_EXFAT : ProcedureReturn 1 : EndIf
  CompilerIf Defined(ANVIL_LINUX_FS, #PB_Constant)
  If fs_kind = #FS_EXT : ProcedureReturn ExtRefuseWrite() : EndIf
  CompilerEndIf
  ProcedureReturn fs_Fail(#FS_E_STEPS)
EndProcedure
Procedure.i fs_LooseFat()
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  If fs_kind <> #FS_FAT : ProcedureReturn fs_Fail(#FS_E_STEPS) : EndIf
  ProcedureReturn 1
EndProcedure
Procedure.i FsLooseMark()
  Define ok.i
  If fs_LooseFat() = 0 : ProcedureReturn 0 : EndIf
  ok = FatLooseMark()
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
Procedure.i FsLooseBegin(total.i)
  Define ok.i
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT
    ok = FatLooseBegin(total)
    fs_LooseLook()
    ProcedureReturn ok
  EndIf
  exfat_looseFirst = 0 : exfat_looseBytes = 0 : exfat_looseFlags = #EXFAT_STREAM_ALLOC_POSSIBLE
  ProcedureReturn ExFatLooseCheck(total)
EndProcedure
; Would that many bytes be taken? Nothing is written.
Procedure.i FsLooseCheck(total.i)
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT : ProcedureReturn FatLooseCheck(total) : EndIf
  ProcedureReturn ExFatLooseCheck(total)
EndProcedure
Procedure.i FsLooseRoom(n.i)
  If fs_kind = #FS_FAT : ProcedureReturn FatLooseRoom(n) : EndIf
  ProcedureReturn 1
EndProcedure
Procedure.i FsLooseClaim()
  Define ok.i
  If fs_LooseFat() = 0 : ProcedureReturn 0 : EndIf
  ok = FatLooseClaim()
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
Procedure.i FsLooseWrite(*src, count.i)
  Define ok.i
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT : ok = FatLooseWrite(*src, count) : Else : ok = ExFatLooseWrite(*src, count) : EndIf
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
Procedure.i FsLooseRead(offset.i, *dst, n.i)
  If fs_LooseVolume() = 0 : ProcedureReturn -1 : EndIf
  If fs_kind = #FS_FAT : ProcedureReturn FatLooseRead(offset, *dst, n) : EndIf
  ProcedureReturn ExFatLooseRead(offset, *dst, n)
EndProcedure
Procedure.i FsLooseSync()
  Define ok.i
  If fs_LooseFat() = 0 : ProcedureReturn 0 : EndIf
  ok = FatLooseSync()
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
; The open file's content is the loose chain from here on, and the loose chain is what the file had.
Procedure.i FsLooseSwap()
  Define ok.i
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  If fs_kind = #FS_FAT : ok = FatLooseSwap() : Else : ok = ExFatLooseSwap() : EndIf
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
Procedure.i FsLooseCreate(*path)
  Define ok.i
  If fs_Volume(*path) = 0 : ProcedureReturn 0 : EndIf
  If fs_LooseFat() = 0 : ProcedureReturn 0 : EndIf
  If fs_SplitPath(*path) = 0 : ProcedureReturn 0 : EndIf
  ok = FatLooseCreate(fs_rest)
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
Procedure.i FsLooseRemove(*path)
  Define ok.i
  If fs_Volume(*path) = 0 : ProcedureReturn 0 : EndIf
  If fs_LooseFat() = 0 : ProcedureReturn 0 : EndIf
  If fs_SplitPath(*path) = 0 : ProcedureReturn 0 : EndIf
  ok = FatLooseRemove(fs_rest)
  fs_LooseLook()
  ProcedureReturn ok
EndProcedure
; Behind an FsRename or an FsMkdir between FsLooseMark and FsLooseFinish.
; What had been written for a chain, and had been answered with 1, has failed since. THE CHAIN'S VOLUME IS NOT ALWAYS THE MOUNTED ONE:
; the first read of a mount is what waits for the writes before it, and nothing is mounted then. Only FAT has such writes.
Procedure FsLooseLate()
  FatLooseLate()
  fs_loosePartition = 0
EndProcedure
Procedure FsLoosePark()
  If fs_kind = #FS_FAT : FatLoosePark() : EndIf
EndProcedure
; What that will be, as a kind of step (Anvil/Storage/hwfile_beside.pbi, #HWK_COUNT and on).
Procedure.i FsLooseNext()
  If fs_kind <> #FS_FAT : ProcedureReturn 10 : EndIf
  ProcedureReturn FatLooseNext()
EndProcedure
; The next thing on the way to the end: 1 there is more, 0 that was the last, -1 it failed: what was left
; is lost space, nobody touches it again, and the volume stays marked for a check.
Procedure.i FsLooseFinish()
  Define r.i
  If fs_loosePartition = 0 : ProcedureReturn 0 : EndIf
  If fs_LooseFat() = 0 : ProcedureReturn -1 : EndIf
  r = FatLooseFinish()
  fs_LooseLook()
  ProcedureReturn r
EndProcedure
; exFAT: all of it, 1 or 0.
Procedure.i FsLooseFree()
  Define r.i
  If fs_loosePartition = 0 Or fs_kind <> #FS_EXFAT : ProcedureReturn 1 : EndIf
  If fs_LooseVolume() = 0 : ProcedureReturn 0 : EndIf
  r = ExFatLooseFree($7FFFFFFF)
  exfat_looseFirst = 0 : exfat_looseBytes = 0
  fs_LooseLook()
  ProcedureReturn Bool(r = 0)
EndProcedure
; THE CHAIN YIELDS. Whoever is about to write `n` bytes in one go wants room for them beside what the file has now
; (FatReplace); where the chain is what stands in the way it is given back first, all of it, and whoever was
; writing it finds it gone. The writer is armed.
Procedure FsLooseYield(n.i)
  If fs_loosePartition = 0 Or fs_loosePartition <> fs_partition Or fs_kind <> #FS_FAT : ProcedureReturn : EndIf
  If fat_freeCount >= n / fat_clusterBytes + 65 : ProcedureReturn : EndIf
  While FatLooseHolds() <> 0
    If FsLooseFinish() <= 0 : Break : EndIf
  Wend
EndProcedure
; Would a change have to count the volume's free space first? On a big FAT volume that takes seconds.
Procedure.i FsFreeUnknown()
  ProcedureReturn Bool(fs_kind = #FS_FAT And FatFreeUnknown() <> 0)
EndProcedure
Procedure.i FsMountedPartition()
  If fs_kind = #FS_NONE : ProcedureReturn 0 : EndIf
  ProcedureReturn fs_partition
EndProcedure
; The partition a path names, 0 when it names none there is.
Procedure.i FsPathPartition(*path)
  If fs_SplitPath(*path) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn fs_pathPartition
EndProcedure
