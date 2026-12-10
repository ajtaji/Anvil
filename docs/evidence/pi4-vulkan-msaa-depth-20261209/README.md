# Pi 4 Vulkan four-sample depth and stencil

Attachment-only optimal D16, D24/S8 and X8/D24 images can use four samples.
Render passes and framebuffer views agree on the depth and color sample
counts. Packed attachments with one aspect loading and one clearing apply
the clear before the combined V3D tile load. The four-sample rectangle path
covers all four values of each affected pixel.

| Capture | Test | Evidence |
| --- | --- | --- |
| 127 | D16 sample-mask draw and reload | [Two-sample resolves](d16-results.txt) |
| 128 | D24/S8 alternating depth and stencil clear/load | [Three resolved draws](d24-results.txt) |
| 129 | X8/D24 sample-mask draw and reload | [Two-sample resolves](x8-d24-results.txt) |
| 130 | Single-color pass with D16 and a color resolve | [Indexed attachments](single-results.txt) |
| 131 | Depth-only draw consumed by a later color pass | [Two-sample resolve](depth-only-results.txt) |
| 132 | Depth-only clear consumed by a later color pass | [All samples rejected](depth-clear-results.txt) |
| 133 | Render pass and framebuffer with incompatible sample counts | [Both refusals and a successful retry](invalid-results.txt) |
| 134 | Ordered D16 clear between draws | [Four samples passed inside the rectangle and two elsewhere](rect-results.txt) |
| 135 | Unmodified Vulkan CTS 1.1.3.0 depth, stencil, and depth/stencil tests | [Three passing cases](depth-cts-results.txt), [full log](depth-cts.qpa.gz) |

The eight application fixtures checked 27,648 resolved pixels and 432
guard words. The 4× image-format query is scoped to attachment usage.
The general framebuffer sample-count limits remain conservative while
broader image combinations are qualified.

The [signed build 553 verification](build-553-verification.txt) matched host,
boot-card and live bytes. The [memory map](build-553-map.txt) retained the
firmware device tree. On reboot, captures 136–139 repeated the
[three 4× depth/stencil CTS cases](build-553-depth-cts.qpa.gz),
[1× packed clears and loads](build-553-packed-1x-results.txt),
[two 4× color CTS regressions](build-553-color-cts.qpa.gz), and
[the ordered depth clear](build-553-depth-rect-results.txt).
Capture 140 verified the [ordered stencil clear](build-553-stencil-rect-results.txt) with an EQUAL depth comparison after the clear.
