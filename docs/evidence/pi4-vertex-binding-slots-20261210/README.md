# Pi 4 Vulkan vertex-buffer binding slots

Vulkan 1.0 requires sixteen public vertex-buffer binding slots. The Pi 4
now accepts indices 0 through 15. Pipeline creation accepts sparse
binding numbers, arbitrary declaration order, and declarations unused
by the shader. Draw snapshots carry just the bindings the validated
vertex attributes read. This preserves the existing compact draw
record and its hardware attribute indexing.

Capture 285 created pipelines with sixteen out-of-order declarations
and with only sparse slots 7 and 15. The test alternated indexed and
non-indexed draws, a full-range bind and separate binds. Geometry in slot
15 came from a distinct buffer offset. Rebinding that slot to a
degenerate triangle after each draw left the recorded draw intact.
The seven draws checked 1,792 pixels and 56 guards. The host transport
splits a full-range bind into four requests.
[Candidate log](candidate-sparse-bindings.txt)

The first candidate stopped on a processor exception at PC 00B086B8
and FAR 00000009 before drawing. The matching image resolved the
fault to `avkPipeVertexInput`. The short local declaration tables
overwrote the binding pointer when binding 15 was decoded. The
candidate uses all sixteen entries for both the shared declaration
tables and the extended diagnostic wire decode.

The signed returning endpoint is
`outputs/dec10-vulkan-vertex-bindings-567-endpoint.img.pmf` with SHA-256
`79b9721106fa26541bbf20812b18dd2a9a29eb905a6565f3384ac69a21948717`.
The runner is `work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`.
Use suite `vertex-binding-proof` for the targeted draw tests.

The pinned dispatch inventory passed 295 checks and the ABI inventory
passed 37 checks.

Capture 286 passed the [stock RGBA8 render-pass draw](candidate-renderpass.qpa.gz)
from CTS 1.1.3.0 using the existing single-binding transport.

## Build 567

The signed host image, boot-card readback and running monitor matched
at 7,371,776 bytes. The live map confirms staging at `00A00000`, the
Vulkan heap at `18000000..1BFFFFFF`, and the firmware device tree at
`2EFF1000..2EFFFFFF`.
[Verification](build-567-verification.txt) and [map](build-567-map.txt).

Capture 287 repeated the [pinned CTS 1.0.2.6 query subset](build-567-pinned-queries.qpa.gz).
All 190 case outcomes matched build 566. The result remains at 140 passes
and 50 failures, with the device-properties case now reporting 38 limit
diagnostics. It accepts `maxVertexInputBindings=16`.

Capture 288 [repeated the seven sparse draws](build-567-sparse-bindings.txt).
The [native command test](build-567-native-bind.txt) separately bound
all sixteen slots in one call on the Pi, rebound slot 15, and cleared
the slots with a command-buffer reset. The two programs are archived
as [proof sources](proof-sources.zip). The layering check retained the
same findings as build 566.
