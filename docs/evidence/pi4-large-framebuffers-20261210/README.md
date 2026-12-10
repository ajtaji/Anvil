# Pi 4 Vulkan 4096-pixel framebuffers

The Pi 4 driver uses Vulkan-owned tile buffers, overflow storage and
control lists when an attachment exceeds the display's capacity.
The 4096×4096 image and framebuffer limits use native V3D rendering.
Four-sample targets store a 2×2 sample footprint per pixel in UIF
storage. The storage planner handles physical extents up to 8192×8192
and the sampler retains its separate logical image limit.
[Vulkan core limits](https://docs.vulkan.org/spec/latest/chapters/limits.html)

The proof draws near the far edge through static and dynamic viewports.
Each pair compares 512 pixels and 16 guard words. The four-sample wide
and tall tests resolve the entire target in the draw command buffer.
The four-sample square uses a 256 MiB attachment in a 280 MiB diagnostic
heap. It renders the full target and resolves a far-corner region through
the CSD path in the same command buffer. The resident console heap is 64 MiB.

| Capture | Target | Hardware evidence |
| --- | --- | --- |
| 220 | 4096×16, 1× | [Wide draw](wide-1x.txt) |
| 221 | 16×4096, 1× | [Tall draw](tall-1x.txt) |
| 226 | 4096×16, 4× | [Wide draw and resolve](ordered-wide-msaa.txt) |
| 227 | 16×4096, 4× | [Tall draw and resolve](ordered-tall-msaa.txt) |
| 228 | 4096×4096, 1× | [Square draw](ordered-square-1x.txt) |
| 229 | 4096×4096, 4× | [Square draw and partial resolve](ordered-square-msaa.txt) |
| 230 | 4096×16, 1× | [Packed D24/S8 depth rejection](wide-depth-1x.txt) |
| 231 | 16×4096, 4× | [Packed D24/S8 depth rejection](tall-depth-4x.txt) |
| 232 | 4096-texel 1D image | [Linear RGBA8 upload and readback](1d-linear.txt) |
| 233 | 4096-texel 1D image | [Optimal BGRA8 upload and readback](1d-optimal.txt) |
| 235 | 4096×16, 4× | [Red clear and resolve](ordered-clear-4x.txt) |

Captures 222 and 223 hit the existing transfer-only rule when draw and
resolve commands shared a command buffer. The queue now admits blits and
explicit resolves after the render pass on backends with ordered render
transfers. Captures 226, 227, 229 and 235 exercise that admission path.

Capture 234 repeated the [190 pinned query cases](candidate-pinned-queries.qpa.gz).
The one-dimensional and two-dimensional image limit diagnostics and
the framebuffer width and height diagnostics cleared. The same 139
cases passed and 51 failed.

The [build 562 verification](build-562-verification.txt) records matching
host, boot-card and running image hashes. Its [live map](build-562-map.txt)
reserves the firmware device tree. Captures 236 and 237 repeated the
[four-sample square](build-562-square-4x.txt) and
[large sampled texture](build-562-texture-results.txt) checks after reboot.
Captures 238 and 239 passed both stock
[four-sample color](build-562-color-4x.qpa.gz) cases and all three
[four-sample depth and stencil](build-562-depth-4x.qpa.gz) cases.

Capture 240 repeated the [pinned queries](build-562-pinned-queries.qpa.gz)
with the same 139 passes, 51 failed cases and
[41 remaining device-limit diagnostics](build-562-query-limits.txt).
The dispatch inventory passed 295 checks. The core ABI inventory passed
37 checks. The layering findings match build 561.

The signed axis endpoint is `dec10-vulkan-large-framebuffer-ordered.img.pmf`
with SHA-256 `0dc13f6340982be579bf51bcdac040eaa8a61709296a9062f797f31345323e4c`.
The square endpoint is `dec10-vulkan-large-framebuffer-ordered-square.img.pmf`
with SHA-256 `188f255d78732ddeae6726d5d3ad887c548156461db62a0db6e9971b5ff91c19`.
The diagnostic heap occupies 1C000000–2D7FFFFF inside payload window 2.
The Windows bench fixtures and suite runner are in `work/physical`.
