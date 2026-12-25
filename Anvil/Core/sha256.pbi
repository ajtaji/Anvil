; ======================================================================
;  sha256.pbi - SHA-256 (FIPS 180-4)
; ======================================================================
;
;  Translated from BearSSL (c) 2016 Thomas Pornin - MIT licence.
;  The notice ships as licenses/BearSSL-LICENSE.txt (release condition).
;
;     XIncludeFile "Anvil/Core/sha256.pbi"
;
;  One digest is in progress at a time:
;    Sha256Begin()                 start a fresh digest
;    Sha256Update(src.i, len.i)    absorb len bytes at address src
;    Sha256End(dst.i)              finish; writes 32 bytes at dst
;    Sha256Of(src.i, len.i, dst.i) the one-shot: Begin + Update + End
;    Sha256Snapshot(dst.i)         save the 104-byte running state
;    Sha256Restore(src.i)          reload a 104-byte running state
;
;  The names, the shape and the snapshot are those of the RP2350 library, so a
;  program moves between the families by changing an include line. The file needs
;  no other library and touches no peripheral. It turns EnableExplicit on for the
;  program that includes it.
;
;  SPEED. Whole blocks are read where they lie. On 64-bit Arm the compression
;  function is assembly (sha256_a64.pbi, written by tools/gen_sha256_a64.py); the
;  chips Anvil runs on that lack the SHA instructions, the BCM2711 among them,
;  have nothing faster. Every other processor uses the one in this file, and an
;  Arm build does too with #SHA256_PORTABLE = 1 in front of the include. What
;  either does in a second is in docs/evidence/pi4-tcp-sha256-20261225.
;
;  EVERY ACCESS IS ALIGNED, so the file also works while the MMU is off, when an
;  unaligned one faults. A source at an odd address goes through the block buffer.
;
;  CONSTANT TIME. There is no branch and no address that depends on message bytes;
;  only the length decides what is done.
;
;  WORDS ARE 32 BITS AND .i IS 64. Between operations every word of the state and
;  the schedule is a clean number in 0..$FFFFFFFF, held in eight bytes: PeekI and a
;  stride of eight. In between, sums and rotates may leave anything above bit 31 -
;  a carry only goes up - and the mask at the end of the line cuts it off. A
;  rotate of x is a shift of x | (x << 32), whose low half is the word turned.
;  Bytes are read with PeekA and words with PeekN, which do not extend a sign.
;
;  PROVED on the Raspberry Pi 4 by sha256Proof.pi4, both compression functions:
;  the FIPS vectors, a million times "a", and 400 random messages of 0 to 2,000
;  bytes at every alignment, whole and in random pieces, with a snapshot taken in
;  the middle. The digests come from Python's hashlib. "crypto test sha256" in the
;  monitor checks the vectors the other families are held to.
; ======================================================================
; ==== PORTABLE CORE A64 BEGIN ====
EnableExplicit

#SHA256_W32 = $FFFFFFFF

