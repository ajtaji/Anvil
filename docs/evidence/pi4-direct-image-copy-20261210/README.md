# Vulkan direct image-copy regions on Raspberry Pi 4

The public image-copy command uses the shared per-subresource CPU
copy for general single-sample 2D four-byte color transfers involving
an optimal image. It supports raw transfers between size-compatible
formats, dissimilar image extents, mixed tilings and disjoint
same-image regions. Eligible whole-image hardware copies use
their existing path. [Vulkan image-copy command reference](https://docs.vulkan.org/refpages/latest/refpages/source/vkCmdCopyImage.html)

Capture 369 ran a multi-region optimal RGBA8-to-BGRA8 copy between
different-sized images, copies in both directions between optimal and
linear storage, and a two-layer same-image copy in GENERAL. Whole-image
readbacks matched 10,661 texels bit for bit, including all untouched
texels, padded rows and guard bytes. Recording rejected a same-image
copy whose destination overlapped the source of another region in the
same command. [Physical log](physical-image-copy-regions.txt)

The signed returning diagnostic measured 2,127,284 bytes with SHA-256
a5b516428fccd6ecef3bb4489e015796f18c7b9c5ccb8df5e1ba5c0a3ea158a4.
The [fixture and board runner](proof-sources.zip) use the Vulkan query
transport and must run under the Pi 4 board lease after checking the map.

The signed build 582 host image, boot-card readback and running memory matched.
[Verification](build-582-verification.txt) · [Live map](build-582-map.txt)
