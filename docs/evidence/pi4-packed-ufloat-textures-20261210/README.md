# Pi 4 Vulkan packed floating-point textures

The Pi 4 accepts optimal two-dimensional images in
`VK_FORMAT_E5B9G9R9_UFLOAT_PACK32` and
`VK_FORMAT_B10G11R11_UFLOAT_PACK32`. Raw transfers retain the stored words,
V3D texture descriptors select the packed decoder, and the existing
floating-point blit program clamps the values for UNORM destinations.
[Vulkan format definitions](https://docs.vulkan.org/spec/latest/chapters/formats.html),
[V3D packet definitions](https://raw.githubusercontent.com/chaotic-cx/mesa-mirror/main/src/broadcom/cle/v3d_packet.xml)

Captures 241 and 242 verified 16 packed upload/readback words, two
bilinear samples across 512 rendered pixels, an HDR clear and conversion
to RGBA8. The sampled results included opaque alpha. The blit clamped
the clear's red value of 2.0 to 255 and retained green 128 and blue 64.
[RGB9E5](rgb9-candidate.txt), [R11G11B10F](r11-candidate.txt)

Captures 244 and 245 checked the exponent carry, a large input and
small mantissa handling with exact packed clear readbacks.
[RGB9E5 rounding](rgb9-clear-rounding.txt), [R11G11B10F rounding](r11-clear-rounding.txt)

Capture 243 passed 140 of the [190 pinned format and device queries](candidate-pinned-queries.qpa.gz),
up from 139. RGB9E5 changed from Fail to Pass. The R11G11B10F case
retains the uniform texel-buffer feature diagnostic.

Capture 246 passed all four stock [Vulkan CTS 1.1.3.0 blit cases](candidate-blit-cts.qpa.gz).
The cases covered nearest and linear filtering into RGBA8 across 76
blit regions. Capture 247 reported NotSupported for all four stock
[texture-filtering cases](candidate-filter-cts.qpa.gz) because the CTS
requires more mip levels than Anvil currently exposes.

The [build 563 verification](build-563-verification.txt) records matching
host, boot-card and running hashes. The [live map](build-563-map.txt)
reserves the firmware device tree. Captures 248 and 249 repeated the
[RGB9E5](build-563-rgb9.txt) and [R11G11B10F](build-563-r11.txt) proofs
after reboot. Capture 250 passed all four stock
[R32_SFLOAT blit cases](build-563-r32-blit-cts.qpa.gz). Capture 251
repeated the [existing large BGRA8 texture test](build-563-bgra-texture.txt).

Capture 252 repeated [140 passes and 50 failures](build-563-pinned-queries.qpa.gz)
across the 190 pinned queries. The device-properties case retains 41
limit diagnostics. The pinned dispatch and ABI gates passed 295 and 37
checks. The layering findings match build 562.

The Windows host proof is `work/physical/dec10-vulkan-packed-ufloat-proof.c`.
Run it with suite `packed-ufloat` and mode `rgb9` or `r11`. The optional
`rounding` argument adds three arithmetic checks. The signed RAM endpoint
`dec10-vulkan-packed-ufloat-candidate.img.pmf` has SHA-256
`33d8b2764065a368b3c5db939466f375a15c8066f03d3df07ff2967e14cda450`.
