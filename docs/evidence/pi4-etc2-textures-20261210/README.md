# ETC2 and EAC textures on Raspberry Pi 4

Anvil reports the ETC2 compression feature and all ten ETC2/EAC formats on the
Pi 4 V3D backend. Optimal 2D images store the original 4×4 blocks in V3D tiles.
Transfers preserve the compressed bytes, including edge blocks, padded buffer
rows and layer strides. The V3D texture hardware handles decoding, sRGB
conversion, filtering and blits to supported uncompressed destinations.

| Capture | Physical result |
| --- | --- |
| 319 | The unmodified CTS 1.0.2.6 compressed-format query passed. [QPA](pinned-compression-query.qpa.gz) |
| 322 | All twenty unmodified CTS 1.1.3.0 compressed-texture cases passed. The cases cover power-of-two and non-power-of-two 2D images for all ten formats. The texture engine completed 40 bin and 40 render jobs. [QPA](cts-compressed-texture.qpa.gz) |
| 330 | A padded upload, image copy and readback covered two layers. The Pi preserved 64 compressed bytes plus the row, layer and buffer guards. The view sampled the second layer and interpolated red to 104 between decoded values of 70 and 138. [Log](physical-layer-filter.txt) |
| 331 | The final driver passed 23 copy, sampling and blit configurations. It verified 17,920 RGBA8 pixels in 47 draws and 23 blits, covering both filters on every format and two mip-2 paths. All 23 V3D compute blit jobs completed. [Log](physical-copies-samples-blits.txt) |
| 332 | The 190 pinned CTS 1.0.2.6 core queries returned 143 passes and 47 failures on the Pi running build 576. The compressed-format and D32_SFLOAT queries passed. The remaining failures comprise 46 format queries and the device-properties query with 38 limit diagnostics. [QPA](build-576-pinned-queries.qpa.gz) · [Failure details](build-576-pinned-failures.txt) |
| 333 | The D32_SFLOAT regression matched 256 float words, 1,280 sample pixels, and 48 guard words across the blit and five mips. [Log](physical-d32-regression.txt) |

Capture 322 used the sampler and tiling candidate with the final sRGB state.
Captures 330 and 331 also include the public layered transfer fix, which routes
compressed requests around the legacy per-texel layer stride calculation.

The [proof sources and CTS case list](proof-sources.zip) are included. Build
the Vulkan transport from `tools/vulkan_cts_query_transport.c` using the pinned
Vulkan-Headers include directory. The local live runner is
`work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`. Acquire the Pi 4 lease
and check its staging map before running `dec10-vulkan-etc2-final` with
`etc2-proof all` or `etc2-linear-proof`. The final signed endpoint SHA-256 is
`e659a505d5013ad305d429d38101d57b07ef11a194e7de2de15c3088ec4cf5f9`.

The signed monitor, boot-card readback and running image matched for all
7,394,480 bytes. [Verification](build-576-verification.txt) · [Live map](build-576-map.txt)
