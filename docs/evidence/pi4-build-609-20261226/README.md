# Monitor 609 on the Raspberry Pi 4: a board can be deployed, with no way in

Physical Raspberry Pi 4 with the DSI panel, December 26, 2026. Made 2026-12-26 at 19:43:47, 7,235,136 bytes, SHA-256
`3ce4185b80b75c52a7f9eb993636fd938f29a775d9290d6bb6a3e5d01c0e0e7b`, signed. Installed from signed build 608, and the running
image's digest matches the file. Signed build 608 is the one backup on the stick. The installed board is in development.

## What changed

Until now a board was always open: the network console on every interface, the serial line, the prompt on the screen, and
the pushes that install a monitor or load a program. `console while-running off` closed the network console only while a
program ran, and the board still answered `BUSY`.

`deploy on yes` closes the board from its next start on (chapter 4 of the guide, "Deploying a board"):

- Nothing of Anvil's listens on the network, on the cable or over the air: no console, no answer to a search for boards, no
  push, no picture of the screen, no address server. Such a packet is dropped before it is read.
- The serial line takes nothing, the break key included. There is no prompt on the screen.
- The board starts its program (`boot.file`) by itself, with a deadman armed (`deploy.deadman`, 15 seconds unless set from
  5 to 15, or 0 for none). When the program ends, hangs or fails, the board writes its record and starts again, waiting
  longer each time a program fails early.
- The program keeps its own network, files, screen and input.
- The only way back is the boot medium in another computer. This is not secure boot: whoever holds the medium can change it.
- If the settings cannot be read at a start, the board stays closed and tries again.
- Only the Raspberry Pi 4 can be deployed. On the other boards the command refuses and names what would stay open.

`tools/deployed_check.py` fails when a network listener or a console input is added that does not ask whether the board is
deployed: 17 doors, 53 calls, PASS.

## Measured

A deployed board cannot be asked anything, so the deployed runs used a monitor in memory, the same source with its settings
kept under another file name, and a gallery that ends by itself after three minutes as its program. The board's own settings
file was not touched. The probes came from another computer on the same network.

| What | Result |
|---|---|
| `deploy on` without a program to start | refused, by name |
| `setenv deploy on`, `settings set deploy on` | refused: "set by its own command only" |
| `setenv deploy.deadman 30` | refused: 5 to 15, or 0 |
| `deploy on`, then `deploy on yes` | the explanation and nothing changed; then saved and read back |
| Deployed, probed every 19 s for 200 s: ping | answered |
| The search for boards | not found |
| The console's port, asked directly and by broadcast | silent |
| UDP 67, 69, 5556; TCP 80, 5001, 23 | silent |
| When the program had ended | the board restarted; `last run`: "with a 10 s deadman armed. It RETURNED" |
| The same probes against a board in development, before and after | found, and the console answered |
| Build 609 installed, in development: `coretest`, the gallery's fullest page, the mirror test | PASS; 16,649 microseconds a frame; PASS |

## Not run

A deployed installed build and the way back with the medium. A medium pulled or damaged at a start. The serial line (no
cable on it). The address server on a bare cable. A program that stops feeding its deadman while deployed. An SD card in the
slot. The other five boards compile; the command refuses there.
