> Current graphical-console status (2026-11-10): the counted monitor now
> boots through the ROM to the shared Neon/Vulkan TrueType prompt. Native
> 128MB/640x480 acceptance covers real UART commands, a filesystem-loaded
> returning PMF application, its RAM effect and graphical restoration.
> `tools/zentaji_graphical_boot_check.py` captures the actual displayed plane;
> `--exercise` checks the command/application path. Earlier text-only status
> below records the preceding bring-up. Full desktop, visible/physical input,
> cross-host graphics and full self-hosted Forge language support remain unfinished.

# Zentaji backend bring-up

The resident monitor uses the existing Anvil banner composition in
`Anvil/Graphics/Vulkan/neon_vk_banner.pbi`: PureMetal Forge title, ANVIL logo,
platform/build identity and clock caption. The Pi4 path is a compatibility
include of that same source. Zentaji supplies its own identity and native
presentation, with console rows below the reserved 128-pixel top band.
The boot-only graphical check verifies all 5624 logo pixels, the orange rule
and console band on Anvil itself, without compiling or loading an application.
The adapter preserves the completed image and repaints changed console rows,
the clock band, or the logo animation through the shared LOAD transaction.
A frame clears all its rows with one draw and puts the text of each colour in one
more, however many rows changed; a font whose letters leave their row, or a scaled
console, is drawn row by row. After a scroll every row is painted again. The copy
to the display planes moves only the bands of rows that a plane still lacks: the
console says what a frame changed, and a producer that says nothing gets a full
copy. `tools/zentaji_console_scroll_check.py` checks the scrolled picture.
Input does not wait for the display's refresh. A key or a touch wakes the prompt
at once, and what it changes is drawn while the picture before it still waits
for its refresh; only the copy of the new picture waits for that plane.
Payload handoff and monitor shutdown drain the pending console frame before
releasing graphics ownership. Each retired native draw renews the two-second
stall budget for the next draw. A stalled queue retains its resources and
the handoff fails.
The logo uses the same eight-step,350ms glint as Pi4, now shared in
`Anvil/Graphics/banner_glint.pbi`; the ordinary timer/WFI prompt pump advances
it without a separate animation loop. The clock uses the board RTC. Visible
Zentaji boot seeds that RTC from host UTC; deterministic headless fixtures
retain their fixed epoch unless an explicit recorded seed is supplied.

Window resize requests negotiate the active guest dimensions and replace the
native render target while preserving console text, styles and cursor. The
existing target survives a refused or stale request. The graphics arena sets
the maximum admitted target size; a window-aware boot reserves resize capacity
before applications are admitted. `zentaji_console_resize_check.py` observes
the actual monitor at640x480,1024x768 and800x600. The console-damage check
observes all eight glint phases, clock changes, typed X/Backspace and an echo
command while independently checking preserved pixels and the complete logo.
These native frame checks do not establish host-GPU acceleration or live
performance. The separate host-GPU boot check now proves the counted build31
monitor at1024x768: shared header, all5624 logo pixels, a presented sparkle phase,
resident prompt and zero graphics faults. Full shader ISA, replay/snapshot
integration and platform/performance acceptance remain unfinished.

Resident graphical applications use Anvil's existing slot38 Neon service and
retained-UI client. Protocol ownership and dispatch are shared with Pi4;
Zentaji supplies native surface/presentation and return-cleanup hooks.
`tools/zentaji_graphical_boot_check.py --resident` runs the existing shared
retained-UI application twice and checks its real frames and restored prompt.
`tools/zentaji_neon_service_return_check.py` checks that foreign DMA/GPU/display
ownership pins resources and stops before a false prompt; add `--particles`
to cover live palette/staging allocations. The public particle service uses
the existing CPU-prepared geometry and native GPU palette path, independently
of optional Vulkan compute. `tools/zentaji_neon_particles_check.py` checks four
complete native frames, the 10000-record limit, copied input, wire layout and
cleanup. Full desktop and platform acceptance remain unfinished.

`tools/zentaji_neon_composed_check.py` builds and runs the existing composed
application with native input and boot TrueType slot4, captures its real first
frame, and requires all90 frames and clean return. Its initial native run renders
9 frames, then fails the existing8-second application budget (-30); this is a
known timing failure, not completed desktop acceptance. The original budget
and frame count remain in place. Fixture volumes support larger cluster sizes
so the composed application fits without changing the guest filesystem.

The counted Zentaji board now boots Anvil through the machine ROM and owned
supervisor startup. It uses the shared command loop, serial console, clock,
settings and FAT32/exFAT storage code. Ordinary and service-backed PMFBOOT
applications load from files or memory and return. Hardware text output mirrors
serial on admitted display profiles. Native keyboard/mouse input uses the shared
event pipeline and resident service. The shared monitor owns scheduler and command policy.

Acceptance executes the shipped ASM tools against explicit instruction/register
effects, bytes/pixels, ABI boundaries and application behavior. Python helpers
write fixture data or calculate mathematical/byte expectations. Observation
helpers read native state and take debugger snapshots of native execution.

## Built-in Zentaji Forge

Anvil's `forge` command opens the guest editor. From an unattended UART
session, `forge print 2+2`, `forge load PROGRAM.ZEN`, `forge run`, and
`forge compile PROGRAM.PMF` leave the normal Anvil prompt available. The
compiler emits Zentaji scalar instructions for an integer PureMetal core.
Immediate expressions and editor runs execute native Zentaji code, including
signed division, remainder, shifts, and bitwise operations. `Select` cases
accept lists and inclusive ranges. Counted `For` loops support mutable
limits, signed steps and `Continue` or `Break`. Logical expressions support
short-circuit `And` and `Or`, plus `XOr`, `Not` and `Bool()`. File-scope
integer constants can name values and set array dimensions. Scalar globals
share initialized 64-bit state across procedures for one run. Global
structures and record arrays support nested integer fields and checked
subscripts.
Programs can define named quad procedures with trailing integer defaults,
share fixed integer arrays and
issue drawing statements on the retained Forge canvas. Use `.a` arrays for
raw byte buffers with `FileSize`, `FileRead`, and `FileWrite` on Anvil's
mounted storage. Saved PMFBOOT v2 files use Anvil's validated payload
loader and resolve the canvas and file services they need.
For an automated canvas run, use `boot mem <address> shot` on a loaded PMF.
After the program calls `Present()` and returns, `shot status` reports its
capture sequence and return register. The `sr` command delivers that physical
frame over the UDP console. Drawing without a completed presentation leaves
the previous capture available.
The host compiler builds the monitor image.
The running guest compiles editor input and files using its own CPU.
Disk builds accept up to 256 KiB of source and generate up to 2 MiB
of code and static data.
`XIncludeFile` resolves source dependencies relative to the importing file
and reports compiler diagnostics at the original file and line.
A guest code generator can use `PmfWrite` to save its position-independent
native instructions in the same returning PMFBOOT container.

`tools/zentaji_guest_forge_check.py` drives the real ROM-booted monitor
over UART, inspects the written disk, and checks both emitted opcodes and
executed return values. See the Zentaji guide chapter for supported syntax
and commands.

## Shared console model

The terminal model and bounded output taps now live in
`Anvil/Core/console_grid.pbi` and `console_mirror.pbi`. Pi4 keeps a compatibility
include; Zentaji uses the same implementation in its native acceptance, with
concrete callback signatures and unchanged zero/uninstalled behavior.
The core owns grid/style/cursor/wrap/scroll/viewport state, not hardware.
Boards supply the proportional-advance measurement when enabling that policy.

`tools/zentaji_console_grid_check.py` uses the tracked production Forge, strict
language maps, independent assembler bytes and the native CPU. It checks exact
model state, callback ordering/uninstall/reset and 10001 bytes without loss.
The existing A64 capture/console gate also passes four rotations, exact RLE CRCs,
45150 lossless bytes and styled terminal operations. Resident Zentaji console
rendering now uses this shared model in the counted graphical monitor.

The Zentaji UART can now feed both shared output taps after an accepted serial
write. Diverted messages and refused writes stay out; the prompt's screen style
is metadata only. Taps remain off until a consumer enables them. The expanded
`zentaji_console_check.py` executes 25 native transport/model cases, including
bounded overflow and 10001 lossless UART-to-grid bytes. Its live sleeping-input
check retains exact native replay. The counted text monitor has been rebuilt and
qualified through actual ROM disk/host-file boot, storage, text and keyboard paths.

## Native graphics bring-up

The graphics queue waiter uses the device's completion/error interrupt to wake
WFI promptly when its interrupt line is free. It borrows the line only during
the wait, keeps interrupt delivery masked, and restores device enable, core
enable, routing and priority before checking retirement. The existing prompt
timer still bounds the wait. A line already owned by other code keeps its
configuration and uses the bounded timer path. Completion reasons remain
latched until the queue validates the fence and retires the command.

`tools/zentaji_graphics_queue_check.py` covers eighteen native queue cases,
including early completion, completed work, occupied or enabled interrupt lines,
invalid CPU context, missing timer ownership, timeout, abort, fault and foreign
queue quarantine. Its completion cases require an actual WFI wake before the
timer deadline and verify exact restoration of borrowed interrupt state.

The graphics components now reserve an immutable, page-aligned arena below the
text reservation and supervisor stack. The memory HAL removes it, including
alignment padding, from payload/staging admission while retaining a 4KB staging
minimum. Graphics admission seals text admission; call text admission first.
A refused request changes no ranges. A GPU timeout, release or device loss does
not return this memory to applications.

`Board/graphics_display.pbi` owns the native pixel display and its advertised
two or three pinned image buffers. Present requires a retired native GPU queue;
completion means the hardware has latched the requested buffer. Wait sleeps
through the existing timer/WFI owner. Pending presentation cannot be released,
and foreign mode/stride/buffer/text ownership quarantines the owner. Images
are rendered by the native GPU, with no processor pixel fallback.

`tools/zentaji_graphics_memory_check.py` compiles these components with the real
owned startup. Eleven cases check independent memory boundaries, exact staging
capacity, refusal, text coexistence, native GPU pixels/fence/guards, display
latching, pending timeout, foreign-owner quarantine and release. A headless frame
must match the independently calculated CRC of the expected displayed pixels.
The original memory and text gates remain green.

The combined `tools/zentaji_vulkan_present_check.py` also executes real owned
startup, protected memory admission, public Vulkan image/allocation/barrier/
clear/fence calls, native display latch and an independent expected frame CRC.
It releases scanout before destroying the live Vulkan image/allocation.

