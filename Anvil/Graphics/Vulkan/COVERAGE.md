# Anvil Vulkan foundation coverage

The schema compatibility target is Vulkan 1.0. It is not an implementation or
conformance claim. Vocabulary is derived from the official Khronos
`Vulkan-Headers` tag `v1.4.350`, commit
`8864cdc896bbc2a9b6eb36b3218fc9ef57908d77`. The raw
`registry/vk.xml` SHA-256 is
`50BD8C0F316EABF73D1C5FE3ADD2D89EAA480DBDA9282C12C289E80E9D081E08`.
The registry is dual licensed Apache-2.0 OR MIT.

The annotated tag object is `a33416ed2ce6bf8ef48b4eda821825f66d1850d3`; it is not the raw-file commit.
Use `tools/fetch_vulkan_registry.py --out <vk.xml>` to download the exact
commit-pinned input with size/SHA-256 verification. The original checksum is
unchanged. The tag URL and resolved commit URL were independently fetched and
compared byte for byte; the XML is an external build input, not vendored here.


`../../../docs/VULKAN_COMPATIBILITY_STATUS.md` holds the authoritative
entry-point table and the cross-layer inventory. `ROADMAP.md` holds the
detailed gap list. The board/backend capability matrix is in
`../../../docs/VULKAN_BOARD_BACKENDS.md`. This file says what each of the
four coverage classes
currently amounts to and where the files are.

## The files

