#!/usr/bin/env python3
"""Data and judge of vulkanShaderCompilerProof.pi4.

  python vulkanShaderCompilerProofCheck.py --data vulkanShaderCompilerProofCases.pbi     before compiling the program
  python vulkanShaderCompilerProofCheck.py result.bin                                    judges what the board returned
  with --random COUNT SEED behind it, both times: random shaders of tools/vulkan_shader_random.py, up to 60 at once
"""
import base64
import json
from pathlib import Path
import struct
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools'))
import spirv_reference as R
import vulkan_image_model as G
import vulkan_shader_check as K
from vulkan_shader_cases import CASES

MODULES = {n: base64.b64decode(s) for n, s in json.loads((ROOT / 'tools/vulkan_shader_cases.json').read_text()).items()}


VK = {'rgba32f': 109, 'rgba16f': 97, 'r32f': 100, 'rgba8': 37, 'rgba8_snorm': 38, 'rg32f': 103, 'rg16f': 83, 'r16f': 76, 'rgba16': 91, 'rg16': 77, 'rg8': 16, 'r16': 70, 'r8': 9, 'rgba16_snorm': 92,
      'rgba32i': 108, 'rgba16i': 96, 'rgba8i': 42, 'r32i': 99, 'rg16i': 82, 'rgba32ui': 107, 'rgba16ui': 95, 'rgba8ui': 41, 'r32ui': 98, 'rg32ui': 101, 'r8ui': 13, 'r11f_g11f_b10f': 122, 'rgb10_a2': 64,
      'rgb10_a2ui': 68, 'd16': 124, 'd32f': 126}
WRAP = {'r': 0, 'm': 1, 'e': 2, 'b': 3}
UNIFORM, COMBINED, SAMPLED, SAMPLER, STORAGE, TEXELS, STORETEXELS = range(1, 8)


def kinds(blob):
    """What stands at every (set, binding): 0 a storage buffer, else one of the names above; and whether the view is of layers."""
    m = R.Module(blob); out = {}
    for g, (t, space, _) in m.globals.items():
        if space not in (0, 2, 12): continue
        t = m.types[t][1][1]
        while m.types[t][0] in (28, 29): t = m.types[t][1][0]
        op, a = m.types[t]; kind = UNIFORM if space == 2 and 3 not in m.dec.get(t, {}) else 0; image = a if op == 25 else m.types[a[0]][1] if op == 27 else None
        if op == 26: kind = SAMPLER
        if image: kind = (TEXELS if image[5] == 1 else STORETEXELS) if image[1] == 5 else COMBINED if op == 27 else SAMPLED if image[5] == 1 else STORAGE
        d = m.dec[g]; out[d.get(34, 0), d.get(33, 0)] = kind, bool(image and image[3])
    return out


def parts(name):
    """(set, binding, element, first contents) of every buffer, in the program's order."""
    b, push = K.buffers(name, 0)
    return [(s, n, e, x) for (s, n), v in b.items() for e, x in enumerate(v if isinstance(v, list) else [v])], push