Lib/Vulkan/vk_zentaji_shader.pbi now lowers verified typed IR into native
GPU shader code. It resolves declared input locations and block offsets,
supports scalar/vector constants, loads, composite extract/construct, stores
and float32 add/subtract/multiply, and records required push/uniform extents.
It also lowers combined-image sampling through the actual TEX2D boot-ROM
service. SSA registers avoid the ROM's documented scratch range, the GPU return
link is retained, and dead inputs do not manufacture resource requirements.
Vertex bindings include per-instance inputs. A target flag adapts Vulkan's
positive viewport Y to the native rasterizer without changing the SSA value.
Code is published only after successful validation and bounded emission;
unsupported operations and exhausted code/register storage leave it unchanged.

The native-only tools/zentaji_shader_check.py executes real SPIR-V parsing,
typed-IR adaptation and generated shaders on the GPU. Eight cases check exact
triangle pixels, interpolated RGB, push/UBO reads, scalar/vector arithmetic,
viewport orientation, padding/guards and atomic refusal. It separately compares
one generated shader against independent assembly. Two additional cases execute
nearest/bilinear sampling through the real ROM and compare complete triangle
pixels with independent integer-filter expectations. The public backend connects
this lowerer to Vulkan pipeline creation and sampled-image draw submission;
remaining unsupported IR operations are explicit refusals.

The native Vulkan backend now advertises opaque drawing and attachment loads.
Pipeline creation publishes two immutable native shader entries, retaining
resource extents rather than shader-module pointers. Submission rechecks target,
index and binding intervals, push/UBO extents, viewport/scissor and queue ownership
before launch. Commands, draw metadata and scratch stay in the driver's own 80 KB at the start
of the graphics window. Each clear resets full-target scissor state left by earlier draws.

Depth attachments are D32_SFLOAT, the unit's one depth format, stored as rows in
both tilings. `avkBackendMoreCaps()` offers them to the shared layer; other
backends answer zero there and keep their formats. Compare operations, depth
writes, load clears, attachment-clear rectangles, viewport depth ranges, depth-only
passes, vkCmdClearDepthStencilImage and buffer copies work. The unit has no NEVER
test, so such a draw submits no triangles. An empty fragment shader writes depth and
leaves every stored color as it was. Depth images cannot be sampled, and
there is no stencil and no second sample.

The unit clips at z >= 0 but not at Vulkan's z <= w. Generated vertex shaders
publish z - w in a free varying, and fragment shaders discard where it is positive.
This holds for every viewport depth range and also for draws without depth.

R5G6B5_UNORM_PACK16 is a color target and transfer format, stored as rows of 16-bit
texels in both tilings. The unit keeps the high bits of each 8-bit result. Clears go
to it as ARGB8888, so a cleared and a drawn color become the same texel. It is a
texture format too.

Viewports lie anywhere from -32768 to 32767, in steps of 1/128 pixel, also outside the
target. Indexed draws have a base vertex.

Transfers, clears and render passes may share a command buffer and run in recorded
order. A draw's index values and indirect arguments may come from the same submission:
`Anvil/Graphics/Vulkan/vk_late_inputs.pbi` closes such a pass again when its turn comes.
The Pi 4 does the same.

tools/zentaji_vulkan_scene.py runs described scenes through public calls in one boot
and computes every stored texel and depth from Vulkan's rules in exact fractions.
The depth, rgb565, blend_modes, texture, ordered and viewport checks of
tools/zentaji_vulkan_*_check.py use it. Each also proves that deliberately
wrong expectations are refused, and checks the device's own answers about formats.

tools/zentaji_vulkan_draw_check.py qualifies seven public API cases: actual
pipeline/render-pass/vertex/push/queue/fence execution, source-module destruction,
pre-launch refusal, scissor followed by full clear, uint16/uint32 indices using
nontrivial vertices, two hardware instances, zero sample mask and a second
scissored pass with LOAD preserving earlier pixels. Three cases also match an
independent headless frame CRC. Per-instance attribute addressing is implemented
but is not claimed as qualified by the instance-count case.

Public combined-image descriptors now resolve to a frozen ROM texture table in
the draw's record in the driver's own memory. Pipeline publication checks the
fragment binding against the portable descriptor contract. Sampling supports
BGRA8 and R5G6B5, normalized coordinates, equal nearest or linear min/mag filters,
and repeat, mirrored repeat or clamp to edge, the same for U and V. Different min/mag filters are refused before launch. Linear images use
their validated row pitch; native optimal images are tightly packed rows. The portable image-format query and creation
both require the explicit OPTIMAL_COLOR_ATTACHMENT backend capability before
accepting optimal render targets; texture-only backends retain their refusals.
The native backend advertises that capability and resets its texture-table state
on every draw, including a subsequent untextured pipeline.

tools/zentaji_vulkan_sample_check.py renders the source texture on the real GPU,
transitions it with a public barrier, then samples it through a second public
pipeline. Four cases cover linear/optimal source images and nearest/bilinear
filters. Independent integer-filter expectations check every RGBA pixel,
including fractional alpha on the filtered edge, unchanged source pixels and
exact native scanout CRC. Shader modules are destroyed before use; the flight
ledger must retain the sampler, image and view until retirement. Closed-record
probes check bounds, filter/layout/pitch refusals, null/truncated descriptors
and source/target aliasing without changing the queue.

Native blending now supports RGB SRC_ALPHA/ONE_MINUS_SRC_ALPHA and alpha
ONE/ONE_MINUS_SRC_ALPHA, both ADD. This is explicitly closed mode ALPHA_ONE,
which maps to hardware blend1. The older SRC_ALPHA-for-alpha equation remains
a separate portable mode and capability; the native backend refuses it instead
of silently substituting an equation. Format queries advertise blend availability,
while pipeline creation checks the exact requested factor against backend support.
The software executor supports both equations and now squares source alpha only
when SRC_ALPHA was requested for alpha. It keeps a wide numerator and rounds
once at the final UNORM8 write, avoiding the previous approximate destination
conversion's downward bias at half-alpha boundaries. Its Q16 source precision
and the native GPU's documented UNORM8 pre-blend quantization have separate
rational pixel expectations. V3D retains that existing equation and also supports the explicit ALPHA_ONE
equation in both legacy and ordered-list submission paths.

The unit's three other equations are offered under names of their own, with the same
factors for color and alpha: additive, multiply, and premultiplied alpha. Any way to
write them selects them; every other equation is refused at pipeline creation. Face
culling takes the front, the back or both sides, with either winding as the front.
tools/zentaji_vulkan_blend_modes_check.py checks each on both color formats.

tools/zentaji_vulkan_blend_check.py checks full RGBA with alpha zero, quarter,
half and one, plus a scissored second pass using attachment LOAD. Native GPU
cases also require independent scanout CRCs. Separate software-backend cases
execute the actual shared renderer on the native Zentaji CPU, against explicit
expected pixels for both equations; they are not a native graphics fallback.
The existing software backend reserves 64MiB internally, so that focused proof
uses a 128MiB machine. Native GPU proofs use the separate 32MiB component profile.
Neither profile changes the counted monitor's text boot memory requirements. A separate
Linux ASM headless run of the qualified native second-pass fixture also checks
all 256 RGBA words, the public queue/fence/cleanup result and an exact scanout
CRC. This bounded Linux case does not establish visible input or full platform
acceptance.

The shared Neon textured, line and outline pipeline builders now request ONE
for source alpha. V3D advertises that exact mode, emits the corresponding alpha
factor in both submission paths and budgets the extra blend packet on every
required transition. Its older SRC_ALPHA alpha equation remains available.

tools/zentaji_neon_pipeline_check.py compiles the actual production textured
pipeline builder and atlas fragment-shader generator into the native test.
Four GPU cases cover linear/optimal sources and nearest/bilinear filtering,
including binding1 sampling, push tint, zero UBO, dynamic viewport/scissor and
ALPHA_ONE blending. Every RGBA pixel and native display CRC is independently
checked. This qualifies these production components, not ChromeCreate, font
upload, complete line/outline shader execution or the resident lifecycle.

tools/zentaji_v3d_blend_packets_check.py executes both actual V3D emission
branches and packet encoders on the Zentaji CPU. Fourteen cases check exact
command bytes, guards and cached transition sizing for disabled and both alpha
equations. It also proves the source guard refuses retargeted metadata writes
and added CPU writes while accepting bounded command-metadata writes.
tools/zentaji_v3d_list_check.py runs the repaired existing closed-list fixture
on the native CPU at focused 35/40-list sizes, retaining its independent
property grader and adding ALPHA_ONE/hostile-mode checks. These V3D checks do
not execute a Pi4 GPU; that physical pixel proof remains owed. The repaired
fixture also compiles for Pi4.

The native backend now advertises ordered draw lists and rectangular attachment
clears. It preflights every record and nested snapshot before launching any item,
then sends them in one command list with one fence, up to 128 items or 510
commands. A longer pass continues in another list after that fence. Equal
viewport, scissor, pipeline and texture commands are sent once a list.
Only the first item applies the render-pass clear; later items preserve pixels.
The public fence signals only after final retirement. A later fault quarantines
the lease and all flight resources until reset instead of permitting retry/free.

tools/zentaji_vulkan_list_check.py executes six production Neon textured draws
with distinct push tints/scissors and an interleaved GPU rectangle clear. Eight
native cases check all RGBA pixels, final fence/scanout CRCs, linear/optimal
sources, both filters, clear-only lists, complete admission bounds, an unsupported
last sampler with no launch and same-command/fence retry, and a real later shader
fault with retained resource/destroy refusal and unsignalled fence. The maximum
4096-record list is preflighted; it is not claimed as a full execution stress run.

Native transfer uses Board/dma_transfer.pbi's dedicated channel7 with pinned
48-byte descriptors, up to 85 rows per batch. It bounds complete pitched spans
before launch, rejects overlapping data/private metadata and detects foreign ownership.
The hardware moves bytes at its own rate; bounded waits use timer/WFI when busy.
A deadline never cancels DMA or proves retirement. Timeout, device error or
foreign configuration permanently quarantines this owner until reset.

The Vulkan backend shares the first 2 KB of its idle private page between retired
GPU commands and DMA descriptors under the existing queue lease, 42 rows per batch.
The retired GPU fence at +2048 remains intact for presentation. It supplies buffer copy/fill/
update, and upload, readback and copy of image rectangles in both tilings: an
optimal image is rows too, so it takes the linear path. A foreign channel at initialization leaves
graphics usable with BUFFER_TRANSFER/LINEAR_TRANSFER absent. Display buffers
remain conservatively excluded from both transfer source and destination spans.

