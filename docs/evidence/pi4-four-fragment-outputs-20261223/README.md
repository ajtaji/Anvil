# Four fragment outputs on Raspberry Pi 4

A fragment shader may write up to four outputs, at Locations 0 to 3,
each into its own color target.

[vulkanFourOutputsProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanFourOutputsProof.pi4)
ran on the physical board from RAM, with four different results per
draw into RGBA8 and BGRA8 targets that alternate:

- all four outputs, and a shader that writes only 3 and 1: the other two
  targets keep their clear colors
- blending with constants, and green and blue turned off
- four samples, resolved into four images
- a pass with one target, which takes output 0 and drops the others
- a flat viewport depth range beside the four outputs

[Result](physical-four-outputs.txt)

The checker refused deliberately wrong expectations. Blend constants are
refused when the targets differ in the order of their colors. A pass
with several targets takes RGBA8 and BGRA8 colors only, so
maxColorAttachments and maxFragmentOutputAttachments still report one.
The upstream CTS was not run for this change.
