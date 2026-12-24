; SPDX-License-Identifier: MIT
; ======================================================================
;  sae.pbi - Simultaneous Authentication of Equals, the password
;            authentication of WPA3-Personal: IEEE 802.11-2020 section
;            12.4, finite cyclic group 19 (P-256), the password element
;            by hunting and pecking (12.4.4.2.2).
;
;  Needs Anvil/Core/sha256.pbi, Anvil/Crypto/hmac.pbi, kdf80211.pbi,
;  bignum.pbi and ec256.pbi before it. No device, no frame header
;  and no wait: it takes and gives the fields of the four frames.
;
;     SaeSetRandom(*fn)                              fn(dst, bytes) answers bytes, or it is no source
;     SaeBegin(ownMac, peerMac, password, bytes)     1 / 0
;     SaeWriteCommit(dst, token, tokenBytes)         bytes written
;     SaePeerCommit(src, bytes)                      1 / 0, and the keys
;     SaeWriteConfirm(dst, counter)                  bytes written
;     SaePeerConfirm(src, bytes)                     1 / 0
;     SaePmk() 32 bytes, SaePmkid() 16 bytes, SaeWipe()
;
;  The key may only be used after SaePeerConfirm has answered 1: until then
;  nothing says that the other end knows the password.
;
;  CONSTANT TIME. Nothing that depends on the password, the two secret
;  numbers or the key decides a branch or an address. The search for the
;  password element always makes all of its rounds, and the found one is
;  picked by mask. What an eavesdropper sees anyway - the addresses, the
;  length of the password's buffer, the peer's fields - may branch.
; ======================================================================

#SAE_GROUP = 19
#SAE_ROUNDS = 40                       ; k of 12.4.4.2.2
#SAE_FIELDS = 96                       ; a scalar and the two coordinates of an element
#SAE_COMMIT_BYTES = 98                 ; the group number and those
#SAE_CONFIRM_BYTES = 34
#SAE_POW_WORDS = 700                   ; BnModpow2 with a window of five