tools/zentaji_dma_transfer_check.py checks nine native cases: 100-row copy/fill
across descriptor batches, reuse, bounds/alias/context refusals, foreign initial/
idle registers, a real later descriptor fault, timeout with late completion,
and disjoint rows sharing one allocation without touching the source bytes.
tools/zentaji_vulkan_upload_check.py follows mapped staging data through public
fill/copy/update/upload commands and the production Neon sampling shader. It
checks linear/optimal and nearest/bilinear, all channel values/bytes and scanout
CRCs; linear cases also check pitched readback and optimal cases whole-image
copies between separate allocations. A 100-row backend copy crosses three
descriptor batches and proves the retired GPU fence stays intact. Two owner-loss
cases additionally check repeated public device loss, unsignalled fences and
retained buffers/memory/images with destruction refused. These are Windows component proofs.

The native-core rounding repair on compiler main `fda44fac5` passes the same Linux optimal/bilinear guest
that exposed 13 low red-channel results: exact staging/transfer/texture bytes,
all RGBA pixels, scanout CRC and the retired GPU fence across 100 DMA rows now
match. A Linux public owner-loss case also retains resources and refuses
destruction. The native helper passes 29,301 inputs under 12 host floating-point
configurations on both Windows and Linux. These are headless Linux component
proofs; full platform, visible-input and physical-device acceptance remain owed.
The strict-arithmetic compiler repair at `943213eab` passes independent native
FMATH/VMATH checks on Windows and Linux: 142,117 scalar bit/flag outcomes and
4,560 vector operations. Full Linux frontend and interaction/platform
qualification remains open.
Resident font integration and the managed display adapter still precede
graphics boot.

The managed display owner now leases private planes carved outside the Vulkan
heap. Writer tokens survive plane rotation and are never reused on display
restart. DMA completion and a retired producer GPU fence precede presentation;
pending latches and submitted or quarantined writers prevent reuse/release.
The composition pins its source and holds the external GPU lease. The native
`tools/zentaji_display_writer_check.py` case checks two GPU colors, DMA row/page
guards, actual scanout CRCs, stale tokens, premature presentation/release and
real DMA ownership loss. This primitive is not yet the resident Neon adapter.

`Lib/Vulkan/vk_zentaji_present.pbi` connects a public image to this owner.
`AnvilVkZentajiPresentBegin(image)` returns a writer token while pinning the
image and its allocation and acquiring the external GPU lease. The image must
match the display geometry, have BGRA8 format and transfer-source usage, and be
in GENERAL or TRANSFER_SRC layout. Both linear and this backend's private
optimal images are supported. Abort releases an unsubmitted writer; Commit
copies with native DMA and waits for the display latch before dropping pins.
Uncertain retirement retains the resources and quarantines the GPU lease until
reset. `AnvilVkZentajiDisplayWindow()` reads the native display geometry and
descriptor buffer count, carves page-rounded private planes from the end of the
protected graphics arena, starts the managed display and gives Vulkan only the
remaining window. Call it before any Vulkan heap discovery or allocation.
An undersized arena is refused before hardware setup. Native coverage:
`tools/zentaji_present_pin_check.py`.

These components are not yet connected to the counted monitor composition or
the resident shared Vulkan/Neon Arcade presentation adapter. The shipped monitor remains
text; resident adapter/font integration and graphical boot remain owed.

```text
python tools/zentaji_graphics_memory_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_present_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_shader_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_draw_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_sample_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_blend_check.py --backend native --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_blend_check.py --backend software --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_depth_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_rgb565_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_blend_modes_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_texture_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_ordered_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_vulkan_viewport_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_neon_pipeline_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_v3d_blend_packets_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_v3d_list_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

## Native text output

`Board/text.pbi` uses the machine's text PUTC, CLEAR and hardware scrolling.
The console decodes its UTF-8 byte stream to BMP cells; unsupported supplementary
characters and malformed completed sequences render the replacement character.
Serial receives the original bytes. Message diversion happens before either
transport, so background messages retain the shared routing policy.

Before loading settings or admitting payloads, `Board/memory.pbi` reserves a
page-rounded cell extent below the supervisor stack. Its size is the largest
grid over every advertised mode and every hardware font. The complete extent
is initialised, including cells that later mode/font changes can expose. The
memory HAL reports it as owned and removes it from the payload/staging window.
This boot-time decision is immutable. A profile with no usable grid or insufficient
RAM for both text and the existing 4KB staging minimum retains serial output.

Services retain the resident text/display owner. Ordinary payloads receive both
disabled and must return them quiescent; Anvil refuses to overwrite a live
foreign layer or display. Changed resident ownership fails with 0x5B05 rather
than resuming a false prompt. Text mode does not claim the pixel graphics
capability or change the service table. The application-facing text interface
is separate remaining work.

```text
python tools/zentaji_text_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_monitor_check.py --zen-tools <tools/zentaji directory>
python tools/zentaji_boot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory> --native-text --case text
```

The component proof executes the actual compiled console and memory HAL, with
independent expected cells, protection and guard checks, native CPU/RAM
comparison and headless frame hashes. It covers UTF-8/controls/scroll, retained
mode/font growth, release/reacquisition, ownership refusals and serial fallback.
The monitor and boot checks use the counted ROM-loaded product. No visible host
window or physical input proof is implied.

## Application text cells

ABI1.16 supplies a portable, versioned text-grid service at slot208, separately
from the pixel console and existing native input protocol. Applications query
its format/dispatch, open a session and use bounded rectangle writes/fills,
cursor placement, synchronous hardware scrolling and next-frame presentation.
PRESENT uses the qualified timer/WFI owner and has a finite timeout, allowing
an editor to poll input and sleep between frames. No kernel RAM address or raw
device address is part of the application contract. See
[Native text](../docs/NATIVE_TEXT.md) for layouts, operations and errors.

The monitor retains its protected cell reservation. Diagnostics remain on serial
while an application owns text. Close and return retire the session, clear its
whole protected capacity (including rows hidden by a shrink) and restore the
monitor cursor; foreign hardware state fails-stop0x5B05.
The shared service-table owner manages scope on every architecture. Targets
without a bound text provider honestly answer ENOSYS. This interface supports
the planned built-in editor; the editor and genuine guest compiler remain work
to do.

```text
python tools/zentaji_text_service_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_text_boot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_text_live_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The component proof executes actual provider/lifetime code with independent
cell, status and memory-bound expectations, ring-origin/stride/resize cases,
presentation/timeout, full native CPU/RAM and exact headless frames. The
product proof uses ROM disk boot and real separately compiled PMFs to discover
the table/dispatch, render cells, present and return with both text/input open;
a damaged text owner must fail-stop before any false prompt. These remain
headless Windows proofs, with Linux and visible host interaction separate.

## Native keyboard and mouse

`Board/input.pbi` owns one bounded drain of the machine's keyboard queue. It
uses native HID usages and host-resolved characters, including the supplied
auto-repeat marker. It adds no synthetic repeat timer or second keyboard layout.
The prompt receives the existing normalized ASCII/navigation events. Keyboard
events also cancel long commands and autoboot through the shared cancellation
mux; releases and cancellation notices alone do not abort commands. Payload
focus protects its event queue from that command consumer.
The portable prompt accepts a distinct queued-event admission result, claims
local ownership for accepted physical text/navigation, and skips byte translation
for those already-normalized events. Num Lock changes close an old keypad
navigation state before new text is admitted and preserve its matching release.

The existing slot39 NativeInputApi1.0 provider is independent of graphics. It
offers keyboard/mouse events, validated payload request buffers, monotonically
owned contexts, focus generations and bounded nonblocking polling. Raw HID edges
and typed events retain separate lanes; repeats add typed events without fake
physical edges. Open, flush, overflow, close and payload return fence held state
and stale queued input. Mouse positions clamp to current display pixels; the
existing wire carries three buttons and signed16-bit wheel steps. Unicode text,
side buttons and gamepads are not silently reinterpreted as that wire format.
No gamepad state, rumble, capture mode or input interrupt enable is installed.

Service payloads retain the hardware owner, with automatic NUI cleanup before
the prompt resumes. Ordinary payloads receive it quiescent. A return that leaves
mouse capture or input interrupts enabled halts with0x5B06; the monitor does not
overwrite the foreign owner to appear recovered. Geometry changes produce one
cancellation and require the client to close/reopen. The prompt continues using
the qualified timer/WFI idle backend. Application polling remains nonblocking.

```text
python tools/zentaji_input_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_input_boot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_autoboot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory> --keyboard-cancel
```

The input component compiles the production backend, NUI/focus owners and
cancellation code. Recorded device events prove exact typed/physical/pointer
results, held fences, hardware overflow, quarantine recovery, geometry changes,
explicit flush, bounded pumping and command cancellation, with complete
native CPU/RAM/device digests. The product checks boot separately compiled
applications from disk through the ROM, real PMF/SHA loader and actual slot39;
they also cover return with an input session open and unsafe hardware returns.
The monitor check includes keyboard-only commands, caret editing, sleep
cancellation and exact headless frames. Visible host input and Linux execution
remain separate proofs.

During ARM regression, the test interpreter's unsigned-offset load decoder was
found treating LDRSW as a store. The compiler's emitted words were correct.
The oracle now decodes both opc bits; raw-word sign/width/SP/ZR/alias/offset tests
verify values and absence of memory writes, and reject the former store and a
zero-extension defect. `tools/rxbreak_emitted_check.py` exercises normalized
keyboard cancellation and payload-focus preservation using that repaired oracle.
The editor regression gate now follows the shared touch/CRLF owners, portable
prompt callbacks and scheduler, and the current payload-entry method. Its clock,
echo and idle-readiness leaves remain scripted; the dispatcher/editor/accounting
procedures are production code and their fault mutations remain required.

`Board/clock.pbi` supplies `Ticks()` from the CPU's TIME register and `TickHz()`
from the timer device's read-only frequency. `Board/prompt_idle.pbi` selects the
Zentaji CPU runtime and implements the three prompt-idle HAL methods. The
runtime in `Anvil/Kernel/Zentaji/zen_cpu.pbi` is the byte-identical shipped
guest library, with its source revision and hash in `PROVENANCE.json`.

