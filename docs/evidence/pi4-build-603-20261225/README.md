# Monitor 603 on the Raspberry Pi 4: the UI kit, and a program's frames at sixty a second

Physical Raspberry Pi 4 with the DSI panel, 1280 x 800, December 25, 2026. Stamp 20261225 232646, 7,050,128 bytes, SHA-256
`0dd203ac39ceef9872444ad30588d27cdfac1c6ad9d136b31ddeaf83369e3c8b`, signed. Installed from signed build 602, and the running
image's digest matches the file. Signed build 602 is the one backup on the stick.

Build 603 brings the UI kit (guide chapter 26: the Flutter-style kit of the Neon Arcade Display Engine for a program on
Anvil, with its gallery `RaspberryPi4/Examples/UiGallery/ui_gallery.pi4`) and what it took to draw it fast.

## What a frame of the gallery took, and what it takes

Microseconds a frame, the mean of 18 frames of each page, by the kit's own timers (`NeonApp_Timing`):

| page | frame | the program's calls | shapes | texts | end | frame before |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 16,650 | 3,917 | 2,981 | 1,746 | 2,740 | 49,950 |
| 1 | 16,648 | 2,995 | 2,049 | 2,781 | 3,186 | 33,300 |
| 2 | 16,650 | 2,661 | 1,487 | 2,110 | 2,602 | 66,600 |
| 3 | 16,650 | 2,877 | 1,945 | 1,473 | 1,993 | 33,300 |
| 4 | 16,649 | 2,765 | 2,619 | 849 | 2,083 | 33,300 |
| 5 | 33,300 | 6,781 | 3,903 | 2,436 | 3,354 | 49,950 |
| 6 | 16,657 | 2,860 | 2,267 | 1,790 | 2,571 | 33,300 |
| 7 | 16,649 | 2,044 | 1,751 | 1,600 | 2,019 | 66,600 |

The panel is refreshed every 16.65 ms, and a frame takes a whole number of refreshes. "Frame before" is page 0 as it was
first measured, and the other pages as they were measured after the first three steps below. What is left of a frame beside
the four parts is the wait for the graphics chip and for the refresh.

## Page 0, step by step

At the start: 49.95 ms = 4.1 the program's calls + 1.2 shapes + 5.0 texts + 39.4 end. Of the end, 21.9 ms were the chip's,
6.1 ms the copy of the finished frame into the display's buffer, the rest the wait for the refresh. 195 shapes, 54 texts.

1. Shapes are cut into pieces: the plain inside to a program that only fills, the rim or a shadow's falloff to the
   program that works the curve out. The chip's time: 21.9 ms to 10.9 ms. The frame: 33.3 ms.
2. The driver recognises a draw state it has seen and keeps a record it has made ready for a pass. A test of 400 draws
   that alternate between two programs: 7.6 ms to 5.1 ms.
3. Pieces and texts of a kind are drawn together where the picture stays the same: 124 draws for 578 pieces, and 357
   thousand pixels of shadows' insides that the next shape hides are left out. The chip's time: 9.0 ms.
4. A letter's four places are worked out once, not three times, and 256 laid-out texts are kept, not 16: texts 5.0 ms to
   2.8 ms.
5. A font that was selected comes back without being parsed again (18 ms each time). Pages 2 and 7 use two fonts: their
   texts took 39.5 ms and take 2.8 ms; the frame 66.6 ms to 33.3 ms.
6. A frame is shown where it was drawn, with no copy: 6.1 ms a frame. Page 7: 16.65 ms.
7. A frame is shown later (`#NEON_SERVICE_LATER`, guide chapter 23): the program builds its next frame while the chip
   draws. Pages 0, 2, 3 and 4: 16.65 ms.
8. A text that is drawn again as it was is a copy of its corners: texts 2.8 ms to 1.7 ms. Pages 1 and 6: 16.65 ms.

## What the chip and the driver cost, for whoever goes on

- A frame with nothing in it: 0.83 ms. A pixel of a plain rectangle: 1.14 ns. A pixel of a filled rounded shape 5.66 ns,
  of a border 6.3 ns, of a shadow 6.1 ns.
- Page 0's render pass now: the driver's lists 1.6 ms for 178 draws, the chip's sorting into tiles 0.16 ms, its rendering
  6.0 ms. Around the pass, the submit checks the draws (0.56 ms), keeps what they use (0.37 ms) and lets it go (0.36 ms).
- Parsing a font file: 18 ms. Copying a frame by DMA: 6.1 ms for 4 MB.
- Page 5 is the one page at 33.3 ms: its own calls take 6.8 ms and its 256 shapes 3.9 ms; with its texts and its end that is
  more than a refresh leaves beside the chip's 9 ms.

## What was checked

- Pictures. `gallery-page-0.png` to `gallery-page-7.png` here are build 603's. Pages 1, 2, 3, 4 and 7 are the same pixel
  for pixel as before steps 5 to 8. Pages 0, 5 and 6 differ where they move (a progress bar and a spinner; charts that grow
  in): the kit animates by the clock, and two runs of one build differ as much (5,045 pixels of page 6). Step 1 changed
  2,849 pixels of page 0 by one step of 255, along the seams between pieces; steps 2 to 4 changed 2 to 4 pixels by one step.
- The Khronos tests against the changed driver, 5,492 cases: the dynamic-state and draw groups whole (1,205 cases: 123
  pass, 1,082 are for what the chip does not have) and the 4,287 cases of drawing, pipelines and descriptors that had
  passed in the earlier samples (4,286 pass; one went silent for 25 seconds in the run, with the server alive, and passed
  three times on its own). None fails.
- Other programs of the Neon service on build 603: the resident one, the loop with scripted contacts, mapping, fonts and both
  particle scenes return 0. They do not ask for frames that are shown later, and their frames are shown where they were
  drawn. The sprite program stops at its 40th check on 603 and on 602 alike: it expects a picture of 16 MB to be refused,
  and the heap of 64 MB takes it.
- Three restarts of build 603: each back after 24 seconds, 12.0 seconds to the prompt.
- The monitors of the Raspberry Pi 3 and 5, Zentaji, the UNO Q and the ROCK Pi 4C compile from these sources.
  `tools/guide_check.py` and `tools/build_truetype_state.py --check` pass.

## What was not

- No proof that runs a Raspberry Pi 4 program in the A64 interpreter was run: the board was connected. That is
  `tools/a64/a64_abi_check.py` and the presentation proofs under `Anvil/Graphics/Vulkan/Tests`.
  `RaspberryPi4/Tests/screen_frame_present_proof.pbi` has no cases yet for a frame that is shown where it was drawn.
- HDMI: frames are copied there as before, and that path was not run. Other boards were compiled, not run.
- Nobody touched the panel in these runs. The pages were started on a page and timed.
