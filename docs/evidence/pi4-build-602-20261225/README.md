# Monitor 602 on the Raspberry Pi 4: a start from memory finds the radio switched off and on, and a failed join says why

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 202414, 6,906,576 bytes, SHA-256
`871a19e51d3be78f16f4e8eda048f2f3cfcee6bddc14b202b42bc28df61a1578`, signed. Signed build 601 is the one backup on the stick.

## What was wrong

`last start` of build 601 showed it first: a monitor that is started from memory - a test monitor, or `boot mem` with a
monitor's image - sometimes gave its network step 0.1 seconds instead of 7.6. The Wi-Fi join was given up at once, and the link
came back only with the re-association a minute later, or, earlier that day, not at all. Started from the firmware it joined
every time.

Nothing said why: the reason was printed to the console while the board started and scrolled away, and over the network
nobody could have read it, since the link it would have come over was the one that had failed.

## How it was found

Build 601's sources with one addition: the bring-up remembers the step it stopped at, and the start keeps that as a message.
On the second start that failed, the message read

```
Wi-Fi did not join while the board started: the radio's bus did not come up: sdio: command timed out - no response.
```

The radio had not answered its first command. Since August the bring-up left a radio alone that it found powered: after a start
from the firmware that is a radio which has only just been switched on. After a start from memory it is the radio of the
monitor that ran before, still running, and awake or asleep by its own clock. Asleep it answers no command.

It was left alone because the firmware had seemed to refuse writes to the radio's power line: every such write came back with
its tag unmarked. That question had been open since 2026-08-26. Measured now, in a start from memory:

| | |
| --- | --- |
| the power line as found | an output, high |
| written low | the answer unmarked, zero bytes long; **read back: low** |
| written high | the answer unmarked, zero bytes long; **read back: high** |

The firmware carries the write out and only leaves its answer unmarked.

## What build 602 does

- A radio that is found powered is switched off for 20 ms and on again at the beginning of every bring-up, on the Raspberry Pi 4
  as on the Raspberry Pi 5. Every write to the power line is judged by reading the line back. A line that will not go low is
  left as it was found, which is what happened before.
- The same holds for the re-initialisation that runs in the background after a failed join.
- When the join of the start does not get through, the step it stopped at is kept as a message, and so in `MSGLOG.TXT`.
- The sentence of `last stop` for a step of the start that ran out of time no longer speaks of 15 seconds without a sign of
  life: it says that the step did not end in the time a start gives it.

## Proof on the board

Each line is a test monitor started from memory by the installed build, which had itself just been restarted
([hunt.sh.txt](hunt.sh.txt)).

| sources | starts | joined at once | gave the join up |
| --- | --- | --- | --- |
| build 601 (the evening's starts, all kinds) | 11 | 9 | 2, each without a link for 77 to 78 s |
| build 601 with the message only | 2 | 1 | 1 - the message above |
| with the radio switched off and on | 8 | 8 | 0 |

The eight took 7.7 to 7.8 s for their network step and answered on the network 20 to 23 s after they were started. The first of
them printed what had become of the power line: found an output and high, read back low after it was written low, high at the
end.

Build 602 itself, installed: the restart into it and three more with `reset` came back in 24 s each, 11.7 to 11.8 s to the
prompt, the network step 7.7 to 7.8 s - 0.2 s more than build 601, which is the radio being switched off and on. A test
monitor of the same sources started from it found the power line high, read it back low and high again, and joined.

The Raspberry Pi 3 and 5, the ROCK Pi 4C, the UNO Q and Zentaji monitors compile with the shared changes.

## Not proven

- Eight starts without a failure where three in thirteen failed before is strong, not certain: by chance alone it would
  happen about one time in eight.
- The Raspberry Pi 5 now switches its radio off and on at every bring-up, not once per run. That was not run on a Raspberry Pi 5.
- `tools/a64/a64_sdio_check.py` was changed to the new rule - a radio found powered is switched off and on once, no command
  while it is off - and its model of the firmware now carries the write out. `tools/wifi_radio_init_emitted_check.py` and its
  fixture compile again; they had not since the radio's bring-up gained three calls they had no stand-ins for. Neither was
  run: they execute Pi 4 code on the desk, and the board was connected.
- What blanked build 600 after `reset`, and what froze build 599 three times that afternoon, are still not found.
