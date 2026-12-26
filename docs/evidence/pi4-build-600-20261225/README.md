# Monitor 600 on the Raspberry Pi 4: the watchdog also stands behind commands, the prompt and the crash report

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 174928, 6,888,304 bytes, SHA-256
`44c692e84c1aa6c2ab25528919bc9e620c195af78d15f26861e00a5bcced7163`, signed. Signed build 599 is the one backup on the stick.

**Replaced by build 601 the same evening.** Restarted once with `reset`, build 600 left a dark screen that only the mains ended:
its watchdog and its record did not stand behind the start of the monitor. What stopped that start is not found. Build 601 begins
both before the first step: [../pi4-build-601-20261225/README.md](../pi4-build-601-20261225/README.md).

## Why

On the afternoon of December 25 the board froze three times, twice with installed build 599 about half a minute after it was
switched on, and each time only the mains ended it. The board's own Wi-Fi record has no lost link in those hours: it stood still.
**What froze it is not found.** Asked again on a monitor that cannot stay frozen, none of these did it: `last run` with and
without a record, the commands that preceded the first freeze, a run of the UI gallery, fetching the time.

What is found is why nothing restarted the board. Build 598 put the chip's watchdog behind the steps of the monitor's background
work, and stopped it whenever such a step was left. It did not stand behind

1. a command while it is carried out,
2. the moments between two rounds at the prompt,
3. the crash report: it was armed after the report had been mirrored to the screen and the network, and a second fault in
   there parks the processor.

A watchdog armed by hand at the prompt of build 599 read back as stopped at once (`PM_RSTC = $102`): the guard's own.

## What build 600 does

The watchdog is never off once the prompt is there, but for a payload and for `wifi test`, which is silent on purpose. A command
may take as long as it likes, but not 15 seconds without a sign of life: a character printed, a look for the break key, a block
read or written, a frame of the network, a marker of the boot trail. The stop record keeps the first word of the command that was
being carried out, and nothing else of the line. A restart that is meant (`reset`) is not written down as a stop, and a fault that
is written down is no longer turned into "a step that did not end" by the next boot. A payload that stops at an exception with no
deadman restarts the board after a minute too.

## Proof on the board

The same sources with commands that misbehave on purpose ([test-commands.py.txt](test-commands.py.txt)), started from memory by
build 599 and driven by [proof-run.py.txt](proof-run.py.txt):

| what | result |
| --- | --- |
| at its prompt, 76 to 198 seconds | answers; not restarted |
| a command that prints a line every 5 seconds for 40 seconds | left alone, 41 s |
| a silent command that looks for the break key for 40 seconds | left alone, 41 s |
| a payload of 25 seconds that feeds nothing, no deadman ([source](wait25.pi4.source.txt)) | left alone, 26 s, came back |
| a command of 40 seconds without any sign of life | **ended**: build 599 answered 41 seconds after it was sent |
| what the page then held | step 8, and the word `trialsilent` |
| the next boot's part, run on a record as that leaves it | `!! The monitor stopped: what it was doing did not end, and the watchdog restarted the board after 15 seconds without a sign of life. It was carrying out the command 'trialbegin'.` |

The Raspberry Pi 3 and 5, the ROCK Pi 4C, the UNO Q and Zentaji monitors compile with the shared changes.

## Not proven

- **The crash report's part was not run on the board**: a fault at the prompt (`trialfault`) and a second fault inside the report
  (`trialnest`). The test monitor for them did not get its Wi-Fi back and ended itself after its twelve minutes.
- `tools/a64/exception_report_check.py` was repaired (it had no stand-ins for the stop record since build 598) and compiles. It
  was not run: it executes Pi 4 code on the desk, and the board was connected.
- **The start itself**: see the note at the top.
- A power-on start of build 600 has not been watched for half a minute after the link comes up, which is when 599 froze.
