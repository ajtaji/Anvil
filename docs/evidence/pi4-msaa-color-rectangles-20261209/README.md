# Pi 4 Vulkan ordered four-sample color rectangles

Multiple-color 4× render passes clear the selected color attachments through
the target-local rectangle draw. Intermediate jobs preserve the multisample
surfaces. The final job resolves the finished values, including when the
last recorded operation is a clear.

| Capture | Test | Evidence |
| --- | --- | --- |
| 141 | Clear after the last draw | [Final color resolves](tail-results.txt) |
| 142 | Clear before the first draw | [First-pass clears and resumed draw](front-results.txt) |
| 143 | Clear between depth-tested draws | [Resolves after resuming](between-results.txt) |
| 144 | Clear-only pass with discarded multisample sources | [Resolves still preserved](clear-only-results.txt) |

The fixture used four color targets with mixed RGBA and BGRA mappings,
permuted indices, and a D16 attachment. It checked 8,192 resolved pixels and
128 guards. Cleared color targets resolved the requested color in all four
samples, and the two-sample color in the drawn attachment was preserved.

The [signed build 554 verification](build-554-verification.txt) matched the
host, boot-card and running image. The [physical memory map](build-554-map.txt)
retained the firmware device tree. Capture 145 repeated the
[final color resolves](build-554-color-tail-results.txt), and capture 146
repeated the [stencil clear with a depth equality test](build-554-stencil-rect-results.txt).
Capture 147 passed the [two stock 4× color tests](build-554-color-cts.qpa.gz).
Capture 148 passed the [three stock 4× depth/stencil tests](build-554-depth-cts.qpa.gz).
