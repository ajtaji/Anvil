# Vulkan optimal buffer-copy regions on Raspberry Pi 4

The public buffer upload and readback commands use the V3D tiled region
recorder for four-byte optimal color texels when a copy needs partial
rectangles, region arrays, layers, or relaxed buffer alignment. The
region path computes the tiled addresses on the CPU. Eligible
single-level whole-image copies still use the TFU and DMA paths.
[Vulkan queue-family transfer granularity](https://docs.vulkan.org/refpages/latest/refpages/source/VkQueueFamilyProperties.html)

Capture 368 used layered uploads and readbacks in one command buffer with
GENERAL layout, including three disjoint regions, odd interior offsets,
a one-row edge, distinct layer contents, and padded buffer rows. Partial
and whole readbacks checked 7,967 texels and all guards. A separate
whole-image optimal upload at byte offset four used the transfer
layouts and checked 3,225 texels with guards. A zero-width layered
upload was rejected during recording. [Physical log](physical-optimal-regions.txt)

The signed returning endpoint is 2,123,132 bytes with SHA-256
ff87712b38f0dce9a1420393c2d775db9c7cf73a00fadbabca5a155ba7c46196.
Use the [fixture and board runner](proof-sources.zip) with the existing
Vulkan query transport after acquiring the board lease and checking the map.

The signed build 581 host image, boot-card readback and running memory matched.
[Verification](build-581-verification.txt) · [Live map](build-581-map.txt)
