# Monitor 608 on the Raspberry Pi 4: a program's frames are drawn on a core of their own

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026. Made 2026-12-26 at 18:41:28, 7,209,600 bytes,
SHA-256 `4e749ffce06b05d431e1b460765bbe46d8de28a046e9cbc73a313db0fb96c0c4`, signed. Installed from signed build 607, and the
running image's digest matches the file. Signed build 607 is the one backup on the stick.

## What changed

The gallery's fullest page (Pro+Glass) was drawn thirty times a second: the program's core needed a little more than one
refresh for a frame, and a frame's hand-over waited for the frame before it.

- **The drawing core** (`RaspberryPi4/Board/draw_core.pi4`). While a program runs with the monitor's caches, core 2 owns the
  graphics chip, the driver, the fonts and the display's flip. The program's core copies each graphics request into a ring
  and goes on; what needs an answer is asked and waited for. The driver has one owner, as before, and nothing is locked.
- **Two frames in work.** Frame N+1 is recorded while the chip draws frame N. `NeonApp_FrameEnd` waits only when two ended
  frames are not on the display yet, and is released the moment the panel has one, so a program's loop ticks once a refresh.
- **The step a program is given** (`NeonApp_FrameBegin`) is the panel's own interval while the display keeps pace, measured
  from the refreshes the drawing core sees.
- A request that fails after the program went on is told at its next call, with the reason; `vkstat` names the request.
- `vkstat` and `console` show the drawing core's work. `last stop` and `messages` name the core that stopped at an exception
  and what it was doing. The line about a reset that cut off a file is shown in the start after that reset only.
- Without a free core, with the caches off, and on the other boards a program is drawn on its own core as before.

## Measured on the installed build

| What | Result |
|---|---|
| `coretest run`, `coretest service` | PASS, PASS |
| The gallery's Pro+Glass page, 894 frames | 16,649 microseconds a frame, 16,653 at worst (33,300 on build 607) |
| From one return of the program's frame end to the next | shortest 16,648, longest 16,652; none of 870 more than 1,000 off the panel's 16,650 |
| Frames recorded while the chip drew the one before | 899 of 900 |
| The gallery's first page, 894 frames | 16,649 microseconds a frame, 16,653 at worst |
| The UI kit's mirror test | PASS |
| The gallery with the console beside it: a picture over Wi-Fi, `console`, `stop` | CRC32 verified; "on core 3"; returned 0 |
| The deepest the drawing core's stack has been | 10,752 of 258,048 bytes |

On the same tree as a test monitor in memory: the first still page was the same picture as on build 607 (0 pixels differ);
the service's own programs (resident, loop, font, targets, target continuation, target load, particles) returned 0.

**A fault provoked on the drawing core** (a test monitor that reads a wrong address at its 300th frame): the program came
back, the board restarted, and build 608 said at its next start:

    !! One of the monitor's cores stopped at a processor exception: core 2, the drawing core.
       It draws for a program while it runs, and was between two graphics requests.
       Build 608, boot 150, 77 s after its start, with a payload inside.
       PC=... ESR=0000000096000004 FAR=FFFFFFFFFFFFFFF0

## Not run

A drawing core that hangs. A request that fails late. HDMI. A program with a secure connection and a screen open at once.
The same fault on the console's core. The sprite program of the service returns 40, as before this work: its check is stale.
The other five boards compile; none of this ran on them. A run of hours.
