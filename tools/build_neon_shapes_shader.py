#!/usr/bin/env python3
"""The shaders of the curved shapes and of glass, GLSL to SPIR-V to data sections of the monitor.

    python tools/build_neon_shapes_shader.py           writes Anvil/Graphics/Vulkan/neon_vk_shapes_spirv.pbi
                                                       and Anvil/Graphics/Vulkan/neon_vk_glass_spirv.pbi
    python tools/build_neon_shapes_shader.py --check   says whether they are what the sources give (exit 1: one is not)

Needs the Vulkan SDK (VULKAN_SDK, or C:/VulkanSDK/1.4.328.1): glslangValidator, spirv-opt, spirv-val.
"""
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / 'Anvil/Graphics/Vulkan/Shaders'
OUT = ROOT / 'Anvil/Graphics/Vulkan/neon_vk_shapes_spirv.pbi'
KINDS = 14                             # as WHAT in the fragment shader
GLASS_OUT = ROOT / 'Anvil/Graphics/Vulkan/neon_vk_glass_spirv.pbi'
GLASS = [(0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (2, 1), (3, 1), (4, 1)]      # WHAT and CLIPPED of neon_glass.frag; neon_vk_glass.pbi counts them so
SDK = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'


def run(tool, *args):
    r = subprocess.run([str(SDK / tool), *map(str, args)], capture_output=True, text=True)
    if r.returncode:
        sys.exit('%s: %s%s' % (tool, r.stdout, r.stderr))


def words(source, constants=None):
    with tempfile.TemporaryDirectory() as t:
        raw, small = Path(t) / 'a.spv', Path(t) / 'b.spv'
        run('glslangValidator', '-V', '--target-env', 'vulkan1.0', '-g0', '-o', raw, SOURCES / source)
        frozen = ['--set-spec-const-default-value', constants, '--freeze-spec-const', '--fold-spec-const-op-composite'] if constants else []
        run('spirv-opt', *frozen, '-O', '--strip-debug', raw, '-o', small)
        run('spirv-val', '--target-env', 'vulkan1.0', small)
        data = small.read_bytes()
    return struct.unpack('<%dI' % (len(data) // 4), data)


def rows(code):
    return ['  Data.l ' + ','.join('$%X' % w for w in code[k:k + 16]) for k in range(0, len(code), 16)]


def packed(modules):
    """Where each module begins and how long it is, in bytes, and all of them one after another."""
    table, blob = [], []
    for code in modules:
        table += [len(blob) * 4, len(code) * 4]
        blob += code
    return table, blob


def glass_text():
    """The programs of glass and of round pictures. Their vertex shader is the shapes'."""
    table, blob = packed([words('neon_glass.frag', '0:%d 1:%d' % k) for k in GLASS])
    lines = ['; Written by tools/build_neon_shapes_shader.py from Shaders/neon_glass.frag.',
             '; nvgTable: where in nvgFragments each program begins, and its bytes.',
             '#NVG_PROGRAMS = %d' % len(GLASS), 'DataSection', '  nvgTable:', '  Data.l ' + ','.join(map(str, table)), '  nvgFragments:']
    return '\n'.join(lines + rows(blob) + ['EndDataSection', ''])


def text():
    """The vertex shader, and the fragment shader once for every kind of shape, without and with a round clip."""
    vertex = words('neon_shapes.vert')
    fragments = [words('neon_shapes.frag', '0:%d 1:%d' % (what, clipped)) for clipped in (0, 1) for what in range(KINDS)]
    table, blob = packed(fragments)
    # sizes are numbers here: a label stands on 8 bytes, so the one after a module can be 4 bytes past its end
    lines = ['; Written by tools/build_neon_shapes_shader.py from Shaders/neon_shapes.vert and .frag.',
             '; nvsTable: where in nvsFragments each kind of shape has its program, and its bytes; the clipped ones follow the plain.',
             '#NVS_KINDS = %d' % KINDS, '#NVS_VERTEX_BYTES = %d' % (len(vertex) * 4), 'DataSection', '  nvsVertex:']
    return '\n'.join(lines + rows(vertex) + ['  nvsTable:'] + ['  Data.l ' + ','.join(map(str, table[k:k + 16])) for k in range(0, len(table), 16)]
                     + ['  nvsFragments:'] + rows(blob) + ['EndDataSection', ''])


def main():
    bad = 0
    for out, make in ((OUT, text), (GLASS_OUT, glass_text)):
        new = make()
        if '--check' in sys.argv:
            same = out.exists() and out.read_text().replace('\r\n', '\n') == new
            bad += not same
            print(out.stem + ': ' + ('PASS, the data section is what the shaders give' if same else 'FAIL, run tools/build_neon_shapes_shader.py'))
        else:
            out.write_text(new, newline='\n')
            print('%s: %d bytes' % (out.name, len(new)))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