The board's interrupt owner must reserve the calling core's timer and configure
line 1 as a level source, enabled above that core's interrupt threshold. Anvil
must already be running in its required supervisor context. Then call
`ZentajiPromptIdlePrepare(maxMicroseconds)` with a 50-2000 microsecond deadline.
It refuses an active timer, a nonzero period or pending timer status, an
inadmissible interrupt, a busy interrupt context, or a second reservation.
It reads the machine frequency and rounds the interval down; an interval
smaller than one machine tick is refused.

The backend uses the calling-core MMIO aliases. It never changes global timers,
other cores' timers, line configuration/routing, interrupt enables or thresholds.
Before each wait it rechecks its reservation and interrupt admission, masks
delivery, and rechecks again. It arms one bounded timer and executes actual
`WFI`. WFI wakes with delivery masked; another enabled pending source can return
early. The backend disarms its timer, clears only its FIRED reason, restores the
inactive compare value, then restores the original STATUS. It does not consume
another interrupt or require an idle-timer handler. Timer history counters reflect
the use of this reserved resource.

`ZentajiPromptIdleRelease()` unregisters an inactive, unchanged reservation.
It can release after the board disables interrupt admission, but refuses a
foreign timer configuration rather than overwriting it. The board owns timer
and interrupt-controller configuration before registration and after release.
The monitor serializes prepare/release and keeps one prompt registration at a
time. Other code must not use that timer while it is reserved. The deadline bounds
hardware timer scheduling; host scheduling latency and service execution are
separate from that interval.

The actual `Anvil/Core/prompt_scheduler.pbi` decides whether work, queued input
or software PWM allows sleeping. `HwPromptBoardService()` currently has no
additional board maintenance hook.

The monitor binds `ZentajiPromptEventIdleWait()` as a prompt-only provider.
It temporarily borrows otherwise unconfigured serial/input interrupt lines,
enables receive/key/mouse wakeups, and sleeps for at most 16ms. Already queued
input skips sleeping. Before returning it restores interrupt routing, enables,
timer ownership and CPU STATUS; it does not consume input events. A drained
serial receive latch is cleared before the final FIFO recheck. Foreign device
or interrupt ownership falls back to the original bounded wait.

The shared scheduler's optional provider uses its existing hardware wait by
default and after unbinding. Binding while a provider is active is refused.
GPU, DMA and disk completion waits keep their original 2ms bound. The 16ms
prompt bound is a hardware deadline, not a guarantee of host scheduling latency.

`tools/zentaji_event_idle_check.py` checks 28 native cases across both cores:
timer and early event wakeups, queued input, foreign ownership, unbinding,
STATUS restoration, stale receive status and binding refusal during a callback.
`tools/zentaji_host_gpu_boot_check.py --zen-tools ZEN --keep PROOF` boots the
counted monitor through the actual ROM on the host GPU at 1024x768 and checks
the shared header, exact logo/sparkle pixels and guest graphics fault state.
It deliberately observes the resident prompt for 20 seconds; that deadline is
not a normal guest exit, a calibration result, or physical-input acceptance.

Run the focused proof with the current external Forge and matching Zentaji tools:

```text
python tools/zentaji_idle_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The check compiles the production backend and shared scheduler, compares complete
image bytes with independent assembly, and executes 32 native CPU-state and
RAM cases on cores 0 and 1. It exercises reservation and admission failures,
timer preservation, input admission, early interrupt wake and STATUS preservation.
Only unrelated service lanes and queued-input providers are adapters. Timer,
CPU, clock and interrupt behavior use actual emulated hardware. A two-second
headless live run keeps service lanes active and verifies startup-adjusted CPU
use below 20%, with exact recorded native replay. This is currently a
Windows execution proof; Linux execution and visible input remain unverified.

`Board/console.pbi` adopts serial port 0 without resetting it, draining RX,
changing baud or clearing counters. The monitor must exclude block/DMA users;
adoption refuses active TX/RX block transfers. Reads preserve all byte values,
including NUL and 255. Read readiness never consumes input. Healthy blocking
input uses the qualified timer/WFI backend above; missing idle admission or
lost transport ownership returns -1 and records a fault instead of spinning.

Transmit pressure, bounded polling and drain have a 4096-probe ceiling and a
100 ms machine-time deadline. These ceilings are upper bounds, not promised
wait durations; a fast polling loop may exhaust its probes earlier. Drain checks
actual timed TX completion. Baud changes require an empty, unowned transmitter;
zero selects the machine's unpaced mode. Logical detach preserves configuration
and queued bytes. Drop reporting combines rejected writes with the hardware
counter delta for the attachment, frozen at detach.

`Anvil/Core/console_bytes.pbi` owns the existing byte-string and CRLF output
helpers shared by all four transports. `Anvil/Core/input_byte_state.pbi` owns
CRLF normalization state used by the shared input queue. The existing ARM
board-global compositions include this guarded state at their original position.
The Zentaji console proof compiles the actual shared input queue and line editor;
it dispatches their events without duplicating their implementation.

```text
python tools/zentaji_console_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

Twenty native full-state, RAM and exact-output cases cover byte/UTF8
output, nonconsuming readiness, editing/cancel and cross-line CRLF, pressure,
drain, adoption/detach, baud validation, DMA ownership and timer-backed input.
They also check nested/partial/newline message diversion, unbound output,
drop-newest overflow, FIFO wrap, fatal abandon and unregister/register behavior.
A two-second headless live input wait also has exact recorded native replay
and checks startup-adjusted host CPU below 20%. This is a Windows component
proof. `Anvil/Core/console_messages.pbi` now owns background-message byte
routing once for all four transports. A registered drain receives bracketed
output; ordinary console bytes stay on the wire. With no drain, brackets do
not divert anything. A concrete unbound callback target plus a separate bound
flag makes this optional service compile in standalone diagnostics without
claiming that a log has been installed. Registration/writes remain serialized;
the drain must not print, and callback entry is guarded against reentry.

The console supplies `PrintChar` over `UartWrite` and selects the existing
`Shared/A64/string_out.pmi` guest formatters unchanged. Despite the historical
folder name, those procedures contain no CPU instructions or hardware access.
Their revision and byte hash are recorded in `PROVENANCE.json`. Forge routes
Print/PrintN to ordinary formatter calls before shared call analysis, so those
edges also participate in recursion and callback checking. Dynamic `.s` runtime
operations and floating conversion-to-text libraries remain separate work.

```text
python tools/zentaji_prompt_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

This compiles the complete production `parse.pbi`/ReadLine, input queue, editor,
message log and scheduler with the real Zentaji console/timer backend. Five
native full-state/RAM/exact-output cases cover editing, cross-line CRLF,
case-insensitive words, full-width hex parsing, Ctrl-C, normalized keyboard Tab
refusal in the log, line truncation and fair background service. Serial Tab is
intentionally ignored by the existing byte translator; the refusal case feeds
a normalized key event through the real event API. A two-second live ReadLine
wait keeps service lanes and message routing active, checks CPU below 20%, and
has exact recorded native replay. Providers for unavailable display, mouse,
network, radio maintenance and log-file notification are counted test adapters.
They are not implemented Zentaji devices. This is still a component composition,
not a complete monitor image, command dispatcher, ROM boot or physical input proof.

## Owned privileged entry and ROM handoff

`Anvil/Kernel/Zentaji/startup.zen` now establishes Anvil's supervisor entry.
It runs before an ordinary compiled frame and uses no incoming stack. It checks
core 0, reset STATUS, disabled page protection, the documented device table and
boot source, actual RAM and image/stack separation. Successful entry installs
a 4 KB-aligned table for all 64 causes and a private stack below the ROM's top 1 MB
workspace. Other cores stay parked. Interrupt delivery stays masked; the board
still owns routing and the later idle-timer reservation.

Compiled entry receives r1=device table, r2=boot source and r3=context, with
r4..r15 zero and a valid return link. Callable `--entry-returns` startup
may return its result to a final halt; ordinary Forge startup halts itself.
The 128-byte version2 context records the incoming stack, actual RAM,
owned stack bounds, vectors and image extent. `boot_context.pbi` supplies the
field constants and bounded validation for the compiled monitor. Version1 stays
readable with its final reserved word zero; version2 publishes the owned CPU
payload-call address there. Default stack
size is64 KB; the packer accepts aligned sizes 16 KB..1 MB and startup checks that
the selected size fits the actual machine. At least 2 MB RAM is required.

Every unhandled cause reports cause/PC/info on serial0 and halts. Causes 13..15
use NEPC/NEINFO; other causes use EPC/EINFO. The report has no stack dependency
and bypasses ordinary console/message state. Raw output skips an active TX block
transfer and has a finite 4096-probe budget per byte under FIFO pressure. This is
best-effort fail-stop reporting, not trap resumption, page-protection recovery,
payload return recovery or secondary-core startup.

Wrap a Forge result and its matching compiler source map:

```text
python tools/zentaji_boot_image.py compiled.zex anvil-entry.zex --zasm <zasm executable>
```

The original payload stays at its original addresses, without relocation. BSS
becomes zero bytes at its original addresses before the appended startup slab.
The output is a supervisor ZEX with a new entry and CRC; input flags/reserved
fields, extents and CRC are checked, with a 64 MB input payload/BSS pack limit.
The tool emits `.boot.json`, `.asm` and `.zmap` beside the image and publishes
all four as one rollback transaction. It refuses collisions with its compiler
inputs, input source map or startup source. This tool supplies architecture
entry, not a board composition or PMFBOOT architecture identifier.

The merged map retains the compiler's exact instruction rows and source hashes.
New startup rows come from the production ASM assembler, rebound to the actual
startup file and physical lines. Embedded guest data, padding and LIQ trailing
words acquire no synthetic breakpoints. The map hashes the final wrapped image;
invalid input identity, rows or merged limits refuse before publication.

```text
python tools/zentaji_startup_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

Twenty real native full-state/RAM cases check direct entry, RAM rounding,
owned SP/EVEC/context, rejected table/status/core/source/protection/size/overlap,
original BSS, minimum stack, callable entry return, damaged-SP BRK and raw TX-block exclusion, NMI and
watchdog reporting. All64 vector slots are independently checked. Both actual
ROM boot routes load the compiled entry and then also reach the complete shared
ReadLine composition with timed serial input and service/message activity.
The latter still uses the previously documented counted adapters for unavailable
hardware. Native source break/step reaches startup and original language source;
publication rollback, input collisions and damaged maps are checked too.
Actual host MCHECK injection, visible input and Linux remain unverified.

