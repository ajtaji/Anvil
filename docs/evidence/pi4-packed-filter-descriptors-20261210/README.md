# Pi 4 packed-texture filtering with separate descriptor sets

Build 564 failed all four stock packed-float filtering cases at shader
creation. Shared Anvil now records four graphics descriptor set slots
and checks the bound layout prefix for each statically used set. A draw
can use one uniform-buffer binding and one combined image-sampler
binding in different slots. The Pi 4 fragment backend fetches decorated
16-byte color vectors at their declared offsets within a 64-byte
uniform range. SPIR-V `RelaxedPrecision` values execute at binary32.

| Capture | Result |
| --- | --- |
| 268 | Four stock CTS 1.1.3.0 shaders created. Each pipeline still rejected `RelaxedPrecision`. [QPA](candidate-before-relaxed-precision.qpa.gz) |
| 269 | A scratch board trace identified fragment-stage `OpDecorate` as the remaining refusal. |
| 270 | Seven targeted draws passed using separate texture and uniform descriptor sets. |
| 271 | All four stock RGB9E5 and R11G11B10F nearest and linear filtering cases passed after binary32 lowering, with 16 successful pipeline creations and 20 completed V3D bin/render pairs. [QPA](candidate-stock-filtering.qpa.gz) · [Runner](candidate-stock-filtering.txt) |
| 272 | The final signed endpoint repeated the seven draws against 1,792 pixels and 56 guards. The run alternated uniform buffers, tested two member offsets and exercised both combined and split binding calls. [Log](candidate-descriptor-bindings.txt) |
| 273 | The same endpoint passed 6,144 pixel and guard checks with one-set uniform descriptors exposing 16, 7, 3 and 1 bytes. [Log](candidate-uniform-bounds.txt) |

The signed return payload is
`outputs/dec10-vulkan-filter-565-endpoint.img.pmf` with SHA-256
`5b11dd728c9007682d10b92c4f9f42aa5e0916ced783586479eb634fa48b201c`.
The bench runner is `work/physical/dec09-vulkan-msaa-depth-transfer-suite.py`.
Use the `packed-ufloat-filter-sets`, `filter-sets-proof`, or `uniform-bounds`
suite. The targeted host fixture is
`work/physical/dec10-vulkan-filter-sets-proof.c` in the development workspace.

The registry audit passed 295 dispatch checks and 37 ABI inventory checks.
The layering gate reported the same findings as build 564.

## Build 565

The host image, boot-card readback and running monitor matched at
7,370,928 bytes. Payload staging stays at `00A00000`. The live map
retains the Vulkan heap at `18000000..1BFFFFFF` and firmware device tree
at `2EFF1000..2EFFFFFF`.
[Boot verification](build-565-verification.txt) and [live map](build-565-map.txt).

Capture 274 repeated all four [stock filtering cases](build-565-stock-filtering.qpa.gz)
after reboot. Capture 275 ran the 190-case [pinned CTS 1.0.2.6 query subset](build-565-pinned-queries.qpa.gz).
It retained 140 passes and 50 failures with identical case outcomes. The
device properties case now accepts four bound descriptor sets and reports
40 failed limits, down from 41. The uniform-buffer limit grew from 16 to
64 bytes and still falls below the core 1.0 requirement of 16,384 bytes.

Capture 276 passed the stock CTS 1.1.3.0 RGBA8 render-pass draw.
[QPA](build-565-renderpass.qpa.gz)

Capture 277 found a command-recording failure when the shader sampled from
descriptor set 3. Capture 279 identified the recorded layout compatibility
check as the failing path. The layout and pipeline binding-count arrays
allocated fewer rows than their four-set indexing required.

Capture 278 passed the 11-draw mip probe. Linear mip blending selected the
expected colors at LOD 0.4375 and 0.5625. An implicit LOD of 2 selected the
expected end levels with sampler bias -2 and +2. This probe used sampler
state bias. The SPIR-V sampling instruction's bias operand still requires
its own implementation and qualification.

The [host fixtures](host-proof-sources.zip) contain the two descriptor
binding programs, the mip precision program and the four-case CTS list.
Build the C programs against the pinned Vulkan headers and Anvil CTS
transport. The public cases use the original CTS executable and case list.

## Build 566

Capture 280 validated the corrected allocation at the highest advertised
descriptor set index. Seven draws sampled from set 3 with uniforms in
set 0, covering one four-set bind and separate calls. The run checked
1,792 pixels and 56 guards. [Log](build-566-set3.txt)

Capture 282 repeated all 11 mip draws with the final endpoint. Anvil
reports the core minimum of four mip precision bits. The runtime already
packed the fractional clamps, so the change exposes the verified limit.
Capture 281 returned to the monitor but the host runner timed out.
[Successful repeat](build-566-mip-precision.txt)

The signed return payload is `outputs/dec10-vulkan-filter-566-endpoint.img.pmf`
with SHA-256 `e79605979c7c5e9bd390274b7f0bca3868881376b2af1225e902ea9432fdbb4a`.
The new suite names are `filter-set3-proof` and `mip-precision`.

The host and boot-card readback matched the running build 566 monitor.
Its payload staging, Vulkan heap and firmware device-tree ranges stayed
in place. [Boot verification](build-566-verification.txt) and [live map](build-566-map.txt).

Capture 283's [pinned CTS 1.0.2.6 query rerun](build-566-pinned-queries.qpa.gz)
retained 140 passes and 50 failures with the same outcome per case.
Reporting four mipmap precision bits cleared the corresponding limit,
leaving 39 device-limit diagnostics, down from 41 on build 564.

Capture 284 passed all four [unmodified packed-texture filtering cases](build-566-stock-filtering.qpa.gz)
again. The hardware completed 20 bin/render pairs.
[Runner](build-566-stock-filtering.txt)

The [physical typed-IR gate](build-566-typed-ir-gate.txt) passed the
nonzero UBO offset, multiple address-word and byte-identical
`RelaxedPrecision` assertions. It passed 65 of 66 assertions. The one
failure also occurred in the gate built from clean build 564 source.
The separate SPIR-V adapter checker stopped before execution because its
pinned PureMetalForge digest differs from the installed executable.
