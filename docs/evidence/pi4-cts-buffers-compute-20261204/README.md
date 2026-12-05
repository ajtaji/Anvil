# Pi 4 Vulkan CTS buffers, mappings and indirect dispatch

The pinned upstream executable is Vulkan CTS 1.0.2.6, commit
`6b3bca439862e986409ffd76e857ada0cc7c9080`. The board ran signed diagnostics
in RAM above the resident Anvil 521 monitor. [runs.json](runs.json) identifies
the payload for each capture, counts the actual upstream outcomes and gives the
SHA-256 of each uncompressed QPA. Failed baselines are included. Captures 81
and 82 overlap the full buffer run. Count 84 and 85 for distinct buffer cases.

Build the Linux LP64 transport from `tools/vulkan_cts_query_transport.c` with
the Vulkan headers and `-shared -fPIC -Wl,-Bsymbolic` as `libvulkan.so.1`.
Build and sign `RaspberryPi4/Examples/Diagnostics/vulkanCtsQueries.pi4`.
Run `tools/run_vulkan_cts_queries.py` with the dEQP executable, the transport,
the pinned registry, the board address and a unique output directory.
Start the signed payload using the held board lease while the host awaits
the endpoint. Run each buffer shard separately with `--suite buffers
--buffer-shard 0` and `--buffer-shard 1`. Use `--suite mappings` for the 40
mapping cases. For `--suite indirect` and `--suite indirect-generated`,
select `--indirect-group` from `short`, `large_offset`,
`large_offset_multiple_invocations` and `multi`.

The board trace consists of little-endian 32-bit words. For a CTS run, byte 4
holds the endpoint status, byte 12 the request count, and bytes 20 through 48
the allocation, free, sampler create/destroy, buffer create/destroy,
requirements and bind counts. Bytes 64 through 84 count map, unmap, read,
write, flush and invalidate requests. Compute endpoints add shader-module and
pipeline creation calls at bytes 88 and 92, indirect recording and submission
calls at 96 and 100, and the V3D completion delta at 104. Capture 92 also
records the rejected SPIR-V opcode and word position at 108 and 112.
A successful endpoint exit can accompany failing upstream assertions.
Read each QPA for the verdict on individual cases.

Captures 93 and 94 exercise wide and scalar storage projections. In each
capture the first dispatch produced the second dispatch's indirect arguments
in GPU memory. The runs prefilled those arguments with invalid values and
compared the consumer output with a saved reference including adjacent guards.
Words at byte offsets 184 and 188 must be 2 and 1. The first run launched both
jobs and the second run produced an empty consumer grid. Byte 112 confirms that
a stale indirect buffer in the second command prevented the first launch.

Capture 95 repeated all six conditional atomic submissions, three invalid
shader variants and the shared-allocation lifetime check. The report at offsets
44 through 56 holds the values 6, 1, 3 and 1. The six observed counters were
49, 19, 19, 19, 25 and 19.
