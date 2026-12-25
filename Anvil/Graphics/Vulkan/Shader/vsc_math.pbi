; What the chip has no instruction for, made of what every chip has.
; SPDX-License-Identifier: MIT
; Scalars in, scalars out. Semantics: SPIR-V 1.6 unified1 and GLSL.std.450.

#VSC_ONE=$3F800000 : #VSC_HALF=$3F000000 : #VSC_TWO=$40000000

Procedure.i vscC(value.i)
  ProcedureReturn vscConst(value)
EndProcedure
Procedure.i vscNot(a.i)
  ProcedureReturn vsc1(#VSC_NOT,a)
EndProcedure

; --- integers ----------------------------------------------------------------
; The high 32 bits of an unsigned product, from four 16-bit products.
Procedure.i vscUMulHigh(a.i,b.i)
  Protected al.i,ah.i,bl.i,bh.i,t.i,u.i,m.i=vscC($FFFF),s.i=vscC(16)
  al=vsc2(#VSC_AND,a,m) : ah=vsc2(#VSC_SHR,a,s) : bl=vsc2(#VSC_AND,b,m) : bh=vsc2(#VSC_SHR,b,s)
  t=vsc2(#VSC_IADD,vsc2(#VSC_UMUL24,ah,bl),vsc2(#VSC_SHR,vsc2(#VSC_UMUL24,al,bl),s))
  u=vsc2(#VSC_IADD,vsc2(#VSC_UMUL24,al,bh),vsc2(#VSC_AND,t,m))
  ProcedureReturn vsc2(#VSC_IADD,vsc2(#VSC_IADD,vsc2(#VSC_UMUL24,ah,bh),vsc2(#VSC_SHR,t,s)),vsc2(#VSC_SHR,u,s))
EndProcedure
Procedure.i vscSMulHigh(a.i,b.i)
  Protected h.i=vscUMulHigh(a,b),s.i=vscC(31)
  h=vsc2(#VSC_ISUB,h,vsc2(#VSC_AND,vsc2(#VSC_ASR,a,s),b))
  ProcedureReturn vsc2(#VSC_ISUB,h,vsc2(#VSC_AND,vsc2(#VSC_ASR,b,s),a))
EndProcedure

; Unsigned quotient, or the remainder. The reciprocal is estimated as a float a
; little too low (by 2^-20: a chip's may err by several units, and one too high wraps),
; refined once in integers, and the quotient corrected at most twice.
Procedure.i vscUDivRem(a.i,b.i,remainder.i)
  Protected r.i,q.i,n.i,ge.i,k.i,shift.i,v.i
  If vscIsConst(b)
    v=vscConstValue(b)
    If v<>0 And (v&(v-1))=0
      If remainder : ProcedureReturn vsc2(#VSC_AND,a,vscC(v-1)) : EndIf
      While v>1 : v=v>>1 : shift=shift+1 : Wend
      ProcedureReturn vsc2(#VSC_SHR,a,vscC(shift))
    EndIf
    If vscIsConst(a) And v<>0
      If remainder : ProcedureReturn vscC(vscConstValue(a)%v) : EndIf
      ProcedureReturn vscC(vscConstValue(a)/v)
    EndIf
  EndIf
  r=vsc1(#VSC_F2U,vsc2(#VSC_FMUL,vsc1(#VSC_FRCP,vsc1(#VSC_U2F,b)),vscC($4F7FFFF0)))
  n=vsc2(#VSC_IMUL,r,vsc1(#VSC_INEG,b))
  r=vsc2(#VSC_IADD,r,vscUMulHigh(r,n))
  q=vscUMulHigh(a,r) : n=vsc2(#VSC_ISUB,a,vsc2(#VSC_IMUL,q,b))
  For k=0 To 1
    ge=vsc2(#VSC_UGE,n,b)
    If remainder=0 : q=vsc2(#VSC_ISUB,q,ge) : EndIf          ; ge is -1 or 0
    n=vsc2(#VSC_ISUB,n,vsc2(#VSC_AND,ge,b))
  Next
  If remainder : ProcedureReturn n : EndIf
  ProcedureReturn q
EndProcedure
Procedure.i vscIAbs(a.i)
  ProcedureReturn vsc2(#VSC_IMAX,a,vsc1(#VSC_INEG,a))
EndProcedure
; Negate a where s is all ones, keep it where s is 0.
Procedure.i vscApplySign(a.i,s.i)
  ProcedureReturn vsc2(#VSC_ISUB,vsc2(#VSC_XOR,a,s),s)
EndProcedure
Procedure.i vscSDiv(a.i,b.i)
  Protected s.i=vsc2(#VSC_ASR,vsc2(#VSC_XOR,a,b),vscC(31))
  ProcedureReturn vscApplySign(vscUDivRem(vscIAbs(a),vscIAbs(b),0),s)
EndProcedure
Procedure.i vscSRem(a.i,b.i)
  ProcedureReturn vscApplySign(vscUDivRem(vscIAbs(a),vscIAbs(b),1),vsc2(#VSC_ASR,a,vscC(31)))
EndProcedure
Procedure.i vscSMod(a.i,b.i)
  Protected r.i=vscSRem(a,b),other.i
  ; A remainder of the wrong sign moves up by one divisor.
  other=vsc2(#VSC_AND,vsc2(#VSC_ILT,vsc2(#VSC_XOR,r,b),vscC(0)),vsc2(#VSC_INE,r,vscC(0)))
  ProcedureReturn vsc2(#VSC_IADD,r,vsc2(#VSC_AND,other,b))
EndProcedure

Procedure.i vscSwapBits(a.i,mask.i,shift.i)
  Protected m.i=vscC(mask),s.i=vscC(shift)
  ProcedureReturn vsc2(#VSC_OR,vsc2(#VSC_AND,vsc2(#VSC_SHR,a,s),m),vsc2(#VSC_SHL,vsc2(#VSC_AND,a,m),s))
EndProcedure
Procedure.i vscBitReverse(a.i)
  a=vscSwapBits(a,$55555555,1) : a=vscSwapBits(a,$33333333,2) : a=vscSwapBits(a,$0F0F0F0F,4) : a=vscSwapBits(a,$00FF00FF,8)
  ProcedureReturn vsc2(#VSC_OR,vsc2(#VSC_SHR,a,vscC(16)),vsc2(#VSC_SHL,a,vscC(16)))
EndProcedure
Procedure.i vscBitCount(a.i)
  Protected m.i
  a=vsc2(#VSC_ISUB,a,vsc2(#VSC_AND,vsc2(#VSC_SHR,a,vscC(1)),vscC($55555555)))
  m=vscC($33333333) : a=vsc2(#VSC_IADD,vsc2(#VSC_AND,a,m),vsc2(#VSC_AND,vsc2(#VSC_SHR,a,vscC(2)),m))
  a=vsc2(#VSC_AND,vsc2(#VSC_IADD,a,vsc2(#VSC_SHR,a,vscC(4))),vscC($0F0F0F0F))
  a=vsc2(#VSC_IADD,a,vsc2(#VSC_SHR,a,vscC(8)))
  ProcedureReturn vsc2(#VSC_AND,vsc2(#VSC_IADD,a,vsc2(#VSC_SHR,a,vscC(16))),vscC($3F))
EndProcedure
; count ones from bit 0; count 0..32.
Procedure.i vscLowMask(count.i)
  Protected one.i=vscC(1)
  ProcedureReturn vscSel(vsc2(#VSC_UGE,count,vscC(32)),vscC(-1),vsc2(#VSC_ISUB,vsc2(#VSC_SHL,one,count),one))
EndProcedure
Procedure.i vscBitInsert(base.i,insert.i,offset.i,count.i)
  Protected m.i=vsc2(#VSC_SHL,vscLowMask(count),offset)
  ; An offset of 32 shifts by nothing on the chip; its count is 0, so is the mask.
  ProcedureReturn vsc2(#VSC_OR,vsc2(#VSC_AND,base,vscNot(m)),vsc2(#VSC_AND,vsc2(#VSC_SHL,insert,offset),m))
EndProcedure
Procedure.i vscBitExtract(a.i,offset.i,count.i,signed.i)
  Protected up.i
  If signed=0 : ProcedureReturn vsc2(#VSC_AND,vsc2(#VSC_SHR,a,offset),vscLowMask(count)) : EndIf
  up=vsc2(#VSC_ISUB,vscC(32),count)
  a=vsc2(#VSC_ASR,vsc2(#VSC_SHL,a,vsc2(#VSC_ISUB,up,offset)),up)
  ProcedureReturn vscSel(vsc2(#VSC_IEQ,count,vscC(0)),vscC(0),a)
EndProcedure
Procedure.i vscFindMsb(a.i)
  ProcedureReturn vsc2(#VSC_ISUB,vscC(31),vsc1(#VSC_CLZ,a))
EndProcedure

; --- floats --------------------------------------------------------------------
Procedure.i vscFAdd(a.i,b.i)
  ProcedureReturn vsc2(#VSC_FADD,a,b)
EndProcedure
Procedure.i vscFSub(a.i,b.i)
  ProcedureReturn vsc2(#VSC_FSUB,a,b)
EndProcedure
Procedure.i vscFMul(a.i,b.i)
  ProcedureReturn vsc2(#VSC_FMUL,a,b)
EndProcedure
Procedure.i vscFDiv(a.i,b.i)
  ProcedureReturn vsc2(#VSC_FMUL,a,vsc1(#VSC_FRCP,b))
EndProcedure
Procedure.i vscFClamp(x.i,lo.i,hi.i)
  ProcedureReturn vsc2(#VSC_FMIN,vsc2(#VSC_FMAX,x,lo),hi)
EndProcedure
Procedure.i vscSqrt(x.i)
  ProcedureReturn vsc1(#VSC_FRCP,vsc1(#VSC_FRSQ,x))
EndProcedure
; sin(x), or cos(x)=sin(x+pi/2): x in half turns, less the nearest whole one,
; whose parity is the sign.
Procedure.i vscSinCos(x.i,cosine.i)
  Protected t.i=vscFMul(x,vscC($3EA2F983)),n.i,s.i
  If cosine : t=vscFAdd(t,vscC(#VSC_HALF)) : EndIf
  n=vsc1(#VSC_FROUND,t) : s=vsc1(#VSC_FSINPI,vscFSub(t,n))
  ProcedureReturn vsc2(#VSC_XOR,s,vsc2(#VSC_SHL,vsc1(#VSC_F2I,n),vscC(31)))
EndProcedure
Procedure.i vscExp(x.i)
  ProcedureReturn vsc1(#VSC_FEXP2,vscFMul(x,vscC($3FB8AA3B)))
EndProcedure
Procedure.i vscLog(x.i)
  ProcedureReturn vscFMul(vsc1(#VSC_FLOG2,x),vscC($3F317218))
EndProcedure
; atan for 0..1. The coefficients are a fit of our own to atan(x)/x in x*x,
; 11 units in the last place at worst.
Procedure.i vscAtanUnit(x.i)
  Protected y.i=vscFMul(x,x),p.i=vscC($3C032F50)
  p=vscFAdd(vscFMul(p,y),vscC($BD195DC2)) : p=vscFAdd(vscFMul(p,y),vscC($3DACC1CE))
  p=vscFAdd(vscFMul(p,y),vscC($BE0A5D59)) : p=vscFAdd(vscFMul(p,y),vscC($3E4BA56B))
  p=vscFAdd(vscFMul(p,y),vscC($BEAAA262)) : p=vscFAdd(vscFMul(p,y),vscC($3F7FFFF6))
  ProcedureReturn vscFMul(p,x)
EndProcedure
Procedure.i vscAtan2(y.i,x.i)
  Protected ay.i=vsc1(#VSC_FABS,y),ax.i=vsc1(#VSC_FABS,x),lo.i,hi.i,t.i,turn.i,zero.i=vscC(0)
  lo=vsc2(#VSC_FMIN,ax,ay) : hi=vsc2(#VSC_FMAX,ax,ay) : turn=vsc2(#VSC_FLT,ax,ay)
  ; 0/0 is 0 and inf/inf is 1.
  t=vscSel(vsc2(#VSC_FEQ,lo,hi),vscC(#VSC_ONE),vscFDiv(lo,hi))
  t=vscSel(vsc2(#VSC_FEQ,lo,zero),zero,t)
  t=vscAtanUnit(t)
  t=vscSel(turn,vscFSub(vscC($3FC90FDB),t),t)
  t=vscSel(vsc2(#VSC_ILT,x,zero),vscFSub(vscC($40490FDB),t),t)  ; the sign bit of x, -0 as well
  ProcedureReturn vsc2(#VSC_OR,t,vsc2(#VSC_AND,y,vscC($80000000)))
EndProcedure
Procedure.i vscAtan(x.i)
  Protected a.i=vsc1(#VSC_FABS,x),big.i=vsc2(#VSC_FLT,vscC(#VSC_ONE),a),t.i
  t=vscAtanUnit(vscSel(big,vsc1(#VSC_FRCP,a),a))
  t=vscSel(big,vscFSub(vscC($3FC90FDB),t),t)
  ProcedureReturn vsc2(#VSC_OR,t,vsc2(#VSC_AND,x,vscC($80000000)))
EndProcedure
Procedure.i vscUnitOther(x.i)                    ; sqrt(1-x*x)
  Protected one.i=vscC(#VSC_ONE)
  ProcedureReturn vscSqrt(vsc2(#VSC_FMAX,vscFMul(vscFSub(one,x),vscFAdd(one,x)),vscC(0)))
EndProcedure
; m*2^e for a whole e, in steps so that no factor leaves the range: two, and a
; third for what is left below -252, where only the largest numbers are not zero.
Procedure.i vscLdexp(x.i,e.i)
  Protected half.i,bias.i=vscC(127),s.i=vscC(23)
  e=vsc2(#VSC_IMIN,vsc2(#VSC_IMAX,e,vscC(-378)),vscC(254))
  half=vsc2(#VSC_IMIN,vsc2(#VSC_IADD,e,vscC(252)),vscC(0)) : e=vsc2(#VSC_IMAX,e,vscC(-252))
  x=vscFMul(x,vsc2(#VSC_SHL,vsc2(#VSC_IADD,half,bias),s))
  half=vsc2(#VSC_ASR,e,vscC(1)) : e=vsc2(#VSC_ISUB,e,half)
  x=vscFMul(x,vsc2(#VSC_SHL,vsc2(#VSC_IADD,half,bias),s))
  ProcedureReturn vscFMul(x,vsc2(#VSC_SHL,vsc2(#VSC_IADD,e,bias),s))
EndProcedure
Procedure.i vscFSign(x.i)
  Protected zero.i=vscC(0)
  ProcedureReturn vscSel(vsc2(#VSC_FLT,zero,x),vscC(#VSC_ONE),vscSel(vsc2(#VSC_FLT,x,zero),vscC($BF800000),zero))
EndProcedure

; One component of a GLSL.std.450 function that works component by component,
; 0 for one that does not.
Procedure.i vscGlslScalar(f.i,x.i,y.i,z.i)
  Protected t.i,one.i=vscC(#VSC_ONE),zero.i=vscC(0)
  Select f
    Case 1,2 : ProcedureReturn vsc1(#VSC_FROUND,x)
    Case 3 : ProcedureReturn vsc1(#VSC_FTRUNC,x)
    Case 4 : ProcedureReturn vsc1(#VSC_FABS,x)
    Case 5 : ProcedureReturn vscIAbs(x)
    Case 6 : ProcedureReturn vscFSign(x)
    Case 7 : ProcedureReturn vsc2(#VSC_IMAX,vsc2(#VSC_IMIN,x,vscC(1)),vscC(-1))
    Case 8 : ProcedureReturn vsc1(#VSC_FFLOOR,x)
    Case 9 : ProcedureReturn vsc1(#VSC_FCEIL,x)
    Case 10 : ProcedureReturn vscFSub(x,vsc1(#VSC_FFLOOR,x))
    Case 11 : ProcedureReturn vscFMul(x,vscC($3C8EFA35))
    Case 12 : ProcedureReturn vscFMul(x,vscC($42652EE1))
    Case 13 : ProcedureReturn vscSinCos(x,0)
    Case 14 : ProcedureReturn vscSinCos(x,1)
    Case 15 : ProcedureReturn vscFDiv(vscSinCos(x,0),vscSinCos(x,1))
    Case 16 : ProcedureReturn vscAtan2(x,vscUnitOther(x))
    Case 17 : ProcedureReturn vscAtan2(vscUnitOther(x),x)
    Case 18 : ProcedureReturn vscAtan(x)
    Case 19 : ProcedureReturn vscFMul(vscFSub(vscExp(x),vscExp(vsc1(#VSC_FNEG,x))),vscC(#VSC_HALF))
    Case 20 : ProcedureReturn vscFMul(vscFAdd(vscExp(x),vscExp(vsc1(#VSC_FNEG,x))),vscC(#VSC_HALF))
    Case 21                                       ; beyond 10 it is 1 to the last bit
      x=vscFClamp(x,vscC($C1200000),vscC($41200000)) : t=vscExp(vsc1(#VSC_FNEG,x)) : x=vscExp(x)
      ProcedureReturn vscFDiv(vscFSub(x,t),vscFAdd(x,t))
    Case 22                                       ; asinh, odd: made from the magnitude
      t=vsc1(#VSC_FABS,x) : t=vscLog(vscFAdd(t,vscSqrt(vscFAdd(vscFMul(t,t),one))))
      ProcedureReturn vsc2(#VSC_OR,vsc1(#VSC_FABS,t),vsc2(#VSC_AND,x,vscC($80000000)))
    Case 23 : ProcedureReturn vscLog(vscFAdd(x,vscSqrt(vscFSub(vscFMul(x,x),one))))
    Case 24 : ProcedureReturn vscFMul(vscLog(vscFDiv(vscFAdd(one,x),vscFSub(one,x))),vscC(#VSC_HALF))
    Case 25 : ProcedureReturn vscAtan2(x,y)
    Case 26 : ProcedureReturn vsc1(#VSC_FEXP2,vscFMul(y,vsc1(#VSC_FLOG2,x)))
    Case 27 : ProcedureReturn vscExp(x)
    Case 28 : ProcedureReturn vscLog(x)
    Case 29 : ProcedureReturn vsc1(#VSC_FEXP2,x)
    Case 30 : ProcedureReturn vsc1(#VSC_FLOG2,x)
    Case 31 : ProcedureReturn vscSqrt(x)
    Case 32 : ProcedureReturn vsc1(#VSC_FRSQ,x)
    Case 37,79 : ProcedureReturn vsc2(#VSC_FMIN,x,y)
    Case 38 : ProcedureReturn vsc2(#VSC_UMIN,x,y)
    Case 39 : ProcedureReturn vsc2(#VSC_IMIN,x,y)
    Case 40,80 : ProcedureReturn vsc2(#VSC_FMAX,x,y)
    Case 41 : ProcedureReturn vsc2(#VSC_UMAX,x,y)
    Case 42 : ProcedureReturn vsc2(#VSC_IMAX,x,y)
    Case 43,81 : ProcedureReturn vscFClamp(x,y,z)
    Case 44 : ProcedureReturn vsc2(#VSC_UMIN,vsc2(#VSC_UMAX,x,y),z)
    Case 45 : ProcedureReturn vsc2(#VSC_IMIN,vsc2(#VSC_IMAX,x,y),z)
    Case 46 : ProcedureReturn vscFAdd(vscFMul(x,vscFSub(one,z)),vscFMul(y,z))
    Case 48 : ProcedureReturn vscSel(vsc2(#VSC_FLT,y,x),zero,one)
    Case 49
      t=vscFClamp(vscFDiv(vscFSub(z,x),vscFSub(y,x)),zero,one)
      ProcedureReturn vscFMul(vscFMul(t,t),vscFSub(vscC($40400000),vscFMul(vscC(#VSC_TWO),t)))
    Case 50 : ProcedureReturn vscFAdd(vscFMul(x,y),z)
    Case 53 : ProcedureReturn vscLdexp(x,y)
    Case 73 : ProcedureReturn vscFindMsb(vsc2(#VSC_AND,x,vsc1(#VSC_INEG,x)))
    Case 74 : ProcedureReturn vscFindMsb(vsc2(#VSC_XOR,x,vsc2(#VSC_ASR,x,vscC(31))))
    Case 75 : ProcedureReturn vscFindMsb(x)
  EndSelect
  ProcedureReturn 0
EndProcedure

; A number as sixteen bits hold it, rounded as the chip does: to the nearest, a tie to the even one. For any number,
; also those the chip is left to compute elsewhere: a specialization constant has to be known.
Procedure.i vscQuantized(v.i)
  Protected sign.i=v&$80000000,a.i=v&$7FFFFFFF
  If a>$7F800000 : ProcedureReturn v|$400000 : EndIf      ; not a number
  If a<$38800000 : ProcedureReturn sign : EndIf
  a=(a+$FFF+((a>>13)&1))&~$1FFF : If a>=$47800000 : a=$7F800000 : EndIf
  ProcedureReturn sign|a
EndProcedure
; Component by component instructions of the core: op, up to three operands.
Procedure.i vscCoreScalar(op.i,x.i,y.i,z.i)
  Protected t.i,m.i
  Select op
    Case 109 : ProcedureReturn vsc1(#VSC_F2U,x)
    Case 110 : ProcedureReturn vsc1(#VSC_F2I,x)
    Case 111 : ProcedureReturn vsc1(#VSC_I2F,x)
    Case 112 : ProcedureReturn vsc1(#VSC_U2F,x)
    Case 113,114,115,124,83,400 : ProcedureReturn x       ; same-width conversions, bitcast, copies
    Case 116                                              ; quantize to 16 bits; what is too small becomes a zero
      If vscIsConst(x) : ProcedureReturn vscC(vscQuantized(vscConstValue(x))) : EndIf
      t=vsc1(#VSC_UNPKL,vsc2(#VSC_PACKH,x,vscC(0)))
      ProcedureReturn vscSel(vsc2(#VSC_FLT,vsc1(#VSC_FABS,x),vscC($38800000)),vsc2(#VSC_AND,x,vscC($80000000)),t)
    Case 126 : ProcedureReturn vsc1(#VSC_INEG,x)
    Case 127 : ProcedureReturn vsc1(#VSC_FNEG,x)
    Case 128 : ProcedureReturn vsc2(#VSC_IADD,x,y)
    Case 129 : ProcedureReturn vsc2(#VSC_FADD,x,y)
    Case 130 : ProcedureReturn vsc2(#VSC_ISUB,x,y)
    Case 131 : ProcedureReturn vsc2(#VSC_FSUB,x,y)
    Case 132 : ProcedureReturn vsc2(#VSC_IMUL,x,y)
    Case 133 : ProcedureReturn vsc2(#VSC_FMUL,x,y)
    Case 134 : ProcedureReturn vscUDivRem(x,y,0)
    Case 135 : ProcedureReturn vscSDiv(x,y)
    Case 136 : ProcedureReturn vscFDiv(x,y)
    Case 137 : ProcedureReturn vscUDivRem(x,y,1)
    Case 138 : ProcedureReturn vscSRem(x,y)
    Case 139 : ProcedureReturn vscSMod(x,y)
    Case 140 : ProcedureReturn vscFSub(x,vscFMul(y,vsc1(#VSC_FTRUNC,vscFDiv(x,y))))
    Case 141 : ProcedureReturn vscFSub(x,vscFMul(y,vsc1(#VSC_FFLOOR,vscFDiv(x,y))))
    Case 156 : ProcedureReturn vsc2(#VSC_FNE,x,x)
    Case 157 : ProcedureReturn vsc2(#VSC_IEQ,vsc2(#VSC_AND,x,vscC($7FFFFFFF)),vscC($7F800000))
    Case 164,170 : ProcedureReturn vsc2(#VSC_IEQ,x,y)
    Case 165,171 : ProcedureReturn vsc2(#VSC_INE,x,y)
    Case 166,197 : ProcedureReturn vsc2(#VSC_OR,x,y)
    Case 167,199 : ProcedureReturn vsc2(#VSC_AND,x,y)
    Case 168,200 : ProcedureReturn vsc1(#VSC_NOT,x)
    Case 172 : ProcedureReturn vsc2(#VSC_ULT,y,x)
    Case 173 : ProcedureReturn vsc2(#VSC_ILT,y,x)
    Case 174 : ProcedureReturn vsc2(#VSC_UGE,x,y)
    Case 175 : ProcedureReturn vsc2(#VSC_IGE,x,y)
    Case 176 : ProcedureReturn vsc2(#VSC_ULT,x,y)
    Case 177 : ProcedureReturn vsc2(#VSC_ILT,x,y)
    Case 178 : ProcedureReturn vsc2(#VSC_UGE,y,x)
    Case 179 : ProcedureReturn vsc2(#VSC_IGE,y,x)
    Case 180 : ProcedureReturn vsc2(#VSC_FEQ,x,y)
    Case 181 : ProcedureReturn vscNot(vsc2(#VSC_OR,vsc2(#VSC_FLT,x,y),vsc2(#VSC_FLT,y,x)))
    Case 182 : ProcedureReturn vsc2(#VSC_OR,vsc2(#VSC_FLT,x,y),vsc2(#VSC_FLT,y,x))
    Case 183 : ProcedureReturn vsc2(#VSC_FNE,x,y)
    Case 184 : ProcedureReturn vsc2(#VSC_FLT,x,y)
    Case 185 : ProcedureReturn vscNot(vsc2(#VSC_FGE,x,y))
    Case 186 : ProcedureReturn vsc2(#VSC_FLT,y,x)
    Case 187 : ProcedureReturn vscNot(vsc2(#VSC_FGE,y,x))
    Case 188 : ProcedureReturn vsc2(#VSC_FGE,y,x)
    Case 189 : ProcedureReturn vscNot(vsc2(#VSC_FLT,y,x))
    Case 190 : ProcedureReturn vsc2(#VSC_FGE,x,y)
    Case 191 : ProcedureReturn vscNot(vsc2(#VSC_FLT,x,y))
    Case 194 : ProcedureReturn vsc2(#VSC_SHR,x,y)
    Case 195 : ProcedureReturn vsc2(#VSC_ASR,x,y)
    Case 196 : ProcedureReturn vsc2(#VSC_SHL,x,y)
    Case 198 : ProcedureReturn vsc2(#VSC_XOR,x,y)
    Case 204 : ProcedureReturn vscBitReverse(x)
    Case 205 : ProcedureReturn vscBitCount(x)
    Case 207,210,213 : ProcedureReturn vsc1(#VSC_FDX,x)
    Case 208,211,214 : ProcedureReturn vsc1(#VSC_FDY,x)
    Case 209,212,215 : ProcedureReturn vscFAdd(vsc1(#VSC_FABS,vsc1(#VSC_FDX,x)),vsc1(#VSC_FABS,vsc1(#VSC_FDY,x)))
  EndSelect
  ProcedureReturn 0
EndProcedure

; --- packing -----------------------------------------------------------------------
; count parts of 32/count bits, signed or not, from floats at pool list a.
Procedure.i vscPackNorm(a.i,count.i,signed.i)
  Protected k.i,bits.i=32/count,scale.i,lo.i=vscC(0),v.i,r.i=vscC(0),m.i=vscC((1<<bits)-1)
  If signed : lo=vscC($BF800000) : EndIf
  If bits=8 : scale=$437F0000 : If signed : scale=$42FE0000 : EndIf : Else : scale=$477FFF00 : If signed : scale=$46FFFE00 : EndIf : EndIf
  For k=0 To count-1
    v=vsc1(#VSC_F2I,vsc1(#VSC_FROUND,vscFMul(vscFClamp(vscP(a+k),lo,vscC(#VSC_ONE)),vscC(scale))))
    If signed : v=vsc2(#VSC_AND,v,m) : EndIf
    r=vsc2(#VSC_OR,r,vsc2(#VSC_SHL,v,vscC(k*bits)))
  Next
  ProcedureReturn r
EndProcedure
Procedure.i vscUnpackNorm(a.i,k.i,count.i,signed.i)
  Protected bits.i=32/count,v.i,scale.i
  If bits=8 : scale=$3B808081 : If signed : scale=$3C010204 : EndIf : Else : scale=$37800080 : If signed : scale=$38000100 : EndIf : EndIf
  If signed=0 : ProcedureReturn vscFMul(vsc1(#VSC_U2F,vsc2(#VSC_AND,vsc2(#VSC_SHR,a,vscC(k*bits)),vscC((1<<bits)-1))),vscC(scale)) : EndIf
  v=vsc2(#VSC_ASR,vsc2(#VSC_SHL,a,vscC(32-bits-k*bits)),vscC(32-bits))
  ProcedureReturn vscFClamp(vscFMul(vsc1(#VSC_I2F,v),vscC(scale)),vscC($BF800000),vscC(#VSC_ONE))
EndProcedure
