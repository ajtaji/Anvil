# The UI kit's animation clock keeps its pace for any running time

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026, on signed monitor build 604. The monitor is
unchanged: the kit is part of the program that uses it.

## What was wrong

The kit's waiting bar, waiting ring and shimmer go by one clock, `nfClock` in `GlUIFlutter.pbi`: the seconds they have
been drawn for. It was a binary32 that only grew, multiplied by a speed where it was used. A binary32 has 24 bits. At
sixty frames a second a frame's time is added some percent wrong from the fifth hour on; past 262,144 seconds (73 hours)
it is added as 0.03125 and everything runs at nearly twice its speed; past 524,288 seconds (6 days) adding it changes
nothing and the animations stand still. The ring's angle, the clock times 3.8, grew without end as well.

## What changed

In the engine's text (`GlUIFlutter.pbi`, `GlUIFlutterPro.pbi`), brought over by `tools/import_neon_engine.py`: the clock
is a `.d`, and a widget is handed only its place within its own cycle, `nfClockCycle(perSecond)` from 0 to under 1 and
`nfClockAngle(radiansPerSecond)` from 0 to under 2 pi, worked out in double and narrowed only then. No widget reads the
clock itself any more.

## What ran

On the PC, the engine's own check (`tools/flutter_ui_check.py` in the engine's repository) in an invisible window: 363
checks pass. With the clock made a single again, two of them fail: in a second that begins a week on, and in one that
begins thirty years on, the ring turns 0.0000 radians where 3.8 are due.

On the Raspberry Pi 4:

| What | Result |
|---|---|
| `Anvil/Graphics/Engine/Tests/ui_clock_gate.pbi` | returned 0 after 0.8 s |
| The gallery's first page, clock begun at 0, 593 frames | the ring turned 37.5204 radians while the kit ticked 9.873807 s; 3.8 a second of that is 37.5204 |
| The same, clock begun at 600,000 s | 37.5205 radians in 9.873841 s; 3.8 a second of that is 37.5205 |
| The same with the kit as it was (commit `b4e50bfb`), clock begun at 600,000 s | 0 radians in 9.873807 s |
| The first page's frame | 16,650 microseconds (16,648 before the change) |
| The second page's picture | 0 of 1,024,000 pixels differ from build 603's |
| The fragment of the guide's chapter 26 as a program | returned 18000: 0.18 of a cycle, a quarter of a second past a week at 0.72 cycles a second |

The ring's turning was read from what the kit drew (its draw log: an arc's start), from the seventh frame of 600 to the
last, and added up; the frame times are the ones the kit ticked its clock with. By the board's own clock the three runs
took 9.874318, 9.873354 and 9.873279 seconds. None of them handed back an error.

The machine code of `nfTickClock`, `nfClockCycle` and `nfClockAngle` was read from the image: the frame's time is widened
and added in double (`fcvt d0, s0`, `fadd d0`), the cycles are a double product cut off to a whole number
(`fmul d0`, `fcvtzs x11, d0`), and the narrowing to a single is the last step (`fcvt s0, d0`).

## What is not in this

- No program was left running for days: the clock was set ahead.
- The kit is built into programs for the Raspberry Pi 4 only so far; nothing was run on another board.
- The proofs that run in the instruction interpreter were not run; the board was connected.
