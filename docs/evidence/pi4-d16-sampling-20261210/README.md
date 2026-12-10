# Pi 4 D16 depth sampling

The Pi 4 backend now samples an optimal, single-level, single-layer, single-sample
D16_UNORM image with nearest filtering and an ordinary float sampler.
Image memory requirements include a page-aligned tiled copy. The raster depth
image continues to hold the attachment and transfer data. The texture format unit
refreshes the tiled copy from the raster depth image before the consuming draw.
The draw programs the existing texture state with the copy's address and the
V3D R16 normalized format. The shader uses existing image sampling instructions.

| Capture | Physical result |
| --- | --- |
| 307 | The Pi returned 4,047 exact pixel values and 24 intact readback guard words. The 71×19 source alternated upload, clear and reupload across shader-read-only, depth-stencil-read-only and general layouts. [Log](physical-samples.txt) |
| 302 | All 11 checks of color mip filtering, LOD clamps and sampler bias passed on the same endpoint. [Log](physical-color.txt) |
| 304 | Pinned CTS 1.0.2.6 returned 141 passes and 49 failures across 190 cases. The D16 format case passed. [QPA](pinned-queries.qpa.gz) |
| 308 | The stock CTS 1.1.3.0 normalized-color render-pass draw passed. The Pi completed binning, rendering and readback. [QPA](renderpass.qpa.gz) |
| 306 | The same D16 fixture with upload and draw in a single command buffer failed at vkEndCommandBuffer. The board reported a descriptor compatibility fault during recording. [Log](physical-ordered.txt) |

The [host fixture](d16-sample-proof.c) defaults to separate submissions for the
write and consuming draw. Pass **ordered** to reproduce the command-recording
failure. It uses the Vulkan headers and the CTS transport in this checkout.

The board ran signed [build 570](build-570-verification.txt) during the
final pixel and stock render-pass checks. The boot-card readback and the live
image matched the signed artifact. The [board map](build-570-map.txt)
shows the Vulkan heap and firmware device tree. The returning endpoint was
built from the same Vulkan sources and uploaded through that monitor.

Vulkan 1.0 qualification remains open. The query subset still contains 38
individual device-limit diagnostics. Comparison sampling and the ordered
depth-write-to-sample case remain open.
