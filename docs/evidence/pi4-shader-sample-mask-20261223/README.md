# Sample masks written by the shader on Raspberry Pi 4

A fragment shader may write gl_SampleMask, with or without colors.

[vulkanShaderSampleMaskProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanShaderSampleMaskProof.pi4)
ran on the physical board from RAM in thirteen cases at one and at four
samples. The mask comes from the first or the second integer of a push
constant block, or from a constant, alone and together with the
pipeline's own mask. A second draw behind the first fills the samples it
left, so the resolved colors show which samples kept their depth, and an
occlusion query counts them. [Result](physical-sample-mask.txt)

One case writes the mask only; its vertex shader passes a color that
nobody reads.

Push constants may be scalars, and a pipeline layout may declare a range
shorter than sixteen bytes. The checker refused deliberately wrong
expectations. The upstream CTS was not run for this change.
