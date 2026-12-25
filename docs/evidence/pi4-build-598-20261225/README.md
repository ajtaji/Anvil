# Monitor 598 on the Raspberry Pi 4: it starts again by itself, and says why

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 082951, 6,883,760 bytes, SHA-256
`d8f48db1d966adf64b00c6b59af0b150e6b19954277610be6c15089db11a838a`, signed, and checked as the staged image, as the file on
the boot stick and as the image running after the restart. Signed build 596 is the one backup on the stick.

Builds 595 and 596 went silent at their prompt, each once in some hundred `net recv` transfers and each right after one, and
only the power switch brought them back. This build has the instrument for that, `RaspberryPi4/Board/stoprecord.pi4`:

- An exception in the monitor is written down with its registers and the top of the stack, in memory a restart keeps. After a
  minute the board starts again.
- Every round of the prompt's work, its sleep, the look at the radio and what is sent through it have the hardware watchdog
  behind them. A step that does not end within 15 seconds restarts the board, and the next boot names it.
- `last stop` prints the record, and the next boot puts it into the messages and `MSGLOG.TXT`.

Tried on the board with a copy of the monitor in memory that had two commands more:

| | what was typed | what happened |
| --- | --- | --- |
| an endless loop in a round of the prompt | `stuck` | back on the network 32 s later; the next start of that copy said "a step of its background work did not end ... It was taking a frame from the radio" |
| `brk #7` in a command | `boom` | silent for 67 s, then back; the record: ESR F2000007, the address of that instruction, SP, 31 registers |

The guard never touches a watchdog somebody else has armed and does nothing inside a payload.
