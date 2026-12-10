# Ordered render passes on Raspberry Pi 4

A primary Vulkan command buffer can record successive render passes. Each pass
retains its framebuffer and attachment state, its own draw range, and the image
layouts available to sampled descriptors at pass entry. Queue admission checks
each pass before launching work and keeps referenced objects alive until the
submission completes. Color attachments can end in shader-read-only layout.

Physical capture 315 tested three passes and three framebuffers in one
submission. The first pass cleared the source to red. The second pass sampled
the source into the top half of a green target. The third pass sampled the
entire second target. Readback matched all 768 pixels and 96 guard words across
the three targets. The Pi completed all three V3D bin and render jobs.

The fixture then deliberately submitted a recording with a destroyed later
framebuffer. Anvil returned -20004 at admission. A separate readback verified
all 256 pixels and 32 guard words from the earlier attachment, which had
retained its red contents. [Physical log](physical-multipass.txt)

The [host fixture](multi-pass-proof.c) uses the pinned Vulkan headers and CTS
transport. The workspace runner is
work/physical/dec09-vulkan-msaa-depth-transfer-suite.py. Use endpoint
dec10-vulkan-multi-pass-final and suite multi-pass-proof.

The [build 572 verification](build-572-verification.txt) includes the matching
signed host artifact, boot-card and live-image hashes. The driver hardware
proof used a signed returning endpoint compiled from the same Vulkan source.
The [running board map](build-572-map.txt) identifies the device tree, Vulkan
heap and payload staging window.
