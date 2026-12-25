; ======================================================================
;  partition.pbi - where on the medium partition N begins. One answer,
;  for every file system.
;
;  PartLocate(@reader, N) reads the table through the reader it is given,
;  `reader(lba, *dst)` for one 512-byte block, 1 or 0, and leaves
;
;    part_lba, part_blocks   the partition, in 512-byte blocks
;    part_type               the MBR's type byte, or a #PART_TYPE_*
;    part_error              #PART_E_* when it returns 0
;
;  THE NUMBERS A PATH MAY SAY (`N:/name`):
;    MBR      1 to 4, the table's four slots
;    GPT      the Microsoft Basic Data partitions in the table's order,
;             behind them the EFI System partitions, and behind those the
;             Linux ones. Everything else in the table has no number.
;    neither  a volume written straight onto the medium is partition 1
;
;  A GPT IS BELIEVED ONLY WHEN IT CHECKS OUT: its header and its entries
;  each carry a CRC-32, both are computed, and an entry has to lie inside
;  the range the header calls usable. A disk whose table is damaged is a
;  disk for a repair tool; mounting from a guess is how the wrong sectors
;  get written.
;
;  WHAT IS IN THE PARTITION IS NOT DECIDED HERE. A type byte is a claim by
;  whoever wrote the table; the driver looks at the boot sector.
; ======================================================================

#PART_E_NONE     = 0
#PART_E_READ     = 1     ; the reader failed; its own error says why
#PART_E_NO_TABLE = 2     ; block 0 does not end in $55 $AA
#PART_E_NUMBER   = 3     ; no table has a partition of that number
#PART_E_STATUS   = 4     ; the slot's status byte is neither $00 nor $80
#PART_E_EMPTY    = 5     ; there is no such partition on this medium
#PART_E_GEOMETRY = 6     ; it begins at 0 or holds nothing
#PART_E_GPT      = 7     ; the GPT does not check out

#PART_TYPE_GPT_DATA = $100   ; Microsoft Basic Data
#PART_TYPE_GPT_EFI  = $101   ; EFI System: FAT by its specification
#PART_TYPE_GPT_LINUX = $102  ; Linux filesystem data
#PART_TYPE_RAW_EXFAT = $200  ; the volume begins at block 0
#PART_TYPE_RAW_FAT   = $201
#PART_TYPE_RAW_LINUX = $202  ; ext2, ext3, ext4: its first 1024 bytes are free

Global *part_reader = 0
Global part_lba.i
Global part_blocks.i
Global part_type.i
Global part_error.i
Global Dim part_block.a[512]
Global Dim part_gptEntry.a[48]

DataSection
  ; {EBD0A0A2-B9E5-4433-87C0-68B6B72699C7}, {C12A7328-F81F-11D2-BA4B-00A0C93EC93B},
  ; {0FC63DAF-8483-4772-8E79-3D69D8477DE4}
  part_guids: Data.a $A2,$A0,$D0,$EB,$E5,$B9,$33,$44,$87,$C0,$68,$B6,$B7,$26,$99,$C7
              Data.a $28,$73,$2A,$C1,$1F,$F8,$D2,$11,$BA,$4B,$00,$A0,$C9,$3E,$C9,$3B
              Data.a $AF,$3D,$C6,$0F,$83,$84,$72,$47,$8E,$79,$3D,$69,$D8,$47,$7D,$E4
EndDataSection

Procedure.i part_Fail(code.i)
  part_error = code
  ProcedureReturn 0
EndProcedure

Procedure.i part_U16(*b, off.i)
  ProcedureReturn PeekA(*b + off) | (PeekA(*b + off + 1) << 8)
EndProcedure

Procedure.i part_U32(*b, off.i)
  ProcedureReturn part_U16(*b, off) | (part_U16(*b, off + 2) << 16)
EndProcedure

Procedure.i part_U64(*b, off.i)
  ProcedureReturn part_U32(*b, off) | (part_U32(*b, off + 4) << 32)
EndProcedure

Procedure.i part_Crc32(crc.i, value.i)
  Define bit.i
  crc = crc ! (value & $FF)
  bit = 0
  While bit < 8
    If (crc & 1) <> 0
      crc = (crc >> 1) ! $EDB88320
    Else
      crc = crc >> 1
    EndIf
    bit = bit + 1
  Wend
  ProcedureReturn crc & $FFFFFFFF
EndProcedure

Procedure.i part_IsGuid(*entry, which.i)
  Define i.i
  i = 0
  While i < 16
    If PeekA(*entry + i) <> PeekA(?part_guids + which * 16 + i)
      ProcedureReturn 0
    EndIf
    i = i + 1
  Wend
  ProcedureReturn 1
