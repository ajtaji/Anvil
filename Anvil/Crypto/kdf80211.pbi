; SPDX-License-Identifier: MIT
; KDF-Hash-Length of IEEE 802.11-2020 section 12.7.1.7.2 with SHA-256, over
; Anvil/Crypto/hmac.pbi. The key is the one HmacKey was given last.
Global Dim kdfTwo.a[2]
Global Dim kdfBlock.a[32]
Procedure Kdf80211(label.i, labelBytes.i, context.i, contextBytes.i, dst.i, bits.i)
  Protected i.i, done.i, n.i, round.i
  round = 1
  While done < bits / 8
    kdfTwo[0] = round & 255 : kdfTwo[1] = round >> 8
    HmacBegin() : HmacUpdate(@kdfTwo[0], 2) : HmacUpdate(label, labelBytes) : HmacUpdate(context, contextBytes)
    kdfTwo[0] = bits & 255 : kdfTwo[1] = bits >> 8
    HmacUpdate(@kdfTwo[0], 2) : HmacEnd(@kdfBlock[0], 32)
    n = bits / 8 - done : If n > 32 : n = 32 : EndIf
    For i = 0 To n - 1 : PokeA(dst + done + i, kdfBlock[i]) : Next
    done = done + n : round = round + 1
  Wend
  For i = 0 To 31 : kdfBlock[i] = 0 : Next
EndProcedure
