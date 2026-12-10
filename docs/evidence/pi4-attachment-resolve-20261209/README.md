# Pi 4 render-pass attachment resolve

A full-framebuffer single subpass can resolve a four-sample color
attachment into a compatible single-sample color attachment. The driver
stores the samples using the existing draw or clear path and uses the
existing V3D tile resolve before advancing the queue. The resolve target
uses color attachment usage. A following readback can share the command
buffer and fence.

The physical pixel proof covered clear-only rendering with reordered
attachments, sample-mask draws to linear and tiled resolve destinations,
and two-layer resolve. Each draw used a pipeline created with a compatible
single-subpass render pass without a resolve attachment. It checked
2,560 destination pixels and 32 guard words in total. A stale destination
view was rejected with an unsignalled fence. A missing clear value for
a resolve attachment marked CLEAR invalidated its command buffer.
The suite recorded ten bin and ten render completions, all from its
four valid submissions.

The pinned CTS 1.1.3.0 triangle and line cases for four rasterization
samples both passed on the Pi 4. The signed endpoint logged four bin
and four render completions and two image readbacks across the cases.
CTS source commit `30a3335775b189e11279bd7bf3442e03be4e101b`.

Multiple color outputs, resolves between subpasses and partial render
areas remain open. The one-subpass pipeline compatibility rule is
described in the [Vulkan render-pass specification](https://docs.vulkan.org/spec/latest/chapters/renderpass.html#renderpass-compatibility).

The physical Pi booted signed build 546. The boot-card readback and
running monitor matched SHA-256 `c5ded2a9c1dd71bd67d3736093ff86f64b708745eac95c909dffeb8c2579a55a`.
The firmware device tree is reserved at `2EFF1000..2EFFFFFF` and the
RAM staging base is `00900000`.
