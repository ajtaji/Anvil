# Monitor 605 on the Raspberry Pi 4: a UI program keeps the network, and the kit has its mirror

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026. Stamp 20261226 092039, 7,060,864 bytes, SHA-256
`97599c5a46525d1b17b77206b6c269b8b51fa772c28dd80dab9cb6c25e43cc5f`, signed. Installed from signed build 604, and the running
image's digest matches the file. Signed build 604 is the one backup on the stick.

## The network while a program of the UI kit runs

Build 604's gallery had run for 6 hours 16 minutes. When it ended the Wi-Fi link was gone; Anvil joined again by itself in
4 seconds, under another address. Nothing serves the radio while a program runs unless the program gives the monitor the
time (service 85), and the kit never did.

It does now, once in every frame (`NeonApp_FrameEnd`, `NeonApp_Network` in `Anvil/Graphics/Engine/anvil_host_draw.pbi`).
The monitor's part was there already; what changed in it is its record, which wrote the whole run as "radio unserviced"
whether that was so or not.

| What, on build 605 | Result |
|---|---|
| The gallery's first page, 1,494 frames, the network served in every frame | 16,649 microseconds a frame, 16,715 at worst, none over 17,500 |
| The same without the turn | 16,649 microseconds a frame, 16,710 at worst |
| The turn itself | 107 microseconds on average, 436 at worst, none over 1,000 |
| A ping while the gallery ran (build 604's monitor, the same kit) | answered, three of three |
| `python tools/anvil_wifi.py --find` while it ran | found the board at its address: `BUSY` |
| A console command from another connection while it ran | answered `BUSY` at once |
| A command typed on the connection that started the gallery, while it ran | nothing while it ran, and not run after it had returned |

The record of those runs, as `wifi incidents` shows it (the link was dropped once on purpose with `wifi drop` so that the
record was saved; Anvil had its address again 5.5 seconds later, the same one):

```
  -110.2  payload entered (the radio is served when it asks)  10485760 / 0
  -84.5  payload returned; longest s unserved / times served  0 / 1500
  -68.6  payload entered (the radio is served when it asks)  10485760 / 0
  -62.9  payload returned; longest s unserved / times served  5 / 0
```

The second pair is the run without the turn: five seconds, never served. Programs that do not use the kit are recorded
the same way (`4 / 0` for the service's own test programs) and behave as before.

## The mirror

`NeonF_MirrorBegin` / `NeonF_MirrorEnd`, `NeonF_MirrorRect` and `NeonF_TextMirrored` answered "the mirror is not there yet"
until this build, and the gallery handed back -21504 once its page "Pro+Glass" had been shown. The kit now draws the part
of its frame that is to be mirrored once more, into a target of the graphics service, and the service has a new request
that draws a target's picture with its ends changed over (`#NEON_SERVICE_TARGET_DRAW_FLIPPED`, capability 262144,
minor 17).

| What, on build 605 | Result |
|---|---|
| `Anvil/Graphics/Engine/Tests/ui_mirror_gate.pbi` | returned 0 |
| `tools/ui_mirror_check.py` on its kept picture (`ui-mirror-gate.png`): a card left to right, top to bottom, both | 0 of 24,000 pixels differ, each |
| a mirror inside a mirror | 0 of 24,000 pixels differ |
| a text left to right, top to bottom, both (102 x 21) | 0 of 2,142 pixels differ, each |
| The same check on a picture in which one card and one text were put back unflipped | fails those two, passes the rest |
| The gallery's HUD card with "HUD Mirror Mode" on (test monitor, the same sources): against the plain card flipped | 0 of 26,344 pixels differ; a band of 6 pixels round it unchanged |
| The page "Pro+Glass" with the mirror off, before and after | 738 of 1,024,000 pixels differ, all in its moving shimmer bar; the HUD card 0 |
| The page "Pro+Glass", 294 frames, mirror on | no error, 33,300 microseconds a frame (33,301 with it off) |
| The gallery's first page with a mirror added to every frame | no error, 33,300 microseconds a frame (16,649 without the mirror) |
| A still page's picture | 0 pixels differ from build 603's |

`gallery-pro-glass-mirror-on.png` is the gallery's page with the mirror on.

A mirror is a small frame of its own, drawn after the frame before is on the display: beginning it 97 microseconds,
drawing 723, ending 720, turning back 15 for one of 178 x 148 pixels. The gallery's first page has less than that to
spare, so it is drawn thirty times a second while a mirror is on it.

One fault of the service was found on the way and is repaired in this build. A program that had frames shown later and
owned a target could not close the screen while its last frame was on its way (-21342 from closing the target).
Seen on the test monitor with the gallery, and within a minute of that run the board had restarted; on build 605 the
same run ends with no error and the board stays up.

## The page "Pro+Glass" and its glass

That page is drawn thirty times a second and the other seven sixty times. Its glass is not the reason. On Anvil glass is
a tinted panel so far (the blur behind it is not drawn), four shapes; with the glass card left out the page takes the
same time (measured on build 604's monitor, 18 frames each):

| The page | shapes | microseconds a frame | your calls | shapes | texts | ending |
|---|---|---|---|---|---|---|
| as it is | 256 | 33,300 | 6,898 | 4,060 | 2,467 | 3,365 |
| without the glass card | 252 | 33,301 | 6,817 | 3,936 | 2,461 | 3,274 |

One frame of it is 16.9 milliseconds of the processor's work, and a refresh is 16.65: every frame waits for a second
refresh. The graphics chip's own time for it, about 9 milliseconds, comes on top, because a frame is recorded only when
the chip has finished the one before.

## What else ran on build 605

- `Anvil/Graphics/Engine/Tests/ui_clock_gate.pbi` returned 0.
- The service's own programs returned 0: the resident program, the loop (scripted), the fonts, and the three for targets
  (targets, continuation in the middle of a frame, a kept target drawn on).
- The other boards' monitors compile from the same sources: Raspberry Pi 3 and 5, Zentaji, UNO Q, ROCK Pi 4C.

## What is not in this

- No run of hours on build 605 yet: that the link and the address outlast the access point's change of keys and the
  renewal of the address while a program runs is what the turn is for, and it was begun after this was written.
- A mirrored text goes through a picture of its own like any mirror; many of them in one frame cost what many mirrors
  cost.
- Glass that blurs and an avatar's picture are still not drawn.
- The proofs that run in the instruction interpreter were not run; the board was connected. Nothing ran on another board.
