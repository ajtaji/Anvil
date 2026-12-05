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

## Upstream format queries and installation

Capture 108 ran the pinned upstream physical-device and format tests using the signed query endpoint. The board answered 209 requests, including 189 format queries. The [full QPA](format-queries.qpa.gz) contains 137 passes and 53 failures. Relative to capture 103, only the diagnostic messages for R8G8B8A8_UNORM and B8G8R8A8_UNORM changed. Both gained blit-source, blit-destination and linear-filter support. RGBA8 also gained sampled-image support. Both formats still lack required attachment and buffer features.

The counted monitor build 523 contains the implementation from public main 4dfe8109. Its signed image is 6,996,768 bytes with SHA-256 588622FA01BD2BD81E32FB3FDD115EF8A6FDAA039E4D7B72FC49AFD1FAE5B8F6. The running build 522 verified this image at staging address 0x00900000, wrote KERNEL8.IMG, and acknowledged reset. The signed build 522 rollback matched the readback from the card before this write. A live build 523 version and boot-file hash have yet to be read after the reset.