| File | What it owns |
|---|---|
| `vk_core_1_0.pbi` | Registry-derived vocabulary: constants and 86 naturally aligned AArch64 C-layout structures with the registry's own member names, order and widths. `VkPhysicalDeviceFeatures` is complete even though every member currently reports false; `VkFormatProperties`, `VkImageFormatProperties`, `VkSamplerCreateInfo`, `VkSemaphoreCreateInfo`, `VkClearAttachment`, `VkClearRect`, `VkImageCopy` and `VkPipelineDynamicStateCreateInfo` carry only proven state. |
| `vk_core_1_3.pbi` | The same for what Vulkan 1.1, 1.2 and 1.3 added: 724 constants and 181 structures, written by `tools/build_vulkan_vocabulary.py` from the registry of the SDK (`--check` compares). |
| `vk_newer.pbi` | The functions of Vulkan 1.1 to 1.3, for a backend that says `GENERAL_GRAPHICS`: answers in chains, the second kind of binds, copies, render passes, barriers and submissions, templates, private data, dynamic state, timeline semaphores and buffer addresses. |
| `vk_foundation.pbi` | Handles, generations, parents; instance, physical device, device, queue, command pool and command buffer tables; the validation-fault record; the backend seam's declarations. |
| `vk_memory.pbi` | `VkDeviceMemory` and `VkImage`: the device heap, first-fit suballocation with real reuse, one checked host mapping per host-visible allocation, memory requirements, binding rules, linear and bounded optimal image plans, image usages including `COLOR_ATTACHMENT`, layout and queue-family ownership. |
| `vk_graphics.pbi`, `vk_graphics_run.pbi`, `vk_picture.pbi` | Render passes, framebuffers, graphics pipelines, draws, blits and resolves of every kind, for a backend that says `GENERAL_GRAPHICS`; the Pi 4's half is `vk_v3d_graphics.pi4`. |
| `vk_sync.pbi` | `VkFence`: two states, one owner while in use, reset and destroy refusals. |
| `vk_semaphore.pbi` | Core-1.0 binary semaphore lifetime and ordered transaction state: generation owners, reserve/commit/complete/rollback, one-signal consumption, pending references and atomic device teardown. There is no timeline behavior or host signal/reset operation. |
| `vk_command.pbi` | The recorded command stream, layout and dynamic-scissor tracking across a recording, generation-tagged resource retention, submission, completion, and bounded finite host waits. It owns multi-region `vkCmdCopyBuffer` and ordered `vkCmdFillBuffer` / `vkCmdUpdateBuffer` transactions, the one-region whole optimal-image TFU or bounded multi-region rectangular strided linear-image DMA `vkCmdCopyBufferToImage` transaction, and bounded multi-region rectangular linear-image `vkCmdCopyImage` / strided `vkCmdCopyImageToBuffer` transactions lowered through guarded DMA on Pi 4, plus full linear-to-optimal or optimal-to-optimal `vkCmdCopyImage` regions lowered through TFU. A bounded partial optimal-image `vkCmdCopyBufferToImage` route accepts up to two separate one-region calls per command buffer into the same optimal BGRA8 image. Each region has a 64-byte-aligned buffer offset, tight or padded source pitch with exact last-row span, 4×4-aligned destination offsets and extents, and at most 256 utiles; the combined tile count is at most 256. Destination rectangles and source byte spans must be disjoint. The entire stream is preflighted before guarded DMA dispatch, and calls execute in recorded order behind a dedicated buffer-to-tiled capability. Desk checks prove 257 combined tiles are refused before backend work; the exact 256-tile aggregate passed a separate Pi 4 RAM proof on 2026-10-01. The 2026-09-30 Pi 4 proof replaced 32 destination texels and preserved 224; it checked 288 source words including 48 source-padding words, 64 readback-padding words and 128 guard words. TFU stayed at 1, DMA advanced 0→2 and jobs 1→3; a later readback advanced DMA 2→18. A misaligned second operation returned `-20005` during recording, before submit or DMA. MMU, OOM and native fault counts were zero, with one intentional validation fault. See `docs/evidence/vulkan-two-partial-optimal-uploads-pi4-20260930/README.md`. The complete-image TFU upload remains unchanged, and other boards do not advertise this capability. Edge-tail extension: destination XY remains 4-aligned; a width or height not divisible by four is accepted only when that rectangle reaches the matching image right or bottom edge. The backend clamps each 4×4 UIF tile to its valid columns and rows, issuing guarded DMA for only `validColumns * 4` bytes across `validRows`; this preserves neighboring texels and padded storage. It requires both `BUFFER_TO_TILED_RECT_COPY` and the separate `BUFFER_TO_TILED_TAIL_COPY` capability. Up to two calls remain allowed, with disjoint rectangles and source spans and a cumulative limit of 256 `ceil(width/4) * ceil(height/4)` tiles. Source bounds remain `(height - 1) * pitch + width * 4`, with DMA row-skip bounds checked for the smallest tail row. The complete stream and every tile address/span are preflighted before DMA. Full-image TFU uploads remain unchanged; other boards fail closed. The 2026-09-30 Pi 4 proof changed 25 texels, left 196 valid texels untouched, and preserved 291 padded UIF backing words outside the copy. It checked 246 source words including 54 source-padding words, 91 readback-padding words and 92 guards. TFU stayed at 1, DMA advanced 0→4 and jobs 1→2; later readback advanced DMA 4→24. A non-edge 5×5 request returned `-20005` during recording before more DMA. MMU, OOM and native faults were zero, with one intentional validation fault. Submit-time malformed-stream preflight remains desk-gate evidence. See `docs/evidence/vulkan-optimal-upload-edge-tail-pi4-20260930/README.md`. A separate two-call Pi 4 proof used a 13×13 target: 17 texels changed, 152 valid texels remained unchanged, and 343 padded UIF backing words outside the copies were preserved. It checked 186 source words including 58 source-padding words, 39 readback-padding words and 112 guards. TFU stayed at 1, DMA advanced 0→2 and jobs 1→3; later readback advanced DMA 2→18. A non-edge second call returned `-20005` during recording before DMA. Submit-time malformed-second preflight is proven by signed desk regression only. See `docs/evidence/vulkan-optimal-upload-edge-tail-pi4-20260930/README.md` (`two-call-report.bin`). A bounded partial linear-to-optimal region is implemented separately from the full-image TFU path: one region per command buffer between distinct equal-size level-zero BGRA8 images, arbitrary in-bounds linear source offsets using the actual source pitch, and 4×4-utile-aligned optimal destination offsets and extents, capped at 256 utiles. It uses guarded DMA behind a dedicated capability. The 2026-09-30 Pi 4 proof copied 16 exact texels, preserved 240 untouched texels, matched all 256 source texels, and passed 64 padding and 96 guard checks. TFU stayed at 1, DMA advanced 0→1 and backend jobs 1→2; a later readback advanced DMA 1→17. A misaligned destination returned `-20005` before readback. MMU, OOM and native fault counts were zero, with one intentional validation fault. See `docs/evidence/vulkan-partial-linear-optimal-pi4-20260930/README.md`. Other boards do not advertise this capability. One-utile micro upload: a separate guarded-DMA shape accepts a 1–4 by 1–4 BGRA8 rectangle wholly contained in one 4×4 UIF utile, including an unaligned interior pixel origin. It writes only the requested row bytes and rows, preserving the other texels in that utile. It requires both `BUFFER_TO_TILED_RECT_COPY` and `BUFFER_TO_TILED_MICRO_COPY`; a micro upload is isolated from other buffer-to-image operations in its command buffer. Buffer offsets remain 64-byte aligned, source bounds use `(height - 1) * pitch + width * 4`, and source/image alias, row-stride, utile and guarded-window bounds are preflighted before DMA. Other boards do not advertise this capability. The 2026-09-30 Pi 4 proof changed six requested texels and preserved 250, including ten same-utile neighbors; checks covered 272 source words (262 payload and ten padding words), 64 readback-padding words and 96 guards. TFU stayed at 1, DMA advanced 0→1 and jobs 1→2. A crossing-utile request returned `-20005` during recording. MMU, OOM and native fault counts were zero. See `docs/evidence/vulkan-buffer-optimal-microrect-pi4-20260930/README.md`. Submit-time malformed-stream preflight remains desk-gate evidence. A bounded partial optimal-to-optimal region is implemented for distinct equal-size level-zero BGRA8 UIF images: at most one region per command buffer, four-texel-aligned source and destination offsets and extents, and at most 256 4×4 utiles. The Pi 4 path uses guarded DMA behind its dedicated tiled-rectangle capability. The 2026-09-30 Pi 4 proof copied 16 exact texels, preserved 240 untouched texels, and passed 64 padding and 96 guard checks. TFU remained at 2, DMA advanced 0→1, and backend jobs advanced 2→3. A later full readback advanced DMA 1→17. An unaligned request returned `-20005` without extra transfer work; MMU, OOM and native fault counts were zero, with one intentional validation fault. See ``docs/evidence/vulkan-partial-optimal-copy-pi4-20260930/README.md`. The complete-image TFU path is unchanged. A bounded optimal-to-linear `vkCmdCopyImage` partial-region path is implemented for distinct equal-size level-zero BGRA8 images: source offsets are 4×4-utile aligned, and width/height tails are allowed only at the corresponding source edge. Pi 4 silicon passed a 5×5 right-and-bottom edge-tail copy with exact texels, intact guards, four DMA operations and a no-work refusal for a non-edge tail; see `docs/evidence/vulkan-partial-optimal-linear-pi4-20260930/README.md`. Each accepted linear image-copy, upload or readback call may hold up to 32 regions; its complete array is preflighted before any DMA transfer. The two-region linear upload passed on Pi 4 with eight guarded DMA rows and exact whole-image bytes; see `docs/VULKAN_IMAGE_UPLOAD_ARRAY_DMA_PI4_2026-09-27.md`. Two separate linear upload calls also passed in one command buffer with eight DMA rows and an exact 1,024-pixel destination check (`docs/VULKAN_MULTI_CALL_UPLOAD_DMA_PI4_2026-09-27.md`). Two separate linear `vkCmdCopyImage` calls also passed in one command buffer with eight DMA rows; see `docs/VULKAN_MULTI_CALL_IMAGE_DMA_PI4_2026-09-27.md`. Separate linear image-to-buffer readback calls execute in recorded order through guarded DMA; two disjoint calls passed on Pi 4 with eight DMA rows and an exact 16,512-byte destination check (`docs/VULKAN_MULTI_CALL_READBACK_DMA_PI4_2026-09-27.md`). Supported buffer copies, fills and updates can interleave with buffer-to-image uploads, image-to-image copies and linear image readbacks in one transfer-only command buffer; a Pi 4 DMA staging update fed two ordered TFU jobs and V3D sampled the fresh result (`docs/VULKAN_DMA_TFU_STREAM_PI4_2026-09-27.md`). A Pi 4 upload/barrier/readback stream passed with two guarded DMA operations and exact 64-byte results (`docs/VULKAN_MIXED_READBACK_DMA_PI4_2026-09-27.md`). All calls are preflighted before the first TFU or DMA job; a Pi 4 run sampled the fresh destination of an ordered upload and image copy with a distinct staging texel (`docs/VULKAN_MIXED_IMAGE_TFU_PI4_2026-09-27.md`). The flight ticket publishes or rolls back binary semaphore state only at real immediate or polled completion. An already-satisfied `UINT64_MAX` wait succeeds; an unsatisfied one is explicitly withheld until host calls are reentrant. |
| `vk_api.pbi` | The public `vk*` entry points and their validation, including one bounded color `vkCmdClearAttachments` rectangle in a render pass; Pi 4 supports partial rectangles on even-sized framebuffers. |
| `vk_backend_none.pbi` | The absent backend: no device is enumerated. A target without a GPU backend can link this; whether a board monitor includes Vulkan is determined by that board's composition root. |
| `vk_backend_test.pbi` | The explicit test backend: state and a call log, **no GPU and no pixels ever written**. |
| `vk_descriptor.pbi` | Set layouts, pools and sets with any bindings, arrays and all eleven descriptor types. The contents of a set layout are one shared record that sets, pipeline layouts, pipelines and bound sets refer to; equal records mean compatible. |
| `vk_compute.pbi` | Compute pipelines and dispatches: keeps shader modules, checks a compiled program's resources against the layout, records dispatches, and fills in the words a launch hands to the program. |
| `Shader/` | The general shader compiler: SPIR-V reader, translation into scalar code, images, optimization, and the V3D 4.2 code generator. |
| `vk_image_general.pbi` | Images of every kind the texture unit reads: one, two and three dimensions, cubes, layers, all levels, 82 formats, storage images, views of other types, formats and component orders, and copies and clears of them by the driver's own compute shader (`Shader/internal`). |
| `vk_host.pbi` | Memory for what an application may forget after a call: shader words, uniform recipes, buffer updates. |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_format.pi4` | How the V3D 4.2 texture unit reads a Vulkan format, where it expects every level of an image, and the texture and sampler records. |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_compute.pi4` | The Pi 4 half of compute: runs the compiler and launches dispatches on the compute unit, up to 32 supergroups at once. |
| `vk_interp_expect.pbi` | What an interpolated varying must be at a named pixel, in exact integers. Target neutral, no floating point, and no hardware. |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_shader.pi4` | The Pi 4 QPU emitter for the accepted shader plans, including the V3D 4.2 TMU general vec4 load used by a uniform-buffer descriptor and the bounded combined-sampler texture request. BGRA8 sampling uses the format table's Z,Y,X,W logical swizzle; identity swizzle is a measured red/blue reversal, not an alternative. |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_backend.pi4` | The real Pi 4 backend: validated full clears, bounded partial attachment clears and ordered draw lists lowered to one V3D bin/render transaction through Neon, including transition-cached per-draw `CLIP_WINDOW`, blend and varying state; bounded raster-to-`UIF_NO_XOR` uploads, linear-to-optimal image copies, and `UIF_NO_XOR`-to-`UIF_NO_XOR` whole-image copies lowered to the TFU; and buffer copies/fills/updates plus linear image copies/readbacks through guarded DMA. Its bounded optimal-to-linear partial `vkCmdCopyImage` detile path passed the 5×5 edge-tail Pi 4 proof; see `docs/evidence/vulkan-partial-optimal-linear-pi4-20260930/README.md`. A composition without DMA refuses those transfers rather than copying pixels on the CPU. Mapped ranges are validated/coalesced and handed to the V3D cache manager as one barrier batch. Partial attachment clears require even framebuffer dimensions; the full pre-draw load-clear path supports odd dimensions. |
| `RaspberryPi4/Lib/Vulkan/vk_v3d_texture.pi4` | The Pi 4 backend implements exact raw-four-byte TFU copies from raster staging or a level-zero `UIF_NO_XOR` source to a level-zero `UIF_NO_XOR` destination, reached through validated Vulkan image-transfer commands, including whole linear-to-optimal `vkCmdCopyImage`. The separate bounded optimal-to-optimal partial path uses guarded DMA. The 2026-09-30 Pi 4 proof matched all 16 copied texels, preserved 240 untouched texels, and passed 64 padding and 96 guard checks. TFU stayed at 2, DMA advanced 0→1 and backend jobs 2→3; a later full readback advanced DMA 1→17. An unaligned request returned `-20005` without extra transfer work. See ``docs/evidence/vulkan-partial-optimal-copy-pi4-20260930/README.md`. |

Exactly one backend file is linked per program. There is no run-time
registration, so a build with none fails to link and a build with two fails to
compile — neither can silently enumerate the wrong thing.

## Four distinct coverage classes

| Class | Current coverage |
|---|---|
| Generated vocabulary | A pinned core-1.0 generator exists. The checked-in slice contains the exact result, structure-type, command-lifecycle, image, format-feature, memory, queue-family, access, stage, aspect, fence and binary-semaphore values this implementation uses, plus 71 scalar, nested, fixed-array, structure-array and pointer-bearing structures. The complete ABI inventory reports 114 of 281 declaration categories present: 31 enums, 12 bitmasks and 71 structures; 165 are missing and two unions are deliberately unrepresentable. It is not the complete 1.0 vocabulary. `VkPhysicalDeviceFeatures` carries all 55 core feature members; every member is currently false. `VkClearColorValue` is a union and is deliberately **not** declared, because PureMetal has no union and one arm of it posing as the whole type is the silent wrong answer this project refuses. |
| Semantic implementation | Opaque typed and generation-tagged handles including binary semaphores; instance, physical device, device and one queue that always advertises transfer and advertises graphics exactly when its backend owns the draw capability; exact format/image-format answers for implemented linear BGRA8 and the bounded optimal sampled/transfer-source/transfer-destination combination; device memory plus linear and optimal `B8G8R8A8_UNORM` images with exact requirements, binding, usage and layout; one active checked host mapping; whole-image clears, a whole optimal-image TFU upload and a rectangular linear-image DMA upload with live-resource revalidation and retention; destination layout publication only after copy success; binary semaphore waits/signals and fences with bounded waits; one-sample-mask suppression; a bounded sampler; immutable copied descriptor schemas with independent per-type pool accounting; a mixed uniform-buffer plus combined-image-sampler set; ordered lists up to 4,096 draws; exact disabled/source-over blend; and static or public per-draw dynamic scissor. Every refusal is a real code and a whole sentence naming it and the next thing to check. |
| Explicit test backend | `vk_backend_test.pbi` models one device over a caller-supplied window. It records the exact clear it was asked for — address, extent, pitch, colour word — and **writes nothing**, so a gate can then read the image back and require that every poisoned byte survived. It can hold a submission outstanding or fail a later poll once, making pending semaphore/fence/resource ownership and both completion and rollback reachable from a desk. |
| V3D execution | `vk_v3d_graphics.pi4` executes every render pass, draw, blit and resolve since 2026-12-24, as [three suites of random scenes](../../../docs/evidence/pi4-general-graphics-20261224/README.md) show. Before that, `vk_v3d_backend.pi4` lowers whole-image clears and accepted graphics draw lists through transactional Neon/V3D bin-render jobs, and lowers the bounded optimal buffer-to-image copy through a real TFU job. A draw list uses one bin/render pair, normalizes each snapshotted scissor without overflow, emits `CLIP_WINDOW` only when it changes, and performs all coalesced cache-range maintenance under one final barrier. There is no processor or DMA image fallback in rendering; presentation is a separate display-owner DMA operation. The 2026-09-13 4x4 proof copied raster BGRA8 into `UIF_NO_XOR`, then sampled it. The 2026-09-16 six-draw proof executed one bin/render pair and one DMA presentation. The final 8x8 atlas/chrome Pi 4 run returned exact `x0=0x6C85A0`, recorded one TFU advance, one bin/render pair and one display-DMA presentation, passed 211 exact report/pixel checks and produced a clean rotated 800x1280 screenshot. |

The 2026-09-26 Pi 4 RAM proof cleared a 64×64 linear BGRA8 image on V3D,
then copied it into a buffer by guarded DMA through the public
`vkCmdCopyImageToBuffer` command. It returned zero after exact pixel and guard
checks, one bin/render pair, one DMA completion, quiescence and write-bound
restoration; see `docs/VULKAN_IMAGE_READBACK_PI4_2026-09-26.md`. This is a
bounded whole-image silicon result. A later 17×13 rectangular linear readback
passed on silicon with thirteen guarded DMA operations and exact copied/untouched
bytes; see `docs/VULKAN_IMAGE_RECT_READBACK_PI4_2026-09-27.md`.
A two-region readback with a padded destination pitch then passed on Pi 4
silicon with eight guarded DMA rows, exact copied/padding/guard bytes and
fresh capture 48; see `docs/VULKAN_IMAGE_READBACK_ARRAY_DMA_PI4_2026-09-27.md`.
A complete level-zero optimal BGRA8 image can be read into a transfer-destination buffer through guarded 2D DMA with tight or padded rows; the 37×13 Pi 4 run checked all 481 texels, untouched padding and 40 DMA operations. R2 passed a 4×4-aligned partial region (16 texels, 16 padding words, 32 guard words, one DMA) and refused an unaligned region with `-20005`. R3 then passed the right-and-bottom edge region at `(32,8)` with extent `5×5` on the same odd-sized image, checking 25 exact texels, 15 padding words and 32 guard words; a non-edge `(28,4)` region of the same extent returned `-20005` without extra work. Partial offsets remain 4×4-utile aligned; width or height tails may be short only when they reach the corresponding image edge. Mips, layers, format conversion, and other edge shapes remain unsupported. See `docs/VULKAN_OPTIMAL_IMAGE_BUFFER_DMA_PI4_2026-09-27.md` and `docs/evidence/vulkan-optimal-edge-tail-pi4-20260930/README.md`.

The 2026-09-30 Pi 4 clear-rectangle proof executed a 64×64 even-sized target with two draws and two attachment clears in one bin/render transaction. All 4,096 pixels matched exactly, including alpha-zero color `$00FF8000`; the padding mismatch count was zero. The out-of-bounds x=60, width=8 rectangle returned `-20001` before jobs. Partial rectangles are bounded to even framebuffer dimensions; the full pre-draw load clear remains supported on odd-sized targets. See `docs/evidence/vulkan-clear-attachments-pi4-20260930/README.md`.

A separate 2026-10-01 Pi 4 standalone `vkCmdClearColorImage` proof cleared a 1024×768 linear BGRA8 image: all 786,432 pixels matched `$FF3380B2`, the neighboring native guard checksum stayed unchanged, and bin/render counters each advanced 0→1. Binner OOM, MMU, native and validation faults were zero. Both raw `ERR_STAT` snapshots contained only `$1000`, the read-only VCDI idle status bit, not an error. This offscreen run did not present or establish other-board support. See `docs/evidence/vulkan-clear-extent1024-pi4-20261001/README.md`.

## Compiler ABI boundary

On AArch64 the public memory ABI is LP64: Vulkan 32-bit scalars align to 4,
64-bit values (`VkDeviceSize` among them), pointers and handles align to 8, and
structures carry C tail padding. Every checked-in public record opts into
`Structure ... Align #PB_Structure_AlignC`; default PureMetal packed layout is
unchanged. Nested members, fixed character arrays and fixed arrays of
structures retain their registry names and extents. The emitted gate checks
sizes and nested `OffsetOf` results, including `VkApplicationInfo` (`pNext` at
byte 8, size 48), `VkSubmitInfo` (size 72), `VkImageCreateInfo` (extent at 28,
`initialLayout` at 80, size 88), `VkImageMemoryBarrier` (`image` at 40,
`subresourceRange` at 48, size 72) and
`VkPhysicalDeviceMemoryProperties` (`memoryHeaps` at 264, size 520),
`VkSemaphoreCreateInfo` (size 24), and
`VkSamplerCreateInfo` (`magFilter` at 20, `addressModeW` at 40,
`unnormalizedCoordinates` at 76, size 80). Hand
padding and flattened substitute members are not used. A compiler that lacks
this explicit layout mode must reject these declarations loudly; it must not
silently use packed layout.

