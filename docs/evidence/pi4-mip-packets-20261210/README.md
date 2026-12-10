# Pi 4 Vulkan mip packet evidence

Two signed returning payloads tested V3D 4.2 texture and sampler state on the physical Pi 4 under resident build 563. The host populated known tiled bytes in device memory and drew through the existing implicit-LOD fragment shader. The returning payload supplied test-only packet fields. This experiment qualifies the hardware layout and sampling behavior. The public driver still exposes one mip level while image subresource handling is implemented.

| Capture | Texture | Result |
| --- | --- | --- |
| 253 | 16×16 RGBA8, five distinct mip colors | Seven draws, 1,792 checked pixels and 56 guards. Tested fixed LOD 0 and 1, nearest at 0.75, linear interpolation at 0.5, base levels 2 and 4, and derivative-selected LOD 2. [Log](16x16-lod.txt) |
| 254 | 131×513 RGBA8, ten populated mip levels | Ten draws, 2,560 checked pixels and 80 guards. Each draw sampled a known texel in a different non-power-of-two slice. The tested layouts span strictly UIF level zero with five UB pad rows, UIF XOR in an odd block group, ordinary UIF, both UBLINEAR widths and LINEARTILE. [Log](131x513-levels.txt) |

The 131×513 texture used these offsets relative to the test allocation. The level-zero address is aligned to 4096 and is programmed for every view. Width and height in the texture state describe level zero even when the view starts at a smaller level.

| Level | Logical extent | Tile layout | Padded height | Slice offset | Verified texel |
| --- | --- | --- | ---: | ---: | --- |
| 0 | 131×513 | UIF | 560 | 143360 | (98,384) |
| 1 | 65×256 | UIF XOR | 256 | 45056 | (48,192) |
| 2 | 32×128 | UIF | 128 | 12288 | (24,96) |
| 3 | 16×64 | UIF | 64 | 4096 | (12,48) |
| 4 | 8×32 | UBLINEAR 2 | 32 | 2048 | (6,24) |
| 5 | 4×16 | UBLINEAR 1 | 16 | 1536 | (3,12) |
| 6 | 2×8 | LINEARTILE | 8 | 1408 | (1,6) |
| 7 | 1×4 | LINEARTILE | 4 | 1344 | (0,3) |
| 8 | 1×2 | LINEARTILE | 4 | 1280 | (0,1) |
| 9 | 1×1 | LINEARTILE | 4 | 1216 | (0,0) |

The development checkout retains the host programs `work/physical/dec10-vulkan-mip-packets-proof.c` and `work/physical/dec10-vulkan-mip-packets-odd-proof.c` and the returning endpoint patch `work/physical/dec10-vulkan-mip-packets-ram-only.patch`. The signed artifacts are `outputs/dec10-vulkan-mip-packets.img.pmf` and `outputs/dec10-vulkan-mip-packets-odd.img.pmf` with their matching catalogs. The board returned to the resident monitor after both tests.

V3D reference material covers [slice layout](https://raw.githubusercontent.com/chaotic-cx/mesa-mirror/mesa-24.3.4/src/broadcom/vulkan/v3dv_image.c), [byte addressing](https://raw.githubusercontent.com/chaotic-cx/mesa-mirror/mesa-24.3.4/src/broadcom/common/v3d_tiling.c) and [texture and sampler fields](https://raw.githubusercontent.com/chaotic-cx/mesa-mirror/mesa-24.3.4/src/broadcom/cle/v3d_packet.xml).
