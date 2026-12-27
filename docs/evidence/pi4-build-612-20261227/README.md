# Monitor 612 on the Raspberry Pi 4: the monitor at exception level 2, the first stage of the rings

Physical Raspberry Pi 4 with the DSI panel, December 27, 2026. Made 2026-12-27 at 09:03:27, 7,448,544 bytes, SHA-256
`a22e2763e7d1a2b186cda0bcc2ab41205eb5b8ba10a8be2f0eb26e82346b223f`, signed. Installed from signed build 611, and the running
image's digest matches the file. Signed build 611 is the one backup on the stick. The boot stub is unchanged.

## What changed

Until now the monitor and every program ran at exception level 3 on all four cores. A program cannot be put in a ring
below a monitor that has nothing above itself to stand on, so the monitor steps down (`docs/design/rings_a64.md`):

- The board is still entered at level 3, and only Anvil's own code runs there: one page (`RaspberryPi4/Lib/el3_rest.pi4`)
  with no stack and no variables. It brings a core down to level 2, answers for the three registers only level 3 can
  read, takes cores 1 to 3 back into their waiting loop, and hands a fault of its own down to be reported.
- The monitor runs at level 2 on every core: its tables, caches, vectors, interrupts, timer and the service cores.
- **This stage protects nothing.** A program still runs at the monitor's level. The second stage puts a program at level 0.
- A program built for level 3 needs no rebuild, unless it names level-3 registers without asking which level it is at.
- `level` says what every core runs at. `el3test` tests the timer interrupt and a controlled fault of the level it is at.
- The step is guarded: the data cache is cleaned at level 3 before it, the watchdog is armed before it, and a start that
  stops in it twice in a row stays at level 3 the third time and says so. The other 64-bit boards stay where they were.

## Measured on the installed build

| What | Result |
|---|---|
| The first start after the install, through the firmware | at the prompt in 12.3 s; `level`: core 0 at 2, cores 1 to 3 at 3 in their waiting loop, SCR_EL3 = $00000531 |
| `coretest run`, `coretest service` | PASS ("three resident workers at exception level 2"), PASS |
| `el3test` | the timer of level 2 delivered one IRQ; the controlled BRK returned: EL 2 slot 4, ESR F2000531 |
| The gallery's fullest page, 894 frames; its first page | 16,649 microseconds a frame, 16,652 at worst; 16,649 |
| The mirror test; the glass test | PASS; PASS |
| The gallery with the console beside it | `level`: core 2 draws and core 3 answers, at level 2 |
| A file of 5,300,000 bytes put and fetched beside it; a picture; `stop` | the same bytes; CRC32 verified; returned 0 |
| After the program | cores 1 to 3 back at level 3 |

On the same tree started from memory:

| What | Result |
|---|---|
| A program that returns, twice, between two `coretest run` | 5202 both times; PASS before and after |
| A program that reads a level-3 register on purpose | reported: core 0, taken at level 2 from level 2, PC 0000000000A00064, ESR 0000000002000000; the board restarted |
| `reset` beside the gallery | restarted |
| **The cold entry, from memory**: a loader puts the real boot stub back at address 0, holds cores 1 to 3 as the firmware leaves them, fills the level-2 registers of every core with wrong values and enters the image linked for the installed place | came up at level 2; `coretest` PASS, PASS; the gallery 16,649; the mirror test PASS |
| The same with two strikes already counted | came up at level 3 and said so; the gallery's first page 16,650 on its own core |

## Not run

A start after the power was off (the starts here followed a reset). A start that really stops in the step. A fault at level 3
handed down. HDMI. The other boards compile and stay at their levels. Three emulator checks that model a level-3 monitor
(`a64_core_worker_check`, `core_accept_check`, `parallel_run_check`) will fail until their models are changed.
