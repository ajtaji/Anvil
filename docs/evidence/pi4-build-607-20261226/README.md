# Monitor 607 on the Raspberry Pi 4: the console answers while a program runs, on a core of its own

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026. Made 2026-12-26 at 11:51:29, 7,153,712 bytes,
SHA-256 `be051201530d9ca7a2ad1e50a69e8e9fdb7d03c79ae7b73a0fa3fa04b10bbf88`, signed. Installed from signed build 605, and the
running image's digest matches the file. Signed build 605 is the one backup on the stick. There is no build 606: the number
steps whenever the monitor is built.

## What changed

Until now a program had the whole board. The network console answered `BUSY` to everybody else, nothing could stop a program
from outside, and the radio was served only when the program gave the monitor the time.

- **Service cores** (`RaspberryPi4/Lib/core_service.pi4`). A routine can be given a core for as long as a program runs. It is
  brought home when the program ends. The cores it does not use stay with the parallel calculations of chapter 7.
- **The console's core** (`RaspberryPi4/Board/console_core.pi4`). While a program runs with the monitor's caches (service
  187), core 3 owns the radio, the network, the network console, the message log and the settings. The program's core asks
  it through a mailbox; a picture of the screen is taken by the program's core at its next frame, when the console knocks.
  There is no lock that means "inside the monitor": every piece has one owner.
- **`stop`** asks the program to end (service 188; `NeonApp_Stopped` in the UI kit). That is the clean way. **`reset`** is the
  hard way and always allowed; it says so when it cuts off a file that was being written, and the next start records it.
- **`console while-running on|off`**. On for a development board, the default. Off for a product: every other host is
  answered `BUSY` again. It is changed at the prompt, not beside a program.
- Commands that need what the program holds (the boot medium, USB, fonts, a device's registers) are refused by name, with the
  reason. `console` lists what runs beside a program.
- An exception on any core has that core's own frame and stack. If the console's core does not come home when a program
  ends, the board restarts with that recorded, rather than carry on.

## Measured on the installed build

| What | Result |
|---|---|
| `coretest run`, `coretest service` | PASS, PASS |
| The UI kit's mirror test | PASS |
| The gallery's first page, 594 frames | 16,649 microseconds a frame, 16,690 at worst, none over 17,500 |
| The network's turn on the program's core | 1 microsecond a frame (107 on build 605, where that core served the radio itself) |
| The gallery's Pro+Glass page with the mirror | 33,300 microseconds a frame, as on build 605 |
| `console` from a second connection while the gallery ran | answered in under a second: "on core 3; rounds 2662" |
| `ls` from there | refused: "the boot medium, USB and the fonts are the program's" |
| A picture of the screen over Wi-Fi while the gallery ran | 87,178 runs, 697,424 bytes, CRC32 verified (the picture in this folder) |
| The deepest the console core's stack has been | 1,504 of 258,048 bytes at that point |
| `reset` while the program rewrote a 4 MiB file in every frame | the two usual lines and "A file was being written just now, and this reset cuts it off, as a power cut would." |
| After that restart, `last stop` and `messages` | "The reset that ended start 136 cut off a file that was being written." |
| The medium after it | listed, and the test file removed; the volume flushed |

On the same tree as a test monitor in memory, before the install: `memory` on a device range refused and on RAM answered;
three pictures in a row; `stop` ended the gallery after 35 s with 0 returned; with the setting off a second host was answered
`BUSY` while the first page still ran at 16,649 microseconds; `reset` beside the idle gallery printed its two lines only.

## Not run

The failure paths on hardware: a console core that does not come home, a request withdrawn under a deadman, a fault while it
serves. HDMI. A program that uses the network itself while the console's core has it. The other five boards compile; none of
this ran on them. A run of hours with the console's core serving the radio.
