# Monitor 611 on the Raspberry Pi 4: files from the console while a program runs

Physical Raspberry Pi 4 with the DSI panel and a USB stick (FAT32), December 26, 2026. Made 2026-12-26 at 23:54:40,
7,431,776 bytes, SHA-256 `c98a8894d77a884a09c4e291d8d64c61a5fb4afe1ea934d2d3a92100babe7c75`, signed. Installed from signed
build 610, and the running image's digest matches the file. Signed build 610 is the one backup on the stick.

## What changed

Beside a program every command that touched the boot medium was refused: the medium is the program's.

- The program's core keeps the medium. The console's core asks it, and the request is carried out in small steps at the
  program's own service calls (`Anvil/Storage/hwfile_beside.pbi`). A step is to take 7 milliseconds at most.
- `ls`, `cat`, `rm`, `mkdir`, `rmdir`, `rename`, `save`, `settings save` and `console while-running` work beside a program.
  `putfile` and `getfile` move a file to and from the medium without a place in memory (`tools/anvil_file.py put|get`),
  at the prompt too.
- Refused by name: what fills memory the program may use (`load`, `wb`, `net recv`), a file the program has open, the file
  the program was started from, the files the board starts from, a change on exFAT that one step cannot finish.
- A long write is a chain of clusters no folder names until one entry write makes it the file; after a cut the file is the
  old one or the new one. What was written is read back before the file changes.
- A step's writes are handed to the USB driver and sent while the program goes on (`RaspberryPi4/Lib/usbmsc.pi4`,
  `xhci.pi4`); the console is answered when they are on the medium. Without a step nothing in the driver is different.
- The words of a transfer cannot be typed: every datagram of one has a mark the console's input refuses. That closes a hole
  the older pushes (`wb`, the picture's acknowledgements) had as well: a file's text could run as commands after a failed push.
- A program that comes to no service call for 3 seconds: the request is taken back, and nothing arrives late.
- `console` shows the steps by kind, the two longest, and how often the stick was reset.

Four independent reviews read the change before it touched the stick; a copy of the stick's files was taken first with
`getfile`.

## Measured on the installed build

| What | Result |
|---|---|
| `coretest run`, `coretest service`; the mirror test; the gallery's fullest page | PASS, PASS; PASS; 16,649 microseconds a frame |
| `putfile` of 5,300,000 bytes beside the gallery | 13.6 s, 389 KB/s |
| `getfile` of it | 4.0 s, the same bytes |
| The gallery's frames meanwhile, 2,100 of them | 16,558 to 16,743 microseconds apart; none more than 1,000 off |
| Steps on the program's core | 628; 14 over 7 ms, the longest 8.6 ms (claiming clusters) |
| Writes left with the medium while the program went on | 22; the slowest was done after 133 ms |
| The USB stick reset; commands repeated | 0; 0 |
| A picture of the screen, `stop` | CRC32 verified; returned 0 |

On the same tree as a test monitor in memory:

| What | Result |
|---|---|
| Beside the gallery: `ls`, `cat`, `getfile` of the 7,235,136-byte backup image | 5.7 s, SHA-256 equal to the signed build; frames untouched |
| At the prompt: put 100 KB, replace by 5.3 MB, fetch, rename, remove | the same bytes; 461 to 517 KB/s |
| Beside a program that writes and compares its own files all the time | put, replace, fetch (the same bytes), remove; its report: errors 0 |
| `rm` of a file that program has open | refused: "the program has that file open" |
| `settings save` beside it | the file differs from before in the saved clock only |
| A push cut off part way | the old file stayed |
| Afterwards, 14 start-up and data files against the copy taken before | the same, every one |

Before the writes were handed to the driver, the same transfer beside the gallery held the program for up to 228 ms in one
step and put 111 of 5,357 frames off: the program's core stood in the driver's wait for the stick. The test program, which
does not draw, did not show it.

## Not run

Removing one of the board's start files beside a program (the refusal). A program that comes to no service call. A cut of
the power during a transfer. A USB error (the three paths the last review found were fixed and run on a model of the stick
only). exFAT and a second partition. The emulator checks of the USB driver. The other five boards compile; the console's
core is on the Pi 4 only.
