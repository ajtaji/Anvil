# Flat viewport depth ranges on Raspberry Pi 4

A viewport may have minDepth equal to maxDepth. Every pixel then gets
that one depth, and the near and far planes still cut the geometry. The
V3D 4.2 rasterizer loses that clipping when all depths are equal, so a
shader that supplies its own clip Z was refused.

Such a draw is now rasterized over 0 to 1, and its fragment program
writes the one depth. The program is a second one, compiled only for a
pipeline that can meet the case. Every other draw keeps its program and
the depth, one per sample, that the hardware interpolates.

[vulkanFlatDepthProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanFlatDepthProof.pi4)
ran on the physical board from RAM, with a quad whose depth runs from in
front of the near plane to behind the far one. Every pixel of each 64 by
48 target had the expected color, and every flat depth was exact in D16:
static ranges at 0, 0.25, 0.5 (with w = 2) and 1, four draws with their
own dynamic ranges in one pass, and a pipeline without a depth test. One
of the four draws covers 0 to 1; its interpolated depths were allowed
one step. At four samples the resolved colors were checked.
[Result](physical-flat-depth-range.txt)

The checker refused deliberately wrong expectations. Still refused by
the driver: a range narrower than 2^-21 that is not flat, and a flat
range when the pipeline biases depth or its fragment shader reads
FragCoord.z. The upstream CTS was not run for this change.
