# Raspberry Pi 4 V3D color targets

The returning diagnostic [pi4V3dColorTargetsProof.pi4](../../../RaspberryPi4/Examples/Diagnostics/pi4V3dColorTargetsProof.pi4) verified the V3D 4.2 native color-target path on a physical Pi 4. The 65Ã—35 fixtures mix raster and UIF surfaces and alternate channel-swapped targets. They check per-target LOAD, CLEAR and STORE, four simultaneous four-sample resolves with distinct samples, both STORE and resolve for a single target, and unchanged multisample sources for resolve-only targets. The report covers 56,875 pixel or sample words, including the legacy one-target clear. Every word outside each declared surface inside its scratch slot was checked against a sentinel. An overlapping attachment pair was rejected before submission.

Capture 61 used resident build 546 and a signed RAM payload. [Physical results](physical-results.txt) identify the binary [report](capture-61-report.bin). The payload reports 48 little-endian 32-bit values. Words 0â€“7 are the signature, verdict, completion counters and first/last changed guard offsets. Words 8â€“25 and 26â€“43 are the single-sample and four-sample cases. Each case starts with verdict and source, resolve and guard mismatch counts, followed by alias-rejection status, tile geometry, sample pixels, and the last successful submission stage. Words 44â€“45 contain the legacy verdict and last successful stage.

Capture 62 ran the linked V3D planner and inactive-backend regression on the same board. All 109 checks passed. Its [decoded report](capture-62-regression.bin) contains four 32-bit fields for signature, check count, failure count and fault count, followed by the individual check results.

This checkpoint qualifies the native RGBA8 path. Vulkan render-pass declarations, pipeline state and fragment output lowering still need wiring for multiple attachments.

Build 547 matched the signed monitor, boot-card readback and live SHA-256. The board-reported [memory map](build-547-map.txt) retains the firmware device tree. Capture 63 repeated the native test on build 547 and returned the same report.