Global Dim saeP.w[#EC_WORDS]
Global Dim saeB.w[#EC_WORDS]
Global Dim saeR.w[#EC_WORDS]
Global Dim saeA1.w[#EC_WORDS]
Global Dim saeA2.w[#EC_WORDS]
Global Dim saeX.w[#EC_WORDS]
Global Dim saeXm.w[#EC_WORDS]
Global Dim saeX2.w[#EC_WORDS]
Global Dim saeV.w[#EC_WORDS]
Global Dim saeY.w[#EC_WORDS]
Global Dim saeYm.w[#EC_WORDS]
Global Dim saeZ.w[#EC_WORDS]
Global Dim saeFx.w[#EC_WORDS]
Global Dim saeFy.w[#EC_WORDS]
Global Dim saePow.w[#SAE_POW_WORDS]
Global Dim saePt1.w[3 * #EC_WORDS]
Global Dim saePt2.w[3 * #EC_WORDS]
Global saeP0.i                         ; -1/p mod 2^15
Global Dim saePBytes.a[32]
Global Dim saeRBytes.a[32]
Global Dim saeRoot.a[32]               ; (p + 1) / 4
Global Dim saeMacs.a[12]
Global Dim saeSeed.a[32]
Global Dim saeValue.a[64]
Global Dim saeBlock.a[32]
Global Dim saeTwo.a[2]
Global Dim saePwe.a[65]
Global Dim saePoint.a[65]
Global Dim saeRand.a[32]
Global Dim saeMask.a[32]
Global Dim saeSum.a[32]
Global Dim saeOwn.a[#SAE_FIELDS]
Global Dim saePeer.a[#SAE_FIELDS]
Global Dim saeKck.a[32]
Global Dim saePmkBytes.a[32]
Global Dim saePmkidBytes.a[16]
Global Dim saeCheck.a[32]
Global saeState.i                      ; 0 nothing, 1 committed, 2 has the keys, 3 the other end is confirmed

Procedure sae_Copy(dst.i, src.i, n.i)
  Protected i.i
  For i = 0 To n - 1 : PokeA(dst + i, PeekA(src + i)) : Next
EndProcedure
Procedure sae_Zero(dst.i, n.i)
  Protected i.i
  For i = 0 To n - 1 : PokeA(dst + i, 0) : Next
EndProcedure

; 1 when the number of 32 bytes at a is less than the one at b.
Procedure.i sae_Less(a.i, b.i)
  Protected i.i, borrow.i
  For i = 31 To 0 Step -1
    borrow = ((PeekA(a + i) - PeekA(b + i) - borrow) >> 63) & 1
  Next
  ProcedureReturn borrow
EndProcedure
; 1 when the number of 32 bytes is 0 or 1.
Procedure.i sae_Tiny(a.i)
  Protected i.i, any.i
  For i = 0 To 30 : any = any | PeekA(a + i) : Next
  any = any | (PeekA(a + 31) & $FE)
  ProcedureReturn BnEq(any, 0)
EndProcedure

; a = a + b and a = a - b modulo m, of numbers below m with its length.
Procedure sae_AddMod(a.i, b.i, m.i)
  Protected over.i
  over = BnAdd(a, b, 1)
  over = over | BnNot(BnSub(a, m, 0))
  BnSub(a, m, over)
EndProcedure
Procedure sae_SubMod(a.i, b.i, m.i)
  BnAdd(a, m, BnSub(a, b, 1))
EndProcedure

Procedure sae_Curve()
  EcInit()
  BnEncode(@saePBytes[0], 32, @EcConstP) : BnDecode(@saeP[0], @saePBytes[0], 32)
  saeP0 = BnNinv15(BnGw(@saeP[0], 1))
  BnCopyWords(@saeB[0], @EcConstB, #EC_WORDS) : BnSw(@saeB[0], 0, BnGw(@saeP[0], 0)) : BnFromMonty(@saeB[0], @saeP[0], saeP0)
  sae_Copy(@saeRBytes[0], ?SaeOrder, 32) : BnDecode(@saeR[0], @saeRBytes[0], 32)
  sae_Copy(@saeRoot[0], ?SaeRootExponent, 32)
EndProcedure

; The password element, into saePwe. Answers 1, or 0 when no round gave one,
; which happens to one password in 2^40.
Procedure.i sae_Element(ownMac.i, peerMac.i, password.i, bytes.i)
  Protected i.i, own.i, round.i, good.i, take.i, diff.i, found.i, odd.i
  For i = 5 To 0 Step -1
    If PeekA(ownMac + i) > PeekA(peerMac + i) : own = 1 : EndIf
    If PeekA(ownMac + i) < PeekA(peerMac + i) : own = 0 : EndIf
  Next
  sae_Copy(@saeMacs[0] + (1 - own) * 6, ownMac, 6) : sae_Copy(@saeMacs[0] + own * 6, peerMac, 6)
  For i = 0 To #EC_WORDS - 1 : BnSw(@saeFx[0], i, 0) : BnSw(@saeFy[0], i, 0) : Next
  For round = 1 To #SAE_ROUNDS
    saeTwo[0] = round
    HmacKey(@saeMacs[0], 12) : HmacBegin() : HmacUpdate(password, bytes) : HmacUpdate(@saeTwo[0], 1) : HmacEnd(@saeSeed[0], 32)
    HmacKey(@saeSeed[0], 32) : Kdf80211(?SaeHuntLabel, 23, @saePBytes[0], 32, @saeValue[0], 256)
    good = sae_Less(@saeValue[0], @saePBytes[0])
    ; x^3 - 3x + b, and its root if it has one: p is 3 modulo 4.
    BnDecodeReduce(@saeX[0], @saeValue[0], 32, @saeP[0])
    BnCopyWords(@saeXm[0], @saeX[0], #EC_WORDS) : BnToMonty(@saeXm[0], @saeP[0])
    BnMontmul(@saeX2[0], @saeXm[0], @saeXm[0], @saeP[0], saeP0)
    BnMontmul(@saeV[0], @saeX2[0], @saeX[0], @saeP[0], saeP0)
    For i = 1 To 3 : sae_SubMod(@saeV[0], @saeX[0], @saeP[0]) : Next
    sae_AddMod(@saeV[0], @saeB[0], @saeP[0])
    BnCopyWords(@saeY[0], @saeV[0], #EC_WORDS)
    good = good & BnModpow2(@saeY[0], @saeRoot[0], 32, @saeP[0], saeP0, @saePow[0], #SAE_POW_WORDS)
    BnCopyWords(@saeYm[0], @saeY[0], #EC_WORDS) : BnToMonty(@saeYm[0], @saeP[0])
    BnMontmul(@saeZ[0], @saeYm[0], @saeY[0], @saeP[0], saeP0)
    diff = 0
    For i = 1 To #EC_PWORDS : diff = diff | (BnGw(@saeZ[0], i) ! BnGw(@saeV[0], i)) : Next
    good = good & BnEq(diff, 0)
    take = good & BnNot(found) : found = found | good
    BnCcopy(take, @saeFx[0], @saeX[0], #EC_WORDS) : BnCcopy(take, @saeFy[0], @saeY[0], #EC_WORDS)
    odd = BnMux(take, saeSeed[31] & 1, odd)
  Next
  ; Of the two roots the one as odd as the seed was.
  BnCopyWords(@saeZ[0], @saeP[0], #EC_WORDS) : BnSub(@saeZ[0], @saeFy[0], 1)
  BnCcopy((BnGw(@saeFy[0], 1) ! odd) & 1, @saeFy[0], @saeZ[0], #EC_WORDS)
  saePwe[0] = 4 : BnEncode(@saePwe[0] + 1, 32, @saeFx[0]) : BnEncode(@saePwe[0] + 33, 32, @saeFy[0])
  sae_Zero(@saeSeed[0], 32) : sae_Zero(@saeValue[0], 64)
  ProcedureReturn found
EndProcedure

; The own scalar and element of the two secret numbers in saeRand and saeMask.
Procedure.i sae_Commit()
  If sae_Tiny(@saeRand[0]) Or sae_Tiny(@saeMask[0]) Or sae_Less(@saeRand[0], @saeRBytes[0]) = 0 Or sae_Less(@saeMask[0], @saeRBytes[0]) = 0
    ProcedureReturn 0
  EndIf
  BnDecodeReduce(@saeA1[0], @saeRand[0], 32, @saeR[0]) : BnDecodeReduce(@saeA2[0], @saeMask[0], 32, @saeR[0])
  sae_AddMod(@saeA1[0], @saeA2[0], @saeR[0]) : BnEncode(@saeOwn[0], 32, @saeA1[0])
  If sae_Tiny(@saeOwn[0]) : ProcedureReturn 0 : EndIf
  sae_Copy(@saePoint[0], @saePwe[0], 65)
  If EcP256Mul(@saePoint[0], 65, @saeMask[0], 32) = 0 : ProcedureReturn 0 : EndIf
  sae_Copy(@saeOwn[0] + 32, @saePoint[0] + 1, 32)
  BnDecodeReduce(@saeA2[0], @saePoint[0] + 33, 32, @saeP[0])
  BnCopyWords(@saeA1[0], @saeP[0], #EC_WORDS) : BnSub(@saeA1[0], @saeA2[0], 1) : BnEncode(@saeOwn[0] + 64, 32, @saeA1[0])
  sae_Zero(@saeMask[0], 32) : saeState = 1
  ProcedureReturn 1
EndProcedure

Procedure SaeWipe()
  sae_Zero(@saeSeed[0], 32) : sae_Zero(@saeValue[0], 64) : sae_Zero(@saeBlock[0], 32) : sae_Zero(@saePwe[0], 65) : sae_Zero(@saePoint[0], 65)
  sae_Zero(@saeRand[0], 32) : sae_Zero(@saeMask[0], 32) : sae_Zero(@saeSum[0], 32) : sae_Zero(@saeKck[0], 32) : sae_Zero(@saePmkBytes[0], 32)
  sae_Zero(@saePmkidBytes[0], 16) : sae_Zero(@saeCheck[0], 32) : sae_Zero(@saeOwn[0], #SAE_FIELDS) : sae_Zero(@saePeer[0], #SAE_FIELDS)
  sae_Zero(@saeFx[0], #EC_WORDS * 2) : sae_Zero(@saeFy[0], #EC_WORDS * 2) : sae_Zero(@saeX[0], #EC_WORDS * 2) : sae_Zero(@saeXm[0], #EC_WORDS * 2)
  sae_Zero(@saeX2[0], #EC_WORDS * 2) : sae_Zero(@saeV[0], #EC_WORDS * 2) : sae_Zero(@saeY[0], #EC_WORDS * 2) : sae_Zero(@saeYm[0], #EC_WORDS * 2)
  sae_Zero(@saeZ[0], #EC_WORDS * 2) : sae_Zero(@saeA1[0], #EC_WORDS * 2) : sae_Zero(@saeA2[0], #EC_WORDS * 2) : sae_Zero(@saePow[0], #SAE_POW_WORDS * 2)
  sae_Zero(@saePt1[0], #EC_WORDS * 6) : sae_Zero(@saePt2[0], #EC_WORDS * 6)
  HmacKey(@saeKck[0], 32)                ; the key schedule HMAC keeps is of the wiped key now
  saeState = 0
EndProcedure

Global *saeRandomFn = 0
Procedure SaeSetRandom(*fn) : *saeRandomFn = *fn : EndProcedure

Procedure.i SaeBegin(ownMac.i, peerMac.i, password.i, bytes.i)
  Protected try.i
  SaeWipe()
  If ownMac = 0 Or peerMac = 0 Or password = 0 Or bytes < 1 Or *saeRandomFn = 0 : ProcedureReturn 0 : EndIf
  sae_Curve()
  If sae_Element(ownMac, peerMac, password, bytes) = 0 : SaeWipe() : ProcedureReturn 0 : EndIf
  For try = 1 To 16                      ; a number out of range is thrown away, never bent into it
    If saeRandomFn(@saeRand[0], 32) <> 32 Or saeRandomFn(@saeMask[0], 32) <> 32 : Break : EndIf
    If sae_Commit() : ProcedureReturn 1 : EndIf
  Next
  SaeWipe() : ProcedureReturn 0
EndProcedure

Procedure.i SaeWriteCommit(dst.i, token.i, tokenBytes.i)
  If saeState = 0 Or tokenBytes < 0 : ProcedureReturn 0 : EndIf
  PokeA(dst, #SAE_GROUP) : PokeA(dst + 1, 0)
  If tokenBytes > 0 : sae_Copy(dst + 2, token, tokenBytes) : EndIf
  sae_Copy(dst + 2 + tokenBytes, @saeOwn[0], #SAE_FIELDS)
  ProcedureReturn #SAE_COMMIT_BYTES + tokenBytes
EndProcedure

; The other end's fields, checked as 12.4.5.4 says, and the keys of both.
Procedure.i SaePeerCommit(src.i, bytes.i)
  Protected i.i, diff.i
  If saeState <> 1 Or src = 0 Or bytes < #SAE_COMMIT_BYTES : ProcedureReturn 0 : EndIf
  If PeekA(src) <> #SAE_GROUP Or PeekA(src + 1) <> 0 : ProcedureReturn 0 : EndIf
  sae_Copy(@saePeer[0], src + 2, #SAE_FIELDS)
  If sae_Tiny(@saePeer[0]) Or sae_Less(@saePeer[0], @saeRBytes[0]) = 0 : ProcedureReturn 0 : EndIf
  For i = 0 To #SAE_FIELDS - 1 : diff = diff | (saePeer[i] ! saeOwn[i]) : Next
  If diff = 0 : ProcedureReturn 0 : EndIf                                       ; our own message, sent back
  saePoint[0] = 4 : sae_Copy(@saePoint[0] + 1, @saePeer[0] + 32, 64)
  If EcPointDecode(@saePt2[0], @saePoint[0], 65) = 0 : ProcedureReturn 0 : EndIf
  ; K = rand * (scalar * PWE + element). Equal or opposite points have no
  ; honest sender.
  If EcPointDecode(@saePt1[0], @saePwe[0], 65) = 0 : ProcedureReturn 0 : EndIf
  EcPointMul(@saePt1[0], @saePeer[0], 32)
  If EcPointAdd(@saePt1[0], @saePt2[0]) = 0 : ProcedureReturn 0 : EndIf
  EcPointMul(@saePt1[0], @saeRand[0], 32) : EcPointEncode(@saePoint[0], @saePt1[0])
  diff = 0
  For i = 1 To 32 : diff = diff | saePoint[i] : Next
  If diff = 0 : ProcedureReturn 0 : EndIf
  sae_Zero(@saeBlock[0], 32) : sae_Zero(@saeSeed[0], 32)
  HmacKey(@saeBlock[0], 32) : HmacBegin() : HmacUpdate(@saePoint[0] + 1, 32) : HmacEnd(@saeSeed[0], 32)
  BnDecodeReduce(@saeA1[0], @saeOwn[0], 32, @saeR[0]) : BnDecodeReduce(@saeA2[0], @saePeer[0], 32, @saeR[0])
  sae_AddMod(@saeA1[0], @saeA2[0], @saeR[0]) : BnEncode(@saeSum[0], 32, @saeA1[0])
  HmacKey(@saeSeed[0], 32) : Kdf80211(?SaeKeyLabel, 15, @saeSum[0], 32, @saeValue[0], 512)
  sae_Copy(@saeKck[0], @saeValue[0], 32) : sae_Copy(@saePmkBytes[0], @saeValue[0] + 32, 32) : sae_Copy(@saePmkidBytes[0], @saeSum[0], 16)
  sae_Zero(@saeValue[0], 64) : sae_Zero(@saeSeed[0], 32) : sae_Zero(@saePoint[0], 65) : sae_Zero(@saeRand[0], 32) : sae_Zero(@saePwe[0], 65)
  saeState = 2
  ProcedureReturn 1
EndProcedure

Procedure sae_Confirm(counter.i, first.i, second.i, dst.i)
  HmacKey(@saeKck[0], 32) : HmacBegin() : HmacUpdate(counter, 2)
  HmacUpdate(first, #SAE_FIELDS) : HmacUpdate(second, #SAE_FIELDS) : HmacEnd(dst, 32)
EndProcedure
Procedure.i SaeWriteConfirm(dst.i, counter.i)
  If saeState < 2 : ProcedureReturn 0 : EndIf
  PokeA(dst, counter & 255) : PokeA(dst + 1, (counter >> 8) & 255)
  sae_Confirm(dst, @saeOwn[0], @saePeer[0], dst + 2)
  ProcedureReturn #SAE_CONFIRM_BYTES
EndProcedure
Procedure.i SaePeerConfirm(src.i, bytes.i)
  If saeState < 2 Or src = 0 Or bytes < #SAE_CONFIRM_BYTES : ProcedureReturn 0 : EndIf
  sae_Confirm(src, @saePeer[0], @saeOwn[0], @saeCheck[0])
  If CtEqual(@saeCheck[0], src + 2, 32) = 0 : ProcedureReturn 0 : EndIf
  saeState = 3
  ProcedureReturn 1
EndProcedure
Procedure.i SaeDone() : ProcedureReturn Bool(saeState = 3) : EndProcedure
Procedure.i SaePmk() : ProcedureReturn @saePmkBytes[0] : EndProcedure
Procedure.i SaePmkid() : ProcedureReturn @saePmkidBytes[0] : EndProcedure

DataSection
  SaeOrder:
  Data.a $FF,$FF,$FF,$FF,$00,$00,$00,$00,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$BC,$E6,$FA,$AD,$A7,$17,$9E,$84,$F3,$B9,$CA,$C2,$FC,$63,$25,$51
  SaeRootExponent:
  Data.a $3F,$FF,$FF,$FF,$C0,$00,$00,$00,$40,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$40,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  SaeHuntLabel:                          ; "SAE Hunting and Pecking"
  Data.a 83,65,69,32,72,117,110,116,105,110,103,32,97,110,100,32,80,101,99,107,105,110,103
  SaeKeyLabel:                           ; "SAE KCK and PMK"
  Data.a 83,65,69,32,75,67,75,32,97,110,100,32,80,77,75
EndDataSection
