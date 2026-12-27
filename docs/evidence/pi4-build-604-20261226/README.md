# Monitor 604 on the Raspberry Pi 4: the gallery no longer stops after 83 minutes

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026. Stamp 20261226 013638, 7,054,672 bytes, SHA-256
`d4008186f77a0a4ae3ef9c4f580222da903f54de02a25ecd274727574daeec2c`, signed. Installed from signed build 603, and the running
image's digest matches the file. Signed build 603 is the one backup on the stick.

## What happened

The UI kit's gallery was left running on build 603, on its first page, at sixty frames a second. After 4,959.3 seconds
(297,816 frames, none failed) it ended by itself and handed back -21201. The board had not restarted and nothing else was
wrong: no Vulkan failure, no timeout.

-21201 is the drawing layer's refusal of an argument. The page's waiting ring breathes by `Sin(seconds * 2.6)`, and
`Sin` of `Anvil/Math/float32.pbi` answered a NaN for an angle beyond 12,867 radians - a refusal the file had on purpose,
because its reduction of an angle is only exact up to there. 12,867 / 2.6 is 4,948.8 seconds on the kit's clock, which
runs a quarter of a percent behind the wall clock once it is past 1,024 seconds. The NaN became the ring's length, a
shape with a NaN in it is refused, and a refused frame ends the gallery's loop.

It was the second time: a focused control's pulse had run into the same limit after 54 minutes and was given a phase that
wraps.

## What changed

1. `Sin`, `Cos` and `Tan` answer for every finite argument. Beyond 12,867 radians the angle is reduced exactly, in whole
   numbers: the argument's 24 bits times the 96 bits of 2/pi that decide the quarter turn and what is left of it
   (`MathReduceLarge`; 2/pi is kept to 224 bits, enough for the largest binary32). Up to 12,867 radians the operations
   and the bits are what they were. Infinity still has no sine.
2. The monitor keeps what a program's graphics requests were refused: how many, and the first - which request, on which
   frame, with what answer - and for shapes which shape and which of its 32 numbers was none. `vkstat` prints both. The
   gallery had handed back a number and nothing said of what.

## What was checked

| check | where | result |
| --- | --- | --- |
| a model of the new reduction against the true value, 39,773 arguments from 12,867 to 3.4e38 | desk | worst 1.42 units in the last place (sine), 1.34 (cosine) |
| the same, 1,508 arguments nearest a multiple of pi/2 | desk | worst 0.98 |
| all 965 million binary32 above 12,867: the one nearest a multiple of pi/2 | desk | 16367173 * 2^72 leaves 2^-29.86 of a quarter turn; the reduction keeps 2^-70 |
| `Anvil/Math/Tests/sin_large_gate.pbi`: 1,323 arguments, the bits of Sin, Cos and Tan against the model's, 300 of them up to 12,867 | the board, builds 603 and 604 | returned 0 |
| the same gate with the library as it was | the board | returned 1000001: the first argument above 12,867 |
| the gallery with the library as it was, the kit's clock begun at 4,940 seconds | the board, build 604 | ended on frame 532 with -21201, as worked out (4,948.8 seconds); `vkstat` below |
| the gallery with the library as it is, the same clock, 1,800 frames | the board, build 604 | returned 0; 1,799 frames ended, none refused |
| page 0 of the gallery, timed | the board, build 604 | 16,648 microseconds a frame, as on build 603 |
| page 1 of the gallery, its picture against build 603's | the board, build 604 | 0 pixels differ |
| three other programs of the Neon service (`resident_app`, `loop_app --scripted`, `font_app`) | the board, build 604 | each returned 0 |
| the monitors of the Raspberry Pi 3 and 5, the ROCK Pi 4C, the UNO Q and Zentaji | desk | compile; not run |

`vkstat` after the gallery with the library as it was:

```
Resident Neon End timings: frames 531, failed 0, tick Hz 54000000
  requests refused since the program opened the screen: 1; the first was request 52 (a run of shapes) on frame 532, answered -21201
Runs of shapes refused for a number that is none: 1; in the last, shape 31 of 33, its number 22 of 0 to 31
```

Number 22 of an arc is how far it goes: the ring's length.

## What is not in this

- The proofs that run in the instruction interpreter were not run; the board was connected.
- The kit's clock is a binary32 that only grows, in the engine's own text. Worked out from the format, not watched: it
  keeps the gallery's animations right for hours, not for days. Past 73 hours (262,144 seconds) its smallest step is
  nearly twice a frame's time and the ring turns nearly twice as fast; past six days (524,288 seconds) a frame's time no
  longer changes it and the ring stands still. Nothing stops for it. The change belongs in the engine
  (`tools/import_neon_engine.py` brings its text over unchanged). Changed later the same day, and then watched:
  `docs/evidence/pi4-ui-clock-20261226/README.md`.
- A second run of the gallery past 83 minutes on build 604 was begun after this was written.

## The second run

The gallery ran on build 604 for 22,590.7 seconds, 6 hours 16 minutes, and was then closed by hand: 1,332,407 frames,
none failed, no timeout, no restart of the board. It handed back -21504. That is not from the run: the kit keeps it from
the moment the page "Pro+Glass" is shown, whose mirror is not there on Anvil yet (`NeonApp_ErrorText()` says so), and a
program goes on after it.

The radio is not served while such a program runs. The monitor's own record shows the link gone when the program came
back, a new association 4 seconds later and an address 5.7 seconds after the return - another address than before, so a
desk tool that asks the old one hears nothing. `python tools/anvil_wifi.py --find` finds the board again. Since build 605 a
program of the kit gives the network its turn in every frame: `docs/evidence/pi4-build-605-20261226/README.md`.
