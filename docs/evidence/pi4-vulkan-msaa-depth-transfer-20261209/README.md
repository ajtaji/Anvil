# Pi 4 Vulkan four-sample depth and stencil transfers

Optimal D16, D24/S8 and X8/D24 images created with depth/stencil attachment
and transfer usage support four-sample image clears and equal-sample image
copies. A clear, rectangular copy and consuming draw can run in one command
buffer. The driver validates the logical rectangle before expanding it to the
V3D sample layout. Packed copies update the requested aspect only.

| Capture | Test | Evidence |
| --- | --- | --- |
| 150 | D16 depth clear and rectangular copy | [Resolved pixels](d16-results.txt) |
| 151 | D24/S8 depth copy with stencil preserved | [Resolved pixels](d24-results.txt) |
| 152 | D24/S8 stencil copy with depth preserved | [Resolved pixels](stencil-results.txt) |
| 153 | X8/D24 depth clear and rectangular copy | [Resolved pixels](x8d24-results.txt) |

The four fixtures checked 16,384 resolved pixels and 256 guard words total.
The copy used a 5×7 rectangle with different nonzero source and destination
offsets. Two copied samples survived inside the destination rectangle and
four cleared samples survived outside it. Packed tests required both the
depth and stencil tests to pass.

The signed returning RAM endpoint was 2,026,636 bytes, SHA-256
`c93413a751429ab7fef79e9311cfcb8b55824069c8807e9e8f072fd36c664128`.
The general framebuffer sample-count limits still report one sample for
depth and stencil while combinations outside the tested usages are open.

The [signed build 555 verification](build-555-verification.txt) matched the
host, boot-card and running image. Its [memory map](build-555-map.txt)
retained the firmware device-tree reservation. After reboot, capture 154
repeated the [packed stencil copy](build-555-stencil-results.txt).
Unmodified CTS 1.1.3.0 passed the [three 4× depth and stencil cases](build-555-depth-4x-cts.qpa.gz)
at capture 155, the [six 1× depth copy and clear cases](build-555-depth-1x-cts.qpa.gz)
at capture 156 and the [two 4× color cases](build-555-color-4x-cts.qpa.gz)
at capture 157.
