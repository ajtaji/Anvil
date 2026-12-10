# Pi 4 graphics draws in a four-attachment Vulkan render pass

The [single-sample](single-results.txt) and [four-sample](msaa-results.txt) fixtures recorded a real Vulkan draw with a shader that writes location zero. The V3D driver masked writes to the other three attachments and retained their independently cleared or loaded contents through store and resolve. The test used permuted attachment indices and mixed RGBA and BGRA formats, changed half of attachment zero with a cyan draw, and read all four results back through the same command buffer. The three positive passes checked 6,144 pixels and 96 guard words.

The current fragment shader compiler emits one output location. The draw path supports identical blend state across the attachments. The published Vulkan color and fragment output limits remain conservative until the compiler and draw path can be qualified together with multiple declared fragment outputs.

The [alias](alias-results.txt) and [stale view](stale-results.txt) controls used real recorded draws. Both submissions left their fences unsignalled and launched zero GPU jobs.

After the signed build 549 install, the [host, boot-card and live hashes matched](build-549-verification.txt). The [physical memory map](build-549-map.txt) retained the firmware device tree. Capture 90 [repeated the four-target draw and resolve](build-549-resolve-results.txt). Capture 91 passed both stock [single-color 4x draw regressions](single-color-cts.qpa.gz).

Capture 92 [verified additive blending](blend-results.txt) and rejected differing per-target blend state with independentBlend disabled. The [stock four-output resolve case](four-color-cts.qpa.gz) continued to stop at fragment shader module creation before any GPU submission.
