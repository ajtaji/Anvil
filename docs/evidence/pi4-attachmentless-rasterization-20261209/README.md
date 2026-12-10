# Pi 4 Vulkan rasterization with zero attachments

Vulkan can create a render pass and framebuffer with zero attachments on Pi 4.
The rasterization sample count comes from the graphics pipeline. V3D uses a
private target for its tile setup. The application supplies no attachment
image, and writes to fragment color outputs are masked.

| Capture | Test | Evidence |
| --- | --- | --- |
| 171 | Build 556 rejected zero-attachment render-pass creation | [Baseline](build-556-baseline.txt) |
| 175 | 1× rasterization observed 256 samples and an empty query observed zero | [1× result](1x-results.txt) |
| 176 | 4× rasterization observed 1,024 samples and an empty query observed zero | [4× result](4x-results.txt) |

[Capture 177](combined-results.txt) reused one render pass and framebuffer
for 1× and 4× pipelines. A four-sample pipeline with two mask bits enabled
counted 512 visible samples. Every empty query returned zero. The device
reported both sample counts in its attachmentless framebuffer limit.

The [stock CTS 1.1.3.0 no-attachments case](upstream-no-attachments.qpa.gz)
at capture 178 stopped at shader-module creation with Anvil error -20005.
The stock fragment shader has an empty body. The shader compiler currently
requires a fragment color output.

The [pinned device-properties test](device-properties-candidate.qpa.gz) at
capture 179 cleared the attachmentless framebuffer sample-count diagnostic.
The device-properties case still failed the remaining limits.

The [signed build 557 verification](build-557-verification.txt) matched
the host, boot-card and live image. The [memory map](build-557-map.txt)
still reserved the firmware device tree. After reboot, capture 180
repeated the [combined sample and mask proof](build-557-combined-results.txt).
Captures 181–183 passed eleven stock CTS 1.1.3.0 regressions covering
[four-sample depth and stencil](build-557-depth-4x-cts.qpa.gz),
[four-sample color](build-557-color-4x-cts.qpa.gz) and
[single-sample depth clears and transfers](build-557-depth-1x-cts.qpa.gz).

Capture 184 repeated the [190 pinned query cases](build-557-core-query-results.qpa.gz).
The same 139 cases passed and 51 failed. The device-properties case cleared
the attachmentless multisample diagnostic and retained
[49 other limit diagnostics](build-557-query-limits.txt).
