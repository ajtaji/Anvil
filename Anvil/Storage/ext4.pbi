; ======================================================================
;  ext4.pbi - ext2, ext3 and ext4 volumes, READ ONLY. What Linux keeps
;  its files on: the second partition of a Raspberry Pi OS card, a USB
;  disk that was formatted on a Linux machine.
;
;  Layout from the Linux kernel's own documentation, "ext4 Data Structures
;  and Algorithms" (Documentation/filesystems/ext4) and "Journal (jbd2)" in
;  the same place. Everything on the disk is little-endian, except the
;  journal, which is big-endian. Every number is assembled from bytes.
;
;  WHY IT DOES NOT WRITE. A writer has to keep the journal, the checksums,
;  five kinds of allocation structure and the hash trees of the folders in
;  step. A half-right one ruins a system card; there is no use for one here.
;  Every call that would change something is refused with
;  #EXT_E_READ_ONLY.
;
;  A VOLUME THAT WAS NOT UNMOUNTED IS READ RIGHT, without touching it. Its
;  last changes stand in the journal only. ext_ReadJournal finds the blocks
;  of every transaction that was completed and reads those blocks from the
;  journal instead of from their place - what Linux does by copying them.
;
;  NAMES ARE CASE-SENSITIVE, as they are on Linux: `Notes.txt` and
;  `notes.txt` are two files. Symbolic links are followed, inside the
;  volume.
;
;  WHAT IS REFUSED BY NAME: encrypted files, compressed volumes, volumes
;  whose journal lies on another disk, journals with fast commits, files
;  kept inside their inode beyond its first 60 bytes.
;
;  One file and one folder cursor at a time, like the other drivers, and no
;  heap: the caches and the journal's table below are all it needs.
; ======================================================================

EnableExplicit

XIncludeFile "Anvil/Storage/partition.pbi"

#EXT_E_NONE        = 0
#EXT_E_NO_READER   = 1
#EXT_E_READ        = 2
#EXT_E_NO_TABLE    = 3
#EXT_E_PARTITION   = 4
#EXT_E_NOT_EXT     = 5
#EXT_E_SUPER       = 6
#EXT_E_FEATURE     = 7
#EXT_E_NOT_MOUNTED = 8
#EXT_E_PATH        = 9
#EXT_E_NOT_FOUND   = 10
#EXT_E_IS_DIR      = 11
#EXT_E_NOT_DIR     = 12
#EXT_E_NO_FILE     = 13
#EXT_E_INODE       = 14
#EXT_E_MAP         = 15
#EXT_E_DIR         = 16
#EXT_E_LINKS       = 17
#EXT_E_SPECIAL     = 18
#EXT_E_ENCRYPTED   = 19
#EXT_E_SEEK        = 20
#EXT_E_READ_ONLY   = 21
#EXT_E_JOURNAL     = 22
#EXT_E_FRAGMENTED  = 23
#EXT_E_INLINE      = 24

; s_feature_incompat
#EXT_F_COMPRESSION = $1
#EXT_F_FILETYPE    = $2
#EXT_F_RECOVER     = $4
#EXT_F_JOURNAL_DEV = $8
#EXT_F_META_BG     = $10
#EXT_F_64BIT       = $80
#EXT_F_KNOWN       = $3F7D6       ; extents, 64bit, mmp, flex_bg, ea_inode, dirdata, csum seed, large dir, inline data, encrypt, casefold and the ones above

#EXT_INODE_ENCRYPT = $800
#EXT_INODE_EXTENTS = $80000
#EXT_INODE_INLINE  = $10000000

#EXT_NODE_BYTES = 256             ; an inode's first 160 bytes, then:
#EXT_NODE_INO   = 160
#EXT_NODE_SIZE  = 168
#EXT_NODE_MODE  = 176
#EXT_NODE_FLAGS = 184
#EXT_FILE = 0                     ; the open file
#EXT_DIR  = 1                     ; the folder being listed
#EXT_WALK = 2                     ; the path walk
#EXT_LOG  = 3                     ; the journal

#EXT_CACHE_SLOTS = 8
#EXT_UNIT_MAX    = 4096
#EXT_PATH_BYTES  = 4096
#EXT_LOG_SLOTS   = 16384          ; blocks a journal may hold for us, a power of two
#EXT_REVOKES     = 16384          ; blocks it may have given back, a power of two

