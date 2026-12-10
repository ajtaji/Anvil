# Vulkan GENERAL uploads and transfer-only mip chains on Raspberry Pi 4

Single-level optimal buffer uploads accept GENERAL. Command recording
checks that the named layout agrees with the tracked subresource.
The optimal 2D mip planner accepts transfer-only image usage for its
supported formats. Image creation and the format query share that rule.
[Vulkan buffer-to-image command reference](https://docs.vulkan.org/refpages/latest/refpages/source/vkCmdCopyBufferToImage.html)
[Vulkan image format properties](https://docs.vulkan.org/refpages/latest/refpages/source/VkImageFormatProperties.html)

Capture 367 confirmed that a GENERAL upload and readback round-tripped
a 75×43 single-level optimal RGBA8 image. Recording rejected a layout
that disagreed with an earlier barrier. Transfer-only RGBA8, BGRA8,
R32_SFLOAT, E5B9G9R9 and B10G11R11 images all preserved distinct
words in levels 0 and 2. Across six round trips the proof compared
20,250 texels and all padded rows and guard bytes. Fifteen format
queries reported thirteen mip levels for transfer source, transfer
destination and combined transfer use. [Physical log](physical-transfer-proof.txt)

The [fixture and runner](proof-sources.zip) exercise the public Vulkan
commands. Compile the fixture against the pinned Vulkan headers and
link the transport built from tools/vulkan_cts_query_transport.c.
The runner uses tools/board_run.py after the board lease and live-map check.

The signed returning payload measured 2,120,396 bytes with SHA-256
268fcaa48dd50993e971cc11e6c285b4a4d0ca843d6fa7b679e0c0b513ce6279.

The build 580 host image, boot-card readback and live memory matched.
[Verification](build-580-verification.txt) · [Live map](build-580-map.txt)
