# Pi 4 public image blit readback

On December 4, the physical Pi 4 ran the signed vulkanImageBlitProof payload under resident build 522. Monitor capture 107 returned the report at 0x06800000. The signed container SHA-256 was 9c82754a1262386b4b8daa3a37b258276cb41353b4c91043bd42481018a40244.

The diagnostic looked up vkCmdBlitImage on the device, created and bound two images, recorded both layout transitions and one blit, submitted it, and waited for its fence. It repeated the sequence with each filter in both tiling directions. The 16 by 12 source and 35 by 19 destination use unequal, reversed source and destination rectangles.

| Source | Destination | Filter | Completed V3D jobs |
|---|---|---|---:|
| Optimal RGBA8 | Linear BGRA8 | Nearest | 1 |
| Optimal RGBA8 | Linear BGRA8 | Linear | 1 |
| Linear BGRA8 | Optimal RGBA8 | Nearest | 1 |
| Linear BGRA8 | Optimal RGBA8 | Linear | 1 |

The independent reference checked all 10,640 destination channels, including pixels outside the written rectangle. Nearest filtering matched exactly at the selected coordinates. Linear filtering allowed one UNORM8 unit of rounding error. The run recorded zero mismatches and intact allocation guards. The 17 little-endian words in [the raw report](public-blit.trace.bin) contain the signature, return code, last pass, submit and GPU status, first mismatch details, four completion deltas, channel count, mismatch count and one reserved word.

The pinned dispatch inventory counted 109 of 137 core commands. This capture covers separate, single-mip, single-layer 2D image allocations and transfer command buffers. Same-allocation blits, additional formats and mip or layer combinations remain unqualified. The diagnostic ran from RAM. The resident image was build 522.
