# D32 float depth reads on Raspberry Pi 4

D32_SFLOAT images use the existing R32F storage, transfer and V3D texture
representation. The Vulkan API keeps the D32_SFLOAT format and depth aspect for
views, barriers, transfers and copies. Optimal images support ordinary nearest
sampling and mip views. Both tilings support nearest blits. The Vulkan
image-format and render-pass validation reserve attachment use for formats
with a depth attachment path.

| Capture | Physical result |
| --- | --- |
| 316 | An optimal-to-linear blit returned all 256 exact binary32 depth words. A linear-to-optimal blit populated a smaller mip. Draws sampled five levels, including the blitted and cleared levels, and returned all 1,280 expected pixels and 40 guard words. The linear readback also kept eight guard words. [Log](physical-sampling.txt) |
| 317 | Unmodified CTS 1.1.3.0 passed four D32_SFLOAT nearest-blit cases covering transfer-optimal and general source and destination layouts. The Pi completed 76 V3D compute jobs for 76 blit regions. [QPA](cts-blits.qpa.gz) |
| 318 | The D32_SFLOAT format query from pinned CTS 1.0.2.6 passed against the physical Pi with build 573 running. [QPA](pinned-format.qpa.gz) |

The [proof sources](proof-sources.zip), [signed build verification](build-573-verification.txt)
and [live board map](build-573-map.txt) capture the hardware setup. The local
runner is work/physical/dec09-vulkan-msaa-depth-transfer-suite.py. Use endpoint
dec10-vulkan-d32-depth and suite d32-depth-proof, depth-blit-cts d32_sfloat, or
d32-format-query. Acquire the Pi 4 board lease and check its staging map before
running the endpoint.
