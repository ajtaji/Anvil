# Monitor 614 on the Raspberry Pi 4: the UI kit at exception level 0, and the compiler marks such a program

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 27, 2026. Made 2026-12-27 at 15:46:26, 7,579,456 bytes,
SHA-256 `9b82cffdf42165a1d876f2cc7e49536f2f7e1294c37888d694822eab6a8b28a4`, signed. Built with the compiler that marks a
program for level 0 in its container. Installed from signed build 613, and the running image's digest matches the file.
Signed build 613 is the one backup on the stick.

## What changed

- **The container decides.** The compiler writes into a program's container that it is built for exception level 0
  (`EnableUnprivilegedMode`), how much stack it has, and whether its heap is the window handed over. `level next 0`, which
  stood in for that, is gone, with `level next 2` and the remembered digest. No word at the console decides a level.
- **The UI kit at level 0.** The gallery's source, unchanged, behind a five-line wrapper
  (`RaspberryPi4/Examples/UiGallery/ui_gallery_level0.pi4`), runs in the ring: glass with its blur, mirrors, pictures, touch,
  keyboard and mouse. Each drawing request is one `svc`, judged on the program's core while the program stands still
  (`Anvil/Kernel/AArch64/level0_kit.pbi`), and handed to the monitor's drawing core. 71 of 152 services are within reach.
  Still refused: sprites, particles, the CRT effect, fonts from the program's own bytes.
- A frame that fills more than 64 times the screen is refused to a level-0 program by name (-21509) and never reaches the
  chip. A frame the chip does not finish, at either level, no longer restarts the board when the program ends: the graphics
  chip is reset and the monitor's renderer rebuilt.
- Before the monitor touches memory a level-0 program named, it asks the processor, page by page, whether it can reach it.
- Ctrl+Alt+Del on the board's own keyboard ends a level-0 program: a program cannot keep the keys from the monitor.
- A list of lines with more than 32 points was always refused, for every program: it is not any more.

Found by the ring: the gallery's text page was ended at level 0 for reading address 0. The compiler's `LCase` and `UCase`
of an empty text read from there; a program at the monitor's level got whatever lay at address 0. Fixed in the compiler's
text library.

## Measured on the installed build

| What | Result |
|---|---|
| `level`, `level errors` after the start; `coretest run`, `coretest service` | core 0 at level 2; none seen; PASS, PASS |
| The gallery at level 0, the Pro+Glass page with the blur | frames 16,648 to 16,652 microseconds apart, none of 847 off; judging its 126 requests a frame took 219 microseconds |
| The gallery at level 0, the text page | 16,648 to 16,652, none of 877 off; 101 microseconds a frame |
| The gallery at level 2, the Pro+Glass page, 894 frames | 16,649 microseconds a frame, 16,653 at worst |
| The mirror test; the glass test | PASS; PASS |
| A level-0 program that reads the monitor's memory; one that hands a monitor address to a file read | ended, each with its sentence |
| Drawing data outside its memory; 5,000,000 shapes in one list | ended: "SvcNeonGraphics was given memory ..."; "... request 52 ..." |
| A frame of 1,200 times the target | refused: -21509 |
| After them | `coretest run` PASS; `level errors`: none seen |

On the same tree started from memory:

| What | Result |
|---|---|
| All eight pages of the gallery at level 0 | every one 16,647 to 16,653 microseconds a frame, none off |
| The still page and the text page at level 0 against level 2 | the same picture: 0 pixels differ |
| Thirteen hostile drawing programs: pointers outside, huge and negative counts, an unknown request, a wrong record size, answers aimed outside, 20,000 random requests | each ended with its sentence or answered an error; of the random ones 7,977 were carried out and 11,653 refused; the board went on |
| Lists that lie in the two pages a program is lent; 1,100,000 input flushes; degenerate shapes and 1,000 line points | all as expected |
| At level 2, 450 screens in a frame, and 2,000 screens into a target | returned; the graphics chip was reset twice, the board went on; the gallery, the mirror and glass tests passed after it |
| Programs compiled by the new compiler, with no word at the console (on build 613) | entered at level 0 by their container |

## Not run

Ctrl+Alt+Del (no keyboard on the board). Touch and a mouse at level 0. `deploy.level0` and a deployed board. The pins a
level-0 program changed being given back. HDMI. The other boards compile; the rings are the Pi 4's.