Next are the production monitor command composition and startup integration,
the remaining runtime/compiler facilities and production payload/service ABI.
Durable disk backing and the shared file-service lifecycle are implemented below.
ROM must load Anvil, and Anvil must then reach the shared prompt and load
applications. The built-in Forge must ultimately target Zentaji itself only.


## Shared storage journal

The shared redo journal in Anvil/Storage/journal.pbi stages up to 16 complete
4 KiB home blocks. The format reserves two marker blocks followed by 16
payload blocks. All addresses in the API are 512-byte sector numbers aligned
to eight sectors. The caller supplies the volume bounds, reserved journal
address and range reader, writer and flusher.

Each marker starts with the eight-byte PMFJNL1 magic and NUL, a 32-bit entry
count and a zero 32-bit field. Entries start at byte 16. Each has a 64-bit home
sector number, a 32-bit CRC-32 of its payload and a zero 32-bit field. The
marker ends with a CRC-32 of its first 4092 bytes. The integer fields are
little-endian. A blank marker is all zeroes.

Commit flushes the payload before publishing the two identical markers in
separate write-and-flush steps. Home blocks become durable before either
marker is cleared. Recovery validates all addresses and payload checksums
before replaying. If neither marker is valid, an interrupted marker write
beside a blank copy can be discarded. Conflicting records and damaged
payloads refuse recovery without modifying the medium.

The backend must preserve completed flushes through restart and confine
partial writes to the addressed range. Zentaji's transaction writer uses
ZentajiDiskWriteBuffered and explicit flushes. FAT32 and exFAT writes retain
FUA. Read-only mounts can open a clean journal and require a writable medium
if replay is pending.

Run the native persistent-image checks with the existing Zentaji tools.

```text
python tools/zentaji_journal_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The check restarts the emulator at commit and replay boundaries and injects
torn block fixtures. Physical media power-cut behavior and the filesystem's
volume, directory, extent and allocation layers remain open.

## Block storage and shared FAT32

`Zentaji/Board/disk.pbi` supplies the existing filesystem range callbacks over
Zentaji's 4096-byte block device. Register `ZentajiDiskRead`, `ZentajiDiskWrite`
and `ZentajiDiskFlush` with `FatSetRangeReader`, `FatSetRangeWriter` and
`FatSetBlockFlusher`. The shared filesystem continues to use 512-byte sectors;
partial physical-block writes use read/modify/write. There is one serialized
controller owner on one core and one outstanding command. Other medium writers
must be excluded for the entire acquisition, including read/modify/write.

The board first establishes normal supervisor context with masked delivery,
configures its bounded idle timer, then calls `ZentajiDiskOpen(instance)`.
Acquisition requires exclusive ownership and a quiesced previous owner; disabled
registers do not prove that old DMA has finished. The driver checks the device
table before accessing a disk instance, refuses enabled or dirty controllers,
and retains the old disabled ring configuration and IRQ enable for close.
It does not configure INTC or reserve another timer. A routed disk IRQ can wake
it early; otherwise the reserved per-core timer bounds each sleep.

`ZentajiDiskRead(lba,count,buffer)` and `ZentajiDiskWrite(lba,count,buffer)` use
512-byte units and return 1 on success, 0 on refusal or failure. Zero-length
requests are allowed after state/range validation. RAM extents and overlap with
private driver storage are checked. `ZentajiDiskSectors()` reports capacity in
512-byte sectors. `ZentajiDiskTimeoutUs(us)` selects a representable 1..2000000 us
deadline; the default is two seconds, with an additional finite probe budget.
`ZentajiDiskLastError()`, `ZentajiDiskErrorText()` and
`ZentajiDiskDeviceStatus()` distinguish admission, device and completion errors.

Every DMA uses private aligned rings and a private bounce buffer. A timeout
quarantines them until a matching completion actually retires. Caller RAM can be
reused after a failed call returns. A timed-out write can still modify the medium
later; failure is not rollback or a multi-sector transaction. `ZentajiDiskClose()`
is nonblocking and refuses while DMA is pending or ownership/completion identity
is uncertain. Successful close restores the acquired disabled configuration and
resets the emptied private queue indices. Mode 0 is closed, 1 ready, 2 quarantined.

Persistent emulator `disk` bindings now sync FUA writes and FLUSH to the host
image before successful completion. A host I/O failure returns status4 and raises
MCHECK on the latched queue producer core; partial host writes may have occurred.
Use exclusive ownership of the image. Explicit `disk-memory` bindings isolate
writes for debugger snapshots/history. Recordings preserve initial disk bytes
in separate sidecars and persistence outcomes; replay never writes source images.
Physical media power-loss behavior remains unverified. The ROM now resets its empty owned queues after both boot READs
complete, then disables and clears their descriptors before entry. The driver can
therefore acquire that same boot disk without treating disable as cancellation.

```text
python tools/zentaji_disk_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

Twenty actual Forge/reference-assembly/native cases compare complete state,
RAM and independently expected medium bytes. They cover unaligned and cross-4KB
I/O, full and partial writes, phase wrap, read-only/bounds/context/ownership
refusals, flush, device errors, timeout quarantine, late DMA, caller-buffer reuse,
corrupt completions and actual core1 execution. Scenario6 uses an actual persistent binding and requires the complete host image
to equal the independent expected medium after FUA writes and FLUSH. Other
transport cases use explicit private memory bindings.

A further case compiles the unchanged full `Anvil/Storage/fat32.pbi`, binds these
real disk callbacks, and runs under Anvil's owned supervisor startup, stack and
vectors. It mounts an MBR partition, walks root/allocation metadata with expected
corrupt-chain refusals, reads a fragmented file, rewinds, reads chunks and checks
EOF/not-found behavior. Native state and RAM match, independent expected file
bytes match, and the read-only medium stays unchanged. This is a component proof
with direct owned startup, not the full storage facade, exFAT,
a writable filesystem transaction proof or the complete monitor command loop.


```text
python tools/zentaji_disk_boot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

This boots the compiled driver through the actual ROM on disk0 and disk15, enters
Anvil's owned supervisor startup, and reacquires the same disk. It reads the boot
header and payload using 512-byte range callbacks, refuses a read-only write,
closes, reopens and reads again. Full native state and RAM match; independent
header/payload bytes match; final queues are empty and disabled; host images stay
unchanged. The fixture uses the production Forge startup (including its global
initialization) and a bounded one-million-instruction allowance. The native tools
must include the ROM queue-reset fix. This closes boot-disk reuse; it does not link the complete monitor/storage
composition. Durable writable backing is covered separately by the persistence
and actual driver checks.


## Shared file services and portable clock policy

```text
python tools/zentaji_storage_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

This composes the complete unchanged FAT32, exFAT, filesystem dispatch and
HwFile/HwDir libraries with the actual Zentaji queue driver, supervisor startup,
HAL vocabulary, console and portable wall clock. `Board/storage.pbi` owns disk
selection, mount admission, the shared seam's mounted/writable/writer values,
and clean shutdown. It does not introduce a second file implementation.

The guest creates a file, reads sequential and random offsets, shrinks it,
creates a folder, renames into a long path, grows the file, creates/removes an
empty folder and deletes another file. It verifies writer disarming, read-only
admission without disk submission, not-found, cross-volume rename refusal and
refused partition switching while a file is open. Directory enumeration and
allocation/root walks use their real APIs and callbacks. Each write uses an
ordinary persistent host disk binding. Full native state and RAM and the
host image match. An independent byte-level oracle checks MBR/BPB, both FATs,
LFN ordering/checksum, dot links, exact file bytes, six reachable allocations
without leaks, FSInfo free count, clean status and the UTC write timestamp.
This is a component proof, not the complete monitor, a ROM-launched file command
or physical power-loss test.

The shared wall clock now admits RTC provenance through
`WallClockRtcAdmit(0|1)`, explicitly controlled by a validated hardware provider.
All compositions start with RTC admission off. Revocation makes an existing RTC
anchor untrusted while retaining its value/provenance for inspection. Manual and
SNTP provenance remain independent. Init/Clear do not unregister hardware. The
Pi5 provider registers after validating its RTC reading; the shared core no
longer selects RTC policy by ARM chip ID. The original Zentaji fixture exercises admission,
invalid registration and revocation as policy tests. The board now also has the
actual RTC binding described below. `HwMicros()` now derives bounded signed
microseconds from hardware TIME/TIME_HZ for shared services and profiling, with
checked arithmetic; the fixture checks it against independent tick brackets.

The compiler prerequisites are natural scalar record alignment and static
DataSection integer/fixed-text tables, including ordinary `?label` addresses.
They preserve the shared libraries' table definitions. Large generated assembly
uses a linear line reader and dense source metadata; all original include paths,
lines and hashes remain represented in instruction maps. General managed strings,
compound record fields, floating Data and Read/Restore remain distinct compiler
work. Full monitor/command composition remains unfinished.


The exFAT path can also start at the real ROM rather than injecting the image:

