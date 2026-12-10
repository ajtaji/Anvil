# Vulkan sRGB attachments on Raspberry Pi 4

R8G8B8A8_SRGB, B8G8R8A8_SRGB and A8B8G8R8_SRGB_PACK32 support
single-sample optimal 2D color attachments. V3D decodes the stored
RGB into half-float tiles, blends in linear light and encodes RGB
on store. The existing four-component half-float fragment write
serves all three formats. Clears encode directly into the image
format. Ordered clears preserve previously rendered pixels
outside the rectangle.

| Capture | Physical result |
| --- | --- |
| 373 | The pixel fixture checked 1,881 texels and buffer guards across all three formats. It exercised a render-pass clear, ordered clears before and after a draw, linear-light source-over with independent alpha, attachment load, a red-only write mask and tile stores. [Pixel proof](physical-pixels.txt) |
| 374 | The three previously failing format-property queries passed in the pinned CTS 1.0.2.6. [Log](physical-format-query.txt) Â· [QPA](cts-format-query.qpa.gz) |
| 375 | The upstream CTS 1.1.3.0 R8G8B8A8_SRGB blend case matched the reference image with four pipelines and one completed bin and render. The CTS ran one selected case. The pixel fixture covers BGRA and the packed alias. [Log](physical-blend.txt) Â· [QPA](cts-blend.qpa.gz) |

The signed diagnostic measured 2,132,188 bytes with SHA-256
6326c1f9f2a0efef2f10ebf1bced150b7c6850f9aaa0481e402c96423879f548.
Build it from RaspberryPi4/Examples/Diagnostics/vulkanCtsQueries.pi4
as a returning service payload at 00A00000 with stack 04F00000.
Each test mode needs a separate leased session.
[Proof sources and board runner](proof-sources.zip)

The signed build 584 host image, boot-card readback and running memory
matched. [Verification](build-584-verification.txt) · [Live map](build-584-map.txt)

The last complete pinned query run remains 145/190 on build 579.
The three new format passes are from the targeted run on this change.
