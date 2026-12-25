# Monitor 599 on the Raspberry Pi 4: the freeze between 8 and 10 1/2 minutes after the start is gone

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 111830, 6,883,760 bytes, SHA-256
`d101e6a52cab03bf2bc7eaf558592ccb69c5211ff385ca44db5f7960bb39d2f0`, signed, and checked as the staged image, as the file on
the boot stick and as the image running after the restart. Signed build 598 is the one backup on the stick.

## What was wrong

The memory map of the monitor had all 8 GB that the chip sets aside for PCI Express, `$6_0000_0000` to `$7_FFFF_FFFF`, as device
memory, and did not mark it never-execute. A processor does not read device memory ahead of need for data, but it may fetch
instructions from it ahead of need, on a guessed branch whose target is whatever the register holds.

The chip's counter runs at 54 MHz. From 477.2 to 636.3 seconds after the start it reads `$6_0000_0000` to `$7_FFFF_FFFF`. A
register with the time in it is then an address in that range, where nobody answers; a fetch from there never ends, and the
whole chip stands still with it: no exception, the other cores as well, only the hardware watchdog alive.

## How that is known

| build 598, from the stick | | |
| --- | --- | --- |
| nothing set, transfers or text on the screen | silent at 477, 482, 483, 493 and 547 s | five starts |
| the counter set to 470 or 474 s (`counterJump.pi4`), text on the screen | silent within seconds | three starts of three |
| the counter set to 640 s, text on the screen | no hang in a minute, 1,800 pictures | one start |
| a second core taking notes (`coreWatcher.pi4`) | it stood still at the same time | it does notice a core that only lost its wake-up signal (`eventStreamOff.pi4`): 146 notes |
| a routine in the idle hook that does the same work and leaves the map alone, counter at 474 s | silent within seconds | [source](idle-hook-one-bit.pi4.source.txt), `#HB_SET = 0` |
| the same routine, setting the never-execute bit of those eight entries | **through the whole range, 4,800 pictures, no hang** | `#HB_SET = 1` |

One bit is the difference between the last two.

Two tests before those did not count: a program changed the live map and returned, and the monitor builds its map anew when a
program returns. And a copy of the monitor at another address did not freeze inside the range: what a processor guesses
depends on where the code lies. So the test is made with the image of the stick itself.

## What is different

- Every device block is never-execute (bit 54) in the maps of the Raspberry Pi 4 and 5 (`RaspberryPi4/Lib/mmu.pi4`) and of the
  Raspberry Pi 3 (`RaspberryPi3/Lib/mmu.pi3`).
- On the Raspberry Pi 4 only the 64 MB that the USB controller's window has are mapped of the PCI Express range. A stray pointer
  past them is an exception with an address now, and `memory 604000000 4` is refused, where build 598 called such an address safe.
  `MmuBuildTables` writes a fourth table and needs 16 KB.

## Tried on the board

| | |
| --- | --- |
| `memoryMapProof.pi4`, the map the monitor runs under, block by block | build 598: 4,096 device blocks that may be executed, 8,256 MB of devices. Build 599: **PASS**, all 32,768 blocks of 2 MB, 128 MB of devices |
| `net recv` transfers of 100,000 bytes to 4 MB from the start on, no counter set | **740 in 12 minutes, none wrong, no hang**; 764 s after the start, 2,942 pictures |
| counter set to 470 s, then `tools/prompt_load.py` with new prompts until past 636 s | answered to the end, 653 s |
| the same with transfers | answered to the end, 639 s; 207 transfers, none wrong |
| the assertions of `tools/hw_memory_emitted_check.py`, as programs for the board | 0 as it is; the three mutants tried end at 22, 29 and 93, as they should |
| one read past the PCI Express window, forced: `force 604000000`, `memory 604000000 4` | the exception's report with FAR=0000000604000000; the board started again by itself, and `last stop` had it with all registers |
| the USB controller, its hub and the boot stick, `usb tree` | there, at 480 Mb/s and 5 Gb/s |
| `powerState.pi4`: undervoltage, capped clock, heat since power-on | none |

At the desk, for boards that are not on the bench: the Raspberry Pi 5's map and cache switch (`a64_mmu_2712_check.py --mutate`,
`a64_cache_2712_check.py`) pass, and a map whose devices may be executed is caught. The monitors for the Raspberry Pi 3 and 5
compile. **No Raspberry Pi 3 or 5 has run this.** Three checks of the map had been red for a while because their fixtures no longer compiled
(`hw_memory_emitted_check`, `cache_map_emitted_check`, `cache_coherence_policy_check`); they compile again and then decline, as
the model of the processor does not run while the board is there.

## Not known

What ended the Khronos test server on build 594 at 07:01:40: the board had started at 06:33:11 and was 1,709 seconds old, so
the clock's value was not it. That program made its map with the same library and lacked the same bit, so another value in a
register may have done the same; longer runs will tell. Of two earlier silences the age was not kept.

Whether an exception's report is drawn onto the panel (build 598) has still not been looked at.
