# One way of drawing on the Raspberry Pi 4, 2026-12-24

Since the general way of drawing does everything, the Pi 4 contained the older one for nothing. It is gone there: its
shader emitter, its draw lists and its texture transfers, and in the shared files everything only it used. Zentaji and the
software and test backends still draw the older way, whose code is in the `vk_older_*.pbi` files now. `#ANVIL_VK_GENERAL` in
`vk_sizes.pbi` says which of the two a program is built with, and a backend of the other kind is refused by the compiler.

| | before | now |
| --- | --- | --- |
| the monitor's image | 8,056,592 bytes | 6,708,880 bytes |
| a small proof, `vulkanWideColorProof` | 2,541,856 bytes | 1,230,032 bytes |

What the device says about itself did not change: every limit, every feature, the memory, the queue and all answers about
optimal images and buffers are word for word those of before. The answers about linear images are honest now. They promised
sampling and depth, which a linear image was then refused for. `tools/vulkan_replay_device.py` asks for both now, for every
format and tiling: a promised feature has to have an image, and an image a promised feature.

The small proof programs of the older way were converted and run on the board. They judge by the picture, the depths, the
guards around the memory and the counted jobs. What asked for the exact packets of a list that nobody writes any more is
gone, and so are the gates that were about removed files alone. Faults of the general way came to light that its own
suites could not have found, since they never asked for it:

- Culling was applied to lines and points too, so with both faces culled they vanished. Only triangles are culled.
- `vkCmdSetDepthBias` lost its values when a program had its address from `vkGetDeviceProcAddr`, as C programs do: the entry
  point for their registers wrote to the older way's tables. `vkCmdSetLineWidth` had no such entry point at all.
- A draw without rasterization, or with an empty scissor, was left out although its vertex shader wrote to a buffer.
- A pipeline with a vertex attribute for a binding it does not describe was accepted. It is an error.
- A resolve that began at a later layer of a multisampled image took layer 0's samples: the driver's own program for it
  reads a picture of one layer, and it was always given the first.
- `vkCreateInstance` refused a list with the same extension twice. The Khronos tests ask that way.

`newer.txt` has tests for culling, for the draw that only stores and for the layers (`faces`, `vertices_alone`,
`resolve_layers`); the second fault is in `vulkanDynamicDepthBiasProof.pi4` and `vulkanLinePrimitivesProof.pi4`, which call
through the address with a C program's registers.

One fault came with the removal and was found before it went anywhere: the interface library asked a table of the older way
how many draws can still be recorded, and got 0 for an answer, so it drew no filled outlines. `AnvilVkDrawRoom()` answers for
either way now, and `vulkanNeonWidgetProof.pi4` passes as it did before.

- `programs.txt`: every Vulkan program and gate, one line each. Eighteen do not pass. The nine `vulkanNeon...` and
  `vulkanProportionalGlyphProof` lines among them stop where they stopped before this change (the last needs a font in memory
  first), and so do the gates of the shared code but for `vulkan_draw_pool_gate`, which did not compile before. They ask for
  behavior that earlier changes replaced, and are still to be brought up to date.
- `newer.txt`, `device.txt`, `draws.txt`, `shapes.txt`, `blits.txt`, `passes.txt`: the replay suites.
- `shaders.txt`, `judged-proofs.txt`: the shader compiler's 40 shaders and the thirteen proofs that are judged on the desk.
- `speed.txt`: times by the board's clock.