`vkCmdPipelineBarrier` now carries the exact ten-parameter registry signature.
The first eight arguments use `x0`..`x7`; the compiler passes the image-barrier
count and pointer through the aligned AArch64 stack argument area. The former
argument-record surrogate has been removed rather than retained as a second,
divergent API.

## 2026-09-11: the SPIR-V front end and the first graphics pipeline

`vk_spirv.pbi` walks a SPIR-V module, validates it against the Vulkan
environment, refuses by name everything outside one declared subset - a
pass-through vertex shader and a flat or interpolated fragment shader - and
originally lowered what remained to a small plan. That first path produced
three QPU programs, their uniform streams and a GL shader state record.
`vk_pipeline.pbi` adds buffers, shader modules, pipeline layouts, render passes,
image views, framebuffers, graphics pipelines and the render-pass recording
commands. `docs/VULKAN_COMPATIBILITY_STATUS.md` has the entry-point table, the
fixed-function state a pipeline may declare and the gate results.

The bounded UINT32 `vkCmdDrawIndexed` path now has a separate Pi 4 silicon
proof. Its UINT32 bind offset, `firstIndex` byte offset, exact V3D packet,
index guards and presentation report are preserved in
`docs/evidence/vulkan-indexed-uint32-pi4-20261001/README.md`.

A separate Pi 4 proof covers the one-sample zero-mask case: three public draws
produce three list records but only two V3D primitives, and all 4,096 target
pixels match the oracle. The backend validates then elides the zero-coverage
draw; this does not demonstrate or claim a V3D sample-mask packet. See
`docs/evidence/vulkan-sample-mask-pi4-20261001/README.md`.

**Board run 5, 2026-09-11, PASSED**: both triangles rendered, every pixel probe
exact, and the picture was presented. That is one uniform-colour triangle and
one triangle whose three vertices carried the SAME colour through the varying
path - a proof of the path and not of interpolation.

That statement describes the first 2026-09-11 slice. The current path retains
the verified module as immutable typed SSA IR and lowers straight-line
binary32 `FAdd`/`FSub`/`FMul` graphs to V3D 4.2. It is still bounded: no general
control flow, phi, calls, conversions, optimizer or scheduler are claimed,
and everything outside the declared IR/lowerer contract is refused.

## 2026-09-11, the same evening: varyings, a second binding, descriptors

Three things followed the triangle, each with its own desk gate and its own
question on the board:

| File | What it owns |
|---|---|
| `vk_interp_expect.pbi` | What an interpolated varying MUST be at a named pixel: the clip-to-screen transform, the pixel-centre sample point, the three edge functions, the weighted average and the 8-bit UNORM rounding, all in exact integers with no floating point. `tools/vulkan_interp_check.py` runs it against a second implementation of the same rule written in Python. |
| `vk_descriptor.pbi` | `VkDescriptorSetLayout`, `VkDescriptorPool` and `VkDescriptorSet` for `VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER` and `VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER`, independently or together in a dense two-binding set. Pool capacity is tracked per type and duplicate size rows are summed with overflow checks. Sets and pipeline layouts copy immutable schemas, so destroying or reusing a source layout cannot substitute a new shape. Sampled writes require a live sampler, full live image view, bound `SAMPLED` image and shader-read-only layout; consumption revalidates every handle and current layout before returning closed resource records. |

`vk_pipeline.pbi` gained one to four vertex input bindings, each with its own
stride, and refuses a binding no attribute reads. `vk_v3d_shader.pi4` builds
each attribute record against the address and stride of the binding ITS
attribute names, which is what the hardware always wanted: an attribute record
carries an address and a stride of its own.

As of 2026-09-12 the descriptor address stays in the fragment uniform stream.
The Pi 4 fragment program loads it into `rf8`, then uses the primary
implementations' ADD-side OR-move to write it to `TMUAU`. That same instruction
carries the thread switch while its uniform sideband consumes the V3D 4.2
regular per-quad fragment vec4-load configuration; after the two architectural
delay slots, four `LDTMU` operations read the components. It deliberately does
not also assert `WRTMUC`: that would consume a second stream word and displace
the tile-buffer configuration. The backend proves all
sixteen source bytes are in its mapped window and cleans that range before
submission. `tools/vulkan_pipeline_check.py` independently decodes the raw
eighteen-instruction program and the three-word stream and rejects mutations of
the address, configuration, TMU port, signal and source register.

**All three paths are now proved on Pi 4 silicon.** The 2026-09-13 clean-state
run of `RaspberryPi4/Examples/Diagnostics/vulkanVaryingProof.pi4` rendered the
uniform-buffer colour, the interpolated gradient and the same gradient from two
vertex bindings. Its report captured the submitted descriptor stream in slots
121..123 and required slot 124 to be one, so the result proves both the emitted
bytes and the GPU-side descriptor fetch. The exact payload, report and recovery
rules are recorded in `docs/VULKAN_DESCRIPTOR_TMU_PROOF_2026-09-13.md`.

**The first sampled pixel is also proved, within its declared one-texel
boundary.** Public commit `85c2db8` built a 636,380-byte flat payload with
SHA-256 `46A07A9F7B943F60BD5E3FCAC19E25F510DD2837F8283D6225929DF4C27D051F`;
its 636,508-byte PMF container has SHA-256
`F7E32E54EF59952868859B629EACA64F3D3BDE85C78790353E8EE18DD0146352`.
Monitor build 101 verified the container and inner image, and the returning
report at `$005A6000` had zero A/B/C/D verdicts, zero submit/wait/fault results,
the Z,Y,X,W state word `$00A9C040`, exact inside/outside pixels, step 13 and
both magics. Bin and render jobs moved from 3 to 4. The screenshot was
1280x800 with SHA-256
`B8D535126FFD61C82E194D196C83F24A5B4AFBCDF01936C70D1DD0C20F7902A62`.
That older run remains the measured one-linear-texel boundary. It is now
superseded for optimal images by the 4x4 proof below; larger linear sampled
images remain unsupported.

**A 4x4 optimal sampled image is proved through a real Vulkan transfer.** The
final returning container was 670,884 bytes with SHA-256
`B1989D9D9E70FE5F01D8CD527DE09D987767E525CE30DA58DB0F16125512CF67`;
its 670,756-byte flat image has SHA-256
`3A3FBDF3F71D3A148600CF667352A49BBA5BB989BD76E5D5E016A29C0129243C`.
Monitor build 101 verified the container at `$00500000` and returned the
176-word report at `$005B6090`. The source buffer selected memory type 0 from
the physical memory properties (bits 1, flags 7, one type), the optimal image
required 1,024 padded bytes and exposed no fake row pitch, and submit/wait were
both zero. TFU jobs advanced 0 to 1; bin and render jobs advanced 3 to 4. The
final image layout was `SHADER_READ_ONLY_OPTIMAL`, the texture-state word was
`$00A9C840`, inside probes were exactly green/blue/red, outside probes remained
`$FF3380B2`, and MMU/OOM/native faults were zero. The 1280x800 screenshot pixel
SHA-256 is
`22724024624AF20F645590647A69F4B7B7D9EE16027241B1793BE86D61AD6B0B`;
the PNG file SHA-256 is
`F6552765902480625D7953E98E7A7AFCD45FB3ACE034E32EAD9853623B0C3B03`.

