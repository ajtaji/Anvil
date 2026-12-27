# Monitor 610 on the Raspberry Pi 4: glass that blurs, and round pictures

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 26, 2026. Made 2026-12-26 at 22:23:16, 7,307,920 bytes,
SHA-256 `a0822caffa70b4d6e384d94e7304fc346dc59ceafcd347471a61a0699abc173b`, signed. Installed from signed build 609, and the
running image's digest matches the file. Signed build 609 is the one backup on the stick.

## What changed

A glass card of the UI kit was a tint and four shapes; the avatars showed letters only.

- **Glass blurs what is behind it** (`Anvil/Graphics/Vulkan/neon_vk_glass.pbi`). What touches the glass is drawn once more
  into a small picture, the graphics chip blurs it with a bell curve as wide as the PC's, and the card is drawn from that
  with its tint. The passes are a part of the frame itself, in front of its own pass, so the next frame is still built while
  the chip draws this one. Cards beside each other share the picture behind them.
- `NeonApp_GlassQuality`: `#NEONAPP_GLASS_FAST` (the default), `#NEONAPP_GLASS_FULL`, `#NEONAPP_GLASS_TINT` (the old picture).
- **Round pictures**: `NeonApp_Picture(@rgba, w, h)` hands the pixels over once; an avatar with that picture is drawn round,
  with a soft edge, at any size. Up to 16 pictures.
- Service minor 19: requests 58 to 65. On boards without the capability glass stays a tint.
- Kept text corners are kept for each target size, so a mirror no longer lays the page out again in every frame.

## Measured on the installed build

| What | Result |
|---|---|
| `coretest run`, `coretest service` | PASS, PASS |
| The glass test (`ui_glass_gate.pbi`, `tools/ui_glass_check.py`) | PASS: every check |
| The widest blur | 14.49 pixels wide, at most 0.8% off; its middle on the edge, 0.01 pixels off |
| A narrow blur | 1.09 pixels, at most 0.1% off |
| The tint over black and over white; glass over glass | as worked out, at most 1 of 255 off |
| Pictures of radius 60, 28 and 12 | the picture inside and nothing outside: 0 pixels wrong; the soft edge at most 1 of 255 off |
| Glass told not to blur | the old picture: 0 pixels differ |
| The mirror test | PASS |
| The gallery's Pro+Glass page, 894 frames, the glass blurring | 16,649 microseconds a frame, 16,653 at worst |
| The glass in it, of the core that draws | 1,535 microseconds a frame: 1 card, 1 picture of what is behind, 3 passes |
| The gallery's first page | 16,649 microseconds a frame, 16,652 at worst |

On the same tree as a test monitor in memory: with `#NEONAPP_GLASS_FULL` the page held 16,649 microseconds a frame, and the
glass took 2,838 of the core that draws (4 passes); the gallery ran with one picture kept and ended at `stop` with 0.

The first version failed the two smaller pictures: `a << 24 | r << 16 | ...` without brackets, where `|` binds tighter than
`<<`, wrote the smaller sizes of a picture as nothing. The test found it; the brackets are there now.

## Not run

HDMI. More than one glass on a page of the gallery (the test draws eleven). The page with the mirror and the glass at once.
A thirteenth glass in a frame. The other five boards compile; glass is a tint there.
