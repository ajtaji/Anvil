# Pi 4 depth and stencil in a four-color Vulkan pass

The shared Vulkan path resolves the indexed depth/stencil view alongside the color views and retains the attachment through submission. V3D loads and stores the selected depth/stencil aspects alongside the four color targets. These are single-sample tests using the existing location-zero fragment output.

| Capture | Test | Observed result |
| --- | --- | --- |
| 94 | [D16 draw](d16-results.txt) | Cleared depth accepted a draw. Reloaded, written depth rejected the next draw. A new clear restored the first result. |
| 95 | [D24/S8 draw](d24-results.txt) | Reloaded depth and reloaded stencil each rejected a draw separately. A later draw passed using the updated stencil reference. |
| 96 | [X8/D24 draw](x8-d24-results.txt) | Packed depth clear, write, store and reload controlled acceptance across three draws. |
| 97 | [Overlapping depth and color memory](alias-results.txt) | Submission left the fence unsignalled and recorded zero GPU completions. |
| 98 | [Destroyed depth view](stale-results.txt) | Submission left the fence unsignalled and recorded zero GPU completions. |
| 99 | [Clear-only D16](clear-results.txt) | A pass without a draw stored depth. A later pass loaded it and drew successfully, and reloading the depth written by that draw rejected the following draw. |

The four positive runs checked all four colors and their guard words in 13 passes, for 26,624 pixels and 416 guards. The fixtures used permuted attachment indices, mixed RGBA/BGRA and both raster and tiled color images.

The [signed build 550 verification](build-550-verification.txt) matched the boot-card and live SHA-256, and the [physical memory map](build-550-map.txt) included the firmware device tree. Capture 100 repeated the [packed depth/stencil draw](build-550-d24-results.txt) after reboot. Capture 101 repeated the [four-color multisample draw and resolve](build-550-resolve-results.txt). Capture 102 passed both stock [single-color four-sample triangle and line tests](single-color-cts-results.txt), with the [CTS log](single-color-cts.qpa.gz) retained. Capture 103 verified [single-color D16 and an ordered transfer clear](build-550-legacy-results.txt).

Open work includes multisampled depth/stencil, ordered partial attachment clears in multi-color passes and shaders that write additional color locations.
