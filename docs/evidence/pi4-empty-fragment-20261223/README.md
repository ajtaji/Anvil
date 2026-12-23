# Empty fragment shaders on Raspberry Pi 4

[vulkanEmptyFragmentProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanEmptyFragmentProof.pi4)
ran on the physical board from RAM. Its fragment shader only returns.

- Over a color target the clear color stays.
- In a D16 depth pass the depth is still written, inside the scissor
  rectangle only.
- With no attachment, as with one, an occlusion query counts all 1,073
  samples of the rectangle.

Each pass ran twice, the second time with a vertex shader that also
writes a vec2 the fragment shader never reads.
[Result](physical-empty-fragment.txt)

The checker refused deliberately wrong expectations. The vertex shader
may pass nothing, one vec2 or one vec4; the vec4 was not run. The
upstream CTS was not run for this change.