This proof is deliberately bounded: one 2D BGRA8 image, one mip, one layer,
one sample, one tightly packed whole-image region at a 64-byte-aligned source
offset, level-zero `UIF_NO_XOR`, and the current normalized nearest-filter
sampler. Mips, partial regions, row-length overrides, layers, scaling,
conversion, blits and other formats are still refused.

**One fragment now combines a sampled image, push constants and a uniform
buffer on Pi 4 silicon.** On 2026-09-15 monitor build 101 verified and ran the
874,740-byte PMF container with SHA-256
`6405122BD5F7BE41BB79B56CDCB770D0499AA1A7E6E602AAE17C42F7419B9D85`;
the 874,612-byte flat image has SHA-256
`C942FDF52697C80DBC3ACC56850431366C04ADDBAA050FC840ECAC3FB965922A`.
It returned the complete 960-byte report at `$005E7E78` in 9.81 seconds.
All four pass verdicts, submit/wait results, MMU/OOM/native errors, and the
current pre/post-draw validation codes were zero. The deliberately cumulative
validation count stayed 5 before, during and after the mixed draw, proving it
added no fault. The typed lowerer published the exact nine-word stream with
semantic indices push RGBA 4..7, UBO address/config 2/3, texture/sampler 0/1
and TLB 8. Runtime patching placed all nine exact values through those indices;
the UBO address was `$067D3000`, the TMU configuration was `$FFFFFF7C`, and
the texture/sampler/TLB words were `$067DD20F`, `$067DD301`, `$FFFFFFFF`.
TFU, bin and render counters each advanced exactly once. The three inside
pixels were `$FF808000`, `$FF800080`, `$FFFF0000`, the three outside pixels
remained `$FF3380B2`, and all nine retained resource counters returned to zero.
The DMA screenshot was 1280x800 with pixel SHA-256
`D1F98B232832C919E8FC96F4EC1EF8144240063B0BF76B05A3B4DC7C44D51A18`.
This closes only the declared straight-line `sample * push + UBO` subset, not
general SPIR-V, arbitrary descriptors, textures, or expression scheduling.

## 2026-09-16: per-draw clip, atlas/chrome fixture and cache batching

`vkCmdSetScissor` is now public and dispatch-visible. A pipeline may declare
exactly `VK_DYNAMIC_STATE_SCISSOR`; a nonempty draw requires supplied state,
reset clears it, and the draw record owns a copy. The V3D backend safely
intersects signed offsets and unsigned extents with the framebuffer and emits
`CLIP_WINDOW` only when the normalized rectangle changes. Static full-viewport
scissor remains supported.

## 2026-09-17: resize-safe dynamic viewport

`vkCmdSetViewport` is public and dispatch-visible. Pipelines may name the
bounded `VIEWPORT` + `SCISSOR` dynamic-state pair; reset makes both undefined,
and every nonempty draw snapshots one origin-zero positive whole-pixel
viewport. The accepted viewport must equal the active framebuffer geometry,
use depth 0..1 and fit V3D's u14.8 offset field. Fractional, translated,
flipped, partial and multiple viewports remain loud refusals.

For dynamic pipelines the V3D draw slot privately clones only the live CS/VS
uniform words, patches the two viewport-scale words, and points that draw's
shader record at the clones. Control-list scaling and offset packets consume
the same closed draw dimensions. Static pipelines keep immutable CS/VS
uniform addresses. The desk gate covers distinct odd/even viewport scales,
private record pointers, exact cache ranges, immutable pipeline templates and
an atomic 32768-pixel refusal. Fresh Pi silicon proof of a resize/rotation
sequence remains outstanding.

The V3D cache owner now has a begin/range/end batch API. It validates and
aligns each range, retains multiple ranges, and issues one final barrier while
preserving the legacy one-range call. Its emitted gate passes 38 exact checks
over 1,961 interpreted A64 instructions and rejects six hostile mutations.

`vulkanAtlasChromeProof.pi4` combines the already implemented pieces as an
IDE-shaped acceptance scene: an 8x8 optimal atlas transferred by TFU, mixed
sample/push/UBO fragment lowering, UV vertices, exact source-over blend, eight
tinted quads, eight snapshotted scissors, one render pass and one display DMA
presentation. `tools/vulkan_atlas_chrome_acceptance_check.py --self-test`
passes 211 exact source/report/pixel-oracle checks. Its board-proven build is
a 976,956-byte PMF container with SHA-256
`485d21a7c1ddb11b87b36220f8e339bc4cd33eeff696b9577fc754841ee73e9a`.
The corrected build-148 RAM-only run at `0x500000` returned exact
`x0=0x6C85A0` in 10.2 seconds with report slot 128 equal to zero. It recorded
one TFU advance, one bin/render pair and one display-DMA presentation. The
960-byte report SHA-256 is
`d8344fe34b86dde9b4b56fae812d0a61a5514f92caa1fc9dba82d9ac94d43179`;
fresh capture sequence 8 is a 1280x800 PNG representing the rotated 800x1280
target with SHA-256
`f71f38f67389ba2edb41a662402797b93df510931092348ffaee343efa8b0e86`.
The same 211-check oracle passes the board report and raw BGRA capture. The
monitor returned to the build-148 prompt with the deadman explicitly off and no
core leases. No flash, reset or persistent write was used.

The first adapter prerequisite is also complete. `neon.pi4` now exposes a
read-only, font-generation-matched CPU RGBA8 atlas contract through
`Neon_AtlasRasterEnsure`, the ready/base/width/height/byte and glyph-range
queries, `Neon_AtlasRasterGlyphUV`, and the reserved opaque-white sample from
`Neon_AtlasRasterWhiteUV`. The base is borrowed for copying only;
there is no setter, detach, free or private UV-table pointer, and the existing
TFU-built UBLINEAR atlas remains private. Its emitted gate passes 26 source
checks and 41 run-time assertions over 3,118,073 interpreted A64 instructions,
rejects five hostile mutations, and leaves the existing rotation pipeline gate
green.

Because that API and the primitive hook refactor the shared renderer, the exact
current-tree artifact is tracked separately rather than borrowing the earlier
board result: 977,076-byte PMF, SHA-256
`c4b43f94547343ef2b01232a81a549f3444f66b4e29c3d90197a2b887fca147b`,
expected report pointer `0x6C85C8`. It compiles and the atlas/display desk gates
pass, but it has not been sent while another lane owns the shared Pi 4.

## Next real backend layers

`neon_vk_chrome.pbi` now implements the first engine-conversion layer. Its
all-or-none hook keeps the existing widget calls unchanged while persistent
Vulkan resources translate boxes, atlas text and clip operations into ordered
draws. The real-widget scene is desk-proved at 109 quads, 47 draws, 654 vertices
and five scissor states, with one submit and one display-owner present intent.
It has no processor pixel fallback. A current-tree short Pi 4 run passed on
2026-10-01: 109 quads, 47 draws, 654 vertices, 35 box calls, 12 text calls,
74 glyph quads, four expected scissor calls, one display-DMA operation, zero DMA fallback
or refusal, zero pending presentation/backend error, and 12 pixel probes. The
scene defines five scissor states; the diagnostic records four expected set/clear API calls
and does not separately measure unique states. The short run skipped capacity and paired-scene checks and produced no
screenshot; see `docs/evidence/vulkan-neon-widget-short-pi4-20261001/README.md`.
A separate current-tree mode-2 Pi 4 run passed the production fan/outline and
line scenes: both 64×64 BGRA captures matched their native golden segments
byte-for-byte, with 12 report probes passing. The diagnostic copied completed
GPU attachment bytes to RAM for comparison; it did not render pixels on the CPU.
See `docs/evidence/vulkan-neon-fan-line-pi4-20261001/README.md`. The earlier
2026-09-26 all-15-scene proof at commit `a6b9a93` remains historical evidence
for that source. A later current-source all-15-scene Pi 4 run on build 242
matched 245,760 native reference pixel bytes and passed 124 widget checks;
see `docs/VULKAN_NEON_ALL15_CURRENT_PI4.md`. The same adapter now accepts
bounded RGBA sprites with source crop, scale, tint, rotation and camera mapping.
A Pi 4 multi-sprite proof exercised the sixteen-slot stable-ID atlas and passed
four V3D draws, 24 vertices, eight exact BGRA probes and pre-allocation
capacity refusal; see
`docs/evidence/neon-multi-sprite-pi4-20261002/README.md`. These paths were
proved by returning RAM payloads; resident build 242 was not replaced with
the new sprite API. Broader HDMI/DSI/rotation/resize coverage remains. After
that, the broader backend stages are
per-object GPU virtual addressing and residency above
today's single window, arithmetic beyond the current straight-line binary32
`FAdd`/`FSub`/`FMul` typed-IR subset, broader optimal-image shapes and transfer commands beyond the proved
whole-image copy, broader immutable pipeline state, command lowering into V3D
bin/render jobs with dependencies, interrupt-driven completion so submission is
genuinely asynchronous, and then WSI against Anvil's existing HDMI/DSI present
seam.
Mesa's V3D documentation is a semantic and hardware reference, not a Linux
runtime dependency and not a source of code. Passing the Khronos CTS and
claiming a Vulkan version come only after those capabilities exist and are
tested.

### One-utile optimal-to-optimal microcopy

A separate Pi 4 capability copies one 1–4 by 1–4 BGRA8 rectangle between distinct equal-size level-zero optimal images. Source and destination offsets are independent; each rectangle must fit within one 4×4 UIF utile, and each image’s other texels are preserved. The route requires both `TILED_RECT_COPY` and dedicated `TILED_MICRO_COPY`; it is isolated as the sole copy/transfer/draw operation in its command buffer. Shared recording and submit validation recheck capability, resource/layout generations, extents and allocation aliasing before dispatch. Pi 4 lowers only the requested row bytes with guarded DMA at a 16-byte row stride; it does not use CPU pixels or TFU. Other backends fail closed. The 2026-09-30 proof changed four destination texels and preserved 252 (including twelve same-utile neighbors); all 256 source texels remained unchanged. Each readback checked 64 padding words and 128 guards. TFU stayed at 2, DMA advanced 0→1 and jobs 2→3; a source utile-crossing request returned `-20005` during recording. MMU, OOM and native fault counts were zero. See `docs/evidence/vulkan-optimal-optimal-microrect-pi4-20260930/README.md`. Submit-time malformed-stream preflight remains desk-gate evidence.

### One-utile optimal-image buffer readback

