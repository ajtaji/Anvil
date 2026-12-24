# Graphics pipelines, render passes and blits of every kind on the Raspberry Pi 4, 2026-12-24

Everything here ran on a Raspberry Pi 4 as a program in RAM, with the monitor of build 587 on the board.
`vulkanReplayProof.pi4` carries out a recorded list of public Vulkan calls and gives back the memory they wrote.
`tools/vulkan_replay.py SUITE` writes the list and judges the answer on the desk.

| Suite | What it draws | Judged against |
|---|---|---|
| `draws` | 15 pairs of vertex and fragment shaders: all kinds of inputs, derivatives, discard, depth, coverage, textures, memory, 48 components between the stages | the SPIR-V reference interpreter, pixel by pixel |
| `passes` | 400 random render passes: one to three subpasses, up to ten attachments in 45 formats, input attachments, one and four samples, resolves, levels, layers, render areas, clears in between, blending, masks, culling, depth, stencil, indexed and indirect draws, instances, occlusion queries | a model of the fixed functions, every pixel and every sample |
| `blits` | 300 random scenes of one to three blits: scaled, turned, soft or nearest, between formats, dimensions, layers, slices and levels, of depth and stencil | the specification's rules for the source texel |

- `draws.txt`, `passes.txt`, `blits.txt`: what the judges said.
- `image-kinds.txt`, `shaders.txt`: the two proofs of [the day before](../pi4-general-images-20261223/README.md), again on this source.
- `older-proofs.txt`: thirteen programs written for the older path.

What came out on the way:

- A blit to a target of ten bits a component has to clamp whole numbers itself. The tile buffer clamps them to sixteen.
- A clear value is rounded to the target's format before anything blends with it, whether the start of a pass or a
  rectangle clears.
- When the two depths of a viewport are the same, or nearly, the clipper loses the depth. The driver draws with a second
  program then, whose fragment shader maps the depth itself.
- The texture unit widens fractions of five or six bits to eight before they become floats.

The Vulkan CTS was not run for this change.
