# Color targets of 32-bit floats on Raspberry Pi 4

R32_SFLOAT, R32G32_SFLOAT and R32G32B32A32_SFLOAT are color attachments,
with one sample or four, alone, together or beside other formats.

[vulkanFloat32TargetsProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanFloat32TargetsProof.pi4)
ran on the physical board from RAM and stored 29 images in nine cases: write
masks, a second pass that loads, partial clears, odd sizes, four 128-bit
targets at once, and four samples resolved by the pass and by commands.
[Result](physical-float32-targets.txt). Cleared texels are exact to the bit,
drawn ones within 0.00001.

The proof also reads what an application is told: maxColorAttachments and
maxFragmentOutputAttachments are four, and R32G32B32A32_SFLOAT is a color
attachment without VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT. The
hardware does not blend 32-bit floats, and Vulkan 1.0 does not ask for it.
A pipeline that blends into one is refused.

A tile store of the hardware cannot average samples of 32-bit floats either.
The driver stores the four samples and averages them after the pass.

Signed build 587 on the board contains this and the
[mixed color targets](../pi4-mixed-color-targets-20261223/):
[verification](build-587-verification.txt),
[memory map](build-587-map.txt).

The upstream CTS was not run for this change.