```text
python tools/zentaji_storage_check.py --filesystem exfat --boot-disk 15 --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The boot fixture places the selected Anvil executable in the disk boot area and
an MBR exFAT partition at sector 4096. The ROM loads Anvil and hands over disk 15;
the production lifecycle adopts that instance, mounts the partition, executes
the same writable file operations, cleanly releases storage and reopens the
persisted file. Native full state, RAM and host image match. An independent
oracle checks boot-region checksums and clean flags, unchanged backup and boot
payload, file entry-set/name hashes, upcase-table checksum, exact file bytes,
eight reachable bitmap allocations without leaks/crosslinks and UTC timestamps.
FAT32 allocation walks run normally; exFAT explicitly refuses those two APIs
until its format-specific corruption-safe walker exists. That limit is checked,
not silently treated as successful enumeration.

FAT32 also passes the complete writable proof using the production lifecycle,
including invalid/unconfigured selection, repeated bring-up without disk
submission, refusal to reconfigure an acquired medium, refusal to shut down an
open file, clean shutdown, repeated shutdown and reopen. These are component
compositions with actual device queues; no monitor command parser is substituted.

## Monitor commands for automation

Use `up` or `uptime` to read `uptime <seconds> boots <count>`. The RTC boot
trail supplies the counter across a ROM reset. A machine with an unavailable
trail reports `?`. `screen timing`, `screen times` and `screen boot` print
the recorded milestones for this boot in milliseconds.

`screen displays` lists the native host-window connector, index 0, and its
current mode. `screen 0` blanks it. `screen 1`, `screen on 0` and a bare
`screen` wake it. Use `screen status` to poll power without waking the
display.

Run `python tools/zentaji_command_names_check.py` to compare literal top-level
Pi 4 and Zentaji names, including aliases. The package and network monitor
checks exercise command behavior on the running Zentaji guest.

## Ethernet through the host NAT

Add `net` to the Zentaji machine description and run it with the native
live host. In Anvil, `net` shows attachment and address state, `dhcp` requests
a lease, and `ping` and `dns` use Anvil's shared IPv4 stack. The default NAT
lease is `10.0.2.15`, with gateway `10.0.2.2` and DNS `10.0.2.3`.

Use `net show` for the configured TFTP server, DNS resolver, and live interfaces.
`net down` and `net up` stop and reopen Ethernet. A complete static address,
netmask and gateway take precedence when the link reopens. Use `settings save`
to keep them across boots.

To receive a file into guest RAM, add `forward tcp 15001 5001 127.0.0.1` to
the machine description. At the Anvil prompt, run `map` and use its staging
address in `net recv 5001 <address> <maximum-bytes>`. The port is decimal and
the address and limit are hexadecimal. Send the file over TCP to localhost
port 15001, then close the sending side. Anvil reports the received length
and SHA-256. The `readback` command can verify the deposited bytes over UART.

The shared UDP console is available on guest port 5555 once Anvil has a
lease. A machine description line such as `forward udp 15555 5555 127.0.0.1`
allows a local UDP client to send commands. The serial console is available
throughout, including when Ethernet is detached.

`net ipv6` shows link-local configuration, neighbor discovery, and the last
echo result. On a live machine with host entropy, wait for `link-local ready`,
then run `net ipv6 ping <assigned-source> fe80::2` with the address from that
report. The virtual Ethernet peer answers discovery and echo locally. Poll
`net ipv6` for echo state 4 and the job number. With the default MAC the
assigned source is `fe80::5054:ff:fe12:3456`. The upstream NAT provides IPv4
connectivity. The emulator's host-socket device is a separate interface.

Use `wifi show` to list Anvil's four guest profile slots and the legacy entry.
For example, `wifi ssid 2 Bench West` sets the name, `wifi phrase 2 <phrase>`
sets its passphrase, and `settings save` writes both to the guest disk.
`wifi find Bench West` looks up the exact name. `wifi forget 2` clears slot 2,
while bare `wifi forget` clears the legacy pair. The listing masks passphrases.

`wifi ip` and `wifi addr` report the guest Ethernet MAC, IPv4 configuration
and DHCP state. They also work on machines with host radios disabled.
`wifi status` includes this guest report followed by the host Wi-Fi status.

`wifi bus`, `wifi transport`, and `bt diag` read the shared RAD1 transport.
They show the access mode, guest profile capability, request number and name,
worker state, and published result length in bytes. The same request is
visible through either radio. Use `wifi result` or `bt result` to read its reply.

`wifi chan [count]` and `wifi channel [count]` sample at 50 ms intervals.
The default is 100 samples and the maximum is 2000. Windows reports the
interface channel. Linux reports the active access point's frequency and
channel. The result shows transitions and read failures. Read longer runs
with `wifi result` after the prompt returns.

`wifi incidents` and `wifi log` show the guest disk's `WIFILOG.TXT`.
Anvil saves failed managed joins, a confirmed disconnection observed after
an association, and the subsequent recovery. Status observations come from
`wifi` or `wifi status`. The prompt records a pending join's outcome even
if the operator never runs `wifi result`. Reading a result again preserves
the incident count. The newest 48 KiB survive reboot on a writable disk.
Guest history can be read with host radios disabled.

`bt scan [units]` starts a Bluetooth Classic inquiry. One unit is 1.28 seconds.
The default is 4 units and the accepted range is 1 through 48. A pending
inquiry returns to the prompt and `bt result` reads its outcome. Older runners
accept a bare scan with their original duration and refuse explicit durations.
`bt devices` lists cached devices without starting an inquiry.

`bt down` closes the guest Bluetooth transport to new requests. An inquiry or
pairing already submitted may finish, and `bt result` can still read it.
Wi-Fi continues to use the shared mailbox. `bt up` verifies the host adapter
before enabling Bluetooth requests again. Host power, firmware and baud are
managed by the host OS. A freshly reset machine starts with Bluetooth enabled
when the machine description includes a radio.
These settings travel with the guest disk. With Windows WLAN or a Linux
Wi-Fi adapter managed by NetworkManager, and with
`radios manage`, bare `wifi join` or `wifi connect` tries the guest entries
in slot order and the older single entry last. Open and WPA2-Personal/AES
infrastructure networks are supported. Use `wifi result` while an operation
is pending. `wifi rejoin` and `wifi reconnect` request a fresh association.
The guest credentials are used for a temporary connection. To use a profile
already saved on the host, use `wifi profiles` and `wifi join <host profile>`.
The Linux package enables status, scan and profile listing by default. Start
`./start-zentaji.sh --radios` to allow association under the host user's
NetworkManager permissions. On Linux with BlueZ, `bt status` reports the adapter
and its power state. `bt devices` lists cached devices and `bt scan` runs a
Bluetooth Classic inquiry. With `--radios`, `bt pair AA:BB:CC:DD:EE:FF` uses the
host pairing agent and checks the device's paired state. Poll with `bt result`.

Use `touch status` to check the attached surface's contact capacity. When a
surface is fitted, `touch points [seconds]` streams changes with the input ID,
phase, physical coordinates, rotated console coordinates and machine timestamp.
Press a key to stop. The default is 15 seconds. `touch trace` prints the last
32 prompt events. `touch axes <swap> <invert-x> <invert-y>` saves three 0/1
calibration flags. Calibration and screen rotation use the Pi 4 touch mapping.
Native input clients can request `#NUI_TOUCH`. Each simultaneous contact
gets a positive service ID valid until release or cancellation. The guest
reads the TCH1 input registers. Timed `touchdev` and `touch` records exercise
this interface on hosts without a digitizer.

On a fitted screen, tap the keyboard button beside the prompt or enter
`screen keyboard show`. The keyboard reserves the lower console rows.
Touch keys and UART input edit the same command line. Shift, the symbol
page, Backspace and Enter use the shared Anvil keyboard model.
`screen keyboard state` reports the layout and visibility. Use the chevron
or `screen keyboard hide` to restore the full console viewport.

`touch test` displays coloured crosshairs, movement trails, release endpoints
and live contact counts on the Vulkan surface. A key ends the test early. The
console returns after 30 seconds, a screen resize or a capacity change.

Returning payloads can also use the Anvil raw touch slots 40–43 to poll a
32-byte `AnvilTouchEvent`, query the queue length, flush, and read the fitted
capacity. The record retains the device ID and timestamp, uses logical screen
coordinates, and reports pressure as −1. Close a native input session before
reading or flushing the raw queue.

`screen scale` reports the console magnification, effective TrueType size, line
height and grid dimensions. `screen scale 1` through `screen scale 8` magnify
the console text. The header and host window keep their own pixel dimensions.
`screen font` and `screen size` accept the same arguments. `screen scale auto`
restores native-size text for the host window. The command writes the setting
to the guest disk and reports a write failure when the medium is unavailable.
`font size` sets the underlying TrueType size independently.

`screen rotate` reports the current angle and both logical and physical dimensions.
Use `screen rotate 0`, `90`, `180` or `270` (degrees clockwise) to turn
the resident console. Anvil saves the angle in `screen.rotate`. At 90 and
270 degrees, the console and its native input service exchange width and height.
Screenshots retain the physical window dimensions and show the rotated image.
A payload that takes direct ownership of the hardware uses physical coordinates.

`vkstat` reports completed resident console frames since the preceding query
(or graphics startup). The counts separate full redraws, partial console or
canvas updates, and header-only frames. Timings are guest microseconds per
completed frame. Submission and display times include the wait until the guest
observes each completion. A frame crossing a query is charged to the interval
in which it completes. The resident Neon End counters reset each time an application opens the
service and remain readable after it returns. Native display presents include other
producers. Blanking the console leaves the UART available for an idle sample.

## Board storage lifecycle

Include `Board/storage.pbi` after the boot-context, console, disk, HAL and wall
clock backends. `ZentajiStorageConfigure(disk, partition)` explicitly chooses
instance 0..15 and partition 1..4. `ZentajiStorageFromBoot(context, partition)`
uses the ROM-selected disk from a validated Anvil boot context; host-file boot
requires explicit selection instead. Neither silently chooses another disk.
The board must already have established normal supervisor context, serialized
access and the qualified timer/WFI idle backend.

`HwStorageUp()` acquires the selected queue driver and mounts through the shared
filesystem facade. Its low-level counterpart `ZentajiStorageUp()` retains an
error code/text without printing; the HAL entry prints the reason on failure.
Repeated successful calls retain open files, mount jobs, current partitions and
caches. The hardware read-only flag controls file-write admission. Shared
HwFile operations arm the writer only around a change and disarm it afterwards.
`HwStorageReport()` reports the selected device and currently mounted format.

### AnvilFS data disk

Create an image from the Anvil repository and attach it as disk 0 when the
Zentaji ROM boots Anvil from the `anvil.zex` host-file slot.

```text
python tools/anvilfs_image.py projects.img --size-mib 64 --source projects
python tools/anvilfs_image.py projects.img --list
python tools/anvilfs_image.py projects.img --extract "notes/read me.txt" --to readme.txt
```

Omit `--source` to start with an empty volume. The monitor uses the existing
`mount`, `ls`, `cat`, `load`, `save`, `mkdir`, `rename`, `rm`, and `rmdir`
commands. The image uses MBR partition 1, supports nested directories and
case-sensitive UTF-8 components up to 255 bytes, and has 128 file and
directory entries. Quote paths containing spaces.
The host listing and extraction commands accept a clean AnvilFS partition 1
and open the image read-only. For pending journal replay, boot Anvil with the
disk attached writable before reading it on the host.

Version 1 allocates one contiguous 4 KiB-aligned extent per nonempty file.
An update needs enough contiguous free space for the new extent while the
old file remains allocated. The data flush precedes the journaled directory
update. A writable mount replays committed metadata after interruption, and
a read-only mount requires a clean journal. The format uses MBR type `0xDA`,
an `ANVLFS1` superblock, the shared redo journal, and a checksummed entry
table. AnvilFS is a data volume, and the ROM still loads the configured
Anvil boot image.