def data(path):
    words, table = [], []

    def add(blob):
        at = len(words); words.extend(struct.unpack('<%dI' % (len(blob) // 4), blob)); return at
    for name in CASES:
        c = CASES[name]; m = add(MODULES[name]); spec = c.get('specialize', {})
        while len(words) % 2: words.append(0)
        s = add(b''.join(struct.pack('<IIQ', i, j * 4, 4) for j, i in enumerate(spec)) + struct.pack('<%dI' % len(spec), *spec.values()))
        buffers, push = parts(name); p = add(push); rows = []
        what = kinds(MODULES[name])
        for st, bi, e, x in buffers:
            kind, layered = what[st, bi]; info = 0
            if isinstance(x, tuple):
                img, smp = x; x = b''.join(bytes(l) + bytes(-len(l) % 4) for l in img.data) if img else b''
                dim = {'1d': 0, '2d': 1, '3d': 2, 'cube': 3, 'buffer': 4}[img.dim] if img else 0
                r = [dim, VK[img.fmt], img.w, img.h, img.d, img.slices, img.levels, img.samples, img.bytes, int(layered)] if img else [0] * 10
                if smp:
                    r += [int(smp.mag == 'l'), int(smp.min == 'l'), int(smp.mip == 'l'), *(WRAP[w] for w in smp.wrap), smp.border * 2, int(smp.compare is not None), smp.compare or 0, *struct.unpack('<3I', struct.pack('<3f', smp.bias, smp.lo, smp.hi))]
                info = add(struct.pack('<%dI' % len(r), *r) + bytes(4 * (22 - len(r))))
            rows += [st, bi, e, len(x), add(x) if any(x) else 0xFFFFFFFF, kind, info, 0]
        table.append([m, len(MODULES[name]), s, len(spec), *c['groups'], p, len(push), len(buffers), add(struct.pack('<%dI' % len(rows), *rows)), 0, 0, 0, 0, 0])
    lines = lambda v: '\n'.join('  Data.l ' + ','.join('$%08X' % x for x in v[k:k + 16]) for k in range(0, len(v), 16))
    Path(path).write_text('; Written by vulkanShaderCompilerProofCheck.py.\nDataSection\nvscCases:\n%s\nvscCaseWords:\n%s\nEndDataSection\n'
                          % (lines([len(table)] + sum(table, [])), lines(words)))
    print('%d shaders, %d words' % (len(table), len(words)))


def judge(path):
    raw = Path(path).read_bytes(); head = struct.unpack_from('<16I', raw); failed = later = 0
    assert head[0] == head[15] == 0x31504656 and head[2] == 10, 'no finished report: %s' % (head,)
    if head[1]:
        print('stopped at step %d in shader %d, code %d, fault %d, encoder %d' % (head[1], head[8], *struct.unpack_from('<3i', raw, 12))); failed = 1
    entries = {}
    for k in range(head[6]):
        e = struct.unpack_from('<IiIiIIIi', raw, 64 + 32 * k); entries.setdefault(e[0], []).append(e)
        if e[0] == 255:
            print('the driver said: %s' % raw[e[5]:e[5] + e[6]].decode('latin-1'))
    for k, name in enumerate(CASES):
        got = entries.get(k)
        if not got:
            print('FAIL %s: not run' % name); failed += 1; continue
        if got[0][1] == 0x7FFFFFFF:
            print('LATER %s: the driver has no image of format %d for binding %d yet, code %d' % (name, got[0][3], got[0][2], struct.unpack('<i', struct.pack('<I', got[0][4] & 0xFFFFFFFF))[0])); later += 1; continue
        if got[0][1]:
            print('FAIL %s: refused, %s' % (name, got[0])); failed += 1; continue
        rows, push = parts(name); want, _ = K.buffers(name, 0); c = CASES[name]
        R.dispatch(MODULES[name], want, c['groups'], push, c.get('specialize'))
        have = {}
        for (s, b, e, x), g in zip(rows, got):
            blob = raw[g[5]:g[5] + g[6]]
            if isinstance(x, tuple):
                img = G.Image(x[0].dim, x[0].fmt, (x[0].w, x[0].h, x[0].d), x[0].layers, x[0].levels, x[0].samples) if x[0] else None; at = 0
                for level in img.data if img else []:
                    level[:] = blob[at:at + len(level)]; at += len(level) + 3 & ~3
                blob = img, x[1]
            if isinstance(want[s, b], list): have.setdefault((s, b), []).append(blob)
            else: have[s, b] = blob
        bad = K.compare(name, want, have); failed += bool(bad)
        print('%s %s: %d words, %d registers, %d us to compile, %d us to run%s' % ('FAIL' if bad else 'PASS', name, got[0][7] >> 8 & 0xFFFF, got[0][7] & 255, got[0][2], got[0][3],
              ' ; %d differ: %s' % (len(bad), bad[:4]) if bad else ''))
    print('%d of %d shaders right on the board%s' % (len(CASES) - failed - later, len(CASES), ', %d wait for the driver\'s images' % later if later else ''))
    return failed


if __name__ == '__main__':
    if '--random' in sys.argv:
        import vulkan_shader_random
        k = sys.argv.index('--random'); CASES.clear(); MODULES = vulkan_shader_random.programs(*map(int, sys.argv[k + 1:k + 3]))
    if sys.argv[1] == '--data':
        data(sys.argv[2])
    else:
        sys.exit(1 if judge(sys.argv[1]) else 0)
