# Pi 4 Vulkan sampled image mip subresources

The Pi 4 sampled optimal 2D combinations for RGBA8, BGRA8, R32_SFLOAT, RGB9E5, and R11G11B10F now plan complete chains. At the 4096×4096 queried extent, the maximum is 13 levels. The existing per-image resource and heap bounds still apply. The hardware layout was established in [the returning packet diagnostics](../pi4-mip-packets-20261210/README.md).

The runtime tracks each layer and mip layout through recording, secondary command buffers, batch preflight, and completed submissions. It uses the selected slice for transfers and blits and retains the level-zero GPU address in a sampled view. Sampled mip transfers handle V3D UIF, UIF XOR, UBLINEAR, and LINEARTILE. A lower-mip blit destination uses a linear scratch surface for the existing V3D filtering program before copying its rectangle into the selected tile layout.

| Capture | Physical result |
| --- | --- |
| 256 | Created, uploaded, cleared, copied, read, and sampled ten independently addressed levels of a 131×513 texture. [Log](initial-subresources.txt) |
| 257 | Queried 13 levels at 4096×4096 and physically blitted between nonzero mip levels before exact readback and sampling. [Log](initial-inter-level-blit.txt) |
| 258 | All four stock CTS 1.1.3.0 packed-format filtering cases uploaded their mip chains and reached shader creation. All failed with Anvil error -20005. [QPA](stock-packed-filtering.qpa.gz) |
| 259 | The corrected shared planner repeated all ten public mip draws, the independent-layout transfer sequence, and the inter-level V3D blit. [Log](candidate-mip-transfers.txt) |
| 260 | Seven public sampler draws tested fixed and fractional nearest or linear LOD, two nonzero view bases, and derivative-selected LOD 2. [Log](candidate-lod.txt) |

The stock filter's fragment shader combines the sampler in descriptor set 1 with color scale and bias in set 0. The current Anvil shader front end rejects sampled images outside set 0. The user's compiler approval covers this filtering shader and its relevant lowering. The runtime here uses the existing shader instructions.

The development workspace holds `work/physical/dec10-vulkan-live-mip-proof.c` and `work/physical/dec10-vulkan-live-lod-proof.c`. Run them with the `live-mip` and `live-lod` suite modes. For the resident build 563 stage, the signed returning endpoint is `outputs/dec10-vulkan-mip-qualified.img.pmf` with SHA-256 `e81074d6c63f28531eba4389db6ea453d10bfa4a7fd68058d277b12eb1ce5cd5`. The qualified candidate passed sampler creation after an earlier [sampler timeout](candidate-recovery.txt). It reserves a complete local array for each mip-chain plan.

## Build 564

The [boot verification](build-564-verification.txt) matched the signed host
image, boot-card readback and running monitor. The running image extends
through 0090697F. It now stages payloads at 00A00000 and still reserves the
firmware device tree. [Live memory map](build-564-map.txt)

Capture 264 repeated the [public mip-transfer test](build-564-mip-transfers.txt)
and capture 265 repeated the [public sampler test](build-564-lod.txt).
Capture 266 passed all four [stock packed-to-RGBA8 blits](build-564-stock-blit.qpa.gz).
Capture 267 reproduced the four [shader-creation failures](build-564-stock-filter.qpa.gz).
The signed relocated endpoint is outputs/dec10-vulkan-mip-564-endpoint.img.pmf
with SHA-256 57ace944db458e8b2abad53168f61517fb113f6beeb1b05e88e80ce0f86c84ca.

Captures 261 and 262 passed the [RGB9E5](candidate-rgb9.txt) and
[R11G11B10F](candidate-r11.txt) single-level regressions. Capture 263
reproduced all [pinned query outcomes](candidate-pinned-queries.qpa.gz).
The 190-case subset has 140 passes and 50 failures. The failed
device-properties case contains 41 limit diagnostics. The dispatch
inventory passed 295 mutation and lookup checks and the ABI inventory
passed 37. The layering gate reports the same findings as build 563.
