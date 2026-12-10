# Pi 4 ordered color attachment rectangles

In one-layer, single-sample multi-color passes, vkCmdClearAttachments records the selected color attachment index. V3D stores live tile state before a clear, loads the selected surface into the existing single-target rectangle path and reloads all live attachments for the following draw. Depth and stencil rectangles share the same ordered submission.

| Capture | Test | Observed result |
| --- | --- | --- |
| 112 | [RGBA and BGRA clears between draws](between-results.txt) | Each selected attachment changed in the rectangle. A depth comparison preserved the first draw. |
| 113 | [RGBA and BGRA clears before a draw](front-results.txt) | Both rectangles survived the subsequent draw. |
| 114 | [RGBA and BGRA clears after a draw](tail-results.txt) | The rectangles and the first draw survived a later pass with LOAD. |
| 115 | [Color and depth rectangles after reboot](build-552-mixed-results.txt) | The two color clears and a depth clear took effect in order. Index four was rejected for a four-target pass. The fence stayed unsignalled for the invalid command buffer. |

These five phases checked 10,240 color pixels and 160 guard words with permuted attachment indices and mixed raster and tiled color targets.

The [signed build 552 verification](build-552-verification.txt) matched host, boot-card and running-image SHA-256. The [physical memory map](build-552-map.txt) retained the firmware device tree.

Capture 116 repeated the [single-color D16 rectangle](build-552-depth-legacy-results.txt). Capture 117 passed both stock [single-color four-sample triangle and line tests](single-color-cts-results.txt). The [CTS log](single-color-cts.qpa.gz) is retained.
