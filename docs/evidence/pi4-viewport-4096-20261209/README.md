# Pi 4 Vulkan 4096-pixel viewports

The reported maximum viewport dimensions are 4096×4096 on Pi 4. The
device can place a viewport outside the bounds of a smaller framebuffer.
The image and framebuffer dimensions keep their separate reported limits.

The physical proof used both static and dynamic viewports sized 4096×4096
with negative origins. Each draw placed a 6×4 green rectangle at a different
position in a 16×16 framebuffer. Both tests verified every pixel and checked
the guards around the readback. The candidate reported 4096 on both axes.
[Build 557 baseline](build-557-baseline.txt), [candidate proof](candidate-results.txt)

In [capture 188](device-properties-candidate.qpa.gz), the pinned device-properties
case cleared its two maximum viewport dimension diagnostics. The case retained
47 other failing limits, including framebuffer width and height.

The [signed build 558 verification](build-558-verification.txt) matched
host, boot-card and live bytes. The [memory map](build-558-map.txt) reserved
the firmware device tree. Capture 189 repeated the
[large viewport draw and query results](build-558-viewport-results.txt).
Capture 190 repeated the [zero-attachment sample and mask proof](build-558-attachmentless-results.txt).

Capture 191 passed the [three stock four-sample depth/stencil regressions](build-558-depth-4x-cts.qpa.gz).
Capture 192 repeated the [190 pinned query cases](build-558-core-query-results.qpa.gz).
The same 139 cases passed and 51 failed. Both viewport dimension diagnostics
cleared, leaving [47 failing device limits](build-558-query-limits.txt).
