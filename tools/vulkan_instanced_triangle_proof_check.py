#!/usr/bin/env python3
"""Validate the Pi 4 two-instance Vulkan payload's 256-byte return report."""

from __future__ import annotations

import argparse
import struct
from pathlib import Path


MAGIC = 0x49505456
TAIL = 0x56545049
RED = 0xFFFF0000
GREEN = 0xFF00FF00
CLEAR = 0xFF000000
PIXELS = (RED, RED, GREEN, GREEN, CLEAR, CLEAR, CLEAR, CLEAR)


def check(data: bytes, indexed_base: bool = False, formats: bool = False,
          scalar_input: bool = False, component_defaults: bool = False, norm8: str | None = None,
          half_float: bool = False, tiled_rgba: bool = False, integer_compare: bool = False, conditional_output: bool = False, tiled_packed: bool = False, integer_target: str | None = None,
          rasterizer_discard: bool = False, color_write_masks: bool = False, blend_equations: bool = False,
          dynamic_blend: bool = False, depth_bias: bool = False, stencil: bool = False, occlusion: bool = False, transient: bool = False) -> tuple[int, int]:
    if len(data) != 256:
        raise ValueError(f"report is {len(data)} bytes; expected 256")
    w = struct.unpack("<64I", data)
    if w[0] != MAGIC or w[63] != TAIL:
        raise ValueError("return report has wrong magic or tail")
    if w[1] != 0 or w[2] != 8 or w[3] != 0 or w[4] != 0:
        raise ValueError(
            f"payload failed: status={w[1]} phase={w[2]} detail=0x{w[3]:08X} native=0x{w[4]:08X}"
        )
    if (depth_bias or stencil) and w[46]:
        raise ValueError(f"unexpected depth/stencil pixel or guard failures: {w[46]}")
    if occlusion and (w[44] != 0 or w[45] == 0):
        raise ValueError(f"unexpected empty and visible occlusion results {w[44:46]}")
    if transient and w[44:46] != (0, 128 * 128 * 4):
        raise ValueError(f"unexpected transient attachment commitment {w[44:46]}")
    pixels = PIXELS
    if dynamic_blend:
        pixels = (0x40FF00BF,) * 2 + (0x4000FFBF,) * 2 + (0x404080BF,) * 4
    if blend_equations:
        pixels = (0xFF400000,) * 2 + (0xBF000000,) * 2 + (0x404080BF,) * 4
    if color_write_masks:
        pixels = (0x40FF80BF,) * 2 + (0xFF0080BF,) * 2 + (0x404080BF,) * 4
    if rasterizer_discard:
        pixels = (CLEAR,) * 8
        if w[46] != 0 or w[47] != 1:
            raise ValueError("discard draw failed its D16 readback or facing configuration check")
    if integer_target:
        fmt = {"uint": 98, "sint": 99, "fragcoord": 98, "rgba8_uint": 41, "rgba8_sint": 42}[integer_target]
        if w[59:62] != (fmt, fmt, fmt):
            raise ValueError(f"incorrect integer image, view or attachment format: {w[59:62]}")
        first, second = (0xFFFFFFA1, 96) if integer_target == "fragcoord" else (0xFEDCBA98, 0x1234ABCD)
        clear = 0x813579AB
        if integer_target.startswith("rgba8_"):
            first, second, clear = 0x813579E9, 0x81357971, 0x81357914
        pixels = (first,) * 2 + (second,) * 2 + (clear,) * 4
    if conditional_output:
        pixels = (RED,) * 2 + (0xFF0000FF,) * 2 + (CLEAR,) * 4
    if integer_compare:
        pixels = (0xFFFF00FF,) * 2 + (0xFF0000FF,) * 2 + (CLEAR,) * 4
    if norm8:
        expected = {"rgba": (10, 5, 38, 37, 16), "red": (10, 5, 38, 9, 17),
                    "packed": (10, 5, 52, 44, 51)}[norm8]
        if w[57:62] != expected:
            raise ValueError(f"unexpected normalized attribute layout: {w[57:63]}")
        if norm8 == "packed" and w[62] != 2:
            raise ValueError("BGRA vertex fetch requires the updated format report")
        first, second = {"rgba": (0xFFC02040, 0xFF30A060), "packed": (0xFF4020C0, 0xFF60A030),
                         "red": (0xFFC00000, 0xFF300000)}[norm8]
        pixels = (first, first, second, second, CLEAR, CLEAR, CLEAR, CLEAR)
    if half_float:
        if w[57:62] != (76, 10, 97, 90, 83):
            raise ValueError(f"unexpected binary16 attribute layout: {w[57:63]}")
        pixels = (0xFFBF2040, 0xFFBF2040, 0xFF309F60, 0xFF309F60, CLEAR, CLEAR, CLEAR, CLEAR)
    if tiled_packed:
        if w[59:62] != (51, 51, 51):
            raise ValueError("expected packed format for the image, view and attachment")
        tiled_rgba = True
    if tiled_rgba:
        pixels = (0xFF0000FF,) * 2 + (GREEN,) * 2 + (0xFFBF8040,) * 4
        if (w[44], w[45]) != (128 * 128, 0):
            raise ValueError("the full-image tiled attachment LOAD check did not pass")
        if w[55:59] != (128 * 128, 0, 5, 5):
            raise ValueError("the ordered clears did not produce the expected texels and completed jobs")
    if tuple(w[16:24]) != pixels:
        raise ValueError(f"incorrect two-instance pixel pattern: {w[16:24]}")
    if any(w[i] for i in (24, 25, 26, 27, 40, 41, 42, 43)):
        raise ValueError("pixel/guard, command-buffer, fault, idle, or in-flight check failed")
    if w[29] != w[28] + 1 or w[31] != w[30] + 1:
        raise ValueError("expected exactly one bin and one render job")
    if w[33] != w[32] or w[35] != w[34]:
        raise ValueError("V3D MMU fault or bin OOM count changed")
    current = w[62] == 2
    scalar_image = 0xC01 if current else 0
    if scalar_input and w[55:59] != (0x40, scalar_image, 100, 24):
        raise ValueError(f"unexpected scalar format masks or pipeline attribute: {w[55:59]}")
    if component_defaults and w[55:62] != (0x40, scalar_image, 103, 24, 106, 103, 103):
        raise ValueError(f"unexpected pipeline formats for component defaults: {w[55:62]}")
    if (norm8 or half_float) and w[62] not in (1, 2):
        raise ValueError("unexpected normalized or binary16 format report version")
    rgba8_buffer = 0x40 if w[62] in (1, 2) else 0
    expected_formats = (0x40, 0x40, 0x40, rgba8_buffer, 0x40 if current else 0,
                        0, 0, 0, 0x1D81 if current else 0)
    if (formats or scalar_input or component_defaults or norm8 or half_float) and w[46:55] != expected_formats:
        raise ValueError(f"unexpected vertex buffer or image tiling features: {w[46:55]}")
    if indexed_base:
        if (w[36], w[39], w[44], w[45]) != (1, 2, 1, 1) or w[8] < 176:
            raise ValueError("expected both signed base/index packet pairs and two backend draws")
    elif stencil:
        if (w[36], w[39], w[44], w[45]) != (2, 3, 392, 392) or w[37] == 0xFFFFFFFF:
            raise ValueError("expected two instanced packets, three draws and 392 stencil updates in each triangle")
    elif color_write_masks or blend_equations or dynamic_blend:
        if (w[36], w[39]) != (3, 3) or w[37] == 0xFFFFFFFF:
            raise ValueError("expected three instanced draw packets")
    elif w[36] != 1 or w[37] == 0xFFFFFFFF or w[39] != 1:
        raise ValueError("expected one full instanced packet and one backend draw")
    if w[10] != (0 if tiled_rgba else 128 * 4) or w[8] < 48 or w[9] < 80:
        raise ValueError("unexpected image pitch or vertex/instance allocation")
    if (w[13] == 0) != rasterizer_discard:
        raise ValueError("unexpected application fragment shader size for this diagnostic")
    if any(w[i] == 0 for i in (5, 6, 7, 11, 12)):
        raise ValueError("missing image, vertex, instance, or shader resource")
    if w[38] == 0 or w[38] > 15_000_000:
        raise ValueError("payload elapsed time outside its deadman window")
    return w[38], w[37]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path, help="256 bytes from board_run.py --trace")
    parser.add_argument("--indexed-base", action="store_true", help="check the signed-base indexed variant")
    parser.add_argument("--formats", action="store_true", help="verify the five queried vertex-buffer format masks and image tiling results")
    parser.add_argument("--scalar-input", action="store_true", help="check the scalar translation attribute and all format results")
    parser.add_argument("--component-defaults", action="store_true", help="verify missing and surplus components in the physical draw")
    parser.add_argument("--norm8", choices=("rgba", "red", "packed"), help="check byte fetch, conversion and odd-stride draws")
    parser.add_argument("--half-float", action="store_true", help="verify four binary16 vertex formats and RGB alpha fill")
    parser.add_argument("--tiled-packed", action="store_true", help="check packed RGBA8 format identity, tiled draw, LOAD and clears")
    parser.add_argument("--tiled-rgba", action="store_true", help="check optimal RGBA8 storage and a preserving second pass")
    parser.add_argument('--integer-target', choices=('uint', 'sint', 'fragcoord', 'rgba8_uint', 'rgba8_sint'), help='verify integer attachment format, fragment writes and clear values')
    parser.add_argument('--integer-compare', action='store_true', help='check both outcomes of integer equality and inequality in fragment colors')
    parser.add_argument('--conditional-output', action='store_true', help='check the true and false fragment branch colors')
    parser.add_argument("--rasterizer-discard", action="store_true", help="check a vertex-only instanced draw with color and D16 readback")
    parser.add_argument("--color-write-masks", action="store_true", help="check red-only, alpha-only and fully masked instanced draws")
    parser.add_argument("--blend-equations", action="store_true", help="check all five core blend operations and static blend constants")
    parser.add_argument("--dynamic-blend", action="store_true", help="check three distinct sets of blend constants within one pipeline")
    parser.add_argument("--stencil", action="store_true", help="check per-face state, draw counts and packed stencil readback")
    parser.add_argument("--depth-bias", action="store_true", help="check the color coverage, polygon offset and attachment guards")
    parser.add_argument("--occlusion", action="store_true", help="check empty and visible occlusion counter values")
    parser.add_argument("--transient", action="store_true", help="check committed bytes before and after binding the render target")
    args = parser.parse_args()
    elapsed, packet_offset = check(args.report.read_bytes(), args.indexed_base, args.formats, args.scalar_input, args.component_defaults, args.norm8, args.half_float, args.tiled_rgba, args.integer_compare, args.conditional_output, args.tiled_packed, args.integer_target, args.rasterizer_discard, args.color_write_masks, args.blend_equations, args.dynamic_blend, args.depth_bias, args.stencil, args.occlusion, args.transient)
    if args.stencil:
        print(f"PASS: three draws, both stencil faces and 784 covered texels, {elapsed} us")
        return 0
    if args.depth_bias:
        print(f"PASS: instanced draw and polygon offset across the framebuffer, {elapsed} us")
        return 0
    if args.dynamic_blend:
        print(f"PASS: three dynamic blend values captured for three draws, {elapsed} us")
        return 0
    if args.blend_equations:
        print(f"PASS: independent color and alpha equations across three instanced draws, {elapsed} us")
        return 0
    if args.color_write_masks:
        print(f"PASS: color and alpha masks preserved disabled components across three draws, {elapsed} us")
        return 0
    if args.rasterizer_discard:
        print(f"PASS: vertex-only instanced draw preserved every color and depth clear value, {elapsed} us")
        return 0
    if args.conditional_output:
        print(f'PASS: conditional fragment stores produced red and blue instances, {elapsed} us')
        return 0
    if args.integer_compare:
        print(f'PASS: integer comparison produced magenta and blue instances, {elapsed} us')
        return 0
    if args.tiled_rgba or args.tiled_packed:
        print(f"PASS: optimal RGBA8 draw, LOAD and ordered clears across 16,384 texels, {elapsed} us")
        return 0
    if args.half_float:
        print(f"PASS: four binary16 formats, eight pixels, guards and instanced packet, {elapsed} us")
        return 0
    if args.norm8:
        print(f"PASS: normalized byte attributes, exact {args.norm8} pixels, odd strides, guards, {elapsed} us")
        return 0
    if args.indexed_base:
        print(f"PASS: signed indexed draws, exact red/green pixels, guards, both V3D packet pairs, {elapsed} us")
        return 0
    print(
        "PASS: two GPU instances, exact red/green pixels, guards, "
        f"one instanced packet at +{packet_offset}, {elapsed} us"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