A separate Pi 4 DMA capability supports one interior `vkCmdCopyImageToBuffer` region of 1–4 by 1–4 BGRA8 texels, wholly inside one source 4×4 UIF utile. Destination offset remains four-byte aligned; tight or padded rows are checked against the exact last-row span `(height - 1) * pitch + width * 4`. The shared API requires both ordinary linear-transfer support and dedicated `TILED_MICRO_READBACK`; it rejects image/buffer aliasing and verifies capability, resource lifetime, bounds and destination stride before any DMA. The Pi 4 backend reads from the source's independent local UIF offset with guarded DMA; other backends fail closed. The 2026-10-01 proof matched four requested texel words, passed twelve row-padding checks, left all 256 source texels unchanged (including twelve same-utile neighbors), and passed 64 full-readback-padding, 16 stage-spare and 128 guard checks. TFU stayed at 1, DMA advanced 0→1 and jobs 1→2. A crossing-utile request returned `-20005` during recording; MMU, OOM and native faults were zero. See `docs/evidence/vulkan-optimal-buffer-microreadback-pi4-20261001/README.md`. Submit-time malformed-stream preflight remains desk-gate evidence. Other backends do not advertise this capability.

### One-utile optimal-to-linear microcopy

A separate Pi 4 path supports one interior `vkCmdCopyImage` rectangle of 1–4 by 1–4 BGRA8 texels from an optimal source utile to a distinct, equal-size linear destination. The rectangle must fit wholly within one 4×4 UIF utile. It requires `LINEAR_TRANSFER` and the dedicated `TILED_TO_LINEAR_MICRO_COPY` capability; the destination pitch and exact written span are checked, and Pi 4 uses guarded DMA for the requested rows. It does not use CPU pixel copying or TFU. Other backends fail closed. The 2026-10-01 silicon proof changed four destination texels and preserved 252; the source remained unchanged, including twelve same-utile neighbors. Destination pitch was 64 bytes with zero row padding; separate oracle and guard checks covered 64 padded words and 96 guards. DMA advanced 0→1, jobs 1→2, and TFU remained at 1. A crossing-utile request returned `-20005` during recording. Submit-time whole-stream preflight remains desk-gate evidence. See `docs/evidence/vulkan-optimal-linear-microcopy-pi4-20261001/README.md`.

### One-utile linear-to-optimal microcopy

A separate Pi 4 path supports one interior `vkCmdCopyImage` rectangle of 1–4 by 1–4 BGRA8 texels from a linear image into a distinct, equal-size optimal image. The rectangle must fit wholly within one 4×4 UIF utile. It requires `LINEAR_TRANSFER`, `LINEAR_TO_TILED_RECT_COPY`, and the dedicated `LINEAR_TO_TILED_MICRO_COPY` capability; the source uses its actual image pitch and the destination utile window is checked before guarded DMA. It does not use CPU pixels or TFU. Other backends fail closed. The 2026-10-01 proof changed four destination texels and preserved 252, including twelve same-utile neighbors, while all 256 source texels remained unchanged. The 64-byte source pitch had zero row padding; source offset/span were 332/72 bytes and destination UIF offset was 1,316 bytes. Separate checks covered 64 padded oracle words and 96 guards. TFU stayed at 1, DMA advanced 0→1, and jobs 1→2. A crossing-utile request returned `-20005` during recording before DMA. Submit-time whole-stream preflight remains desk-gate evidence. See `docs/evidence/vulkan-linear-optimal-microcopy-pi4-20261001/README.md`.

### Two-by-two UIF grid buffer upload

A separate Pi 4 capability accepts one interior `vkCmdCopyBufferToImage` region into an optimal BGRA8 image when the destination rectangle intersects two adjacent UIF tile columns and two adjacent rows. The shared API requires `BUFFER_TRANSFER`, `LINEAR_TRANSFER`, `BUFFER_TO_TILED_RECT_COPY`, and dedicated `BUFFER_TO_TILED_GRID_COPY`; it retains the 64-byte buffer-offset rule, tight or padded source pitch and exact last-row span. Recording and submit preflight all up to four tile intersections, source spans and destination windows before guarded DMA. This is a single-operation command-buffer shape; other backends fail closed, and the full-image TFU route is unchanged. The 2026-10-01 Pi 4 proof at destination `(3,3)`, extent `5×5`, observed intersections `1×1`, `4×1`, `1×4`, `4×4`; it changed 25 texels and preserved 231, including 39 neighbors within the touched grid. Source checks covered 25 exact words and 327 sentinels, including 15 padding words; separate oracle checks covered 64 padding words and 96 guards. TFU stayed at 1, DMA advanced 0→4 and jobs 1→2; later oracle readback advanced DMA 4→20. The recorded `6×6` refusal was tested with only the original ≤2×2 grid cap, before the extended cap existed. With `BUFFER_TO_TILED_GRID_4X4_COPY` enabled, an otherwise-valid `6×6` region can be admitted; that exact size has not been silicon-tested. MMU, OOM and native fault counts were zero. Submit-time malformed-stream preflight remains desk-gate evidence. See `docs/evidence/vulkan-buffer-optimal-grid-pi4-20261001/README.md`.

### Extended four-by-four UIF grid buffer upload

A distinct Pi 4 capability extends optimal BGRA8 buffer upload to rectangles intersecting three or four adjacent UIF columns or rows, up to four-by-four intersections. It does not widen the existing ≤2×2 `BUFFER_TO_TILED_GRID_COPY` contract: the extension uses `BUFFER_TO_TILED_GRID_4X4_COPY`, tag 4, and the same base `BUFFER_TRANSFER`, `LINEAR_TRANSFER` and `BUFFER_TO_TILED_RECT_COPY` prerequisites. The existing 64-byte buffer offset, tight/padded pitch and exact source span apply. Shared recording and submit validation preflight every intersection and source/destination span before guarded DMA. The Pi 4 DMA-linked backend is the only backend advertising it; others fail closed. The 2026-10-01 proof copied a `9×9` region at `(3,3)` from a buffer with offset 64, row length 12 / pitch 48, and 420-byte source span. Nine row-major intersections were `1×1`, `4×1`, `4×1`, `1×4`, `4×4`, `4×4`, `1×4`, `4×4`, `4×4`. It copied 81 texels and preserved 175, including 63 unchanged texels in the touched 12×12 grid. Source checks covered 81 exact words plus 271 sentinels, including 27 padding words; oracle padding and guards covered 64 and 96 words. TFU stayed at 1, DMA advanced 0→9, jobs 1→2; later full oracle readback advanced DMA 9→25. All status slots/helper and MMU/OOM/native/validation-fault counts were zero. A fifth-row/column refusal and submit-time malformed-stream preflight are desk-gate only. See `docs/evidence/vulkan-buffer-optimal-grid4-pi4-20261001/README.md`.

A separate maximum-boundary Pi 4 proof exercised all sixteen 4×4-grid intersections with one 13×13 buffer upload at `(3,3)` into a 16×16 image. The row-major texel counts were `[1,4,4,4]` followed by `[4,16,16,16]` for each remaining row. It changed 169 texels and preserved 87; buffer offset/pitch/span were 64/64/820 bytes. Checks covered 169 source words, 39 row-padding words, 183 total sentinels, 64 readback-padding words and 96 guards. Partial upload DMA advanced by 16 in one backend job while TFU stayed unchanged; the full-image readback advanced DMA by another 16. Status, MMU, OOM, native and validation-fault counts were zero. The evidence is `docs/evidence/vulkan-buffer-optimal-grid4-max-pi4-20261001/README.md`. This exercises the upper 4×4 boundary on Pi 4 only; other backends remain fail-closed and full-image TFU behavior is unchanged.

### Bounded partial optimal-to-optimal edge-tail copy

The shared `vkCmdCopyImage` API supports one partial region per command buffer between distinct, equal-size level-zero BGRA8 `UIF_NO_XOR` images. Source and destination XY offsets remain 4-texel aligned. Width or height may end with a short UIF tile only when that dimension reaches the right or bottom edge in both images; the ceil-divided tile count is capped at 256. This shape requires `TILED_RECT_COPY` plus the separate `TILED_EDGE_TAIL_COPY` capability. Whole-image copies retain their TFU path, aligned full-utile rectangles retain the rectangle path, and one-utile microcopies retain their separate path. The Pi 4 backend preflights all clamped tile windows and performs guarded DMA for valid texel rows only, preserving source data, untouched destination texels and padded UIF storage. Other backends fail closed.

The 2026-10-01 Pi 4 proof copied a `(8,8)` `5×5` region between distinct 13×13 images: 25 destination texels changed, 144 stayed unchanged, and all 169 source texels were unchanged. The report checked 338 exact staging words plus 78 staging-padding words, 91 readback-padding words in each full readback, and 160 guard checks. TFU stayed at 2, partial DMA advanced 0→4 and jobs 2→3; the oracle readbacks advanced DMA 4→20→36. A non-edge `(4,4)` `5×5` request returned `-20005` during `vkEndCommandBuffer` before further DMA. Status slots were zero; MMU, OOM and native faults were zero, with one intentional validation fault. The measured trace is `docs/evidence/vulkan-optimal-optimal-edge-tail-pi4-20261001/report.bin`; the PMF SHA-256 is `8594C760D6E3206CFDC5DEAE41DBAAF6C0A770EDDA5FB5A369EBC3AA40ED027F`.

A separate Pi 4 right-edge-only `5×4` proof copied from source `(8,4)` to destination `(8,8)` in distinct 13×13 optimal images. Its full-image oracles matched 20 copied and 149 untouched destination texels, including five immediately below the rectangle; all 169 source texels remained unchanged. The partial copy advanced guarded DMA 0→2 and backend jobs 2→3 while TFU stayed at 2. Both full-image readbacks then advanced DMA 2→18→34. Staging, readback padding and 160 guards passed; all status, MMU, OOM and native-error slots were zero. A nonedge source `(4,4)` request returned `-20005` during recording without another DMA operation. The measured report is `docs/evidence/vulkan-optimal-optimal-right-edge-pi4-20261001/report.bin` (SHA-256 `B8B121A0578237D93DD3D0DB8B7571253A27C8AC3B7958703A22C21B343D9D5B`). This adds no capability claim for other boards.

