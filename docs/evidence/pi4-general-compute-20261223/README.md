# Whole compute shaders through Vulkan on the Raspberry Pi 4, 2026-12-23

Everything here ran on a Raspberry Pi 4 as a program in RAM, with the monitor of build 587 on the board.

- `shaders.txt`: `vulkanShaderCompilerProof.pi4`. The 28 shaders of `tools/vulkan_shader_cases.py` go through
  `vkCreateShaderModule`, `vkCreateComputePipelines`, descriptor sets, push constants, specialization constants and
  `vkCmdDispatch` or `vkCmdDispatchIndirect`, between copies in the same command buffer. The SPIR-V reference
  interpreter judged the buffers. Caches are off for a program in RAM, so the compile times are far above the monitor's.
- `ordered.txt`: `vulkanOrderedCommandsProof.pi4`. A compute shader writes the index values and the indirect arguments
  of a draw between copies, a clear, a blit and three render passes: step by step, in one command buffer, and in two
  command buffers with the dispatch in a secondary one. All texels are exact.
- `supergroups.txt`: `vulkanSupergroupMeasure.pi4`. With `MAX_SG_ID` at zero, as this driver and others leave it, the
  compute unit runs one supergroup after another. With 31 the same 1,024 workgroups of 16 take 11.7 ms instead of
  63.4 ms. A workgroup's slot number stays below supergroups times workgroups per supergroup, and that is how much
  shared memory the driver now sets aside.

The four older compute proofs (`vulkanComputeProjectionProof`, `vulkanComputeWideProjectionProof`,
`vulkanConditionalAtomicProof`, `vulkanStaticStoreProof`) and fourteen graphics proofs passed on the same source.
