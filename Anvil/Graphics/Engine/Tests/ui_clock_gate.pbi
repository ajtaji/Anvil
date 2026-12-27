; SPDX-License-Identifier: MIT
; THE UI KIT'S ANIMATION CLOCK AFTER DAYS, ON THE BOARD (2026-12-26).
;
; The kit's waiting bar, waiting ring and shimmer go by one clock, nfClock in GlUIFlutter.pbi: the seconds they
; have been drawn for. Until that day it was a single, multiplied by a speed where it was used. A single has 24
; bits: past 262144 seconds (73 hours) a frame's sixtieth of a second was added as 0.03125 and everything ran
; at nearly twice its speed, and past 524288 seconds (6 days) adding it changed nothing: a program left running
; for a week showed a ring that stood still. The clock is a double now, and a widget is handed its place within
; one cycle (nfClockCycle, nfClockAngle), worked out in double and narrowed only then.
;
; The engine's own check holds that on the PC. This is the check of it on the processor a program of Anvil's
; runs on, where the compiler is another and a double is turned into a whole number by cutting it off, not by
; rounding it. Nothing is drawn and no screen is opened: the clock is set, ticked as a frame ticks it, and asked.
;
; Main returns 0 when everything held. Otherwise the number of the first check that did not:
;   1  the ring turns 3.8 radians in its first second (sixty frames of a sixtieth)
;   2  the same in a second that begins a week on (604800 s)
;   3  the same in a second that begins thirty years on (946080000 s)
;   4  a quarter of a second, a week on, moves the waiting bar 0.18 of its cycle
;   5  a place in the cycle is what is left over a whole number: 5.5 and 4.5 give 0.5, 7.75 gives 0.75, 7.25 gives 0.25
;   6  a place in the cycle just under one does not come out as one
;   7  an angle handed to a widget left the range 0 up to 2 pi
;
;   PureMetalForge.exe --compile Anvil/Graphics/Engine/Tests/ui_clock_gate.pbi -t pi4 --load-addr 0x00A00000
;       --stack-addr 0x05F00000 --entry-returns --wants-services -o ui_clock_gate.img
;
; RUN ON A RASPBERRY PI 4 (build 604's monitor, 2026-12-26): returned 0.
EnableExplicit
EnableFloatingPoint
XIncludeFile "Anvil/Graphics/Engine/anvil_ui.pbi"

Global UcgOut.i                       ; an angle was outside 0 up to 2 pi

; How far an animation of Speed radians a second goes round in Frames frames of Dt seconds, from a clock of At.
Procedure.f UcgTurned(At.d, Speed.d, Frames.i, Dt.f)
  Protected i.i, first.f, last.f
  nfClock = At
  first = nfClockAngle(Speed)
  For i = 1 To Frames
    Neon_DeltaTime = Dt : nfClockTicked = #False : nfTickClock()
    last = nfClockAngle(Speed)
    If last < 0.0 Or last >= 6.2832 : UcgOut = 1 : EndIf
  Next
  last = last - first
  If last < 0.0 : last = last + 6.2831853 : EndIf
  ProcedureReturn last
EndProcedure

Procedure.i Main(services.i)
  Protected turned.f, a.f, b.f, c.f, d.f
  turned = UcgTurned(0.0, 3.8, 60, 1.0 / 60.0)
  If Abs(turned - 3.8) >= 0.002 : ProcedureReturn 1 : EndIf
  turned = UcgTurned(604800.0, 3.8, 60, 1.0 / 60.0)
  If Abs(turned - 3.8) >= 0.002 : ProcedureReturn 2 : EndIf
  turned = UcgTurned(946080000.0, 3.8, 60, 1.0 / 60.0)
  If Abs(turned - 3.8) >= 0.002 : ProcedureReturn 3 : EndIf

  nfClock = 604800.0 : a = nfClockCycle(0.72)
  nfClock = 604800.25 : b = nfClockCycle(0.72) - a
  If b < 0.0 : b = b + 1.0 : EndIf
  If Abs(b - 0.18) >= 0.00001 : ProcedureReturn 4 : EndIf

  nfClock = 5.5 : a = nfClockCycle(1.0)
  nfClock = 4.5 : b = nfClockCycle(1.0)
  nfClock = 7.75 : c = nfClockCycle(1.0)
  nfClock = 7.25 : d = nfClockCycle(1.0)
  If a <> 0.5 Or b <> 0.5 Or c <> 0.75 Or d <> 0.25 : ProcedureReturn 5 : EndIf

  nfClock = 0.999999999999 : a = nfClockCycle(1.0)
  If a < 0.0 Or a >= 1.0 : ProcedureReturn 6 : EndIf

  If UcgOut : ProcedureReturn 7 : EndIf
  nfClock = 0.0 : nfClockTicked = #False
  ProcedureReturn 0
EndProcedure