`ZentajiStorageDown()` refuses open files or a pending mount, explicitly flushes
before unmounting, and releases the queues only after success. A failed flush
retains ownership for diagnosis/retry. It clears file admission and callbacks
after release, keeps the selection for reopening, and accepts repeated shutdown.
Changed queue ownership disarms the file service and produces an explicit error;
it does not reset a foreign owner or cancel quarantined DMA. Direct driver and
filesystem clients must not bypass this lifecycle while it owns the medium.

The component proof still does not link the full monitor command dispatcher or
load and execute an application through Anvil's payload ABI.


```text
python tools/zentaji_storage_lifecycle_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

Four focused native cases check invalid/non-disk boot contexts, a missing
selected disk, refusal to adopt or close another queue owner, an invalid volume
with an acquired disk retained for clean release, and a hardware read-only
volume. Read-only writes fail before any command submission; pending mount jobs
block shutdown and survive repeated bring-up until their owner cancels them.
Each case compares complete state/RAM, an unchanged persistent host image and
exact serial output. Report output distinguishes a mounted volume, a pending
mount and no mounted partition after a failed switch. This does not prove
physical power-loss behavior or the final monitor/payload integration.


## Live memory layout and shared file commands

`Board/memory.pbi` binds once to the validated owned-startup context. The payload
window starts at the next 4 KB page after the complete loaded image/BSS/vector
slab and ends before Anvil's supervisor stack. Three enumerated exclusions
protect the low prefix and image, the complete stack, and the ROM's top 1 MB
workspace. Addresses derive from the actual image and fitted RAM; no ARM memory
map or fixed Anvil image-size allowance is used. A composition without a valid
binding admits no payload window. The stage address is the window's first byte.

The unchanged shared `memrange.pbi` walks those windows/exclusions. The address
backend admits ordinary fitted RAM for raw inspection, classifies positive
addresses beyond fitted RAM as absent, and leaves MMIO/ROM apertures unknown.
The shared `addrsafe.pbi` retains its deliberate one-address force policy; that
does not turn a device aperture into an admitted file-load payload window.

```text
python tools/zentaji_memory_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_commands_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The memory gate executes real owned startup with 2 MB, 4 MB and uneven RAM sizes,
and through the actual ROM on disk 15. Native full state and RAM agree.
Independent extents from the packed image and actual RAM check every reported
region/window edge; shared policy refuses negative, reversed, crossing and
monitor/stack/ROM-workspace intervals. The gate writes and checks both admitted
window endpoints and verifies the shared map's output.

The command gate boots from the actual ROM on disk 15 into the owned supervisor
startup, binds the live memory/storage backends and runs the real shared
ReadLine/editor/parser, settings store and file-command implementation. Typed
commands create a folder, save 1800 staged bytes to a quoted long path, clear the
stage and load the file back, list its folder, report a missing file, and refuse
a load over the running monitor. The independent oracle verifies the complete
persisted exFAT result, allocation accounting, hashes and timestamps; the staged
RAM bytes and monitor instruction bytes are independently checked. Native
full state, RAM and host disk match, with expected command echoes/results.

`DispatchStorageCommand()` in `Anvil/Core/fs_cmd.pbi` now owns the storage word
and alias policy used by Pi4, Pi3, Arduino Q and this Zentaji composition:
`mount/load/fatload/f`, `save`, `mkdir`, `rmdir`, `rm/del`, `rename/mv`,
`fatls/ls/dir`, and `cat`. Unknown words return 0 so the next family can try.
This preserves the old aliases and makes `dir` available on Pi4 and `mount`/`cat`
available on Pi3 and Arduino Q through their existing file backends.

This remains a component command composition, not the complete production
monitor. It now uses the production optional-service registration with no
registered display, mouse, keyboard, network, radio-maintenance or file-log
provider. No counted service adapters remain in this command image. The real
`rxbreak.pbi` supplies output cancellation. The test operator sends each line
after observing the prompt and replays that same timed UART schedule natively;
pipelining a later command through an interruptible listing correctly cancels it.
The shared file handlers and filesystem implementation have no test substitutes.
The top-level production board entry, remaining command families, settings at
boot and the Zentaji application/service ABI remain unfinished.


## Optional prompt services

`Anvil/Core/prompt_services.pbi` supplies explicit synchronous registration for
background work (`AnvilPromptServicesBind`), optional input/console ownership
(`AnvilPromptInputsBind`), and the transport pump (`AnvilPromptPumpBind`). A zero
provider unregisters that part. Unbound work and pump calls do nothing; optional
keyboard input reports no byte (0), and network input reports no byte (-1).
Presence getters describe registration, not hardware discovery or capabilities.
Serial input, input events, the editor, message log, clock accounting and the
qualified timer/WFI backend remain real shared/board implementations.

Pi4, Pi3 and Arduino Q register their existing services inside Main after the
firmware-entry capture, before the prompt. Pointer/touch service, display,
DHCP/NTP, fan/temperature and network maintenance retain their scheduler lanes.
The input provider retains keyboard admission and local/remote console ownership.
The pump has a separate callable target because cancellation during a networking
service must not recursively reenter link-local/DHCP or generic maintenance.
Input can be read while work or pumping is active; provider registration cannot
change during any callback. Each dispatcher refuses recursive entry, and invalid
operation IDs report `APS_ERR_OPERATION`; active-entry/rebinding refusals report
`APS_ERR_ACTIVE` through `AnvilPromptServicesLastError()`.

Wi-Fi maintenance and the message log's optional file notification also have
concrete unbound call targets. Their raw registration pointers remain zero when
unregistered, and no connection or file-copy capability is invented. The message
log still keeps and exposes its lines with no file sink.

```text
python tools/zentaji_prompt_services_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

This checks absent defaults, registered work/input/pump routing, input during
work/pumping, active rebinding refusal, independent unregister and invalid IDs.
It also executes the real UART cancellation code: any-byte and Ctrl-C behavior,
sticky abort without consuming extra bytes, rearm and exact output. A real
unbound ReadLine wait checks startup-adjusted host CPU below 20% of one core over
two seconds, with exact recorded native state/RAM replay and a real message
log with no file hook. The qualified timer/WFI wake path is unchanged. This is a
Windows headless execution proof; visible device input and Linux are still owed.
The existing registered-adapter prompt and idle gates remain separate regressions.


## Shared command loop

`Anvil/Core/command_loop.pbi` now owns `AnvilCommandLoop()` and the
single-iteration `AnvilCommandStep()`. Pi4, Pi3 and Arduino Q call that same loop;
the Zentaji ROM command composition calls its step. Prompt bytes stay exactly
`pmf> ` with the trailing space and no newline. Shared preparation arms output
cancellation after input, parses the word, handles `measure`, resets memory
width, ages the one-command force override and strips supported width suffixes.
The shared loop supplies timing reports and the bounded unknown-command reply.

A board implements the two declared HAL entries `HwCommandDispatch(c)` and
`HwCommandLoopHook(phase)`. Dispatch tries its included command families and
returns 0 for the shared unknown-word reply. The hook brackets prompt styling,
output/console-owner flushing, input admission and command completion. It returns
0 to stop the session. A stop after input suppresses dispatch and preparation,
which preserves firmware/deadman exit behavior. Board hooks retain Pi3 foreground
flags and Arduino Q typing, prompt-attribute and transcript-flush behavior;
firmware argument capture and shutdown stay in each board's Main.

```text
python tools/zentaji_command_loop_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

Three real-UART native cases check `.B/.W/.l` handling and reset, exact
one-command force expiry, `measure` and its bare/nested refusals, empty input,
unknown words and 24-byte display cap, all hook phases in order, and stopping
before the prompt or after input without dispatch or state preparation. The
ROM file-command gate also passes using the shared step and its existing
independent RAM/disk oracle. These are bounded component proofs. A counted
production Zentaji board entry is now available below; payload integration is
still unfinished.


## Counted Zentaji monitor image

`Board/board.zentaji` is the production composition. Build it explicitly:

```text
python tools/build.py zentaji --compiler <Forge executable>
```

The usual board build reservation and ledger apply. Forge compiles the actual
board with the Zentaji backend and callable entry; the external native ASM
assembler wraps the owned supervisor startup. The six published files are
`build/zentaji/anvil.zex`, its `.boot.json`, `.asm` and `.zmap`, plus
`.compiled.zex` and `.compiled.asm`. Publication and build identity roll back
together on failure. The experimental target is explicit; `all` retains its
existing ARM target selection. The multi-target host Forge build is unchanged.

The ROM loads this ZEX as the chosen Anvil bootloader. A disk boot adopts the
exact selected disk from the validated context; a host-file boot explicitly
tries disk0. Missing storage reports its real failure and leaves the prompt
usable. Settings and the saved clock floor use the shared file implementation.
`halt` requires successful storage shutdown before releasing the idle timer and
serial attachment. Build1 requires at least 2,410,016 RAM bytes, as recorded in
its boot metadata; use the 8 MiB profile for these checks.

The command set includes version, map, echo, sleep, messages, file commands,
settings/environment, time and force. Help lists the admitted commands.
Service-table applications, raw execution, display, touch and networking are not
admitted by this board yet. The shared PMFBOOT reader and persisted boot-file
policy are now connected below; services remain further work.

Identity presentation is a HAL seam: ARM keeps its AArch64/exception-level
report; Zentaji reports the actual CPU status and supervisor context. The shared
map command uses the live image/stack/ROM boundaries without importing raw-run
commands. Zentaji refuses a file-equivalent content CRC because the loaded
image includes mutable runtime storage; its published artifacts and source map
still have exact file hashes.

The shared `sleep` command now services the prompt scheduler and calls the
qualified idle backend while waiting, with real UART cancellation. On Zentaji
that means bounded timer deadlines and WFI rather than a busy poll.

```text
python tools/zentaji_monitor_check.py --zen-tools <tools/zentaji directory>
python tools/zentaji_monitor_live_check.py --zen-tools <tools/zentaji directory>
python tools/zentaji_build_rollback_check.py --compiler <Forge executable>
```

These gates consume the counted published image. They verify source-map identity
and independent assembly, ROM disk15 and host-file boot, actual version/layout,
time/sleep and file commands, clean halt, full native state and RAM, and an
independent exFAT allocation/content/timestamp oracle. The host-file case has no
disk and verifies honest storage refusal. The publication test performs a real
second compile and injects a failure at the third artifact rename, requiring all
six previous artifacts, the board stamp and ledger to survive byte-for-byte.

The Windows headless live proof compares six-second sessions using `sleep 0`
and `sleep 2`, including ROM startup, real timer wakes and halt. Both consumed
0.15625 seconds of host CPU in this run; the incremental cost was below the host
accounting resolution. Recorded clock/work samples replay exactly through the
native CLI and native observation instrument. This is not a Linux or physical-input
proof, nor instruction-cost calibration.

