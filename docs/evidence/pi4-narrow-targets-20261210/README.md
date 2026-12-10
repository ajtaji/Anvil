# Narrow Vulkan render targets and destination blits on Raspberry Pi 4

B4G4R4A4_UNORM_PACK16 and A1R5G5B5_UNORM_PACK16 support single-sample
optimal 2D color rendering and blending. The Pi 4 uses their native
tile formats and packs clears directly into the attachment. Partial
clears preserve the order of draws and preserve the surrounding texels.

R8_UNORM, R8G8_UNORM, B4G4R4A4_UNORM_PACK16, R5G6B5_UNORM_PACK16
and A1R5G5B5_UNORM_PACK16 support destination blits to optimal 2D
images. The existing V3D compute program samples to float in short row
batches. The driver packs each float to the destination width and writes
the result using the native tiled layout. This preserves nearest samples
that would round differently through an eight-bit intermediate.

| Capture | Physical result |
| --- | --- |
| 350 | Two native attachments passed clear, blend, ordered rectangle, load, color mask, and readback checks on 33Ã—19 images. |
| 351 | Ten nearest and linear destination-blit configurations verified 21,490 texels, including reversed regions, mip 2, and padded buffer guards. V3D completed 70 compute jobs. [Log](physical-destination-blits.txt) |
| 353 | Four unmodified Vulkan CTS 1.1.3.0 format conversions passed, covering R8, R8G8, R5G6B5 and A1R5G5B5. The board processed 76 blit regions and completed 190 compute jobs. [QPA](cts-packed-destination-blits.qpa.gz) |
| 354 | After reboot, both native attachments verified 1,254 texels and six GPU renders. This run added a partial clear before the first draw as well as after it. [Log](physical-packed-targets.txt) |
| 355 | The pinned CTS 1.0.2.6 query set passed 145 of 190 cases, up from 144 on build 577. A1R5G5B5 is the new pass. [QPA](build-578-pinned-queries.qpa.gz) Â· [Remaining failures](build-578-pinned-failures.txt) |
| 356 | The D32 regression checked 256 exact float words, five sampled mip levels, 1,280 color pixels, and 48 guard words. [Log](physical-d32-regression.txt) |
| 357 | An unmodified CTS 1.1.3.0 B4G4R4A4 blend case passed with four pipelines and a matching image. [QPA](cts-b4g4r4a4-blend.qpa.gz) |

The signed, returning endpoint dec10-vulkan-narrow-color-qualified.img.pmf
is 2,120,020 bytes with SHA-256
8899205e811a7b40f0dbcb3d86ad2920ff6fdbd1cc514b22d93d7281a8c5cb5a.
The local runner is work/physical/dec09-vulkan-msaa-depth-transfer-suite.py.
Acquire the Pi 4 board lease and confirm the live staging map before
running its narrow-target-proof, narrow-blit-proof, narrow-blit-cts or
queries suites. Compile the fixtures against the pinned Vulkan headers
and link the transport built from Anvil's tools/vulkan_cts_query_transport.c.
[Proof sources and case lists](proof-sources.zip)

The Vulkan registry gates validated the 137 core 1.0 dispatch entries
and passed all 37 ABI inventory self-checks. The layering gate reported
the same existing findings on build 577 and the candidate.

The signed build 578 monitor, boot-card readback and running image matched
across 7,410,864 bytes. [Verification](build-578-verification.txt) Â· [Live map](build-578-map.txt)

R8, R8G8, and R5G6B5 still require render-target channel routing work.
The board's blend readback put the shader's blue value in the red channel
with both attempted tile R/B settings. Their destination blits passed.
