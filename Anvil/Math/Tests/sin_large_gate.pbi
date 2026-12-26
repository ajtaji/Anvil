; SPDX-License-Identifier: MIT
; SIN, COS AND TAN OF EVERY SIZE OF ARGUMENT, ON THE BOARD (2026-12-26).
;
; Until that day Anvil/Math/float32.pbi answered a NaN for an argument beyond 12867 radians. A program that
; moves something by Sin(seconds * speed) reached that after an hour or so and stopped; the UI kit's waiting
; ring did, after 83 minutes on a Raspberry Pi 4. Large arguments are reduced exactly now (MathReduceLarge),
; and this is the check of it where it counts: on the processor, against bits that were worked out elsewhere.
;
; The cases are in sin_large_cases.pbi, which tools/build_sin_large_cases.py writes: an argument and the bits
; Sin, Cos and Tan are to give for it, from a model that does the same binary32 operations in the same order.
; The tool holds every case above 12867 against the true value as well (pi to 600 bits) and refuses to write
; one that is more than 1.5 units in the last place off. Among them: both sides of 12867, the largest
; binary32, the powers of two, 600 at random over every exponent, the arguments nearest a multiple of pi/2 -
; the one that lies nearest of all 965 million included - and 300 up to 12867, whose bits are to be what
; they were before.
;
; Main returns 0 when every case gave its bits. Otherwise it says which did not: 1000000 + the case for a
; sine, 2000000 + for a cosine, 3000000 + for a tangent (tools/build_sin_large_cases.py --case N says what
; case N is), and 4000000 when the line that stopped the kit still gives a number that is none.
;
;   PureMetalForge.exe --compile Anvil/Math/Tests/sin_large_gate.pbi -t pi4 --load-addr 0x00A00000
;       --stack-addr 0x05F00000 --entry-returns --wants-services -o sin_large_gate.img
;
; RUN ON A RASPBERRY PI 4 (build 603's monitor, 2026-12-26): returned 0 - 1323 cases, 3969 results.
EnableFloatingPoint
XIncludeFile "Anvil/Math/float32.pbi"

; The same bits, or both a NaN (a NaN that came in goes out as it is).
Procedure.i SlgSame(got.i, want.i)
  If (got & $FFFFFFFF) = (want & $FFFFFFFF) : ProcedureReturn 1 : EndIf
  If MathFIsNaNB(got) = 1 And MathFIsNaNB(want) = 1 : ProcedureReturn 1 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i Main(services.i)
  Protected i.i, count.i, at.i, x.f, seconds.f, breath.f
  count = PeekN(?slgCases)
  For i = 0 To count - 1
    at = ?slgCases + 4 + i * 16
    x = MathFromBits(PeekN(at))
    If SlgSame(MathBitsOf(Sin(x)), PeekN(at + 4)) = 0 : ProcedureReturn 1000000 + i : EndIf
    If SlgSame(MathBitsOf(Cos(x)), PeekN(at + 8)) = 0 : ProcedureReturn 2000000 + i : EndIf
    If SlgSame(MathBitsOf(Tan(x)), PeekN(at + 12)) = 0 : ProcedureReturn 3000000 + i : EndIf
  Next
  ; the kit's own line, an hour and a half and a week in
  seconds = 4950.0
  breath = 0.5 + 0.5 * Sin(seconds * 2.6)
  If IsNaN(breath) <> 0 Or breath < 0.0 Or breath > 1.0 : ProcedureReturn 4000000 : EndIf
  seconds = 604800.0
  breath = 0.5 + 0.5 * Sin(seconds * 2.6)
  If IsNaN(breath) <> 0 Or breath < 0.0 Or breath > 1.0 : ProcedureReturn 4000000 : EndIf
  ProcedureReturn 0
EndProcedure

XIncludeFile "Anvil/Math/Tests/sin_large_cases.pbi"
