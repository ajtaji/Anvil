# Pi 4 native four-sample raster depth and stencil

V3D uses a 2-by-2 raster footprint per logical pixel for the four sample
values. The native depth binding validates that extent and emits all-sample
tile loads and stores. Vulkan image, framebuffer and render-pass support
for 4× depth/stencil remains open.

Capture 125 passed D16 clear and reload and packed D24/S8 clear and combined
reload at both one and four samples. The test checked 14,060 depth or packed
words, preserved row padding and guard words, and checked 5,624 color pixels,
including the concurrent color resolves. It recorded eight bin and eight
render completions with zero V3D MMU faults or bin out-of-memory events.
The proof also rejects a backing span smaller than the complete sampled
surface and rejects partial packed multisample transfer masks at binding.
[Qualified report](qualified-report.bin)

Capture 123 compared packed aspect operations with CPU-prefilled values
verified before submission. Clear and combined reload passed with both
raster and UIF storage. Clearing one aspect while loading the other produced
mismatches in both layouts, and the single-sample control reproduced the
mixed clear problem. This matches the mixed clear handling documented in
[Mesa's V3D Vulkan command buffer](https://chromium.googlesource.com/external/gitlab.freedesktop.org/mesa/mesa/%2B/0ae28c9056ae57242fc5ca43fc6b6e57b58c23ea/src/broadcom/vulkan/v3dv_cmd_buffer.c).
[Packed mask comparison](packed-mask-comparison.bin)