Global *ext_reader = 0
Global ext_error.i
Global ext_mounted.i
Global ext_lba0.i                 ; the partition, in 512-byte blocks
Global ext_partBlocks.i
Global ext_blocks.i               ; the volume, in its own blocks
Global ext_blockSize.i
Global ext_secs.i                 ; 512-byte blocks in one of its own
Global ext_unit.i                 ; what the cache holds in one slot
Global ext_firstData.i
Global ext_perGroup.i             ; blocks
Global ext_inodes.i
Global ext_inodesPerGroup.i
Global ext_inodeSize.i
Global ext_descSize.i
Global ext_firstMeta.i
Global ext_incompat.i
Global ext_open.i
Global ext_pos.i
Global ext_dirOpen.i
Global ext_dirPos.i
Global ext_dirIno.i
Global ext_dirType.i
Global ext_dirNameLen.i
Global ext_mapPhys.i              ; ext_Map's answer: 0 is a hole
Global ext_mapRun.i
Global ext_cacheNext.i
Global ext_logCount.i
Global ext_logLive.i              ; 1 when the table below counts; 0 while it is being made
Global ext_revokeCount.i
Global Dim ext_cacheKey.i[#EXT_CACHE_SLOTS]
Global Dim ext_cache.a[#EXT_CACHE_SLOTS * #EXT_UNIT_MAX]
Global Dim ext_nodes.a[4 * #EXT_NODE_BYTES]
Global Dim ext_small.a[256]
Global Dim ext_dirName.a[256]
Global Dim ext_path.a[#EXT_PATH_BYTES]
Global Dim ext_link.a[#EXT_PATH_BYTES]
Global ext_linksClosed.i              ; 1: a symbolic link is not followed (a program that has one folder)
Global Dim ext_logKey.i[#EXT_LOG_SLOTS]   ; block + 1
Global Dim ext_logAt.i[#EXT_LOG_SLOTS]    ; where in the volume its newer copy is, times two, plus 1 when its first word was masked
Global Dim ext_revKey.i[#EXT_REVOKES]     ; block + 1
Global Dim ext_revSeq.i[#EXT_REVOKES]     ; the last transaction that gave it back

Procedure.i ext_Fail(code.i)
  ext_error = code
  ProcedureReturn 0
EndProcedure

Procedure.i ext_BE32(*b)
  ProcedureReturn (PeekA(*b) << 24) | (PeekA(*b + 1) << 16) | (PeekA(*b + 2) << 8) | PeekA(*b + 3)
EndProcedure

Procedure.i ext_Node(which.i)
  ProcedureReturn @ext_nodes[0] + which * #EXT_NODE_BYTES
EndProcedure

Procedure ExtSetRangeReader(address.i)
  *ext_reader = address
  ext_mounted = 0
  ext_open = 0
  ext_dirOpen = 0
EndProcedure

Procedure.i ExtLastError()
  ProcedureReturn ext_error
EndProcedure

; One block for PartLocate.
Procedure.i ext_ReadOne(lba.i, *dst)
  If ext_reader(lba, 1, *dst) = 0
    ProcedureReturn ext_Fail(#EXT_E_READ)
  EndIf
  ProcedureReturn 1
EndProcedure

; ---- the journal's newer copies --------------------------------------
Procedure.i ext_LogSlot(block.i)
  Define s.i
  s = ((block * 2654435761) >> 7) & (#EXT_LOG_SLOTS - 1)
  While ext_logKey[s] <> 0 And ext_logKey[s] <> block + 1
    s = (s + 1) & (#EXT_LOG_SLOTS - 1)
  Wend
  ProcedureReturn s
EndProcedure

Procedure.i ext_RevSlot(block.i)
  Define s.i
  s = ((block * 2654435761) >> 7) & (#EXT_REVOKES - 1)
  While ext_revKey[s] <> 0 And ext_revKey[s] <> block + 1
    s = (s + 1) & (#EXT_REVOKES - 1)
  Wend
  ProcedureReturn s
EndProcedure

; Where a block of the volume is read from, in 512-byte blocks of the
; medium; -1 for a block that is not in the volume.
Procedure.i ext_BlockLba(block.i)
  Define s.i
  If block < 1 And ext_firstData > 0
    ProcedureReturn -1
  EndIf
  If block < 0 Or block >= ext_blocks
    ProcedureReturn -1
  EndIf
  If ext_logLive <> 0
    s = ext_LogSlot(block)
    If ext_logKey[s] <> 0
      ProcedureReturn ext_lba0 + (ext_logAt[s] >> 1) * ext_secs
    EndIf
  EndIf
  ProcedureReturn ext_lba0 + block * ext_secs
EndProcedure

; Was the first word of this block's copy in the journal masked? The
; journal may not hold its own magic number inside a data block.
Procedure.i ext_Masked(block.i)
  Define s.i
  If ext_logLive = 0
    ProcedureReturn 0
  EndIf
  s = ext_LogSlot(block)
  ProcedureReturn Bool(ext_logKey[s] <> 0 And (ext_logAt[s] & 1) <> 0)
EndProcedure

; `count` bytes at `off` in a block, through the cache.
Procedure.i ext_Get(block.i, off.i, *dst, count.i)
  Define key.i
  Define slot.i
  Define i.i
  Define n.i
  Define lba.i
  Define *p
  While count > 0
    key = block * (ext_blockSize / ext_unit) + off / ext_unit
    slot = -1
    i = 0
    While i < #EXT_CACHE_SLOTS
      If ext_cacheKey[i] = key + 1
        slot = i
      EndIf
      i = i + 1
    Wend
    If slot < 0
      lba = ext_BlockLba(block)
      If lba < 0
        ProcedureReturn ext_Fail(#EXT_E_MAP)
      EndIf
      slot = ext_cacheNext
      ext_cacheNext = (ext_cacheNext + 1) % #EXT_CACHE_SLOTS
      ext_cacheKey[slot] = 0
      *p = @ext_cache[0] + slot * #EXT_UNIT_MAX
      If ext_reader(lba + (off / ext_unit) * (ext_unit / 512), ext_unit / 512, *p) = 0
        ProcedureReturn ext_Fail(#EXT_E_READ)
      EndIf
      If off < ext_unit And ext_Masked(block) <> 0
        PokeA(*p, $C0) : PokeA(*p + 1, $3B) : PokeA(*p + 2, $39) : PokeA(*p + 3, $98)
      EndIf
      ext_cacheKey[slot] = key + 1
    EndIf
    n = ext_unit - off % ext_unit
    If n > count
      n = count
    EndIf
    *p = @ext_cache[0] + slot * #EXT_UNIT_MAX + off % ext_unit
    i = 0
    While i < n
      PokeA(*dst + i, PeekA(*p + i))
      i = i + 1
    Wend
    *dst = *dst + n
    off = off + n
    count = count - n
    If off >= ext_blockSize
      off = off - ext_blockSize
      block = block + 1
    EndIf
  Wend
  ProcedureReturn 1
EndProcedure

; ---- inodes ----------------------------------------------------------
Procedure.i ext_HasSuper(group.i)
  Define p.i
  Define base.i
  If group < 2
    ProcedureReturn 1
  EndIf
  base = 3
  While base <= 7
    p = base
    While p < group
      p = p * base
    Wend
    If p = group
      ProcedureReturn 1
    EndIf
    base = base + 2
  Wend
  ProcedureReturn 0
EndProcedure

Procedure.i ext_LoadNode(which.i, ino.i)
  Define group.i
  Define perBlock.i
  Define block.i
  Define table.i
  Define off.i
  Define *n
  *n = ext_Node(which)
  PokeI(*n + #EXT_NODE_INO, 0)
  If ino < 1 Or ino > ext_inodes
    ProcedureReturn ext_Fail(#EXT_E_INODE)
  EndIf
  group = (ino - 1) / ext_inodesPerGroup
  perBlock = ext_blockSize / ext_descSize
  block = ext_firstData + 1 + group / perBlock
  If (ext_incompat & #EXT_F_META_BG) <> 0 And group / perBlock >= ext_firstMeta
    ; each run of groups keeps its own descriptors in its first group
    off = (group / perBlock) * perBlock
    block = ext_firstData + off * ext_perGroup + ext_HasSuper(off)
  EndIf
  If ext_Get(block, (group % perBlock) * ext_descSize, @ext_small[0], 64) = 0
    ProcedureReturn 0
  EndIf
  table = part_U32(@ext_small[0], 8)
  If ext_descSize >= 64
    table = table | (part_U32(@ext_small[0], 40) << 32)
  EndIf
  off = ((ino - 1) % ext_inodesPerGroup) * ext_inodeSize
  If ext_Get(table + off / ext_blockSize, off % ext_blockSize, *n, 128) = 0
    ProcedureReturn 0
  EndIf
  PokeI(*n + #EXT_NODE_MODE, part_U16(*n, 0))
  PokeI(*n + #EXT_NODE_FLAGS, part_U32(*n, 32))
  off = part_U32(*n, 4)
  If (part_U16(*n, 0) & $F000) = $8000 Or (part_U16(*n, 0) & $F000) = $4000
    off = off | (part_U32(*n, 108) << 32)
  EndIf
  If off < 0 Or part_U16(*n, 0) = 0
    ProcedureReturn ext_Fail(#EXT_E_INODE)
  EndIf
  PokeI(*n + #EXT_NODE_SIZE, off)
  PokeI(*n + #EXT_NODE_INO, ino)
  ProcedureReturn 1
EndProcedure

; ---- where a file's blocks are ---------------------------------------
; Bytes of the extent tree: block 0 is its root inside the inode.
Procedure.i ext_TreeGet(*n, block.i, off.i, *dst, count.i)
  Define i.i
  If block <> 0
    ProcedureReturn ext_Get(block, off, *dst, count)
  EndIf
  If off + count > 60
    ProcedureReturn ext_Fail(#EXT_E_MAP)
  EndIf
  i = 0
  While i < count
    PokeA(*dst + i, PeekA(*n + 40 + off + i))
    i = i + 1
  Wend
  ProcedureReturn 1
EndProcedure

Procedure.i ext_MapExtent(*n, at.i)
  Define block.i
  Define depth.i
  Define entries.i
  Define lo.i
  Define hi.i
  Define mid.i
  Define first.i
  Define limit.i
  Define len.i
  Define wantDepth.i
  Dim e.a[16]
  block = 0
  wantDepth = -1
  limit = $100000000
  While 1
    If ext_TreeGet(*n, block, 0, @e[0], 12) = 0
      ProcedureReturn 0
    EndIf
    entries = part_U16(@e[0], 2)
    depth = part_U16(@e[0], 6)
    len = (ext_blockSize - 12) / 12
    If block = 0
      len = 4
    EndIf
    If part_U16(@e[0], 0) <> $F30A Or entries > len Or depth > 5 Or (wantDepth >= 0 And depth <> wantDepth)
      ProcedureReturn ext_Fail(#EXT_E_MAP)
    EndIf
    ; the last entry that begins at or before `at`
    lo = 0
    hi = entries
    While lo < hi
      mid = (lo + hi) / 2
      If ext_TreeGet(*n, block, 12 + mid * 12, @e[0], 12) = 0
        ProcedureReturn 0
      EndIf
      If part_U32(@e[0], 0) <= at
        lo = mid + 1
      Else
        hi = mid
        If part_U32(@e[0], 0) < limit
          limit = part_U32(@e[0], 0)
        EndIf
      EndIf
    Wend
    If lo = 0
      ext_mapPhys = 0
      ext_mapRun = limit - at
      ProcedureReturn 1
    EndIf
    If ext_TreeGet(*n, block, 12 + (lo - 1) * 12, @e[0], 12) = 0
      ProcedureReturn 0
    EndIf
    first = part_U32(@e[0], 0)
    If depth = 0
      len = part_U16(@e[0], 4)
      mid = part_U32(@e[0], 8) | (part_U16(@e[0], 6) << 32)
      If len > 32768                        ; allocated and never written: zeros
        len = len - 32768
        mid = 0
      EndIf
      If at >= first + len
        ext_mapPhys = 0
        ext_mapRun = limit - at
        ProcedureReturn 1
      EndIf
      ext_mapRun = first + len - at
      ext_mapPhys = 0
      If mid <> 0
        ext_mapPhys = mid + at - first
        If mid + len > ext_blocks
          ProcedureReturn ext_Fail(#EXT_E_MAP)
        EndIf
      EndIf
      ProcedureReturn 1
    EndIf
    wantDepth = depth - 1
    block = part_U32(@e[0], 4) | (part_U16(@e[0], 8) << 32)
    If block = 0
      ProcedureReturn ext_Fail(#EXT_E_MAP)
    EndIf
  Wend
EndProcedure

; ext2 and ext3: twelve blocks by number, then one, two and three levels of
; tables of block numbers. How far the blocks follow one another is counted
; as far as the caller wants to go, not to the end of the table.
Procedure.i ext_MapTable(*n, at.i, want.i)
  Define per.i
  Define level.i
  Define span.i
  Define index.i
  Define block.i
  Define i.i
  Define v.i
  Dim e.a[8]
  per = ext_blockSize / 4
  If at < 12
    ext_mapPhys = part_U32(*n, 40 + at * 4)
    ext_mapRun = 1
    While at + ext_mapRun < 12 And ext_mapPhys <> 0 And part_U32(*n, 40 + (at + ext_mapRun) * 4) = ext_mapPhys + ext_mapRun
      ext_mapRun = ext_mapRun + 1
    Wend
    ProcedureReturn 1
  EndIf
  at = at - 12
  level = 1
  span = per
  While level < 4 And at >= span
    at = at - span
    span = span * per
    level = level + 1
  Wend
  If level > 3
    ProcedureReturn ext_Fail(#EXT_E_MAP)
  EndIf
  block = part_U32(*n, 40 + (11 + level) * 4)
  While level > 0 And block <> 0
    span = span / per
    index = at / span
    at = at % span
    If ext_Get(block, index * 4, @e[0], 4) = 0
      ProcedureReturn 0
    EndIf
    v = part_U32(@e[0], 0)
    If level = 1
      i = 1
      While v <> 0 And index + i < per And i < want
        If ext_Get(block, (index + i) * 4, @e[0], 4) = 0
          ProcedureReturn 0
        EndIf
        If part_U32(@e[0], 0) <> v + i
          Break
        EndIf
        i = i + 1
      Wend
      ext_mapPhys = v
      ext_mapRun = i
      ProcedureReturn 1
    EndIf
    block = v
    level = level - 1
  Wend
  ext_mapPhys = 0
  ext_mapRun = span - at
  ProcedureReturn 1
EndProcedure

; Block `at` of a file, and how many behind it follow on the medium: at least
; one, and no more than the caller `want`s where counting costs reads.
Procedure.i ext_Map(*n, at.i, want.i)
  Define ok.i
  Define run.i
  If (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_EXTENTS) <> 0
    ok = ext_MapExtent(*n, at)
  Else
    ok = ext_MapTable(*n, at, want)
  EndIf
  If ok = 0
    ProcedureReturn 0
  EndIf
  If ext_mapRun < 1
    ProcedureReturn ext_Fail(#EXT_E_MAP)
  EndIf
  If ext_mapPhys <> 0 And ext_mapPhys + ext_mapRun > ext_blocks
    ProcedureReturn ext_Fail(#EXT_E_MAP)
  EndIf
  ; blocks with a newer copy in the journal are read one by one
  If ext_mapPhys <> 0 And ext_logLive <> 0
    run = 0
    While run < ext_mapRun And ext_logKey[ext_LogSlot(ext_mapPhys + run)] = 0
      run = run + 1
    Wend
    ext_mapRun = run
    If run = 0
      ext_mapRun = 1
    EndIf
  EndIf
  ProcedureReturn 1
EndProcedure

; `count` bytes at `pos` of a file or folder. The caller stays inside it.
Procedure.i ext_NodeRead(*n, pos.i, *dst, count.i)
  Define off.i
  Define take.i
  Define i.i
  Define lba.i
  If (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_INLINE) <> 0
    If pos + count > 60
      ProcedureReturn ext_Fail(#EXT_E_INLINE)
    EndIf
    i = 0
    While i < count
      PokeA(*dst + i, PeekA(*n + 40 + pos + i))
      i = i + 1
    Wend
    ProcedureReturn 1
  EndIf
  While count > 0
    off = pos % ext_blockSize
    If ext_Map(*n, pos / ext_blockSize, (off + count + ext_blockSize - 1) / ext_blockSize) = 0
      ProcedureReturn 0
    EndIf
    take = ext_mapRun * ext_blockSize - off
    If take > count
      take = count
    EndIf
    If ext_mapPhys = 0
      i = 0
      While i < take
        PokeA(*dst + i, 0)
        i = i + 1
      Wend
    ElseIf (pos & 511) <> 0 Or take < 512
      ; up to the next whole block of the medium
      i = 512 - (pos & 511)
      If take > i
        take = i
      EndIf
      If ext_Get(ext_mapPhys + off / ext_blockSize, off % ext_blockSize, *dst, take) = 0
        ProcedureReturn 0
      EndIf
    Else
      take = take & ~511
      lba = ext_BlockLba(ext_mapPhys)
      If lba < 0
        ProcedureReturn ext_Fail(#EXT_E_MAP)
      EndIf
      If ext_reader(lba + off / 512, take / 512, *dst) = 0
        ProcedureReturn ext_Fail(#EXT_E_READ)
      EndIf
      If off = 0 And ext_Masked(ext_mapPhys) <> 0
        PokeA(*dst, $C0) : PokeA(*dst + 1, $3B) : PokeA(*dst + 2, $39) : PokeA(*dst + 3, $98)
      EndIf
    EndIf
    pos = pos + take
    *dst = *dst + take
    count = count - take
  Wend
  ProcedureReturn 1
EndProcedure

; ---- the journal -----------------------------------------------------
Procedure.i ext_LogRead(index.i, off.i, *dst, count.i)
  If ext_Map(ext_Node(#EXT_LOG), index, 1) = 0
    ProcedureReturn 0
  EndIf
  If ext_mapPhys = 0
    ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
  EndIf
  ProcedureReturn ext_Get(ext_mapPhys, off, *dst, count)
EndProcedure

; The completed transactions of a volume that was not unmounted. Three
; walks, as jbd2 does it: how far the commits reach, which blocks were
; given up again (revoked) and when, and then where the newest copy of
; every other block is.
Procedure.i ext_ReadJournal(ino.i)
  Define pass.i
  Define features.i
  Define total.i
  Define first.i
  Define start.i
  Define sequence.i
  Define seq.i
  Define at.i
  Define last.i
  Define kind.i
  Define tagBytes.i
  Define tail.i
  Define off.i
  Define flags.i
  Define block.i
  Define n.i
  Define i.i
  Define width.i
  Define steps.i
  Define held.i
  Dim h.a[32]
  If ext_LoadNode(#EXT_LOG, ino) = 0
    ProcedureReturn 0
  EndIf
  If ext_LogRead(0, 0, @ext_small[0], 48) = 0
    ProcedureReturn 0
  EndIf
  kind = ext_BE32(@ext_small[0] + 4)
  total = ext_BE32(@ext_small[0] + 16)
  first = ext_BE32(@ext_small[0] + 20)
  sequence = ext_BE32(@ext_small[0] + 24)
  start = ext_BE32(@ext_small[0] + 28)
  features = 0
  If kind = 4
    features = ext_BE32(@ext_small[0] + 40)
  EndIf
  If ext_BE32(@ext_small[0]) <> $C03B3998 Or (kind <> 3 And kind <> 4) Or ext_BE32(@ext_small[0] + 12) <> ext_blockSize Or (features & ~$1F) <> 0
    ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
  EndIf
  If start = 0                              ; nothing in it
    ProcedureReturn 1
  EndIf
  If first < 1 Or total <= first Or start < first Or start >= total
    ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
  EndIf
  tagBytes = 8
  If (features & $10) <> 0
    tagBytes = 16
  Else
    If (features & 2) <> 0 : tagBytes = 12 : EndIf
    If (features & 8) <> 0 : tagBytes = tagBytes + 2 : EndIf
  EndIf
  tail = 0
  If (features & $18) <> 0
    tail = 4
  EndIf
  width = 4
  If (features & 2) <> 0
    width = 8
  EndIf
  last = sequence - 1
  pass = 0
  While pass < 3
    at = start
    seq = sequence
    steps = 0
    While steps < total And (pass = 0 Or seq <= last)
      If ext_LogRead(at, 0, @h[0], 16) = 0
        ProcedureReturn 0
      EndIf
      If ext_BE32(@h[0]) <> $C03B3998 Or ext_BE32(@h[0] + 8) <> seq
        Break
      EndIf
      kind = ext_BE32(@h[0] + 4)
      n = 0                                 ; the blocks behind this one that belong to it
      Select kind
        Case 1
          off = 12
          Repeat
            If off + tagBytes > ext_blockSize - tail
              ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
            EndIf
            If ext_LogRead(at, off, @h[0], tagBytes) = 0
              ProcedureReturn 0
            EndIf
            block = ext_BE32(@h[0])
            If (features & $10) <> 0
              flags = ext_BE32(@h[0] + 4)
            Else
              flags = (PeekA(@h[0] + 6) << 8) | PeekA(@h[0] + 7)
            EndIf
            If (features & 2) <> 0
              block = block | (ext_BE32(@h[0] + 8) << 32)
            EndIf
            n = n + 1
            If pass = 2 And (flags & 4) = 0
              i = ext_RevSlot(block)
              held = Bool(ext_revKey[i] <> 0 And ext_revSeq[i] >= seq)
              If held = 0
                i = at + n
                If i >= total : i = i - total + first : EndIf
                If ext_Map(ext_Node(#EXT_LOG), i, 1) = 0 Or ext_mapPhys = 0 Or block >= ext_blocks
                  ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
                EndIf
                i = ext_mapPhys * 2 + (flags & 1)
                If ext_logCount >= #EXT_LOG_SLOTS * 3 / 4
                  ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
                EndIf
                held = ext_LogSlot(block)
                If ext_logKey[held] = 0
                  ext_logKey[held] = block + 1
                  ext_logCount = ext_logCount + 1
                EndIf
                ext_logAt[held] = i
              EndIf
            EndIf
            off = off + tagBytes
            If (flags & 2) = 0
              off = off + 16
            EndIf
          Until (flags & 8) <> 0
        Case 2
          If pass = 0
            last = seq
          EndIf
          seq = seq + 1
        Case 5
          If pass = 1
            If ext_LogRead(at, 12, @h[0], 4) = 0
              ProcedureReturn 0
            EndIf
            i = ext_BE32(@h[0])
            off = 16
            While off + width <= i And off + width <= ext_blockSize
              If ext_LogRead(at, off, @h[0], width) = 0
                ProcedureReturn 0
              EndIf
              block = ext_BE32(@h[0])
              If width = 8
                block = (block << 32) | ext_BE32(@h[0] + 4)
              EndIf
              If ext_revokeCount >= #EXT_REVOKES * 3 / 4
                ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
              EndIf
              held = ext_RevSlot(block)
              If ext_revKey[held] = 0
                ext_revKey[held] = block + 1
                ext_revokeCount = ext_revokeCount + 1
              EndIf
              ext_revSeq[held] = seq
              off = off + width
            Wend
          EndIf
        Default
          Break
      EndSelect
      at = at + 1 + n
      steps = steps + 1 + n
      If at >= total
        at = at - total + first
      EndIf
    Wend
    pass = pass + 1
  Wend
  ProcedureReturn 1
EndProcedure

; ---- mounting --------------------------------------------------------
Procedure.i ExtMount(partition.i)
  Define i.i
  Define log.i
  Define *s
  ext_mounted = 0
  ext_open = 0
  ext_dirOpen = 0
  ext_error = #EXT_E_NONE
  ext_logCount = 0
  ext_logLive = 0
  ext_revokeCount = 0
  If *ext_reader = 0
    ProcedureReturn ext_Fail(#EXT_E_NO_READER)
  EndIf
  If PartLocate(@ext_ReadOne, partition) = 0
    Select part_error
      Case #PART_E_READ : ProcedureReturn 0
      Case #PART_E_NO_TABLE : ProcedureReturn ext_Fail(#EXT_E_NO_TABLE)
    EndSelect
    ProcedureReturn ext_Fail(#EXT_E_PARTITION)
  EndIf
  ext_lba0 = part_lba
  ext_partBlocks = part_blocks
  If ext_partBlocks > 0 And ext_partBlocks < 8
    ProcedureReturn ext_Fail(#EXT_E_NOT_EXT)
  EndIf
  *s = @ext_cache[0]
  If ext_reader(ext_lba0 + 2, 2, *s) = 0
    ProcedureReturn ext_Fail(#EXT_E_READ)
  EndIf
  If part_U16(*s, 56) <> $EF53
    ProcedureReturn ext_Fail(#EXT_E_NOT_EXT)
  EndIf
  i = part_U32(*s, 24)
  ext_incompat = part_U32(*s, 96)
  If part_U32(*s, 76) = 0                   ; revision 0 has neither features nor another inode size
    ext_incompat = 0
  EndIf
  If i > 6
    ProcedureReturn ext_Fail(#EXT_E_SUPER)
  EndIf
  ext_blockSize = 1024 << i
  ext_secs = ext_blockSize / 512
  ext_unit = ext_blockSize
  If ext_unit > #EXT_UNIT_MAX
    ext_unit = #EXT_UNIT_MAX
  EndIf
  ext_inodes = part_U32(*s, 0)
  ext_blocks = part_U32(*s, 4)
  ext_firstData = part_U32(*s, 20)
  ext_perGroup = part_U32(*s, 32)
  ext_inodesPerGroup = part_U32(*s, 40)
  ext_inodeSize = 128
  If part_U32(*s, 76) <> 0
    ext_inodeSize = part_U16(*s, 88)
  EndIf
  ext_descSize = 32
  If (ext_incompat & #EXT_F_64BIT) <> 0
    ext_blocks = ext_blocks | (part_U32(*s, 336) << 32)
    ext_descSize = part_U16(*s, 254)
  EndIf
  ext_firstMeta = part_U32(*s, 260)
  log = part_U32(*s, 224)
  If (ext_incompat & (#EXT_F_COMPRESSION | #EXT_F_JOURNAL_DEV)) <> 0 Or (ext_incompat & ~#EXT_F_KNOWN) <> 0
    ProcedureReturn ext_Fail(#EXT_E_FEATURE)
  EndIf
  If ext_blocks < 8 Or ext_inodes < 11 Or ext_perGroup < 8 Or ext_perGroup > ext_blockSize * 64 Or ext_inodesPerGroup < 1 Or ext_inodeSize < 128 Or ext_inodeSize > ext_blockSize Or (ext_inodeSize & (ext_inodeSize - 1)) <> 0 Or ext_descSize < 32 Or ext_descSize > ext_blockSize Or (ext_descSize & (ext_descSize - 1)) <> 0 Or ext_firstData <> Bool(ext_blockSize = 1024)
    ProcedureReturn ext_Fail(#EXT_E_SUPER)
  EndIf
  If ext_partBlocks > 0 And ext_blocks > ext_partBlocks / ext_secs
    ProcedureReturn ext_Fail(#EXT_E_SUPER)
  EndIf
  i = 0
  While i < #EXT_CACHE_SLOTS
    ext_cacheKey[i] = 0
    i = i + 1
  Wend
  ext_cacheNext = 0
  If (ext_incompat & #EXT_F_RECOVER) <> 0
    i = 0
    While i < #EXT_LOG_SLOTS
      ext_logKey[i] = 0
      i = i + 1
    Wend
    i = 0
    While i < #EXT_REVOKES
      ext_revKey[i] = 0
      i = i + 1
    Wend
    If log = 0
      ProcedureReturn ext_Fail(#EXT_E_JOURNAL)
    EndIf
    If ext_ReadJournal(log) = 0
      If ext_error <> #EXT_E_READ
        ext_error = #EXT_E_JOURNAL
      EndIf
      ProcedureReturn 0
    EndIf
    ext_logLive = Bool(ext_logCount > 0)
    ; what was read before is what stood there without the journal
    i = 0
    While i < #EXT_CACHE_SLOTS
      ext_cacheKey[i] = 0
      i = i + 1
    Wend
  EndIf
  If ext_LoadNode(#EXT_WALK, 2) = 0
    ProcedureReturn 0
  EndIf
  If (PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_MODE) & $F000) <> $4000
    ProcedureReturn ext_Fail(#EXT_E_SUPER)
  EndIf
  ext_mounted = 1
  ProcedureReturn 1
EndProcedure

Procedure.i ExtUnmount()
  ext_mounted = 0
  ext_open = 0
  ext_dirOpen = 0
  ProcedureReturn 1
EndProcedure

; ---- folders ---------------------------------------------------------
; The entry at *place of a folder, name included. 1, 0 behind the last one, -1
; for a folder that does not hold together. Hash trees need nothing here: to
; a plain walk their blocks look like empty entries, on purpose.
Procedure.i ext_Entry(*n, *place)
  Define pos.i
  Define len.i
  Define size.i
  Define base.i
  base = 0
  size = PeekI(*n + #EXT_NODE_SIZE)
  While 1
    pos = PeekI(*place)
    If (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_INLINE) <> 0
      ; the first four bytes are the parent folder, and there is no "."
      If pos = 0
        pos = 4
      EndIf
      If size > 60
        ext_Fail(#EXT_E_INLINE)
        ProcedureReturn -1
      EndIf
    EndIf
    If pos + 8 > size
      ProcedureReturn 0
    EndIf
    If ext_NodeRead(*n, pos, @ext_small[0], 8) = 0
      ProcedureReturn -1
    EndIf
    ext_dirIno = part_U32(@ext_small[0], 0)
    len = part_U16(@ext_small[0], 4)
    ext_dirNameLen = ext_small[6]
    ext_dirType = ext_small[7]
    If (ext_incompat & #EXT_F_FILETYPE) = 0
      ext_dirNameLen = part_U16(@ext_small[0], 6)
      ext_dirType = 0
    EndIf
    If ext_blockSize = 65536 And (len = 65535 Or len = 0)
      len = 65536
    EndIf
    If len < 8 Or (len & 3) <> 0 Or (pos % ext_blockSize) + len > ext_blockSize Or ext_dirNameLen > 255 Or (ext_dirIno <> 0 And ext_dirNameLen + 8 > len)
      ext_Fail(#EXT_E_DIR)
      ProcedureReturn -1
    EndIf
    PokeI(*place, pos + len)
    If ext_dirIno <> 0
      If ext_dirNameLen = 0
        ext_Fail(#EXT_E_DIR)
        ProcedureReturn -1
      EndIf
      If ext_NodeRead(*n, pos + 8, @ext_dirName[0], ext_dirNameLen) = 0
        ProcedureReturn -1
      EndIf
      ProcedureReturn 1
    EndIf
  Wend
EndProcedure

; The path in ext_path, from the root to the node #EXT_WALK. Links are
; followed; the last one only when `follow` is set.
Procedure.i ext_Walk(*path, follow.i)
  Define i.i
  Define p.i
  Define len.i
  Define links.i
  Define rc.i
  Define pos.i
  Define last.i
  Define size.i
  Define parent.i
  Define *n
  *n = ext_Node(#EXT_WALK)
  If ext_mounted = 0
    ProcedureReturn ext_Fail(#EXT_E_NOT_MOUNTED)
  EndIf
  ext_error = #EXT_E_NONE
  If *path = 0
    ProcedureReturn ext_Fail(#EXT_E_PATH)
  EndIf
  i = 0
  While PeekA(*path + i) <> 0
    If i >= #EXT_PATH_BYTES - 1
      ProcedureReturn ext_Fail(#EXT_E_PATH)
    EndIf
    ext_path[i] = PeekA(*path + i)
    i = i + 1
  Wend
  ext_path[i] = 0
  If ext_LoadNode(#EXT_WALK, 2) = 0
    ProcedureReturn 0
  EndIf
  p = 0
  links = 0
  While 1
    While ext_path[p] = 47
      p = p + 1
    Wend
    If ext_path[p] = 0
      ProcedureReturn 1
    EndIf
    len = 0
    While ext_path[p + len] <> 0 And ext_path[p + len] <> 47
      len = len + 1
    Wend
    If len > 255
      ProcedureReturn ext_Fail(#EXT_E_PATH)
    EndIf
    If (PeekI(*n + #EXT_NODE_MODE) & $F000) <> $4000
      ProcedureReturn ext_Fail(#EXT_E_NOT_DIR)
    EndIf
    If (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_ENCRYPT) <> 0
      ProcedureReturn ext_Fail(#EXT_E_ENCRYPTED)
    EndIf
    parent = PeekI(*n + #EXT_NODE_INO)
    pos = 0
    Repeat
      rc = ext_Entry(*n, @pos)
      If rc < 0
        ProcedureReturn 0
      EndIf
      If rc = 0
        ProcedureReturn ext_Fail(#EXT_E_NOT_FOUND)
      EndIf
      i = -1
      If ext_dirNameLen = len
        i = 0
        While i < len And ext_dirName[i] = ext_path[p + i]
          i = i + 1
        Wend
      EndIf
    Until i = len
    If ext_LoadNode(#EXT_WALK, ext_dirIno) = 0
      ProcedureReturn 0
    EndIf
    p = p + len
    last = p
    While ext_path[last] = 47
      last = last + 1
    Wend
    If (PeekI(*n + #EXT_NODE_MODE) & $F000) = $A000 And (follow <> 0 Or ext_path[last] <> 0)
      If ext_linksClosed <> 0 : ProcedureReturn ext_Fail(#EXT_E_LINKS) : EndIf
      links = links + 1
      size = PeekI(*n + #EXT_NODE_SIZE)
      i = 0
      While ext_path[p + i] <> 0
        i = i + 1
      Wend
      If links > 16 Or size < 1 Or size + i >= #EXT_PATH_BYTES - 1
        ProcedureReturn ext_Fail(#EXT_E_LINKS)
      EndIf
      If (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_ENCRYPT) <> 0
        ProcedureReturn ext_Fail(#EXT_E_ENCRYPTED)
      EndIf
      If size < 60 And (PeekI(*n + #EXT_NODE_FLAGS) & #EXT_INODE_EXTENTS) = 0
        i = 0
        While i < size
          ext_link[i] = PeekA(*n + 40 + i)
          i = i + 1
        Wend
      ElseIf ext_NodeRead(*n, 0, @ext_link[0], size) = 0
        ProcedureReturn 0
      EndIf
      ; what the link says, and behind it the rest of the path
      i = 0
      Repeat
        ext_link[size + i] = ext_path[p + i]
        i = i + 1
      Until ext_path[p + i - 1] = 0
      i = 0
      Repeat
        ext_path[i] = ext_link[i]
        i = i + 1
      Until ext_link[i - 1] = 0
      p = 0
      If ext_path[0] = 47
        parent = 2
      EndIf
      If ext_LoadNode(#EXT_WALK, parent) = 0
        ProcedureReturn 0
      EndIf
    EndIf
  Wend
EndProcedure

Procedure ext_CopyNode(from.i, to_.i)
  Define i.i
  i = 0
  While i < #EXT_NODE_BYTES
    ext_nodes[to_ * #EXT_NODE_BYTES + i] = ext_nodes[from * #EXT_NODE_BYTES + i]
    i = i + 1
  Wend
EndProcedure

; ---- files -----------------------------------------------------------
Procedure.i ExtOpen(*path)
  Define mode.i
  ext_open = 0
  If ext_Walk(*path, 1) = 0
    ProcedureReturn 0
  EndIf
  mode = PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_MODE) & $F000
  If mode = $4000
    ProcedureReturn ext_Fail(#EXT_E_IS_DIR)
  EndIf
  If mode <> $8000
    ProcedureReturn ext_Fail(#EXT_E_SPECIAL)
  EndIf
  If (PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_FLAGS) & #EXT_INODE_ENCRYPT) <> 0
    ProcedureReturn ext_Fail(#EXT_E_ENCRYPTED)
  EndIf
  ext_CopyNode(#EXT_WALK, #EXT_FILE)
  ext_pos = 0
  ext_open = 1
  ProcedureReturn 1
EndProcedure

Procedure ExtClose()
  ext_open = 0
EndProcedure

Procedure.i ExtIsOpen()
  ProcedureReturn ext_open
EndProcedure

Procedure.i ExtSize()
  If ext_open = 0
    ProcedureReturn ext_Fail(#EXT_E_NO_FILE)
  EndIf
  ProcedureReturn PeekI(ext_Node(#EXT_FILE) + #EXT_NODE_SIZE)
EndProcedure

Procedure.i ExtTell()
  ProcedureReturn ext_pos
EndProcedure

Procedure.i ExtSeek(position.i)
  If ext_open = 0
    ProcedureReturn ext_Fail(#EXT_E_NO_FILE)
  EndIf
  If position < 0 Or position > ExtSize()
    ProcedureReturn ext_Fail(#EXT_E_SEEK)
  EndIf
  ext_pos = position
  ProcedureReturn 1
EndProcedure

; Bytes read, 0 at the end, -1 with the reason.
Procedure.i ExtRead(*dst, count.i)
  If ext_open = 0
    ext_Fail(#EXT_E_NO_FILE)
    ProcedureReturn -1
  EndIf
  If *dst = 0 Or count < 0
    ext_Fail(#EXT_E_SEEK)
    ProcedureReturn -1
  EndIf
  ext_error = #EXT_E_NONE
  If count > ExtSize() - ext_pos
    count = ExtSize() - ext_pos
  EndIf
  If count <= 0
    ProcedureReturn 0
  EndIf
  If ext_NodeRead(ext_Node(#EXT_FILE), ext_pos, *dst, count) = 0
    ProcedureReturn -1
  EndIf
  ext_pos = ext_pos + count
  ProcedureReturn count
EndProcedure

; ---- listing ---------------------------------------------------------
Procedure.i ExtDirOpen(*path)
  ext_dirOpen = 0
  If ext_Walk(*path, 1) = 0
    ProcedureReturn 0
  EndIf
  If (PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_MODE) & $F000) <> $4000
    ProcedureReturn ext_Fail(#EXT_E_NOT_DIR)
  EndIf
  If (PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_FLAGS) & #EXT_INODE_ENCRYPT) <> 0
    ProcedureReturn ext_Fail(#EXT_E_ENCRYPTED)
  EndIf
  ext_CopyNode(#EXT_WALK, #EXT_DIR)
  ext_dirPos = 0
  ext_dirOpen = 1
  ProcedureReturn 1
EndProcedure

Procedure.i ExtDirRewind()
  If ext_dirOpen = 0
    ProcedureReturn ext_Fail(#EXT_E_NOT_DIR)
  EndIf
  ext_dirPos = 0
  ProcedureReturn 1
EndProcedure

; The next entry: 1, 0 at the end, -1 with the reason. "." and ".." are not
; told, as on the other formats.
Procedure.i ExtDirNext()
  Define rc.i
  If ext_dirOpen = 0
    ext_Fail(#EXT_E_NOT_DIR)
    ProcedureReturn -1
  EndIf
  ext_error = #EXT_E_NONE
  Repeat
    rc = ext_Entry(ext_Node(#EXT_DIR), @ext_dirPos)
    If rc <= 0
      ProcedureReturn rc
    EndIf
  Until ext_dirName[0] <> 46 Or ext_dirNameLen > 2 Or (ext_dirNameLen = 2 And ext_dirName[1] <> 46)
  If ext_LoadNode(#EXT_WALK, ext_dirIno) = 0
    ProcedureReturn -1
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i ExtDirNameUtf8(*dst, capacity.i)
  Define i.i
  If ext_dirNameLen >= capacity
    ProcedureReturn -1
  EndIf
  i = 0
  While i < ext_dirNameLen
    PokeA(*dst + i, ext_dirName[i])
    i = i + 1
  Wend
  PokeA(*dst + i, 0)
  ProcedureReturn i
EndProcedure

Procedure.i ExtDirIsDir()
  ProcedureReturn Bool((PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_MODE) & $F000) = $4000)
EndProcedure

Procedure.i ExtDirSize()
  If ExtDirIsDir() <> 0
    ProcedureReturn 0
  EndIf
  ProcedureReturn PeekI(ext_Node(#EXT_WALK) + #EXT_NODE_SIZE)
EndProcedure

; The open file and the listing, put aside and taken back: see THE CURSORS PUT ASIDE in fat32.pbi.
#EXT_CURSOR_WORDS = 5 + 2 * #EXT_NODE_BYTES / 8
Procedure ExtCursorKeep(*r)
  Define i.i
  PokeI(*r, ext_open) : PokeI(*r + 8, ext_pos) : PokeI(*r + 16, ext_dirOpen) : PokeI(*r + 24, ext_dirPos) : PokeI(*r + 32, ext_error)
  For i = 0 To 2 * #EXT_NODE_BYTES / 8 - 1
    PokeI(*r + 40 + i * 8, PeekI(@ext_nodes[0] + i * 8))      ; #EXT_FILE and #EXT_DIR, which lie first
  Next
EndProcedure
Procedure ExtCursorBack(*r)
  Define i.i
  ext_open = PeekI(*r) : ext_pos = PeekI(*r + 8) : ext_dirOpen = PeekI(*r + 16) : ext_dirPos = PeekI(*r + 24) : ext_error = PeekI(*r + 32)
  For i = 0 To 2 * #EXT_NODE_BYTES / 8 - 1
    PokeI(@ext_nodes[0] + i * 8, PeekI(*r + 40 + i * 8))
  Next
EndProcedure

; Which file is open and which folder is listed, by the inode.
Procedure.i ExtFileIs()
  ProcedureReturn PeekI(ext_Node(#EXT_FILE) + #EXT_NODE_INO)
EndProcedure
Procedure.i ExtDirIs()
  ProcedureReturn PeekI(ext_Node(#EXT_DIR) + #EXT_NODE_INO)
EndProcedure

Procedure.i ExtBytesPerCluster()
  ProcedureReturn ext_blockSize
EndProcedure

; Blocks of a volume that was not unmounted that are read from its journal.
Procedure.i ExtJournalBlocks()
  ProcedureReturn ext_logCount
EndProcedure

; Where a file is when it lies in one piece. See FsExtentOf.
Procedure.i ExtExtentOf(*path, *firstLba, *blocks, *bytes)
  Define at.i
  Define count.i
  Define first.i
  Define size.i
  If ExtOpen(*path) = 0
    ProcedureReturn 0
  EndIf
  ext_open = 0
  size = PeekI(ext_Node(#EXT_FILE) + #EXT_NODE_SIZE)
  count = (size + ext_blockSize - 1) / ext_blockSize
  If count = 0 Or (PeekI(ext_Node(#EXT_FILE) + #EXT_NODE_FLAGS) & #EXT_INODE_INLINE) <> 0
    ProcedureReturn ext_Fail(#EXT_E_FRAGMENTED)
  EndIf
  at = 0
  first = 0
  While at < count
    If ext_Map(ext_Node(#EXT_FILE), at, count - at) = 0
      ProcedureReturn 0
    EndIf
    If at = 0
      first = ext_mapPhys
    EndIf
    If ext_mapPhys = 0 Or ext_mapPhys <> first + at Or ext_BlockLba(ext_mapPhys) <> ext_lba0 + ext_mapPhys * ext_secs
      ProcedureReturn ext_Fail(#EXT_E_FRAGMENTED)
    EndIf
    at = at + ext_mapRun
  Wend
  If *firstLba <> 0 : PokeI(*firstLba, ext_lba0 + first * ext_secs) : EndIf
  If *blocks <> 0 : PokeI(*blocks, count * ext_secs) : EndIf
  If *bytes <> 0 : PokeI(*bytes, size) : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i ExtRefuseWrite()
  ProcedureReturn ext_Fail(#EXT_E_READ_ONLY)
EndProcedure

Procedure.i ExtErrorText()
  Select ext_error
    Case #EXT_E_NONE : ProcedureReturn "ext4: no error"
    Case #EXT_E_NO_READER : ProcedureReturn "ext4 error 1: no block reader is installed; bring the storage medium up first"
    Case #EXT_E_READ : ProcedureReturn "ext4 error 2: the medium did not read; check that it is still connected"
    Case #EXT_E_NO_TABLE : ProcedureReturn "ext4 error 3: the medium has neither a partition table nor a volume at its start"
    Case #EXT_E_PARTITION : ProcedureReturn "ext4 error 4: there is no partition of that number on this medium, or its table does not check out"
    Case #EXT_E_NOT_EXT : ProcedureReturn "ext4 error 5: the partition holds no ext2, ext3 or ext4 volume"
    Case #EXT_E_SUPER : ProcedureReturn "ext4 error 6: the volume's superblock describes something impossible; check the volume on a Linux computer"
    Case #EXT_E_FEATURE : ProcedureReturn "ext4 error 7: the volume uses a feature this driver does not know, so nothing on it is read"
    Case #EXT_E_NOT_MOUNTED : ProcedureReturn "ext4 error 8: no ext4 volume is mounted"
    Case #EXT_E_PATH : ProcedureReturn "ext4 error 9: that path is empty or too long"
    Case #EXT_E_NOT_FOUND : ProcedureReturn "ext4 error 10: no file or folder of that name; names on a Linux volume tell capitals from small letters"
    Case #EXT_E_IS_DIR : ProcedureReturn "ext4 error 11: that is a folder, not a file"
    Case #EXT_E_NOT_DIR : ProcedureReturn "ext4 error 12: that is a file, not a folder"
    Case #EXT_E_NO_FILE : ProcedureReturn "ext4 error 13: no file is open"
    Case #EXT_E_INODE : ProcedureReturn "ext4 error 14: the volume names a file that cannot exist; check the volume on a Linux computer"
    Case #EXT_E_MAP : ProcedureReturn "ext4 error 15: a file's list of blocks is damaged or leaves the volume; check the volume on a Linux computer"
    Case #EXT_E_DIR : ProcedureReturn "ext4 error 16: a folder's list of names is damaged; check the volume on a Linux computer"
    Case #EXT_E_LINKS : ProcedureReturn "ext4 error 17: too many symbolic links, or one that leads nowhere"
    Case #EXT_E_SPECIAL : ProcedureReturn "ext4 error 18: that is a device, a pipe or a socket, not a file"
    Case #EXT_E_ENCRYPTED : ProcedureReturn "ext4 error 19: that file or folder is encrypted"
    Case #EXT_E_SEEK : ProcedureReturn "ext4 error 20: a position outside the file"
    Case #EXT_E_READ_ONLY : ProcedureReturn "ext4 error 21: Linux volumes are read here, never written; copy the file to a FAT or exFAT partition to change it"
    Case #EXT_E_JOURNAL : ProcedureReturn "ext4 error 22: the volume was not unmounted and its journal cannot be followed; mount it once on a Linux computer"
    Case #EXT_E_FRAGMENTED : ProcedureReturn "ext4 error 23: the file is empty or not in one piece"
    Case #EXT_E_INLINE : ProcedureReturn "ext4 error 24: the file or folder is kept inside its inode beyond what this driver reads"
  EndSelect
  ProcedureReturn "ext4: an unknown internal refusal"
EndProcedure