A separate Pi 4 bottom-edge-only `4×5` proof copied from source `(4,8)` to destination `(8,8)` in distinct 13×13 optimal images. Its full-image oracles matched 20 copied and 149 untouched destination texels, including five immediately right of the rectangle; all 169 source texels remained unchanged. The partial copy advanced guarded DMA 0→2 and backend jobs 2→3 while TFU stayed at 2. Both full-image readbacks then advanced DMA 2→18→34. Staging, readback padding and 160 guards passed; all status, MMU, OOM and native-error slots were zero. A nonedge source `(4,4)` request returned `-20005` during recording without another DMA operation. The measured report is `docs/evidence/vulkan-optimal-optimal-bottom-edge-pi4-20261001/report.bin` (SHA-256 `E52AAB7AD6905E56EDACBD98A89DF2EBA4EC51467D5C39EBCDDB6DE48511F77D`). This adds no capability claim for other boards.

## Pi 4 direct buffer fill proof

The 2026-10-01 Pi 4 run exercised public `vkCmdFillBuffer` with a 16-word fill in a 256-byte transfer-destination buffer. The other 48 words remained unchanged. It used the reported 4,096-byte memory alignment, checked a 1,024-word aligned prefix guard and a 64-word suffix guard, and passed all guards. The accepted fill added one guarded DMA operation and one backend job; TFU, V3D bin/render and display counters were unchanged. An offset-2 request returned `-20001` with one intentional validation fault and no additional DMA. MMU, OOM and native fault counts were zero. The 256-byte report is `docs/evidence/vulkan-buffer-fill-pi4-20261001/report.bin` (SHA-256 `4E3F001899E7B32390484B1D73DD925E1198B8442ACE8DE00BEA89CD66CA50BD`). This is Pi 4 evidence only.

### Exact 256-tile two-call optimal-image upload

A separate Pi 4 RAM proof exercised the existing two-call `vkCmdCopyBufferToImage` path at aggregate budgets 64, 128, 192 and exactly 256 utiles. On a 72×64 optimal image, the maximum run changed 4,096 texels and preserved a 512-texel gap; a TFU-produced baseline first verified all 4,608 logical texels through an independent UIF oracle. The 1,536 padded UIF texels retained their checksum, and 128 image plus 64 source guard words passed. At 256 tiles, guarded DMA advanced 0→256, backend jobs 1→3, and TFU remained at one job after baseline initialization. All four reports pass the strict checker; the full payload took 1.233617 seconds and the monitor run about 1.4 seconds under a 15-second deadman, without a flash. This is Pi 4 evidence only. See `docs/evidence/vulkan-two-partial-optimal-aggregate-pi4-20261001/README.md`.


## Triangle-fan execution and Neon storage - 25 October 2026

TRIANGLE_FAN now has a separate backend capability and Pi 4 primitive mode 6.
The shared validator refuses that topology when the capability is absent.
Neon records n original fan points on capable backends and retains its prior
triangle-list fallback elsewhere. Four-rotation mixed/tight tests match
262,144 combined candidate/fallback GPU bytes, preserve whole-primitive
refusal and retire all objects. A physical no-restoration control is rejected
for 576 wrong bytes; 28 host mutations are rejected. All 245,760 current scene
bytes and 124 widget checks remain exact. Indexed/instanced fan hardware
coverage, native maximum vertex budgets and conformance remain unproven.
Evidence: `../../../docs/evidence/neon-triangle-fan-pi4-20261025/README.md`.


## Neon bulk range preflight - 25 October 2026

Bulk reservations check remaining capacity before multiplying and bulk draws
validate their full span against reserved storage before recording. Physical
Pi 4 before/after evidence records five wrapped-count admissions and four
invalid-draw admissions in the old implementation; the corrected implementation
refuses them without cursor, free-row, fault or buffer changes. Valid exact-
capacity subranges match all 16,384 GPU bytes, with zero final allocations.
The strict oracle rejects 65 corrupted proofs and the old report. Evidence:
`docs/evidence/neon-bulk-range-pi4-20261025/README.md`. Separate family budgets,
maximum native workloads, desktop integration and the broader goal remain open.


## Separate Neon family accounting - 25 October 2026

Default flat4096/262144 and textured2048/98304 record/input-vertex limits
are now enforced independently of configured total commands and actual
emitted storage. All draw families are classified; native path points charge
once, bitmap flat glyphs count native bit rectangles, retained sprite groups
preflight as a whole. Bitmap planning preserves advance/clip/blank semantics.
Begin/Abort/Destroy own ledger resets; the private clear sentinel is uncharged.

Physical tests fill all four logical dimensions, retain the other family,
compare190native glyph/font costs, preserve refusal state/guards, and match
81920 GPU bytes at all rotations plus clear-only output. Seven seeded side-path
refusals and successful recording are separate from actual maximum loads.
All245760 current15-scene bytes and124widget checks remain exact, with blank
flat cells removed from physical vertex counts. Evidence and limits:
`docs/evidence/neon-family-budgets-pi4-20261025/README.md`. Native maximum
path/storage, public-counter ownership, external/grid quota-specific physical
cases, desktop integration and broad Vulkan completion remain open.


## Public renderer state ownership - 25 October 2026

The optional typed state-query/error-writer pair now makes public counters,
clip enable, error and readiness belong to the installed drawing owner.
Vulkan publishes its native-unit ledgers and ancillary counts. Native GPU
internals query hardware readiness independently. Replacement/removal clears
both callbacks; native fallback remains independent, and partial installation
refuses without changing the binding. Frontend errors forward to the owner.

Physical bug1440 before/after evidence checks nine counters before/after submit,
refusal and clip/error semantics, six contract groups, all16384 exact GPU bytes
and zero final allocations. Ninety-three corrupt proofs are rejected. The
complete current15-scene PMF still matches the physical regression and all245760
bytes /124widget checks pass. Evidence:
`docs/evidence/neon-public-state-pi4-20261025/README.md`. Hardware timing/address
accessors, maximum point/storage work, dedicated external/grid quota cases,
desktop integration and the broader completion goal remain outside this claim.


## Full native point staging and fan input - 26 October 2026

The staging boundary now follows the native262144 flat-input vertex limit.
The real Pi4 fan pipeline emits all262144 points; only the final vertices
form the checked rectangle, detecting high-index truncation. All16384 GPU
bytes match the independent oracle; refusal guards and teardown pass, with
38 corrupted proofs rejected. The full current15-scene corpus remains exact
across245760 bytes and124widget checks under the larger variable layout.

Line staging reaches the same boundary, but quad lowering still needs786432
vertices and refuses atomically; line/outline output storage remains open.
The extra staging arrays use3.9375MiB, covered by the linked monitor variable
reservation. Build337 compiles, notinstalled. Evidence:
`docs/evidence/neon-native-points-pi4-20261026/README.md`.

The immediate engine port targets Vulkan on Pi4/Anvil, as the original plan
records; desktop OpenGL is its behavior reference. A separate desktop Vulkan
backend is not established by these proofs. Wider recovery and Vulkan work
remain open; this is a point-boundary result, not full port completion.


## Shared vertex-memory inputs and sixteen-node transforms - 26 October 2026

The Pi4 shared VPM reservation now covers both input and output row counts,
retaining existing varying padding. A twelve-input/six-output compact shader
previously drew blank frames. With unchanged QPU code, larger shared segments
now match all131072 GPU bytes over four rotations. The bounded position planner
accepts sixteen scalar operations, reuses dead index registers for large input
layouts and refuses seventeen operations before publishing a pipeline.

The compiled510-case sizing table, independent instruction/register decoder,
41 damaged-proof refusals and zero-allocation teardown pass. The full current
15 scenes retain245760 bytes and124widget checks. Build338 compiles, notinstalled.
Evidence: `docs/evidence/vertex-shared-vpm-pi4-20261026/README.md`.

Compact32-byte line records work in the isolated public Vulkan proof; production
Neon still uses its prior144-byte lowering. Full native line/outline capacity
and integration remain open, as does the wider high-register stage/mode issue.
No throughput or full engine/Vulkan completion claim follows from this proof.


## Board test ownership - 26 October 2026

Board-specific compositions now belong under each board Tests/Vulkan tree, while portable state fixtures remain in the shared tree. The 61 exact moved paths, caller audit scope, five compiled-image comparisons across four targets, retained failure and corrected physical canvas-spy run are recorded in `docs/evidence/vulkan-board-test-ownership-20261026/`. This does not extend backend hardware coverage.


## Driver ownership - 27 October 2026

Pi4 runtime/emission/transfer/CSD modules belong to RaspberryPi4/Lib/Vulkan; the typed IR lowerer remains shared as vk_ir_v3d42.pbi. Backend composition explicitly includes one implementation and validates its supplied identity. Exact-image/body comparisons, cross-target compile results, actual software-CPU and current fifteen-scene GPU results are in docs/evidence/vulkan-gpu-owner-20261027/. Architecture/provenance publication gates still refuse; this is not conformance or another-board GPU support.


## Shared primitive dispatch - 27 October 2026

The float port now calls shared public Neon drawing wrappers. The Pi4 provider
binds a separate complete native family before Main, preserving fallback after
Vulkan clear/teardown and pre-frame clip writes. The shared 96-assertion contract
passes on actual Pi4; UnoQ is compile-only. Fifteen Vulkan scenes preserve all
245760 current-contract bytes/124 widget checks. Native frames before and after
a real Vulkan scene are byte-identical with expected draw/glyph ledgers and
independent pixel probes. This is dispatch ownership and transition coverage,
not full raster-oracle, application-port or Vulkan completion. Evidence:
`docs/evidence/neon-primitive-dispatch-20261027/`.


## Shared module portability - 27 October 2026

Core Chrome, float/font/UI/sprite/asset/particle adapters now have .pbi owners.
Prepared-native lifecycle selection is an explicit shared integration header;
ordinary lifecycle configuration stays in its existing .pbi binder. The Pi4
hardware backend remains board-owned. All233 implementation bodies are unchanged.
The full Pi4 composition and both GPU proof containers are byte-identical; the
proofs link to their recorded physical scene/native-transition runs rather than
claiming new hardware runs. The actual UnoQ core/file composition compiles with
the absent backend. This does not add an UnoQ GPU or qualify the full application
port. Evidence: `docs/evidence/neon-shared-modules-20261027/`.


Retained control layer (2026-10-27): shared state/input passes89 checks and57
ordered renderer calls on actual Pi4/Anvil354, and compiles for UnoQ. The real
bitmap Vulkan scene passes two65-draw frames,56 interior probes and20224 text
pixels. Fresh whole-frame SHA matches prove the faster poisoned/word-copy path
preserves all8192000 capture bytes; returning time falls13.5s to8.6s. Old parent
handles are rejected after teardown, glyph frame work/faults are zero, Vulkan is
restored and deadman off. No monitor update/reset. Retained TrueType and wider
application acceptance remain open; see docs/NEON_RETAINED_UI.md. These are not
full-engine completion or source-publication claims.

