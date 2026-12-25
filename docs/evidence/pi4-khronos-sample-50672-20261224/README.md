# A sample of 50,672 Khronos tests on the Raspberry Pi 4, 2026-12-24

`tools/khronos/run_khronos.py --every 33` over the core groups of the Khronos conformance tests, the driver of this day in
`vulkanRemote.pi4`, monitor build 593 on the board. 7,526 cases pass, 43,145 are about features and extensions the device
does not have, one is a remark. None fails. This is a sample, and not a conformance run.

- `sample.txt`: the counts of every group, and the three cases that had failed at first. `results.txt.gz`: every case.
- `newer.txt`: `tools/vulkan_replay_newer.py`, 49 tests with 366 answers. New are the tests for the finds below.
- `pools.txt`: `vulkanCommandPoolsProof.pi4`, with the driver before the correction and after it.

What the sample and the families around its failures found, all corrected:

- A command buffer kept its pool's number in a byte, while there may be 16,384 pools.
- Descriptors refused the read-only layouts of Vulkan 1.1, 1.2 and 1.3.
- Draws one after another in the same state took a record of 250 bytes each, and there were 16,384 of those. Now they share
  one record, with 20 bytes a draw: 262,144 draws in a secondary command buffer pass.
- A wait for several events took two of them for one when their places were 64 apart. There were places for 128 events, and
  are for 16,384.
- A specialization constant rounded to 16 bits was refused for numbers too small, infinite or none.
- The device said it filters in 16 steps between two texels and two levels. It has 256, which `newer.txt` measures, and
  places vertices in 1/256 of a pixel. A program that computes what a filter has to give expects values the chip does not
  give when it is told too little.
- A fragment shader that stores did not run for pixels that fail the depth or stencil test, though it has to unless it asks
  for the tests first. The chip leaves such pixels out as soon as a shader has no part in the test.
- A shader that asks for the tests first and then draws no color ran for pixels that failed them, and depth and stencil of
  the others were lost if it threw the pixels away. A depth it named was used, and must not be.
- A pass without any image had one sample, whatever its pipeline said, and a query counted those.

After the corrections the whole groups `fragment_operations`, `query_pool`, `synchronization.basic`,
`rasterization`, `api.command_buffers` and `texture.explicit_lod` ran too, some 34,000 cases, most of them about
extensions.

One case outside the sample stays: `rasterization.depth_bias.d32_sfloat`. With a depth of 32-bit floats the bias is to be
counted in steps as fine as the largest depth of the triangle, and the chip counts in steps of 1/16777216. Other drivers for
this chip leave the case out for the same reason.
