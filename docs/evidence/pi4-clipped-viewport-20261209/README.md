# Pi 4 viewport clipping

Two signed diagnostics under monitor build 532 used a 256 by 256
whole-pixel viewport starting at (-136,-136) over a 128 by 128
framebuffer. The viewport centre was (-8,-8). The V3D control list
encoded a signed coarse offset and unsigned fine remainder for both
axes.

The static viewport was tested with an instanced draw. The dynamic
viewport was set before two indexed draws. In both cases the visible
green pixels, background and buffer guards matched. Both tests had
zero MMU and bin-memory faults. Vulkan's fractional viewport geometry
and programmable depth range remain outside this implementation.

- [Static report](static.bin), signed payload 1,557,924 bytes with SHA-256
  6d191f95f4621ecb9622af5a138e3ab33f65663919e5f193cdc4f0cf8df85750.
- [Dynamic indexed report](dynamic.bin), signed payload 1,563,708 bytes
  with SHA-256
  2970e2c1067f35ba2ebb81ff2958235d320a1f0243340f3a14e5e1378b0f9efb.
