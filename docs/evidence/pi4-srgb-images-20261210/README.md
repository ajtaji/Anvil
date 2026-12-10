# Vulkan sRGB images on Raspberry Pi 4

The driver supports optimal 2D sampled images and transfers for
R8G8B8A8_SRGB, B8G8R8A8_SRGB and A8B8G8R8_SRGB_PACK32.
Native V3D texture state decodes RGB before filtering. Alpha stays
linear. Buffer and image copies preserve the stored bytes, including
size-compatible copies with linear-color formats. Blits and transfer
clears encode the destination RGB from linear light.
[Vulkan blit rules](https://docs.vulkan.org/refpages/latest/refpages/source/vkCmdBlitImage.html)
Ã‚Â· [Vulkan clear values](https://docs.vulkan.org/spec/latest/chapters/clears.html#clears-values)

Capture 370 checked 3,840 rendered pixels using all three formats with
nearest and linear samplers. The linear test samples across two
distinct texels in mip 2 on array layer 1. Six additional blits to
linear RGBA8 checked 1,536 pixels. The fixture also compared raw
copy and clear bytes and verified transfer-buffer guards.
[Graphics and source blits](physical-graphics.txt)

Capture 371 checked 26,520 destination texels across six reversed
partial blits. The fixture checked exact output for nearest filtering
and transfer clears and used a two-code tolerance for linear filtering.
Both mip 0 and mip 2 exercise more than one row batch. Row padding
and outer guard bytes stayed intact. [Destination blits](physical-blit.txt)

The signed diagnostic in captures 370 and 371 measured 2,131,348
bytes with SHA-256
df91641e4f94fa0487ade2502a37f2332650bfaa2cb66975d36e0aa1f863a4d5.
The runner uses a separate leased board session for each test program.
[Fixture and board runner](proof-sources.zip)

Capture 372 checked the shared staging stride with 4,060 texels in an
R8_UNORM destination. The corrected staging index keeps the
existing two-byte working representation for R8. It gives the
same four-byte staging step for sRGB as captures 370 and 371.
[R8 stride proof](physical-r8-stride.txt)

The signed build 583 host image, boot-card readback and running memory
matched. [Verification](build-583-verification.txt) · [Live map](build-583-map.txt)

sRGB color attachment and blending remain open for all three formats.
The last full pinned query result remains 145/190 on build 579.
