# Pi 4 ordered texture upload and sampling

A draw can now sample an image uploaded or cleared earlier in the same command
buffer. At render-pass begin, the shared recorder snapshots the per-mip and
per-layer layouts left by earlier commands. Submission validates sampled
descriptor views against that snapshot, falling back to the queue's entry
layout for untouched subresources. Later barriers can set the command buffer's
exit layout independently. The queue executes the prepared upload and render
jobs in order on backends that support mixed transfers and rendering.

| Capture | Physical check |
| --- | --- |
| 310 | RGBA8 mip uploads, the consuming draw and readback ran in one submission. All 256 pixels and eight guard words matched. [Log](physical-color.txt) |
| 311 | Three D16 submissions each wrote the texture, transitioned it, sampled it and read color back. All 4,047 pixels and 24 guard words matched. [Log](physical-depth.txt) |
| 312 | On the signed build 571 monitor, the D16 fixture also used an indexed draw and independently changed the first source image's layout from shader-read-only to general after the pass. All 4,047 pixels and 24 guard words matched. [Log](build-571-ordered-depth.txt) |

The [build verification](build-571-verification.txt) records the signed image,
boot-card readback, live-image hash and returning endpoint. See the [board
map](build-571-map.txt) for the firmware device tree, Vulkan heap and staging
address.

The [proof sources](proof-sources.zip) use the pinned Vulkan headers and the
CTS transport. The local runner is
work/physical/dec09-vulkan-msaa-depth-transfer-suite.py. Use the
dec10-vulkan-ordered-sampling-candidate endpoint with color-sample-ordered or
ordered-depth-proof.
