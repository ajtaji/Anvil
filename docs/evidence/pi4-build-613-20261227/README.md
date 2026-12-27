# Monitor 613 on the Raspberry Pi 4: a program at exception level 0, the second stage of the rings

Physical Raspberry Pi 4 with the DSI panel, December 27, 2026. Made 2026-12-27 at 11:09:15, 7,550,720 bytes, SHA-256
`05c41c64836bc3b6381bdc85ba31334c07d0e3af109268f4907d7f811da28d06`, signed. Installed from signed build 612, and the running
image's digest matches the file. Signed build 612 is the one backup on the stick.

## What changed

Since build 612 the monitor runs at level 2. A program ran there too, with every right. Now a program can be entered at
level 0 (`docs/design/rings_a64.md`, section 9; chapter 5 of the guide):

- It reaches its own image (to read and run), its variables, stack and heap, a page of service stubs and a page of answers,
  and nothing else of the board: a second-stage table says so to the processor. Before every entry the monitor asks the
  processor's own walk what the program could reach, and does not enter it on a wrong answer.
- It asks for a service by `svc`. Every argument is judged at the door by a row for that service: 68 of 152 services are
  within reach, 84 are refused by name (`tools/level0_rows_check.py` fails for a service without a row).
- What it does wrong ends the program, with what it was and where, and the monitor and the board go on. `stop now` ends
  even a silent loop from the console. The deadman is as before.
- It sees one folder: its container's, or the one `level0.folder` names. The settings and the logs are refused by what was
  opened and not by the name. Its memory is cleared before it is entered and after it has ended. An image entered at
  level 0 is never entered above it by `run`. Its text is shown with `program|` in front and cannot be taken for the
  monitor's.
- The compiler does not mark such a program in its container yet. Until it does, `level next 0` says it for the next
  program, once; a deployed board refuses that and follows the container. `deploy.level0 on` makes a deployed board enter
  its program at level 0 or not at all. A container without the mark still runs at level 2.
- The UI kit does not run at level 0 yet: such a program draws with rectangles and text.

Found on the way, and they were there before:

- **The radio's files lay in a program's memory** (at $01000000 and above), unchecked once loaded: any program put there
  changed what the next radio restart uploaded. They are in the monitor's memory now and are checked, whole, before every
  upload.
- **The Ethernet stop made the processor report a device error (SError) at every start and return of a program**, and at
  every start of the board. Nothing saw it, because the monitor kept such errors masked; a program at level 0 cannot.
  Any access to the MAC block, a read too, is refused by the hardware until the block's reset has been released, which
  only the controller's start does. The driver knows now whether it did, and leaves the block alone otherwise.
  `level errors` lists every such error with the place, `level errors ethernet` shows the accesses one by one, and at the
  prompt these errors are open now and reported where they are made.

## Measured on the installed build

| What | Result |
|---|---|
| `level`; `level errors` after a start through the firmware | core 0 at level 2; none seen |
| `coretest run`, `coretest service`, `el3test` | PASS, PASS; the controlled BRK returned at EL 2 |
| The gallery's fullest page (level 2), 894 frames; the mirror test | 16,649 microseconds a frame, 16,653 at worst; PASS |
| A level-0 program that uses services and draws sixty frames | returned 600D; its last frame in 15,931 microseconds |
| One that reads the monitor's memory | ended: "it read from 00200000, which is not its memory." |
| One that hands a monitor address to a file read | ended: "SvcFileReadAt was given memory that is not the program's to write" |
| One that jumps into the monitor | ended: "it jumped to 00200000, which is not its memory." |
| After them | `level errors`: none seen; `coretest run` PASS |

On the same tree started from memory:

| What | Result |
|---|---|
| Writing the monitor's memory; writing its own code; a device register; an instruction and a system register that are not level 0's; a jump into its own data; service 999 | each ended, each with its own sentence |
| A silent loop | `level`: "program level 0"; `stop now` ended it. Under a deadman of 10 s the board restarted |
| A long SHA-256 call, a flood of printing | `stop now` ended each |
| The heap and the unused stack of a program, twice, a pattern left for the next | 0 words not 0, both times |
| `run` after a level-0 program | refused: "It is not kept once it has ended" |
| SETTINGS.TXT by its name, with a dotless i, by a handle, by a path; MSGLOG.TXT; another partition | -106, every one |
| From its folder: a file in it; `..`, a path out, a partition prefix; a listing | opened; refused; its two files only |
| A forged stop report and a terminal's clear-screen in its text | shown as `program|` lines, the codes as dots |
| An ordinary program placed over $01000000, then the radio restarted | returned 600D; the radio joined again |
| Three level-0 runs and the gallery, then `level errors` | no error after the Ethernet stop any more |
| `level errors ethernet` | the MAC block answers once its reset is released, and not before; the monitor's stop and link question make no error |

On build 612, before: a small program found an error waiting after a fresh start, and a new one at each of two runs
(`BF000002`).

## Not run

Giving back the pins a level-0 program changed (the test drives a header pin). A program that restarts the board again and
again as the boot file. `deploy.level0` and a deployed board. An FIQ. The other boards compile; the rings are the Pi 4's.
The emulator checks of the Ethernet stop and of a level-3 primary core have not been run and will need their models changed.
