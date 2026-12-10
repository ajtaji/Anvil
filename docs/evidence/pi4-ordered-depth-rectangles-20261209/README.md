# Pi 4 ordered Vulkan depth and stencil attachment clears

A single-sample render pass can clear a depth or stencil rectangle while four color attachments are bound. Before writing the rectangle, the driver stores the tile contents needed by later commands. A resumed job loads the preserved attachments and the last job uses the pass's original store operations.

| Capture | Test | Observed result |
| --- | --- | --- |
| 104 | [D16 between draws](between-results.txt) | The second draw overwrote exactly the pixels where the rectangle restored a passing depth. |
| 105 | [D16 before a draw](front-results.txt) | The first draw was rejected inside the cleared rectangle and passed elsewhere in its scissor. |
| 106 | [D16 after a draw](tail-results.txt) | The next pass loaded the earlier colors and the rectangle's depth, then changed only the corresponding pixels. |
| 107 | [D24/S8 between draws](stencil-results.txt) | The second draw passed only where the stencil clear restored the matching reference. |
| 108 | [Single-color D16](legacy-results.txt) | The earlier one-color ordered depth clear still passed. |

The four-color fixtures verified 10,240 color pixels and 160 guards over five phases. The single-color fixture checked 512 pixels and eight guards.

The [signed build 551 verification](build-551-verification.txt) matched the boot-card and live SHA-256. The [physical memory map](build-551-map.txt) retained the firmware device tree. Capture 109 repeated the [D24/S8 rectangle](build-551-stencil-results.txt) with an EQUAL depth comparison after the stencil clear. The second draw passed within the rectangle, confirming the depth previously written there was preserved.

Capture 110 passed the two stock [single-color 4x triangle and line tests](single-color-cts-results.txt). Capture 111 reproduced the [four-output stock case's fragment module refusal](four-output-cts-results.txt) before GPU submission. Both [passing](single-color-cts.qpa.gz) and [failing](four-output-cts.qpa.gz) CTS logs are retained.
