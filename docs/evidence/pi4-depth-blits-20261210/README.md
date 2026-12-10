# Pi 4 nearest depth and stencil blits

Anvil now blits D16_UNORM, X8_D24_UNORM_PACK32 and D24_UNORM_S8_UINT
between matching single-sample formats with nearest filtering.
The Pi stores these images as raster rows. The backend maps destination
texel centers with integer arithmetic and copies the selected depth or
stencil bits. The shared recorder validates matching formats, aspects,
image usage and transfer layouts. The recording pool and CTS transport
now accept up to 64 operations or transfer regions.

| Capture | Physical result |
| --- | --- |
| 289 | All four stock D16 CTS 1.1.3.0 layout pairs passed. [QPA](candidate-d16-cts.qpa.gz) |
| 290 | All four stock X8_D24 layout pairs passed. [QPA](candidate-x8d24-cts.qpa.gz) |
| 291 | The first D24/S8 attempt reached the prior 32-region transport limit before recording the blit. |
| 292 | A D16 render pass stored two depth values, then the same command buffer blitted into a linear destination. [Log](candidate-d16-after-render.txt) |
| 293 | The matching D24/S8 proof checked depth-only, stencil-only and combined blits into an optimal destination. [Log](candidate-d24s8-after-render.txt) |

Both render-store proofs checked 1,024 source and destination pixels,
including reversed offsets, a degenerate source at the far edge, and
unmodified destination pixels. D16 checked 14,336 readback guard bytes.
D24/S8 checked 11,264 guard bytes and preservation of the other aspect.

The [proof sources](proof-sources.zip) include the two host programs
and the stock case lists. The runner is
`work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`. Use
`depth-blit-cts` with the format name, `depth-blit-proof` with
`d16` or `d24s8`, or `depth-blit-before-render-proof` with
`d16` or `stencil`.

## Build 569

Capture 294 passed all four [stock D24/S8 layout pairs](build-569-d24s8-cts.qpa.gz).
The Pi processed 168 regions across the four blits. [Runner](build-569-d24s8-cts.txt) Captures 295 and 296
verified the opposite ordering, with a nearest blit before a render pass
that loaded and tested the destination depth or stencil. Each fixture
checked 1,024 color pixels and 16 guards over two phases.
[D16](build-569-d16-before-render.txt) and [D24/S8 stencil](build-569-stencil-before-render.txt).

The signed returning endpoint is
`outputs/dec10-vulkan-depth-blit-569-endpoint.img.pmf` with SHA-256
`6b151ea8bc8470fd712406462ec0605408d5a56ed301972ddc4b3396420e9987`.
The dispatch inventory passed 295 checks and the core ABI inventory
passed 37. The layering findings matched build 567.

The 7,379,984-byte signed host image, boot-card readback and running
monitor matched. The map retains staging at `00A00000`, Vulkan heap
`18000000..1BFFFFFF`, and firmware device tree `2EFF1000..2EFFFFFF`.
[Boot verification](build-569-verification.txt) and [map](build-569-map.txt).

Capture 297 repeated the packed render-store proof after reboot and
verified a [nonoverlapping same-image blit](build-569-d24s8-self-blit.txt).
It checked every depth and stencil value across 512 pixels after the
self-blit in GENERAL layout.

Capture 298 repeated the [pinned CTS 1.0.2.6 queries](build-569-pinned-queries.qpa.gz).
The result remains 140 passes and 50 failures with the same 38 device-limit
diagnostics. The D16 optimal-tiling format query now accepts
`VK_FORMAT_FEATURE_BLIT_SRC_BIT` and still requires sampled-image support.

Captures 299 and 300 repeated all eight stock layout pairs for
[D16](build-569-d16-cts.qpa.gz) and [X8_D24](build-569-x8d24-cts.qpa.gz)
on the final endpoint after reboot.
