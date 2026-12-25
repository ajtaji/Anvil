# A second sample of Khronos tests on the Raspberry Pi 4: 27,413 cases, 2026-12-25

`tools/khronos/run_khronos.py --every 61` over the core groups of the Khronos conformance tests, tag `vulkan-cts-1.4.7.2`,
under monitor build 599. About seven of eight of these cases were not in the
[sample of 209,021](../pi4-khronos-sample-209021-20261225/). 4,022 cases pass, 23,386 are about features and extensions the
device does not have, one is a remark, three failed and one broke off. With the corrections below those four pass too. This is
a sample, and not a conformance run.

- `sample.txt`: the counts of every group. `results.txt.gz`: every case, as it ran before the corrections.
- `again.txt`: the four cases and those the same faults could touch, 335 in all, with the corrections: 116 pass, none fails.
- `tools/vulkan_replay_newer.py`, our own suite, on the board: 59 tests with 440 answers, all right. Two tests are new, for the
  finds below; the driver before the corrections fails both.

What was wrong in the driver, corrected:

- A view whose four components all read as zero read the image instead: `zzzz` in
  `texture.swizzle.component_mapping`. The order of components was kept as one number, and 0 stood for "as they are".
- A view of a stencil ignored the order of components it was made with. No case of either sample had met that; it stood beside
  the first.
- A shader with more than 4,096 words of constants and addresses was refused (`ssbo.layout.random.scalar.75`). There is room
  for as many as its program can have instructions now, which is the most it can read.

What was wrong in the way to the board, `vulkanRemote.pi4` and `vulkan_remote_ctl.py`, corrected:

- `memory.mapping.dedicated_alloc.buffer.full.variable.implicit_unmap` broke off with "the board is silent". It was not: the
  test maps 64 MB 128 times, all in one message, and for each the server cleared the memory and read it back to know its sum.
  That took minutes, and the other end gives up after 25 s without a word. The sum of zeros needs no reading, and during long
  work the server says once a second that it goes on. The case takes 3.2 s now.
- A goodbye to the server could get lost, and then a second one was started beside it. It is repeated until nobody answers.

One of the silences in the sample of 209,021 (`memory.mapping.suballocation.random.3`) may have been the same. The others do
not look like it, and none of their kind came in this sample.
