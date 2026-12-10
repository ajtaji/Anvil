# Pi 4 attachment readback after a render pass

A single Vulkan command buffer can render, transition the attachment for
transfer access and copy the result to a buffer. The queue waits for the
render pass before starting the DMA readback. It validates the copy
destination and retains the image and buffer before queue work begins.

The build 544 driver rejected the baseline mixed submit. The signed
candidate verified 256 color and 256 depth values per full-size image.
It covered a draw with linear attachments, a clear-only pass, a tiled
color attachment and a packed D24/S8 attachment followed by a transfer
clear. It checked four micro-readback pixels and all 2,044 neighboring
destination words. A stale buffer caused a submission refusal with an
unsignalled fence and 256 unchanged pixels from the original attachment.
The board recorded twelve bin and twelve render completions over the
six modes, including the setup clears, and twelve successful readbacks.

Readbacks before a render pass in the same command buffer remain outside
this change. Such a copy can supply data used by the CPU to prepare the
later draws, including indirect arguments and indices.

Pinned CTS 1.1.3.0 at commit
`30a3335775b189e11279bd7bf3442e03be4e101b` also ran on the same signed
candidate. The previous inverted-depth outcomes repeated, with
`deltasmall` and `deltaone` passing and variable-Z `deltazero`
returning `VK_ERROR_FEATURE_NOT_PRESENT`.

The multisample resolve case `dEQP-VK.renderpass.suballocation.multisample_resolve.r8g8b8a8_unorm.samples_4` stopped at the CTS transport's render-pass create-info adapter before the driver call. The case needs four color attachments and their resolve attachments. The saved QPA ends during this case. The transport observed zero bin and render jobs.

The physical Pi booted signed build 545. The boot-card readback and
running monitor matched SHA-256 `2951797a8442d1a2ebb471758dcac76e6c711319039f6ce3ae6b48262686e190`.
The live map reserves the firmware device tree at `2EFF1000..2EFFFFFF`
and gives `00900000` as the RAM staging base.
