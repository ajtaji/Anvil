# What Vulkan 1.1, 1.2 and 1.3 added, on the Raspberry Pi 4, 2026-12-24

`vulkanReplayProof.pi4` and `vulkanShaderCompilerProof.pi4`, run as programs in RAM with the monitor of build 587 on the board.

- `newer.txt`: `tools/vulkan_replay_newer.py` has 36 tests, function by function. Each records the calls and works out on
  the desk what has to be in memory afterwards, 194 answers in all: features and properties in chains, memory and copies of
  the second kind, templates, inline uniform blocks, private data, timeline semaphores set going by the host, events and
  timestamps, chains of buffer addresses, subgroups, zeroed memory, dot products, block layouts, the memory model, dispatches
  from any workgroup on, images read and written beside their edges, several views and layers a pass, renderings that are
  suspended and resumed in other command buffers, counted draws, demoted pixels, viewports upside down, layouts of each
  aspect, pipelines that may not be compiled, compressed images as numbers at every level, a subpass that reads what it
  has drawn, queries around passes and through secondary command buffers, arrays of resources, draw parameters, clip
  distances, shading by sample, and shaders that ask for the depth test first or make depths of their own.
- `passes.txt`: `tools/vulkan_replay_passes.py` with `NEWER=1` sends its random render passes through render passes of the
  second kind, framebuffers without images or no render pass at all, with depth and stencil resolved and all the state of
  Vulkan 1.3 set by commands while the pipeline says something else. 300 scenes, every sample judged.
- `shapes.txt`: `tools/vulkan_replay_shapes.py` draws triangles as lines and points too. 205 scenes.
- `shaders.txt`: the 40 compute shaders of `tools/vulkan_shader_cases.py`, compiled and run by
  `vulkanShaderCompilerProof.pi4`.
- `speed.txt`: `tools/vulkan_replay_speed.py`, times by the board's clock. `speed-before.txt` is the same without the
  scheduling of instructions, and with lanes waiting where all of them could jump.

They run with the processor's caches on, as the monitor does.

What the suites found: a question for helper pixels behind a branch was never answered, a query inside a secondary command
buffer was refused although the device offers it, exact queries were too, a clear inside a query was counted, and copies of
one- and two-byte texels needed offsets of whole words. While features were added: with four threads a processor each has a
quarter of the memory unit's queue, and storing four words does not fit; one instruction may use one unit beside the two
arithmetic ones, and a reciprocal counts as one, as a lookup's setup word does; a shader that makes its own depth has no part
in the early test.

Random shaders on the desk (`tools/vulkan_shader_v3d_check.py --random`) found one more, older than all of this: a lane that
left a loop at its last block ran its last turn again for as long as others went round. That did no harm to registers, but
a store of that turn happened again, and with few registers a value came back wrong. `leaving a loop` in the 40 shaders is
the case.

With the fault gone, random shaders ran on the board too: 50 compute shaders (`--random 50 1`) and 70 fragment shaders with
`discard` (`RANDOM_PAIRS="30 1"` and `"40 2"` of the draws suite), 267 pixels each, all as the reference has them.

The shaders are compiled for Vulkan 1.3, so they are SPIR-V 1.6.

Signed build 589 on the board contains all of it: [verification](build-589-verification.txt), [memory map](build-589-map.txt).
