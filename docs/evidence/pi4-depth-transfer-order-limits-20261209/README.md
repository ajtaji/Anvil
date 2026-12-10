# Pi 4 Vulkan ordered depth transfers and framebuffer sample counts

Single-sample depth and stencil image clears and copies now share the ordered
queue path used by four-sample images. The queue validates the consuming draw
before a transfer can change the destination. Depth copies work for D16,
D24/S8 and X8/D24, and stencil copies update their selected D24/S8 aspect.

| Capture | Test | Evidence |
| --- | --- | --- |
| 158 | Build 555 rejected the mixed D16 submission | [Baseline](build-555-baseline.txt) |
| 159 | D16 depth | [Pixel proof](d16-results.txt) |
| 160 | D24/S8 depth with stencil preserved | [Pixel proof](d24-results.txt) |
| 161 | D24/S8 stencil with depth preserved | [Pixel proof](stencil-results.txt) |
| 162 | X8/D24 depth | [Pixel proof](x8d24-results.txt) |

The fixtures checked 4,096 pixels and 64 guard words. The second draw used
both depth and stencil where available, passing only inside the copied
rectangle after the clear and copy in its command buffer.

Capture 163 verified that the framebuffer depth and stencil sample-count
limits both report 1× and 4×. It queried, created and bound 15 optimal
4× image combinations across D16, D24/S8 and X8/D24, including transfer
source, transfer destination and transient attachment usage. The linear
D16 query reported 1×. [Hardware results](limits-results.txt)

The pinned CTS 1.0.2.6 device-properties case at capture 164 cleared the two
depth and stencil framebuffer sample-count diagnostics. It retained 50 of
the original 52 failing limit checks and still returned a failing case result.
[Candidate device-properties log](device-properties-candidate.qpa.gz)

The [signed build 556 verification](build-556-verification.txt) matched host,
boot-card and running image. The [memory map](build-556-map.txt) retained the
firmware device tree. Capture 165 repeated the [sample-limit and stencil proof](build-556-limits-results.txt).
Captures 166–168 passed 11 unmodified CTS 1.1.3.0 cases covering
[four-sample depth and stencil](build-556-depth-4x-cts.qpa.gz),
[single-sample depth image copies and clears](build-556-depth-1x-cts.qpa.gz),
and [four-sample color](build-556-color-4x-cts.qpa.gz).

Capture 169 repeated the same [190 pinned query cases](build-556-queries.qpa.gz)
from the build 552 baseline. The same 139 cases passed and 51 failed.
The 50 format-case failures were identical. The device-properties case
retained [50 limit diagnostics](build-556-query-limits.txt) after both
framebuffer depth and stencil sample-count diagnostics cleared.