EndProcedure

Procedure.i part_FindGpt(partition.i)
  Define headerSize.i
  Define stored.i
  Define crc.i
  Define entryLba.i
  Define entryCount.i
  Define entrySize.i
  Define arrayCrc.i
  Define total.i
  Define done.i
  Define i.i
  Define e.i
  Define kind.i
  Define ordinal.i
  Define firstUsable.i
  Define lastUsable.i
  Define backupLba.i
  If part_reader(1, @part_block[0]) = 0
    ProcedureReturn part_Fail(#PART_E_READ)
  EndIf
  If part_U32(@part_block[0], 0) <> $20494645 Or part_U32(@part_block[0], 4) <> $54524150
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  headerSize = part_U32(@part_block[0], 12)
  If headerSize < 92 Or headerSize > 512
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  stored = part_U32(@part_block[0], 16)
  crc = $FFFFFFFF
  i = 0
  While i < headerSize
    If i >= 16 And i < 20                      ; the field itself counts as zero
      crc = part_Crc32(crc, 0)
    Else
      crc = part_Crc32(crc, PeekA(@part_block[0] + i))
    EndIf
    i = i + 1
  Wend
  crc = (~crc) & $FFFFFFFF
  If crc <> stored Or part_U64(@part_block[0], 24) <> 1
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  backupLba   = part_U64(@part_block[0], 32)
  firstUsable = part_U64(@part_block[0], 40)
  lastUsable  = part_U64(@part_block[0], 48)
  entryLba    = part_U64(@part_block[0], 72)
  entryCount  = part_U32(@part_block[0], 80)
  entrySize   = part_U32(@part_block[0], 84)
  arrayCrc    = part_U32(@part_block[0], 88)
  If backupLba <= lastUsable Or firstUsable < 2 Or lastUsable < firstUsable Or entryLba < 2 Or entryCount < 1 Or entryCount > 131072 Or entrySize < 128 Or entrySize > 4096 Or (entrySize & 7) <> 0
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  If entryCount > 16777216 / entrySize
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  total = entryCount * entrySize
  If entryLba + (total + 511) / 512 > firstUsable
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf

  crc = $FFFFFFFF
  done = 0
  While done < total
    If (done & 511) = 0
      If part_reader(entryLba + done / 512, @part_block[0]) = 0
        ProcedureReturn part_Fail(#PART_E_READ)
      EndIf
    EndIf
    crc = part_Crc32(crc, PeekA(@part_block[0] + (done & 511)))
    done = done + 1
  Wend
  crc = (~crc) & $FFFFFFFF
  If crc <> arrayCrc
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf

  ordinal = 0
  kind = 0
  While kind < 3
    e = 0
    While e < entryCount
      done = e * entrySize
      i = 0
      While i < 48
        If i = 0 Or ((done + i) & 511) = 0
          If part_reader(entryLba + (done + i) / 512, @part_block[0]) = 0
            ProcedureReturn part_Fail(#PART_E_READ)
          EndIf
        EndIf
        part_gptEntry[i] = part_block[(done + i) & 511]
        i = i + 1
      Wend
      If part_IsGuid(@part_gptEntry[0], kind) <> 0
        ordinal = ordinal + 1
        If ordinal = partition
          part_lba = part_U64(@part_gptEntry[0], 32)
          part_blocks = part_U64(@part_gptEntry[0], 40) - part_lba + 1
          If part_lba < firstUsable Or part_blocks < 1 Or part_lba + part_blocks - 1 > lastUsable
            ProcedureReturn part_Fail(#PART_E_GPT)
          EndIf
          part_type = #PART_TYPE_GPT_DATA + kind
          ProcedureReturn 1
        EndIf
      EndIf
      e = e + 1
    Wend
    kind = kind + 1
  Wend
  ProcedureReturn part_Fail(#PART_E_EMPTY)
EndProcedure

; Is block 0 itself the first sector of a volume? A FAT boot sector and an
; MBR end in the same two bytes, so this asks for everything a formatter
; writes: the jump, the sector size, the FAT count and the name in the place
; the FAT's width puts it.
Procedure.i part_IsVolume(*b)
  Define at.i
  If PeekA(*b + 3) = 69 And PeekA(*b + 4) = 88 And PeekA(*b + 5) = 70 And PeekA(*b + 6) = 65 And PeekA(*b + 7) = 84 And PeekA(*b + 8) = 32
    ProcedureReturn #PART_TYPE_RAW_EXFAT
  EndIf
  If PeekA(*b) <> $EB And PeekA(*b) <> $E9
    ProcedureReturn 0
  EndIf
  If part_U16(*b, 11) <> 512 Or PeekA(*b + 13) = 0 Or part_U16(*b, 14) = 0 Or PeekA(*b + 16) < 1 Or PeekA(*b + 16) > 2
    ProcedureReturn 0
  EndIf
  at = 54
  If part_U16(*b, 22) = 0
    at = 82
  EndIf
  If PeekA(*b + at) = 70 And PeekA(*b + at + 1) = 65 And PeekA(*b + at + 2) = 84
    ProcedureReturn #PART_TYPE_RAW_FAT
  EndIf
  ProcedureReturn 0
EndProcedure

; No signature in block 0. A Linux volume without a table has none there: its
; superblock stands at byte 1024.
Procedure.i part_RawLinux(partition.i)
  Define shift.i
  If part_reader(2, @part_block[0]) = 0
    ProcedureReturn part_Fail(#PART_E_READ)
  EndIf
  shift = part_U32(@part_block[0], 24)
  If part_U16(@part_block[0], 56) <> $EF53 Or shift > 6
    ProcedureReturn part_Fail(#PART_E_NO_TABLE)
  EndIf
  If partition <> 1
    ProcedureReturn part_Fail(#PART_E_EMPTY)
  EndIf
  part_type = #PART_TYPE_RAW_LINUX
  part_blocks = part_U32(@part_block[0], 4) * (2 << shift)
  ProcedureReturn 1
EndProcedure

Procedure.i PartLocate(*reader, partition.i)
  Define gpt.i
  Define i.i
  Define off.i
  Define status.i
  part_lba = 0
  part_blocks = 0
  part_type = 0
  part_error = #PART_E_NONE
  *part_reader = *reader
  If *reader = 0
    ProcedureReturn part_Fail(#PART_E_READ)
  EndIf
  If partition < 1
    ProcedureReturn part_Fail(#PART_E_NUMBER)
  EndIf
  If part_reader(0, @part_block[0]) = 0
    ProcedureReturn part_Fail(#PART_E_READ)
  EndIf
  If part_block[510] <> $55 Or part_block[511] <> $AA
    ProcedureReturn part_RawLinux(partition)
  EndIf
  part_type = part_IsVolume(@part_block[0])
  If part_type <> 0
    If partition <> 1
      ProcedureReturn part_Fail(#PART_E_EMPTY)
    EndIf
    If part_type = #PART_TYPE_RAW_FAT
      part_blocks = part_U16(@part_block[0], 19)
      If part_blocks = 0
        part_blocks = part_U32(@part_block[0], 32)
      EndIf
    Else
      off = PeekA(@part_block[0] + 108)
      i = part_U64(@part_block[0], 72)
      If off < 9 Or off > 12 Or i <= 0 Or i > $7FFFFFFFFFFFFFFF / (1 << (off - 9))
        ProcedureReturn part_Fail(#PART_E_GEOMETRY)
      EndIf
      part_blocks = i * (1 << (off - 9))
    EndIf
    If part_blocks < 1
      ProcedureReturn part_Fail(#PART_E_GEOMETRY)
    EndIf
    ProcedureReturn 1
  EndIf
  gpt = 0
  i = 0
  While i < 4
    If part_block[$1BE + i * 16 + 4] = $EE
      gpt = 1
    EndIf
    i = i + 1
  Wend
  If gpt <> 0
    ; The MBR says GPT. It is one when its header is there, damaged or not;
    ; without any header what the other slots say still counts, which is how
    ; Linux reads such a disk.
    If part_reader(1, @part_block[0]) = 0
      ProcedureReturn part_Fail(#PART_E_READ)
    EndIf
    If part_U32(@part_block[0], 0) = $20494645 And part_U32(@part_block[0], 4) = $54524150
      ProcedureReturn part_FindGpt(partition)
    EndIf
    If part_reader(0, @part_block[0]) = 0
      ProcedureReturn part_Fail(#PART_E_READ)
    EndIf
  EndIf
  If partition > 4
    ProcedureReturn part_Fail(#PART_E_NUMBER)
  EndIf
  off = $1BE + (partition - 1) * 16
  status = part_block[off]
  part_type = part_block[off + 4]
  If status <> 0 And status <> $80
    ProcedureReturn part_Fail(#PART_E_STATUS)
  EndIf
  If part_type = 0
    ProcedureReturn part_Fail(#PART_E_EMPTY)
  EndIf
  If part_type = $EE
    ProcedureReturn part_Fail(#PART_E_GPT)
  EndIf
  part_lba = part_U32(@part_block[0], off + 8)
  part_blocks = part_U32(@part_block[0], off + 12)
  If part_lba = 0 Or part_blocks = 0
    ProcedureReturn part_Fail(#PART_E_GEOMETRY)
  EndIf
  ProcedureReturn 1
EndProcedure
