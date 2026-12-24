; SPDX-License-Identifier: MIT
; The copy and the wipe of the network code: eight bytes at a time whatever the
; two addresses are. Every access is to an aligned word, so both also work while
; the MMU is off, when an unaligned one faults. A word that is read always holds
; at least one byte that was asked for, so nothing outside is touched. A copy
; may move bytes down over themselves, not up. Native .i is 64 bits.
Procedure NetMove(dst.i, src.i, n.i)
 Define last.i,q.i,part.i,rest.i,mask.i,low.i,high.i
 If n<=0 : ProcedureReturn : EndIf
 last=dst+n
 If n>=24
  While (dst & 7)<>0 : PokeA(dst,PeekA(src)) : dst=dst+1 : src=src+1 : Wend
  part=(src & 7)*8
  If part=0
   q=dst+((last-dst) & (~31))
   While dst<q
    PokeI(dst,PeekI(src)) : PokeI(dst+8,PeekI(src+8)) : PokeI(dst+16,PeekI(src+16)) : PokeI(dst+24,PeekI(src+24))
    dst=dst+32 : src=src+32
   Wend
   q=dst+((last-dst) & (~7))
   While dst<q : PokeI(dst,PeekI(src)) : dst=dst+8 : src=src+8 : Wend
  Else
   ; Two neighboring words of the source make one of the destination.
   rest=64-part : mask=(1<<rest)-1
   q=src & (~7) : low=(PeekI(q)>>part) & mask
   While last-dst>=8
    q=q+8 : high=PeekI(q)
    PokeI(dst,low | (high<<rest)) : low=(high>>part) & mask
    dst=dst+8 : src=src+8
   Wend
  EndIf
 EndIf
 While dst<last : PokeA(dst,PeekA(src)) : dst=dst+1 : src=src+1 : Wend
EndProcedure

Procedure NetZero(dst.i, n.i)
 Define last.i,q.i
 If n<=0 : ProcedureReturn : EndIf
 last=dst+n
 If n>=16
  While (dst & 7)<>0 : PokeA(dst,0) : dst=dst+1 : Wend
  q=dst+((last-dst) & (~7))
  While dst<q : PokeI(dst,0) : dst=dst+8 : Wend
 EndIf
 While dst<last : PokeA(dst,0) : dst=dst+1 : Wend
EndProcedure
