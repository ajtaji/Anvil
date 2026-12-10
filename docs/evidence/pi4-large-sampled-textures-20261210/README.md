# Pi 4 Vulkan large sampled textures

Vulkan image-format queries, image creation and the Pi 4 texture planner
share the extent calculation for sampled images. Optimal sampled images
with transfer source and destination usage report 4096Ã—4096. Adding color
attachment usage limits the result to 1280Ã—1280. The device-wide image
extent and framebuffer limits remain 1280.

Whole-image color clears beyond the display geometry use Vulkan-owned V3D
tile buffers. The public Vulkan proof clears an optimal BGRA8 texture,
uploads 16 texels near its far edges, samples the clear and uploaded colors
into a small framebuffer, and then reads the uploaded region directly. Each
case checks 512 sampled pixels, 16 guards, 16 uploaded texels and 248
untouched readback words. The board recorded three bin and three render
completions in each case.

| Capture | Image extent | Evidence |
| --- | --- | --- |
| 200 | 16Ã—4096 | [Tall test](tall-results.txt) |
| 201 | 4096Ã—4096 | [Square test](square-results.txt) |
| 202 | 4096Ã—16 | [Wide test after the build 559 reboot](wide-results.txt) |

The 4096Ã—4096 image itself occupies 64 MiB. The returning square diagnostic
uses an 80 MiB heap in payload window 2 to leave room for command buffers
and scratch allocations. The regular resident console heap is 64 MiB.
The wide and tall checks used the standard diagnostic heap.

The [signed build 559 record](build-559-verification.txt) matches the
host, boot-card and running image hashes. Its [live map](build-559-map.txt)
reserves the firmware device tree at 2EFF1000â€“2EFFFFFF.

Capture 203 passed all three stock CTS 1.1.3.0
[four-sample depth and stencil cases](depth-stencil-4x.qpa.gz). Capture 204
passed both stock [four-sample color raster cases](color-raster-4x.qpa.gz).
Capture 205 repeated all [190 pinned CTS 1.0.2.6 query cases](pinned-queries.qpa.gz).
The same 139 passed and 51 failed as on build 558, including the same
50 format cases and [47 device-limit diagnostics](pinned-query-limits.txt).

The pinned registry dispatch inventory passed 295 mutation and lookup
checks. The separate core ABI audit passed 37 checks. The layering check
reported the same findings as build 558.

The Windows bench workspace contains the host fixture
`work/physical/dec10-vulkan-large-texture-readback-proof.c`, the driver
`work/physical/dec09-vulkan-msaa-depth-transfer-suite.py` and the square
payload source `work/physical/dec10-vulkan-large-texture-square-endpoint.pi4`.
The standard signed RAM endpoint is
`outputs/dec10-vulkan-large-texture-cts-final.img.pmf` with SHA-256
`ad8f5ae5373498e84fee0bf7de852db58fa2f421080c78879a36716eeca206c0`.
The square endpoint is `outputs/dec10-vulkan-square-texture-api.img.pmf`
with SHA-256
`f6f9405ed4e13af3c2509b4595f41da3fc6805cd71542299a496dd44370cc501`.
