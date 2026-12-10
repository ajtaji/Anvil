# Vulkan color-target clears and resolves on Raspberry Pi 4

The physical [single-sample test](single-sample-results.txt) cleared four color targets in one render job and read all four back on the same queue submission. A second compatible pass loaded and preserved one target while clearing the other three. The [four-sample test](four-sample-results.txt) resolved four independent attachments in one V3D job and checked all four destinations. The fixtures used permuted attachment indices, mixed RGBA and BGRA formats, raster and UIF storage, and readback guards. The three submissions checked 6,144 pixel words and 96 guard words.

The [alias](alias-results.txt) and [stale view](stale-view-results.txt) controls left their fences unsignalled and produced zero V3D jobs. Both stock [single-color four-sample draw regressions](single-color-cts.qpa.gz) still passed.

This checkpoint uses Vulkan render-pass load operations and a one-layer framebuffer. Multiple fragment shader outputs, multiple-color attachment commands within the pass, MRT depth, multilayer MRT, and the stock four-color draw case remain open.

After the signed build 548 install, [boot and live hashes matched](build-548-verification.txt). The [physical map](build-548-map.txt) retained the firmware device tree, and capture 79 repeated the four-output resolve test successfully.