Mixed retained TrueType (2026-10-27): Anvil354/Pi4 now passes two prepared
mixed-face/four-size/Unicode GPU frames,39 setup assertions,65draws each and
720/708vertices. Independent FontTools/MuPDF8x boundary-aware checks pass56
geometry probes and28text runs (6921solid/16929exterior pixels,1channel-unit
tolerance). Current shared controller passes101assertions/57orderedcalls,
including handled callback-mutation refusal without draw truncation. Final
bitmap whole-image equality also passes. Every frame has zero glyph raster/
upload work, clean retirement and restored Vulkan/deadmanoff. A portable full
checksum validation loop is5.9times faster on the539-check workload; this is
not an overall renderer speedup. Shared state/checksum compile for UnoQ; the
full no-device retained canvas composition still refuses missing lifecycle
providers, with no dummy GPU/native implementation. Live retained DSI/application
acceptance and mandatory source publication remain open. Evidence:
docs/evidence/neon-retained-truetype-20261027/.

### Computed sampling coordinates — 28 October 2026

The typed SPIR-V path accepts ordered binary32 vec2 coordinate values, including
arithmetic, reconstruction and constants. Legacy direct-input summaries remain
available only for direct loads; computed graphs retain typed dependencies.
Scalar, vec3, undefined and self-dependent coordinates refuse. The V3D texture
configuration is emitted immediately before the sample request, after any UBO
load used to compute its coordinates. Emitting that configuration in the shader
prologue let an earlier memory request consume it; the first GPU draw failed.

Physical Anvil388 capture44 validates uniform offsets +0.5, -0.5 and zero against
six independently expected red/blue texels, plus 25 API checks and the existing
filter/idle/target/UI and scanout oracles. The initial captures41/43 failed safely
and are retained. CPU captures42 and45 separately proves four coordinate forms through
retained records, typed verification and decoded instructions. These are candidate
payloads; installed388 is unchanged. Full CRT and general Vulkan remain incomplete.


### Fragment dot product — 28 October 2026

OpDot retains two ordered, identically typed binary32 vec2/vec3/vec4 operands
and a scalar result of their component type. The typed verifier rejects shape,
result-type and dominance errors. V3D fragment emission multiplies each lane,
then adds products in lane order without fused contraction. The bounded vertex
position planner does not yet support dot products.

Physical CPU capture47 validates all three widths, a negative case, source
retention after caller-memory destruction, invalid modules and typed mutations.
The decoder checks multiplication operands/destinations, exact FADD encoding and
accumulation order. All105 damaged report/instruction/uniform controls reject.
The first candidate refused vec4 because five registers were requested through
a four-component allocator; products and accumulator now allocate separately.

GPU capture49 validates dot((x,0.5),(0.5,0.25)) for x=+0.5/-0.5, and zero input,
producing coordinate shifts +0.375/-0.125/0.0. Fifteen texel probes distinguish
missing terms and wrong scale from the correct result. Existing filter, target,
idle-scope and scripted UI oracles remain passing. CPU capture47 covers emitted
instructions for all widths; numerical GPU coverage here is vec2. Both are
returning candidates on unchanged Anvil388. Full CRT remains incomplete.

Semantics: https://registry.khronos.org/SPIR-V/specs/unified1/SPIRV.html#OpDot


### Fragment vector scaling — 28 October 2026

OpVectorTimesScalar is retained as a distinct typed operation: its binary32
vec2/vec3/vec4 result matches its vector operand, and the multiplier is the
same scalar component type. The V3D fragment lowerer multiplies each selected
vector register by the one scalar register. Existing componentwise arithmetic
keeps its own lane selection. The bounded vertex-position planner remains
unchanged and does not claim this new operation.

Physical CPU capture50 validates all widths with alternating vector components,
a negative-value case, retained ownership after destroying caller words,
malformed modules and typed operand/dominance mutations. An independent decoder
checks each multiplication's operands, destination, scalar broadcast and uniform
words;131 damaged report/instruction/uniform controls reject.

Physical GPU capture51 composes scaling with dot product and texture sampling:
dot(2*(x,0.5),(0.5,0.25)) produces +0.75/-0.25 for x=+0.5/-0.5;
zero input produces zero. Fifteen expected texels detect omitted scaling and
incorrect lane use. Existing filter, idle, target, UI and full scanout comparisons
pass. CPU/emitted instruction coverage includes all widths; numerical GPU coverage
is vec2. Installed Anvil388 is unchanged. Full CRT remains incomplete.


### Composed CRT curvature — 28 October 2026

The original radial coordinate equation is composed from the shared typed
arithmetic path, including the original 0.015 strength. A zero coefficient and
negative coefficient provide controls; the production Chrome source is unchanged.
The generated fragment uses centered UV, dot(uv,uv), two vector scalings, the
radial addition, and conversion back to texture coordinates before sampling.

Physical Pi4 capture52 returned zero in14.0s on unchanged Anvil388. A64-column
striped texture rendered to256x256 gives18 independently predicted texels at
six positions for +0.015,-0.015,0. The sameX at differentY distinguishes both
squared terms of the radial expression. All25APIchecks and existing filter,
idle,target,UI,parentpixel and fullscanout oracles pass. All71changed API/pixel
records refuse. This proves coordinate curvature, not scanlines, vignette,
outside-bounds black output or the completeCRT effect.

The original vignette uses reversed smoothstep edges(0.8,0.3), which the GLSL
extended-instruction specification leaves undefined/poison. Its intended
center-bright, edge-dark transition will be expressed with ordered edges as
1-smoothstep(0.3,0.8,distance), preserving the cubic interpolation and thresholds.
That path is not yet implemented or qualified.
See https://registry.khronos.org/SPIR-V/specs/unified1/GLSL.std.450.html .


### Sine numerical GPU qualification (28 October 2026)

Physical Pi 4 capture 55 on Anvil 388 returned zero in 14.1 seconds. The typed
fragment path evaluates a mixed vec4 of radians, with independently predicted
RGB output on a mid-gray texture. Eighteen channel samples include zero,
positive/negative extrema, pi boundaries, multiple periods, +/-800 radians,
and nearby extrema. The maximum error against the reference was 0.418 of an
8-bit channel step (allowed one step). This is sampled UNORM output evidence,
not exhaustive binary32 accuracy. All 40 API calls, 45 filter, 142 idle-scope,
164 target, scripted UI, 24511 parent pixels and full scanout comparisons pass.
All 67 damaged GPU report controls reject. The existing rendering is preserved
when the sine input is zero. CPU capture 54 covers all scalar/vector widths.

The original time-dependent scanline expression is not yet composed and the
complete CRT port remains unfinished. Forum 1513 remains open for that work;
installed Anvil 388 is unchanged. Publication still requires architecture-gate
corrections. No vertex-position Sin support is claimed.


### Original scanline composition qualified

Capture 56 on physical Pi 4, Anvil 388, returned zero in 14.1 seconds.
The shader evaluates `sin(uv.y*800-time*10)*.04` and subtracts that scalar
from RGB only. Six normalized image rows at times 0, 0.125 and 12.5 seconds
produce all eighteen expected pixels; alpha remains 255. Maximum channel
error is 0.376 of an 8-bit step. All 25 API calls and baseline filtering,
target, idle, UI and scanout comparisons pass. All 100 damaged report controls
reject. The source image uses its own normalized coordinates rather than an
atlas rectangle. Baseline rendering sets the effect enable to zero.

This closes the missing fragment sine prerequisite (forum 1513). Curvature
and scanlines are qualified separately; the combined CRT pipeline, vignette
and outside-black conditional still require implementation and verification.
Installed monitor unchanged. Source publication remains blocked by the
architecture gate; vertex-position Sin is not claimed.


### Curvature and scanlines composed

Pi 4 capture 57 on Anvil 388 returned zero in 14.2 seconds. The original .015
radial warp feeds both texture coordinates and the vertical coordinate of
`sin(uv.y*800-time*10)*.04`. Alternating gray source columns distinguish warped
sampling from unchanged sampling; six points at three times distinguish the
warped scanline phase. All eighteen pixels match within one UNORM step
(maximum error 0.547), with alpha preserved. All 25 API calls and baseline
filter/target/idle/UI/scanout checks pass; 100 corrupted report controls reject.
The graph fits the existing register/code bounds without bypasses or ID-based
special cases. The production Chrome shader is unchanged. Vignette and
outside-black behavior remain absent; this is not the complete CRT port.


### Fragment Distance qualified on Pi 4

GLSL.std.450 Distance (67) retains two matching binary32 scalar or vector
operands and a scalar component result. Import identity, type, arity and
dominance checks precede lowering. The fragment backend subtracts components,
squares and sums them, then computes reciprocal of reciprocal square root,
with explicit SFU dependency spacing. The vertex planner is unchanged.

CPU capture 58 on Anvil 388 covers scalar through vec4, eight malformed calls,
retained semantics and emitted register/uniform operands. GPU capture 59
returned zero in 14.0 seconds: six vectors include zero distance, signs and
changes confined to the last two components. Eighteen RGB channel observations
match independent Euclidean-distance predictions within one UNORM step;
maximum error is 0.380 step and alpha stays 255. All 40 API results and existing
filter, target, idle, UI, parent-pixel and scanout comparisons pass. There are
149 rejected CPU and 67 rejected GPU report corruption controls.

This is sampled display-output evidence, not exhaustive binary32 accuracy.
Cores, fonts and Vulkan returned healthy, timeouts zero and watchdog off.
Installed Anvil 388 is unchanged. SmoothStep, the complete vignette and
outside-black behavior remain; the overall Neon work is still open. Source
publication remains subject to the architecture gate.


### Fragment SmoothStep qualified on Pi 4

GLSL.std.450 SmoothStep (49) now retains edge0, edge1 and x, verifies matching
binary32 scalar/vector types, and lowers the clamped cubic interpolation per
component. The vertex planner is unchanged. Ordered edges are required for
defined results; the intended Neon fade will use one minus SmoothStep(.3,.8,x).

CPU capture 61 on Anvil 388 covers scalar through vec4, eight malformed calls,
typed arity/dominance refusals and decoded instructions. The first fixture
(capture 60) did not consume results for widths below four; dead-code removal
correctly skipped those operations. The corrected fixture consumes each result.
Its initial host check also assumed sequential constant-register placement and
separate FMin/FMax decode names; the recorded bytes passed after these checking
assumptions were corrected, without changing or rerunning the payload.
All 235 corrupted CPU report/register/uniform controls reject.

