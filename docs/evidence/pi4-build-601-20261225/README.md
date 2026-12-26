# Monitor 601 on the Raspberry Pi 4: the start is written down step by step and has the watchdog behind it

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 192712, 6,901,248 bytes, SHA-256
`0bbdc1df78eff63c01c997b3d85ef6ea27b875fcf393fcf7640972293ede790d`, signed. Signed build 600 is the one backup on the stick.

## Why

Build 600 was restarted with `reset` once, about 110 seconds after it had started. The screen went dark, the board did not answer
on the network, and it stayed like that for 35 minutes, until the power was switched. Afterwards there was nothing to read: the
records are in memory, and the file on the stick had no line of that start.

**What stopped that start is not found, and it has not been seen again** (below). What is found is why nothing ended it and why
nothing could say what it was:

1. The record and the watchdog of builds 598 to 600 began in `BootConfigUp`, behind the display, the touch panel and the console's
   renderer. A start that stops before them is a dark screen, with no watchdog and no record.
2. The messages were written to `MSGLOG.TXT` for the first time 30 seconds after the prompt. A board that lived for less left no
   line. The two power-on starts of build 599 that froze on the afternoon of December 25 are not in that file: they stopped before
   their first save, which is 43 seconds after the start.

## What build 601 does

- The record of the start begins before its first step, at the top of `Main`.
- The start is fifteen steps. Each is written into the page that outlives a restart before it begins, with the time it took when it
  is over, and each has the chip's watchdog behind it for as long as it may take (45 seconds; the renderer 90, USB and the stick
  180, the network 300, the modules 120, the last one 90; no limit for the boot wait and the boot file).
- While the board starts, a look at the clock counts as a sign of life, so a step that waits for a device is ended by its time
  and one that spins by 15 seconds of silence.
- A step that ends the start twice in a row is left out the third time, and the board says so; `reset` has it tried again. A step
  no start can do without runs without the watchdog instead, and after six starts in a row that the chip ended the next one runs
  without it altogether.
- `last start` lists the steps of this start and of the one before it. `last stop` names the step a start ended in.
- Every start leaves one line in the messages, and the messages are saved at the first idle round of the prompt.

## Proof on the board

Build 601 was installed from a monitor of the same sources that ran in memory, so the restart into it was already a watched one.

```
pmf> last start
This start, number 4 since the power came on, build 601: 11410 ms to the prompt.
       1 ms  the processor's clock
       0 ms  the memory map
       0 ms  the timer
      10 ms  the caches
      92 ms  the banner and the font
     776 ms  the display
      10 ms  the touch panel
     137 ms  the console's renderer
    2629 ms  USB, the boot medium and the settings
      34 ms  the time
    7642 ms  the network
      33 ms  the modules
       0 ms  the boot wait and the boot file
      33 ms  the fan
       8 ms  the last preparations before the prompt
```

| what | result |
| --- | --- |
| the restart into build 601 after it was written to the stick | back by itself; the running image is the signed one |
| six restarts with `reset`, each after 45 seconds at the prompt ([restarts.py.txt](restarts.py.txt), [restarts.log.txt](restarts.log.txt)) | all six back after 24 s; 11.4 to 11.5 s to the prompt each |
| what preceded the dark restart of build 600: a payload that clears the last run's record, with `deadman 15`, then `last run`, then `reset` | back after 24 s |
| a test monitor whose display step is a dead loop ([test-monitor.py.txt](test-monitor.py.txt)), started from memory | **ended by the chip**: the installed build answered 52 s after the test monitor was started |
| what the installed build then said | `It was starting the display.` and `Build 601, boot 11, 99 s after its start, before it had a prompt` |
| the same step, waiting for ever while it looks at the clock | **ended when its time was up**: back after 97 s; `It was starting the display, which took longer than the 45 seconds a start gives it.` |
| the rule for a step that ends the start again and again, on records as such starts leave them (test command `trialstrike`) | the display: watched the second time, left out the third. The memory map: watched the second time, run without the watchdog the third |

The Raspberry Pi 3 and 5, the ROCK Pi 4C, the UNO Q and Zentaji monitors compile with the shared changes. They do not have the
steps: on them the record begins where it did.

## Not proven

- **The dark restart of build 600 was not seen again in ten restarts of build 601, so what caused it is not known**, and 601 has
  not been shown to end that one. If it was a stop in the monitor's own start, 601 ends it and names the step. If the firmware did
  not load the monitor at all, nothing in the monitor can end it; `MSGLOG.TXT` then has no line for that start.
- A step was left out by the test command on records, not by two real starts in a row that hung.
- A processor exception in a step of the start was not run on the board, and neither were the two crash-report tests build 600
  still owes (`trialfault`, `trialnest`).
- `tools/a64/exception_report_check.py` was not run: it executes Pi 4 code on the desk, and the board was connected.
- What froze build 599 three times on the afternoon of December 25 is still not found.

## Seen on the way, and open

A monitor that is started from memory right after another start gives its network step 0.1 seconds instead of 7.6: the join to
the Wi-Fi network is given up at once, and the link only comes back with the re-association a minute later. Started from the
firmware it joined every time.
