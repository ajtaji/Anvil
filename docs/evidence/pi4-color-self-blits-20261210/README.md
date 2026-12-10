# Same-image Vulkan color blits on Raspberry Pi 4

The driver accepts color blits within one subresource in GENERAL layout
when the source and destination sample footprints are disjoint. Before
the change it rejected their shared image storage. The V3D program samples
the source and writes up to sixteen rows to separate scratch memory.
After that compute job finishes, the driver writes the batch into
the image through its raster or tiled address mapping. The narrow
format path shares the row scheduling and retains its per-component
float packing. Vulkan requires the destination texels to be disjoint
from the texels sampled by the command. [Vulkan command reference](https://docs.vulkan.org/refpages/latest/refpages/source/vkCmdBlitImage.html)

| Capture | Physical result |
| --- | --- |
| 358 | Build 578 rejected a disjoint GENERAL-to-GENERAL RGBA8 self-blit at submission with -20001. [Log](physical-baseline.txt) |
| 361 | Four self-blits matched 12,900 texels, including the original source pixels, and preserved buffer padding and guards. Cases cover linear RGBA8, optimal RGBA8 at levels 0 and 1, and optimal R8 using nearest and linear filtering. The scaled destination rectangle spans two batches and reverses horizontally. [Log](physical-self-blits.txt) |
| 362 | All ten cross-image narrow destination-blit configurations passed, with 21,490 texels and 70 CSD completions. [Log](physical-narrow-regression.txt) |
| 363 | All four unmodified Vulkan CTS 1.1.3.0 destination-blit conversions passed. [QPA](cts-packed-destination-blits.qpa.gz) |
| 364 | D32 nearest blit and sampled mip regression passed with exact float words and five finished GPU renders. [Log](physical-d32-regression.txt) |
| 365 | All four self-blits passed after booting build 579. [Log](physical-post-reboot.txt) |
| 366 | The 190 pinned CTS 1.0.2.6 query outcomes matched build 578 case for case, with 145 passes. [QPA](build-579-pinned-queries.qpa.gz) |

The signed PMF payload dec10-vulkan-color-self-blit.img.pmf is
2,120,700 bytes with SHA-256
1b3eabdf22ed0dfccb268d0c158be824b0eab3f1a2a13859f8a768e5e549cd47.
Use work/physical/dec09-vulkan-msaa-depth-transfer-suite.py with suite
color-self-blit-proof after taking the board lease and checking the stage.
Pass baseline to reproduce the refusal with the signed build 578 endpoint.
The fixture uses TRANSFER_DST_OPTIMAL for setup, GENERAL for the self-blit
and TRANSFER_SRC_OPTIMAL for readback. Its RGBA8 mip chain is sampled-capable.
[Proof source](proof-sources.zip)

The signed build 579 monitor, boot-card readback and live image matched.
[Verification](build-579-verification.txt) · [Live map](build-579-map.txt)