GPU capture 62 returned zero in 14.2 seconds. Six mixed input vectors exercise
both endpoints, outside values and interior interpolation. All eighteen RGB
channels agree with independent predictions within one UNORM step (maximum
error 0.440); alpha remains 255. All 40 API results and existing filtering,
target, idle, UI, parent-pixel and full scanout checks pass. All 67 damaged GPU
report controls reject. This is sampled numeric output, not exhaustive binary32
verification. Cores/fonts/Vulkan returned healthy, timeouts zero and watchdog
off. Installed Anvil 388 is unchanged. The complete vignette composition and
outside-black behavior remain; source publication awaits architecture checks.


### Fragment register reuse candidate — rendering regression remains

The full curvature/scanline/vignette graph exhausted the monotonic allocator
at Distance result 76 (Pi capture 63, range error -23405 at allocation stage4).
A general free-register allocator now reclaims dead values and scratch at SSA
operation boundaries, protects future operands and aliases, keeps constants
and deferred output, and reserves fixed resource registers. CPU capture65
passes25 focused alias/lifetime/exhaustion checks;53 damaged controls reject.
The graph passes pipeline creation with the candidate, but capture64 fails
cross-target image checks55/57: expected red/green both read opaque black.
This candidate is NOT qualified; the composed vignette and forum1516 remain
open. No hardware bound increase, source-ID exception or monitor installation.
All runs returned healthy on Anvil388, timeouts0 and watchdog off.


### Fragment reuse and composed vignette qualified

Capture66 traced the black output to Dot writing first+lanes rather than its
allocated accumulator, overwriting cached constant1.0 in RF21. Dot now uses
the returned register. Reclamation also retains cached input maps for later
loads, avoiding another varying FIFO read. CPU69 passes36 lifetime, alias,
input-cache, noncontiguous-accumulator and refusal checks;78 damaged controls
reject. GPU70 returns zero13.2s with all18 composed curvature/scanline/vignette
pixels matching within1UNORMstep (maxerror0.486),25API calls and the existing
filter/target/idle/UI/parent-pixel/scanout checks passing.125 damaged GPU
controls reject. Captured code944bytes,24uniformwords,39registers; Dot uses
RF24 while cachedRF21 survives. The trace check rejects the broken capture66.
No hardware limit change or shader-ID exception. Earlier candidate warnings
above are superseded by this qualification. Installed388 unchanged and healthy;
timeouts0, watchdog off. Outside-black behavior and full engine integration
remain; source publication still awaits architecture checks.


### Boolean IR validation — 29 October 2026

The target-neutral IR now represents logical scalar/vector types, true/false
constants, ordered binary32 less/greater comparisons, logical OR and selection
of represented scalar/vector float32, int32 and Boolean values. The verifier
checks exact operand types, result/condition shape, dominance, constant encoding,
and the pre-1.4 per-component selection restriction.

Physical Pi 4 CPU capture 72 passes 68 positive/refusal checks across widths
1–4; this validates the shared verifier, not GPU comparison execution. The
SPIR-V parser and V3D lowerer still refuse these operations pending integration.
The outside-border regression (capture 71) therefore remains failing: 12 corner
samples are gray instead of opaque black, while all six interior samples pass.
Neither result establishes complete Neon application integration.


### Boolean SPIR-V retention — 29 October 2026

The typed parser path now validates and retains Boolean types/constants,
ordered float less/greater comparisons, logical OR, and scalar/vector selection.
The adapter maps each operation and its original operand order into shared IR.
Physical CPU capture 73 passes 91 checks across widths 1–4, including malformed
arity, types, IDs, use after return, SPIR-V selection-version rules and copied
IR remaining valid after a failed parse. The legacy plan path still refuses
Boolean modules. GPU emission remains unimplemented; the outside-border
regression is still failing and the full Neon port remains incomplete.


### Boolean GPU emission and outside border qualified — 29 October 2026

The fragment lowerer emits ordered less/greater comparisons, logical OR and
integer-move selection. GPU capture 74 passes 18 RGB checks including signed
zero, both infinities and positive/negative quiet and signaling NaNs. Capture
76 passes 18 more channels at exact 0/1 bounds and adjacent values. Each report
checker rejects 29 damaged controls. This is sampled fragment verification;
vertex logical operations and arbitrary structured control flow remain outside
this qualification.

The composed curvature, scanline, vignette and opaque outside-border shader
passes GPU capture 75: all 12 outside samples are black and six interior samples
match within one UNORM step across three times. All 77 damaged controls reject.
The 1160-byte program uses 24 uniform words and 39 registers. Code slots expand
from 1 KiB to 2 KiB, coordinated with scratch arrays and shader-record offsets
inside the same 8 KiB pipeline allocation; hardware register limits are unchanged.
All three runs return normally with cores, fonts and Vulkan healthy, zero
display timeouts and watchdog off. Installed Anvil 388 remains unchanged.

The original outside-border regression now passes in the generated shader
fixture. Production Chrome and full Neon engine integration remain incomplete;
this does not close the overall application topic. Source publication remains
blocked by architecture findings.


### Optional public CRT draw path — 29 October 2026

`neon_vk_retro.pbi`, included after Chrome, supplies `NeonVkChromeRetroPrepare`
and `NeonVkChromeRetroDrawId`. Preparation creates a separate pipeline while
idle. A draw samples the complete image, uses its own push constants for time
and effect parameters, and restores the ordinary pipeline. Chrome teardown
owns the optional pipeline. Ordinary images keep the existing shader. The
standard and optional paths share pipeline construction.

Physical Pi 4 capture 80 passes all twelve outside-black samples and six
interior samples across three times, plus the existing filtering, target,
parent restoration and UI checks. The checker rejects 77 damaged controls.
The initial wrapper selected the older fixture (capture 77); after that was
corrected, captures 78/79 exposed an obsolete unread UBO declaration in the
new shader. Removing that declaration produced capture 80. These earlier
runs are failures, not qualification of the effect API. All returned with
healthy cores/fonts/Vulkan, zero display timeouts and watchdog off on unchanged
Anvil 388.

Canvas-level effect selection, warped input mapping, mixed timed effect draws
within one frame and complete engine presentation remain unqualified. This is
not completion of the Neon application port. Architecture findings continue
to block source publication.


### Mixed timed CRT and ordinary draws â€” 29 October 2026

Physical Pi 4 capture 81 records two 256x256 CRT draws at times 0 and .125,
then an ordinary striped image and a red box, all in one frame. Twelve CRT
samples pass the independent curvature/scanline/vignette/border oracle;
three ordinary pixels match exactly. This checks per-draw time snapshots
and restoration of the ordinary pipeline. All 18 API results and existing
filtering, target restoration and UI checks pass; 65 damaged controls reject.
The payload returns zero in 14.2 seconds with healthy cores/fonts/Vulkan,
zero display timeouts and watchdog off. Installed Anvil 388 is unchanged.
Canvas-level effect selection and curved input mapping remain incomplete.


### Canvas CRT composition and curved pointer coordinates — 29 October 2026

The optional `neon_vk_canvas_retro.pbi` interface prepares and draws a canvas
with the existing aspect-fit viewport and checks owner state, completed content,
target generation and sampled-image generation. It also exposes curved pointer
mapping. The shared `neon_canvas_retro.pbi` helper follows the shader's .015
radial mapping using bounded Q24 intermediates and returns Q16 canvas coordinates.
Letterbox and opaque-border points preserve the output and return outside.

Physical CPU capture 82 passes sixteen center, interior, border, letterbox and
maximum-8192-size cases against a separate continuous-coordinate oracle, within
1/1024 canvas pixel. The checker rejects 69 damaged controls. This qualifies the
shared arithmetic on these samples, not interactive clicks or every refusal path.

GPU capture 84 uses the public canvas preparation/draw interface at a 600x600
aspect-fit size inside an 800x600 target. All twelve outside and six interior
samples pass across three times, along with 29 API results and the surrounding
filter/target/UI checks; 77 damaged controls reject. Capture 83 correctly refused
the fixture's attempt to retarget during an active frame. The corrected fixture
selects its temporary target while idle and restores the parent afterward.
An earlier compile-only report layout overlapped one result slot with pixels;
that layout was corrected before upload and was never run.

Both successful proofs return on unchanged Anvil 388 with healthy cores/fonts/
Vulkan, zero display timeouts and watchdog off. Interactive curved hit-testing,
canvas-wrapper mapping refusals and full engine presentation remain. Source
publication remains blocked by architecture findings.


### CRT canvas state contract qualified — 29 October 2026

Physical Pi 4 capture 85 passes 24 checks for the public canvas CRT interface:
missing content and closed owners, mapping the center, preserving output for
letterbox points and stale images, null/misaligned/overlapping outputs, malformed
viewport state, drawing before preparation, preparation during an active frame,
and nonfinite time rejection. Stale-image cases deliberately perturb and restore
the fixture's generation field. Valid aspect-fit drawing still passes afterward.
The host checker rejects 51 altered trace header/result fields.

The initial host check incorrectly required unwritten trace padding to be zero.
Only the 24-byte header and 24 result pairs are owned by this fixture; the checker
now validates those fields exactly, with the initial failed check preserved.
The payload itself returned zero in 14.4 seconds. All normal rendering checks,
cores/fonts/Vulkan, zero display timeouts and watchdog-off checks passed on
unchanged Anvil 388. This does not prove interactive event integration: the
existing canvas event adapter still maps pointers without the CRT curve.


### Curved canvas widget integration, 29 October 2026

Anvil 388 on physical Pi 4 passes the existing text-field interaction sequence
with both CRT presentation and curved pointer mapping enabled: 297 checks over
13 frames, ending with ZA, one submission and cleared focus. The completed
4,096,000-byte attachment equals physical DSI scanout. Captured pixels match
curvature/scanline/vignette expectations. All 301 damaged report controls reject.
This uses scripted normalized events; physical keyboard/pointer actuation is
not claimed. First frame including pipeline preparation is 1061 ms; subsequent
frames are 140–143 ms. Smooth interactive animation remains unqualified.
Fixture: RaspberryPi4/Tests/Vulkan/neon_canvas_keyboard_retro.pbi.
Checker: tools/neon_canvas_keyboard_retro_check.py.


### Aligned shader writes, 29 October 2026

The V3D shader writer uses native 32-bit stores for aligned little-endian words,
retaining byte stores for unaligned packed fields. Physical Pi 4 paired runs
pass all 297 curved-widget checks and full scanout comparison. Steady canvas
preparation measured 9.03 to 8.03 ms; whole-frame means 141.88 to 140.98 ms.
This modest improvement does not establish smooth interactive animation.
Cache maintenance and display transfers remain dominant. Evidence captures91/92.
