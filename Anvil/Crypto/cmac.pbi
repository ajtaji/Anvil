; SPDX-License-Identifier: MIT
; AES-CMAC, NIST SP 800-38B and RFC 4493, over Anvil/Crypto/aes.pbi, which has to
; be before it. One call for a message in one piece. The key that AesSetKey holds
; afterwards is this one.
Global Dim cmacSub.a[16]
Global Dim cmacBlock.a[16]

; A subkey from the one before: doubled in GF(2^128), without a branch on a secret.
Procedure cmac_Double(p.i)
  Protected i.i, carry.i, v.i, top.i
  top = PeekA(p) >> 7
  For i = 15 To 0 Step -1
    v = (PeekA(p + i) << 1) | carry : carry = (v >> 8) & 1 : PokeA(p + i, v & 255)
  Next
  PokeA(p + 15, PeekA(p + 15) ! ($87 & (0 - top)))
EndProcedure

; 16 bytes to dst; 1, or 0 for a key AES does not take.
Procedure.i AesCmac(key.i, keyBytes.i, src.i, bytes.i, dst.i)
  Protected i.i, left.i, n.i
  If bytes < 0 Or AesSetKey(key, keyBytes) = 0 : ProcedureReturn 0 : EndIf
  For i = 0 To 15 : cmacSub[i] = 0 : cmacBlock[i] = 0 : Next
  AesEncryptBlock(@cmacSub[0], @cmacSub[0]) : cmac_Double(@cmacSub[0])
  left = bytes
  While left > 16
    For i = 0 To 15 : cmacBlock[i] = cmacBlock[i] ! PeekA(src + i) : Next
    AesEncryptBlock(@cmacBlock[0], @cmacBlock[0]) : src = src + 16 : left = left - 16
  Wend
  n = left
  If n < 16 : cmac_Double(@cmacSub[0]) : cmacBlock[n] = cmacBlock[n] ! $80 : EndIf
  For i = 0 To n - 1 : cmacBlock[i] = cmacBlock[i] ! PeekA(src + i) : Next
  For i = 0 To 15 : cmacBlock[i] = cmacBlock[i] ! cmacSub[i] : Next
  AesEncryptBlock(@cmacBlock[0], @cmacBlock[0])
  For i = 0 To 15 : PokeA(dst + i, cmacBlock[i]) : cmacBlock[i] = 0 : cmacSub[i] = 0 : Next
  ProcedureReturn 1
EndProcedure
