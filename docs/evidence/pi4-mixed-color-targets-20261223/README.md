# Color targets of any format on Raspberry Pi 4

A render pass may draw into up to four color targets of different formats,
with one sample or four: normalized, packed, sRGB, half float and integer
ones, whichever of them keep red or blue first.

[vulkanMixedTargetsProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanMixedTargetsProof.pi4)
ran on the physical board from RAM and stored 90 images in 27 cases:

- thirteen color formats in passes of four, and four integer formats of one
  and four components beside colors
- blending with constants and write masks across targets that keep their
  colors in different orders
- a second pass that loads what the first one stored
- partial clears of every target before and after a draw, on odd sizes too
- four samples resolved at the end of the pass, and copied and resolved
  in part by commands; integers keep their first sample
- more tiles than the display has, and a target larger than the display

[Result](physical-mixed-targets.txt). Cleared texels hold the nearest code of
their format; drawn ones may be one step off, two for ten-bit components.
The checker refused five deliberately wrong expectations.

What changed underneath:

- Each target has its own tile format, and clear colors reach the tile
  buffer in it. Other formats than RGBA8 used to be filled in memory and
  loaded back.
- All shaders of a pass write their colors in one order, so one set of
  blend constants is right for every target.
- A partial clear is a draw of the driver's own inside the pass. It used to
  end the pass, and the processor wrote depth, stencil and every color but
  RGBA8. Odd-sized RGBA8 targets, targets larger than the display, and
  integer targets that were also drawn into were refused.

[vulkanDepthStencilClearsProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanDepthStencilClearsProof.pi4)
clears rectangles of depth, of stencil and of both around a draw, in D16,
X8_D24 and D24_S8, with one and four samples beside one and four color
targets, and reads every sample. The hardware stores one of the two codes
next to a depth, and the same one whether the start of the pass or a
rectangle cleared it. [Result](physical-depth-stencil-clears.txt)

The older [clear proof](physical-clear-attachments.txt) passes again, with one
bin and one render job. The upstream CTS was not run for this change.
