# Flat and narrow viewport depth ranges on Raspberry Pi 4

A viewport may have minDepth equal to maxDepth, or very close to it. The
near and far planes still cut the geometry. The V3D 4.2 rasterizer loses
that clipping when its depths are all but equal, so a shader that
supplies its own clip Z was refused.

Such a draw is now rasterized over 0 to 1, and its fragment program maps
the depth to the range, adds the depth bias, writes the depth, and gives
it to a shader that reads FragCoord.z. The program is a second one,
compiled only for a pipeline that can meet the case. Every other draw
keeps its program and the depth, one per sample, that the hardware
interpolates.

[vulkanFlatDepthProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanFlatDepthProof.pi4)
ran on the physical board from RAM, with a quad whose depth runs from in
front of the near plane to behind the far one. Every pixel of each 64 by
48 target had the expected color, and every depth of a flat range was
within half a step of the exact value:

- static ranges at 0, 0.25, 0.5 (with w = 2) and 1 in D16, and 0.3 in
  24 bits
- four draws with their own dynamic ranges in one pass
- a range 2^-22 wide in 24 bits, plain, and with constant and slope bias
- a flat range with a constant bias, one without a depth test, and one
  at four samples, where the resolved colors were checked
- a shader that shows FragCoord.z, over a flat and an ordinary range

Interpolated depths were allowed one step. [Result](physical-flat-depth-range.txt)

With four samples a narrow range gets one depth per pixel, that of its
center: the samples of a pixel would differ by less than the range is
wide, 2^-21 at most. The checker refused deliberately wrong
expectations. The upstream CTS was not run for this change.
