# Pi 4 programmable viewport depth

The viewport endpoints reached normal static and dynamic Vulkan draws.
The vertex shader maps z/w into the framebuffer depth range. The
coordinate shader keeps homogeneous clipping coordinates. Dynamic
recording snapshots each draw's geometry and depth range together.

| Physical test | Result |
| --- | --- |
| D16 forward and reversed dynamic ranges in two draws | Exact packet checks, expected covered depths and intact guards |
| D16 static equal endpoints with fixed clip depth | Exact constant depth on covered pixels and intact guards |
| Dynamic indexed fractional XY regression | Expected pixels, centre, scale, and intact guards |
| Narrow reversed range with unequal W | 256 color and D16 pixels checked, including near-plane intersections and fully clipped triangles |
| Static and dynamic flat ranges with shader-supplied clip Z | Refused before drawing, including an unsignalled fence after the dynamic submit |

V3D 4.2 needs a larger internal clipper scale for narrow intervals. The
vertex shader retains the requested scale. At an exactly flat rasterizer
depth, hardware can lose clipping even with that larger clipper scale.
The driver currently refuses deltas smaller than 2^-21 when the vertex
shader supplies variable clip Z. Fixed clip-depth shaders support equal
endpoints. An exact solution for variable clip Z remains open.

All three stock no-depth-clamp inverted-depth cases in CTS 1.1.3.0
reached pipeline creation. The command-buffer preflight rejected the
image clear and render pass recorded together. The QPA records three
failures and the separate submit trace identifies the ordering gap.

The V3D 4.2 guard-band workaround follows the minimum clipper scale
described in Mesa's V3DV viewport emission. [V3DV viewport emission](https://chromium.googlesource.com/external/gitlab.freedesktop.org/mesa/mesa/+/5242d4c171ac929e5cdb4bd92fafdcdba0db0c75/src/broadcom/vulkan/v3dvx_cmd_buffer.c#1324)

The signed monitor booted as build 543 on the physical Pi 4. Both the
boot-card readback and running-image SHA-256 matched
`1d0e304217ece7c854282388b92af6ede76544e9656e5b7ecdfd8c7cd06bc322`.
The running memory map lists the firmware device tree at
`2EFF1000..2EFFFFFF` and the file staging base at `00900000`.
