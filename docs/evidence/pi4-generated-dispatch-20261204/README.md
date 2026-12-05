# GPU-generated indirect dispatch on the Raspberry Pi 4

These are physical runs of the unchanged Vulkan CTS 1.0.2.6 executable
(commit `6b3bca439862e986409ffd76e857ada0cc7c9080`). Its
`compute.indirect_dispatch.gen_in_compute` cases write the command arguments
with a compute shader and verify the results with a separate atomic shader.
The signed Anvil endpoint uploads the original SPIR-V and passes scalar API
arguments across the network. The upstream program checks the mapped result
after the fence wait.

[runs.json](runs.json) lists each capture, signed diagnostic payload SHA-256,
QPA digest before compression, outcome counts and hardware job count. Raw
endpoint counters are little-endian. Bytes 12, 88, 92, 96, 100 and 104 give
network requests, shader-module creates, compute-pipeline creates, indirect
commands, submissions and the V3D completion delta. The endpoint also retains
the last SPIR-V rejection at bytes 108 and 112. The earlier failure is
[capture 92](../pi4-cts-buffers-compute-20261204/generated-short.qpa.gz).
Run each of the four groups with `--suite indirect-generated` using the
[existing leased-board procedure](../pi4-cts-buffers-compute-20261204/README.md).

Captures 97 through 100 ran nine distinct generated-argument cases. They
submitted nine command buffers, recorded nineteen indirect commands, and finished
27 GPU jobs. Each case ran the generator. Eighteen of the nineteen indirect
commands ran a verifier job. Check the per-group hardware counts in runs.json.

Capture 101 used an independently compiled GLSL shader with two levels of
helper calls, multiplication, sparse stores and an overwrite of the same
word. It checked fourteen words, including neighboring guards. A descriptor
four bytes too short failed on resubmission with an unsignalled fence and no
new GPU job. Five single-operand mutations failed at shader module creation.
The trace holds 5, 1, 14 and 1 at offsets 112, 116, 120 and 124. The atomic
and allocation-lifetime regressions also passed in that same payload.

The installed build 522 image is 6,975,888 bytes. The post-boot monitor
reported its live range as 00200000 through 008A718F. Both the running memory
and the copy read back from KERNEL8.IMG yielded SHA-256
A55513A7E75E5B6786D976FAE926BA8698C0C163C6846C5EA2782766DB9E6562.
The firmware device tree remains reserved at 2EFF1000 through 2EFFFFFF.
[Version, memory map, hashes and monitor health](boot522.txt).

Capture 102 repeated the two upstream generated multi-dispatch cases after the
reboot and recorded fourteen GPU completions. Capture 103 matched all 190
named device and format query outcomes and messages from resident build 521,
including 53 failures. Capture 104 reproduced all 192 bytes of the previous
wide storage projection report, including the twenty local-size dispatches
and both GPU-produced argument checks.
