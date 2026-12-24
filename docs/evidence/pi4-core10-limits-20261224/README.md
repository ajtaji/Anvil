# Every limit and format core Vulkan 1.0 asks for, on the Raspberry Pi 4, 2026-12-24

Two suites of `vulkanReplayProof.pi4`, run as a program in RAM with the monitor of build 587 on the board.

- `device.txt`: `tools/vulkan_replay_device.py` asks the device for its limits, features, memory types, queues, formats
  and image properties and compares them with the tables of required limits and mandatory formats of the specification.
- `shapes.txt`: `tools/vulkan_replay_shapes.py` draws 205 scenes. 25 of them read all 97 vertex formats; the others draw
  points, lines, triangles, strips and fans of all widths, with and without indices, restarts and instances, directly and
  from lists in a buffer, some with shaders that write to memory. Geometry on exact numbers says what every pixel must be.

The device now reports, beside the limits: arrays of cubes, a blend state per attachment, several indirect draws and
their first instance, depth bias clamping, wide lines, large points, anisotropic filtering, exact occlusion queries,
queries inherited by secondary command buffers, all storage image formats, gathering at any offsets, and shaders of every
stage that store and count.

What the suites found: a point's coordinates were a quarter turn off, a shader that read only one of the two would have
shifted all its other inputs, and what a vertex shader wrote was lost when its triangle was clipped away.

The tables behind the limits are in `Anvil/Graphics/Vulkan/vk_sizes.pbi`. On the Pi 4 they hold 16,384 recorded
operations, 4,096 buffers, 2,048 images and 1,024 graphics pipelines.
