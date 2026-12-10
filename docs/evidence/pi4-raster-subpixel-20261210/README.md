# Pi 4 Vulkan raster subpixel precision

The driver reports four bits of raster subpixel precision on BCM2711.
Static and dynamic viewport draws moved the left and top triangle edges
between 1/32 pixel below and 1/32 pixel above the sample centers.
Each run verified 512 framebuffer pixels and 16 guard words. Capture 206
verified the existing behavior on build 559. Capture 207 repeated it with
the reported limit set to four bits.
[Baseline](build-559-baseline.txt), [candidate](candidate-results.txt)

The pinned Vulkan CTS 1.0.2.6 device-properties case in capture 208 dropped
the `subPixelPrecisionBits` diagnostic. All of its other 46 failed limit
checks remained. [CTS log](candidate-device-properties.qpa.gz)

The [signed build 560 record](build-560-verification.txt) matched host,
boot-card and running image hashes. The [live map](build-560-map.txt)
reserved the firmware device tree. Capture 209 repeated the
[raster and query proof](build-560-subpixel-results.txt) after reboot.
Capture 210 passed all three stock [4× depth/stencil cases](build-560-depth-stencil-4x.qpa.gz).

Capture 211 repeated the [190 pinned query cases](build-560-pinned-queries.qpa.gz).
The same 139 passed and 51 failed. The device-properties case retains
[46 limit diagnostics](build-560-query-limits.txt). The pinned dispatch
inventory passed 295 mutation and lookup checks, and the ABI audit passed
37 checks. The layering findings matched build 559.

The Windows bench host fixture is
`work/physical/dec10-vulkan-raster-subpixel-proof.c`, run with the
`raster-subpixel` suite of
`work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`. Mode `limits`
asserts the reported capability in addition to coverage. The signed RAM
endpoint `outputs/dec10-vulkan-raster-subpixel-limit.img.pmf` has SHA-256
`86b56df529760639d1b86445eacddacb33e0990e599adde52ab026e85d7e3470`.