The shared FAT32 walker also has typed refusal targets for absent callbacks;
public null callbacks still refuse before disk I/O. Real callbacks retain their
range, visit and prune results. The focused FAT driver check and writable FAT32
storage lifecycle gate cover the actual compiled library; no board-specific
dummy visitors are needed by the production composition.


## Zentaji CPU payload boundary

`Anvil/Kernel/Zentaji/payload_call.pbi` now validates and calls the CPU trampoline
published by startup context version2. It takes the explicit context, entry,
argument, stack top and stack extent. The selected memory HAL must describe that
same context and admit the code and entire stack. Version1 contexts remain valid
for the monitor but report that this call mechanism is unavailable.

The trampoline is standalone startup assembly. Forge's naked leaf procedures
still cannot contain calls or computed dispatch; no compiler rule was relaxed.
The context and `.boot.json` record the call address, and startup/source maps
retain its actual instructions. Saved CPU state belongs to the monitor image,
including its protected extent in the shared staging policy.

Entry receives r1=argument, r2..r15=0, the admitted 16-byte-aligned stack with at
least 16KB available, and clean FPCR/FPSR. Only core0 in ordinary supervisor mode
with protection disabled and the owned vectors may enter. Nested entry refuses
before replacing saved state. The full-width result survives return; Anvil's
SP/link, scalar kept registers, kept vectors, mask registers, FP state and vector
base are restored without trusting the payload's returned SP or frame pointer.
Interrupt delivery stays masked. An unsafe exception context or enabled page
protection at return halts with explicit exit code $5A01 or $5A02 respectively.

```text
python tools/zentaji_payload_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The 25 native full-state/RAM cases use the actual compiled admission code
and packed startup trampoline. Independent raw guest assembly deliberately
clobbers kept registers, vectors, masks, FP state, EVEC and SP. Read-only native debugger
snapshots check entry and restored CPU state against explicit ABI expectations.
Repeated launches receive distinct arguments, including zero. Nested calls,
alignment/range/ownership/context refusals, v1 unavailability, malformed contexts
and unsafe-return fail-stop are covered, with actual ROM host-file boot cases.
The test avoids the ROM's destructive RAM-count word at each 64KB boundary.

This section describes the CPU mechanism. The board now uses it for shared
PMFBOOT entry as described below; service-table integration remains unfinished. Same-level
payloads are trusted programs; CPU-state restoration does not sandbox writes to
monitor memory, recover arbitrary traps, or protect against an earlier foreign
interrupt handler. Applications must return in the required supervisor context,
with protection disabled and interrupts masked.


The counted production image carries the same version2 startup. Build3 is
1,300,896 bytes and requires at least 2,419,040 RAM bytes; its call address and
context version are recorded in `.boot.json`. ROM disk15/file commands and the
no-disk host-file route pass against that published image. The version2 startup
also passed the full startup/vector/fault-reporting regression. The live sleep
comparison on build2 consumed 0.140625s versus0.156250s CPU over 6.2s wall time;
that result covers the unchanged timer/WFI path, not payload device recovery.


## Placed compiler images

Forge now accepts explicit Zentaji `--load-addr` and `--stack-addr`. An explicit
stack emits a PMFBOOT v2 sidecar through the existing shared writer: ISA2 is
Zentaji and target1 is the configurable Zentaji machine family. The PMF contains
the loadable bytes after the64-byte ZEX header, with their exact SHA-256, inline
zero storage, no separate BSS, stack top and return/service flags. Returning
startup preserves loader arguments, uses its own stack and restores caller
SP/FP/link with the full-width result in r1.

```text
PureMetalForge --compile app.zentaji --load-addr 0x280008 --stack-addr 0x2F0000 --entry-returns -o app.zex
```

Default builds retain origin$1000 and caller-stack behavior. Services require an
explicit stack for v2 provenance. Source placement directives and raw assembly
CLI placement remain explicit refusals. Runtime fitted RAM/ownership is the
loader's admission decision; compilation does not assume a fixed machine size.
The normal host Forge C build is retained; native Zentaji tools stay ASM-only.

The payload gate now additionally compiles a real placed returning application,
checks its PMF body/hash/ISA/target/flags/stack against independent assembly, and
calls those exact bytes twice through the actual admission/startup boundary.
Direct and ROM host-file cases check argument changes, full-width results,
restored caller CPU state and unchanged compiled image bytes, with exact full
native state/RAM agreement. The harness places that PMF body; it does not
substitute a product PMF reader or claim public boot-command integration.

The production monitor now admits ordinary and service-backed PMFBOOT
applications through the actual shared ABI. See [ABI_ZENTAJI](../docs/ABI_ZENTAJI.md)
for its native calling convention and current device providers.


## Shared bootloader and ordinary payloads

The counted Zentaji board now includes the actual shared `pmfboot.pbi`, SHA-256
and `bootfile_cmd.pbi`. `boot APP.PMF` reads the real selected filesystem;
`boot mem <address>` uses an already loaded container. Both validate version,
ISA/target, flags, image/BSS/stack windows, native instruction alignment and a
complete entry instruction, place the image, hash those placed bytes and enter
through the same CPU boundary. Zentaji admits ISA2/target1 and refuses untagged
legacy v1. Memory boot also proves the version-specific header and whole source
range before the copy. The monitor also accepts run, go and g for raw Zentaji code. The optional hexadecimal address defaults to the last load entry, then the staging address. A raw call uses the upper 16 KiB of the payload window as its stack and reports the returned r1 through last run.

For automation, `last run` emits the shared fixed-width LASTRUN line.
The sequence advances when the native call enters a payload. State 01 means
entered, 02 records the returned r1, and 03 records the exception cause, PC
and info. The line includes the deadman interval armed at entry. The lower
128 bytes of RTC NVRAM retain the record across a machine reset. A reset
during an unfinished call leaves the elapsed time unknown. If another guest
owns that storage, Anvil keeps the current boot's record in monitor RAM
and reports that reset history is unavailable.

The container engine no longer names the service table's private globals or
file-handle implementation. `HwPayloadServicesReady/Open/Close` belongs to the
selected composition. Both existing ARM boards and Zentaji use the real shared
ABI owner. Zentaji service-backed apps retain resident serial/timer/storage
ownership and receive all 216 actual shared slots, with unchanged error and
capability policy. Entry returns an explicit success/refusal result; ARM marks actual CPU
entry at its branch, preventing a board refusal from being reported as a boot.

For ordinary trusted supervisor code, the board flushes/releases its selected
storage, drains/detaches serial and releases the idle timer before entry.
After CPU-state restoration it checks the owned timer/interrupt configuration,
re-adopts serial/timer and reacquires the same storage. A changed timer or
foreign disk owner stops the machine with a bounded raw-serial sentence and
exit0x5B02/0x5B03. It does not overwrite live foreign hardware to manufacture a
successful return. Payloads must leave devices they touch quiesced. This is not
arbitrary DMA cancellation or isolation from malicious supervisor code.
Service-backed apps instead retain the resident owners and must use the shared
services. Return verifies the owned hardware and closes every service file handle;
a subsequent app receives a fresh scope. Optional hardware and module providers
remain unavailable rather than fabricated.

`boot status/ok/clear` and the boot.file/boot.delay settings use the existing
shared settings/countdown/reboot-loop policy. Configure the saved target with
`setenv` and persist it with `saveenv`. Countdown now services bounded work and
calls qualified timer/WFI idle, with real input cancellation. The attempt counter
is persisted before automatic entry. A returned application is acknowledged by
`boot ok`; return alone does not silently erase the guard.

```text
python tools/zentaji_boot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_boot_check.py --only services --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_autoboot_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_board_ram_check.py --zen-tools <tools/zentaji directory>
```

The boot gate consumes the counted image and a real compiler PMF. It exercises
actual ROM disk15 -> command -> shared file/memory/hash/entry paths, repeated
return, metadata/stack/alignment/length/digest refusals, real service-table calls, truncated memory
source bounds and unsafe hardware return. It compares complete native CPU
state, RAM, exact persisted medium and immutable monitor instructions. The
power-cycle gate provisions settings through real commands, then checks automatic
entry, the persisted failure guard, acknowledgement and cancelled countdown with
an independent SETTINGS.TXT reader. These are Windows headless proofs; physical
boards, visible input and Linux execution remain separate requirements.

Use the 8MiB profile for the application proofs. Counted board metadata now
records `minimum_ram_bytes` including a full 4KB page after the rounded monitor
extent; `startup_minimum_ram_bytes` retains the generic architecture floor.
The exact board minimum admits the prompt/staging window, not every application:
each PMF must also fit its own image and initial stack. Below the board floor,
startup reports 0x5B04 and stops instead of claiming a usable prompt.


## RTC-backed services

`Board/rtc_clock.pbi` reads the version1 RTC: reading SECONDS latches NANOS.
The provider validates 1980 <= UTC < 2100 and 0 <= nanoseconds < one second,
then uses the shared civil conversion to fill the existing seven-field UTC
record. A rejected sample leaves all 28 record bytes zero. The service does not
apply the monitor's manually configured time or timezone to hardware UTC.
No RTC/alarm/timezone/NVRAM register is written, and no oscillator bound or
GNSS sync is invented: uncertainty and last-authoritative-sync remain -1.

The board seeds its software wall clock after saved settings have been loaded.
That anchor has whole-second precision; the service samples hardware subseconds
directly. The existing manual `time` command and saved-floor semantics remain
separate from the hardware source. Shared service dispatch now selects the
composition's `CAP_RTC` provider, with no ARM chip ID in the clock slots.

```text
python tools/zentaji_clock_check.py --compiler <Forge executable> --zen-tools <tools/zentaji directory>
python tools/zentaji_boot_check.py --case services-repeat --compiler <Forge executable> --zen-tools <tools/zentaji directory>
```

The component proof calls the actual RTC and shared slots, including a read whose
SECONDS/NANOS accesses straddle a second boundary. It checks a disabled capability,
null output, bounds and guards, and compares the production snapshot formatter
with independent calendar results at leap days and date/nanosecond limits.
Native CLI and observation runs agree on CPU state and RAM. The counted monitor proof reads UTC through
an actual compiled PMF twice, after manual time/timezone changes, with independent
RTC-time brackets and persisted file checks. These are deterministic headless
proofs; live host civil time and Linux/visible-window execution remain separate.