CompilerIf Not Defined(SHA256_PORTABLE, #PB_Constant)
  #SHA256_PORTABLE = 0
CompilerEndIf
CompilerIf Defined(PMF_CHIP, #PB_Constant)
  ; The Raspberry Pi 3, 4 and 5, the Uno Q and the ROCK Pi 4C.
  CompilerIf #SHA256_PORTABLE = 0 And (#PMF_CHIP = 2837 Or #PMF_CHIP = 2711 Or #PMF_CHIP = 2712 Or #PMF_CHIP = 2290 Or #PMF_CHIP = 3399)
    #SHA256_A64 = 1
  CompilerElse
    #SHA256_A64 = 0
  CompilerEndIf
CompilerElse
  #SHA256_A64 = 0
CompilerEndIf
XIncludeFile "Anvil/Core/sha256_a64.pbi"      ; nothing where it is not wanted

; The running state. A snapshot is exactly this in 104 bytes.
Global Dim Sha256H.i[8]             ; the eight hash words
Global Dim Sha256Blk.i[8]           ; the 64 bytes of a block that is not full yet
Global Sha256CountLo.i              ; bytes so far, the low 32 bits
Global Sha256CountHi.i              ; and the high ones
; The end works on copies, so that the state can go on or be saved after it.
Global Dim Sha256OutBlk.i[16]
Global Dim Sha256OutH.i[8]

CompilerIf #SHA256_A64 = 1
  Procedure sha256_Blocks(state.i, src.i, count.i) : Sha256A64Blocks(state, src, count, ?Sha256KTable) : EndProcedure
CompilerElse
  Global Dim Sha256W.i[64]          ; the message schedule
  ; One round, FIPS 180-4 6.2.2, with the names turned instead of the values moved.
  Macro sha256_R(a, b, c, d, e, f, g, h, n)
    x = e | (e << 32) : h = h + ((x >> 6) ! (x >> 11) ! (x >> 25)) + (((f ! g) & e) ! g) + PeekN(k + n * 4) + PeekI(p + n * 8) : d = (d + h) & #SHA256_W32
    x = a | (a << 32) : h = (h + ((x >> 2) ! (x >> 13) ! (x >> 22)) + ((a & b) | ((a | b) & c))) & #SHA256_W32
  EndMacro
  ; count blocks at src, a multiple of four, into the state.
  Procedure sha256_Blocks(state.i, src.i, count.i)
    Protected a.i, b.i, c.i, d.i, e.i, f.i, g.i, h.i, x.i, y.i, p.i, k.i, last.i, w.i = @Sha256W[0]
    a = PeekI(state) : b = PeekI(state + 8) : c = PeekI(state + 16) : d = PeekI(state + 24) : e = PeekI(state + 32) : f = PeekI(state + 40) : g = PeekI(state + 48) : h = PeekI(state + 56)
    While count > 0
      p = w : last = w + 128
      While p < last
        x = PeekN(src) : PokeI(p, ((x & $FF) << 24) | ((x & $FF00) << 8) | ((x >> 8) & $FF00) | ((x >> 24) & $FF)) : src = src + 4 : p = p + 8
      Wend
      last = w + 512
      While p < last
        x = PeekI(p - 120) : y = PeekI(p - 16)
        PokeI(p, (((x >> 3) ! ((x | (x << 32)) >> 7) ! ((x | (x << 32)) >> 18)) + ((y >> 10) ! ((y | (y << 32)) >> 17) ! ((y | (y << 32)) >> 19)) + PeekI(p - 128) + PeekI(p - 56)) & #SHA256_W32) : p = p + 8
      Wend
      p = w : k = ?Sha256KTable
      While p < last
        sha256_R(a, b, c, d, e, f, g, h, 0)
        sha256_R(h, a, b, c, d, e, f, g, 1)
        sha256_R(g, h, a, b, c, d, e, f, 2)
        sha256_R(f, g, h, a, b, c, d, e, 3)
        sha256_R(e, f, g, h, a, b, c, d, 4)
        sha256_R(d, e, f, g, h, a, b, c, 5)
        sha256_R(c, d, e, f, g, h, a, b, 6)
        sha256_R(b, c, d, e, f, g, h, a, 7)
        p = p + 64 : k = k + 32
      Wend
      a = (a + PeekI(state)) & #SHA256_W32 : b = (b + PeekI(state + 8)) & #SHA256_W32 : c = (c + PeekI(state + 16)) & #SHA256_W32 : d = (d + PeekI(state + 24)) & #SHA256_W32
      e = (e + PeekI(state + 32)) & #SHA256_W32 : f = (f + PeekI(state + 40)) & #SHA256_W32 : g = (g + PeekI(state + 48)) & #SHA256_W32 : h = (h + PeekI(state + 56)) & #SHA256_W32
      PokeI(state, a) : PokeI(state + 8, b) : PokeI(state + 16, c) : PokeI(state + 24, d) : PokeI(state + 32, e) : PokeI(state + 40, f) : PokeI(state + 48, g) : PokeI(state + 56, h)
      count = count - 1
    Wend
  EndProcedure
CompilerEndIf

; The initial hash value, FIPS 180-4 5.3.3.
Procedure Sha256Begin()
  Sha256H[0] = $6A09E667 : Sha256H[1] = $BB67AE85 : Sha256H[2] = $3C6EF372 : Sha256H[3] = $A54FF53A
  Sha256H[4] = $510E527F : Sha256H[5] = $9B05688C : Sha256H[6] = $1F83D9AB : Sha256H[7] = $5BE0CD19
  Sha256CountLo = 0 : Sha256CountHi = 0
EndProcedure

; A block from an address that is no multiple of four into the block buffer: two
; neighboring aligned words of the source make one. Only words that hold a wanted
; byte are read.
Procedure sha256_Turn(src.i)
  Protected part.i = (src & 7) * 8, mask.i = (1 << (64 - part)) - 1, at.i = src & ~7, low.i = (PeekI(at) >> part) & mask, high.i, n.i
  While n < 8
    at = at + 8 : high = PeekI(at) : Sha256Blk[n] = low | (high << (64 - part)) : low = (high >> part) & mask : n = n + 1
  Wend
EndProcedure

; Any split of a message into pieces gives the same digest. The count is kept as two
; 32-bit words because the snapshot is; the sum is done once, in 64 bits.
Procedure Sha256Update(src.i, len.i)
  Protected held.i, total.i, n.i, blk.i = @Sha256Blk[0]
  If len <= 0 : ProcedureReturn : EndIf       ; a negative length is a caller's error, and must not reach the count
  held = Sha256CountLo & 63 : total = Sha256CountLo + len
  Sha256CountLo = total & #SHA256_W32 : Sha256CountHi = (Sha256CountHi + ((total >> 32) & #SHA256_W32)) & #SHA256_W32
  If held
    While held < 64 And len > 0 : PokeA(blk + held, PeekA(src)) : held = held + 1 : src = src + 1 : len = len - 1 : Wend
    If held < 64 : ProcedureReturn : EndIf
    sha256_Blocks(@Sha256H[0], blk, 1)
  EndIf
  If src & 3
    While len >= 64 : sha256_Turn(src) : sha256_Blocks(@Sha256H[0], blk, 1) : src = src + 64 : len = len - 64 : Wend
  ElseIf len >= 64
    n = len >> 6 : sha256_Blocks(@Sha256H[0], src, n) : src = src + n * 64 : len = len & 63
  EndIf
  While len > 0 : PokeA(blk, PeekA(src)) : blk = blk + 1 : src = src + 1 : len = len - 1 : Wend
EndProcedure

; The padding, FIPS 180-4 5.1.1: a $80, zeros, and the length in bits as the last
; eight bytes, big end first, of this block or of one more.
Procedure Sha256End(dst.i)
  Protected held.i = Sha256CountLo & 63, blocks.i = 1, k.i, at.i = @Sha256OutBlk[0], bits.i = ((Sha256CountHi << 32) | Sha256CountLo) << 3
  For k = 0 To 7 : Sha256OutH[k] = Sha256H[k] : Sha256OutBlk[k] = Sha256Blk[k] : Sha256OutBlk[8 + k] = 0 : Next
  For k = held To 63 : PokeA(at + k, 0) : Next
  PokeA(at + held, $80) : If held >= 56 : blocks = 2 : EndIf
  For k = 0 To 7 : PokeA(at + blocks * 64 - 1 - k, (bits >> (k * 8)) & 255) : Next
  sha256_Blocks(@Sha256OutH[0], at, blocks)
  For k = 0 To 31 : PokeA(dst + k, (Sha256OutH[k >> 2] >> (24 - (k & 3) * 8)) & 255) : Next
EndProcedure

Procedure Sha256Of(src.i, len.i, dst.i)
  Sha256Begin()
  Sha256Update(src, len)
  Sha256End(dst)
EndProcedure

; The running state in 104 bytes, the same on every family that has this library:
;    +0    the eight hash words, 32 bits each, little end first
;    +32   the block that is not full yet; only its first (count & 63) bytes count
;    +96   the byte count, the low 32 bits, then the high ones
Procedure Sha256Snapshot(dst.i)
  Protected i.i, blk.i = @Sha256Blk[0]
  For i = 0 To 7 : PokeN(dst + i * 4, Sha256H[i]) : Next
  For i = 0 To 63 : PokeA(dst + 32 + i, PeekA(blk + i)) : Next
  PokeN(dst + 96, Sha256CountLo) : PokeN(dst + 100, Sha256CountHi)
EndProcedure
Procedure Sha256Restore(src.i)
  Protected i.i, blk.i = @Sha256Blk[0]
  For i = 0 To 7 : Sha256H[i] = PeekN(src + i * 4) & #SHA256_W32 : Next
  For i = 0 To 63 : PokeA(blk + i, PeekA(src + 32 + i)) : Next
  Sha256CountLo = PeekN(src + 96) & #SHA256_W32 : Sha256CountHi = PeekN(src + 100) & #SHA256_W32
EndProcedure

; The sixty-four round constants, FIPS 180-4 4.2.2, four bytes each and read by
; address: the first bits of the cube roots of the first sixty-four primes. Four of
; them look like addresses of the peripherals ($4xxxxxxx) and are none.
DataSection
  Sha256KTable:
  Data.l $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5
  Data.l $3956C25B, $59F111F1, $923F82A4, $AB1C5ED5
  Data.l $D807AA98, $12835B01, $243185BE, $550C7DC3
  Data.l $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174
  Data.l $E49B69C1, $EFBE4786, $0FC19DC6, $240CA1CC
  Data.l $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA
  Data.l $983E5152, $A831C66D, $B00327C8, $BF597FC7
  Data.l $C6E00BF3, $D5A79147, $06CA6351, $14292967
  Data.l $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13
  Data.l $650A7354, $766A0ABB, $81C2C92E, $92722C85
  Data.l $A2BFE8A1, $A81A664B, $C24B8B70, $C76C51A3
  Data.l $D192E819, $D6990624, $F40E3585, $106AA070
  Data.l $19A4C116, $1E376C08, $2748774C, $34B0BCB5
  Data.l $391C0CB3, $4ED8AA4A, $5B9CCA4F, $682E6FF3
  Data.l $748F82EE, $78A5636F, $84C87814, $8CC70208
  Data.l $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2
EndDataSection
; ==== PORTABLE CORE A64 END ====
