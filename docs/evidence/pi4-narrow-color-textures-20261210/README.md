# Narrow Vulkan color textures on Raspberry Pi 4

This change adds native optimal 2D R8 and R8G8 UNORM and SNORM,
B4G4R4A4_UNORM_PACK16, R5G6B5_UNORM_PACK16 and A1R5G5B5_UNORM_PACK16.
The shared mip and image transfer paths keep the original bytes, and V3D
decodes and filters them for sampling and as blit sources. Clears pack
the destination's numeric format before filling a mip or layer.

| Capture | Physical result |
| --- | --- |
| 334 | B4G4R4A4 sampled to 136, 68, 34, 136 and cleared to the expected packed word. |
| 335 | Unmodified CTS 1.0.2.6 passed the B4G4R4A4 format query. [QPA](pinned-b4g4r4a4-format.qpa.gz) |
| 336 | Eighteen configurations verified exact uploads, image copies, readbacks and clears, including padded buffer rows, two layers, and nonzero mips. Both filters executed for all seven formats. The board completed 37 renders and 19 compute blits. A signed R8 texel produced −0.5039370 in 256 R32_SFLOAT texels. The second R8 layer interpolated red to 104. [Log](physical-sampling-transfers.txt) |
| 337 | Unmodified CTS 1.1.3.0 passed all four R5G6B5 and A1R5G5B5 2D nearest and linear filter tests. It completed 20 V3D renders. [QPA](cts-packed-filters.qpa.gz) |
| 338 | The pinned CTS 1.0.2.6 core query set returned 144 passes and 46 failures on the Pi running build 577. B4G4R4A4 was the only result to change from build 576. The remaining failures are 45 formats and device properties with 38 limit diagnostics. [QPA](build-577-pinned-queries.qpa.gz) · [Failure details](build-577-pinned-failures.txt) |
| 339–340 | ETC2 regressions passed after reusing the tiler. The 8-byte RGB path verified two layers, padding and a linear blend. The 16-byte RGBA path verified a mip-2 upload, readback, draw and blit. [RGB log](physical-etc2-rgb-regression.txt) · [RGBA log](physical-etc2-rgba-regression.txt) |

The [proof source and CTS case list](proof-sources.zip) use the transport built
from Anvil's tools/vulkan_cts_query_transport.c. Acquire the Pi 4 board lease
and check the staging map before using the local runner
work/physical/dec09-vulkan-msaa-depth-transfer-suite.py with endpoint
dec10-vulkan-small-color and suite small-color-proof all,
small-color-format, or small-color-cts-filter. The signed endpoint is
2,107,764 bytes and its SHA-256 is
9d46706f6a6ad7c6d439a65215a8a4b3f6cb3cff4381bd4277d0426b6566a05a.

The pinned Vulkan-Headers registry ABI inventory passed its 37 self-checks.

All 7,396,528 bytes of the signed monitor, boot-card readback and running
image matched. [Verification](build-577-verification.txt) · [Live map](build-577-map.txt)
