# Pi 4 Vulkan subtexel precision

The device reports four bits of subtexel precision on BCM2711.
The Vulkan proof uploaded a BGRA8 region where red and green change
between neighbors along different axes. Sampling the center between texels
returned red 128 and green 128. Shifting the coordinates by 1/32 texel in
opposing directions returned red 135 and green 120. Each capture verified
512 framebuffer pixels and 16 guard words.

Capture 212 measured the behavior on build 560. Capture 213 repeated it
with the four-bit limit enabled. [Baseline](build-560-baseline.txt),
[candidate](candidate-results.txt)

Capture 214 dropped the `subTexelPrecisionBits` diagnostic from the pinned
Vulkan CTS 1.0.2.6 device-properties case. The other 45 failed limits
remained. [CTS log](candidate-device-properties.qpa.gz)

The [signed build 561 record](build-561-verification.txt) matches the host,
boot-card and running image hashes. The [live map](build-561-map.txt)
reserves the firmware device tree. Captures 215 and 216 repeated the
[texture filtering](build-561-subtexel-results.txt) and
[raster edge](build-561-subpixel-results.txt) proofs after reboot.

Capture 217 repeated the [190 pinned query cases](build-561-pinned-queries.qpa.gz).
The same 139 cases passed and 51 failed. The device-properties case retains
[45 limit diagnostics](build-561-query-limits.txt). The dispatch inventory
passed 295 mutation and lookup checks. The core ABI audit passed 37 checks.
The layering findings matched build 560.

The Windows host fixture is `work/physical/dec10-vulkan-subtexel-proof.c`.
Use suite `texture-subtexel` of
`work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`, with mode `limits`
to verify the public property as well as the sampled pixels. Signed RAM
endpoint `outputs/dec10-vulkan-texture-subtexel-limit.img.pmf` has SHA-256
`ff2cde863d0fa08dd761158a93954a0e2d59b828fa450bbbb111b136fd8e80bd`.
