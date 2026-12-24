# Images of every kind on the Raspberry Pi 4, 2026-12-23

Everything here ran on a Raspberry Pi 4 as a program in RAM, with the monitor of build 587 on the board.

- `shaders.txt`: `vulkanShaderCompilerProof.pi4`. The 37 shaders of `tools/vulkan_shader_cases.py` through the public
  Vulkan calls. Nine of them are about images: fetching, every level of images with uneven sizes, sampling with all
  filters and address modes, gradients and cubes, comparing, gathering, storing in 13 formats, texel atomics, and
  arrays of images. The driver uploads and reads back every image. The SPIR-V reference interpreter with an image
  model written from the specification judged the results.
- `image-kinds.txt`: `vulkanImageKindsProof.pi4`. 40 scenes with two or three images each, of random dimensions,
  sizes, layers, levels and 28 formats, among them compressed ones, linear ones and color attachments. 480 random copies
  between them, clears and transfers with row lengths and image heights, then everything is read back. The check does the
  same on plain arrays and compares every byte.

Two things came out on the way. The texture unit returns the four texels of a gather from the upper left on, row by
row, for every format. And level 1 of a three-dimensional image has as many slices as the power of two over its depth
asks for, so that all smaller levels begin where the unit looks for them.

Fourteen graphics proofs passed on the same source, and so did the Zentaji graphics checks.
