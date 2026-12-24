#!/usr/bin/env python3
"""Data and judge of vulkanShaderCompilerProof.pi4.

  python vulkanShaderCompilerProofCheck.py --data vulkanShaderCompilerProofCases.pbi     before compiling the program
  python vulkanShaderCompilerProofCheck.py result.bin                                    judges what the board returned
"""
import base64
import json
from pathlib import Path
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'tools'))
import spirv_reference as R
import vulkan_shader_check as K
from vulkan_shader_cases import CASES

MODULES = {n: base64.b64decode(s) for n, s in json.loads((ROOT / 'tools/vulkan_shader_cases.json').read_text()).items()}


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
        for st, bi, e, x in buffers:
            rows += [st, bi, e, len(x), add(x) if any(x) else 0xFFFFFFFF, int(bool(re.search(r'binding=%d\) uniform ' % bi, c['source'])))]
        table.append([m, len(MODULES[name]), s, len(spec), *c['groups'], p, len(push), len(buffers), add(struct.pack('<%dI' % len(rows), *rows)), 0, 0, 0, 0, 0])
    lines = lambda v: '\n'.join('  Data.l ' + ','.join('$%08X' % x for x in v[k:k + 16]) for k in range(0, len(v), 16))
    Path(path).write_text('; Written by vulkanShaderCompilerProofCheck.py.\nDataSection\nvscCases:\n%s\nvscCaseWords:\n%s\nEndDataSection\n'
                          % (lines([len(table)] + sum(table, [])), lines(words)))
    print('%d shaders, %d words' % (len(table), len(words)))


def judge(path):
    raw = Path(path).read_bytes(); head = struct.unpack_from('<16I', raw); failed = 0
    assert head[0] == head[15] == 0x31504656 and head[2] == 10, 'no finished report: %s' % (head,)
    if head[1]:
        print('stopped at step %d in shader %d, code %d, fault %d, encoder %d' % (head[1], head[8], *struct.unpack_from('<3i', raw, 12))); failed = 1
    entries = {}
    for k in range(head[6]):
        e = struct.unpack_from('<IiIiIIIi', raw, 64 + 32 * k); entries.setdefault(e[0], []).append(e)
    for k, name in enumerate(CASES):
        got = entries.get(k)
        if not got:
            print('FAIL %s: not run' % name); failed += 1; continue
        if got[0][1]:
            print('FAIL %s: refused, %s' % (name, got[0])); failed += 1; continue
        rows, push = parts(name); want, _ = K.buffers(name, 0); c = CASES[name]
        R.dispatch(MODULES[name], want, c['groups'], push, c.get('specialize'))
        have = {}
        for (s, b, e, x), g in zip(rows, got):
            blob = raw[g[5]:g[5] + g[6]]
            if isinstance(want[s, b], list): have.setdefault((s, b), []).append(blob)
            else: have[s, b] = blob
        bad = K.compare(name, want, have); failed += bool(bad)
        print('%s %s: %d words, %d registers, %d us to compile, %d us to run%s' % ('FAIL' if bad else 'PASS', name, got[0][7] >> 8 & 0xFFFF, got[0][7] & 255, got[0][2], got[0][3],
              ' ; %d differ: %s' % (len(bad), bad[:4]) if bad else ''))
    print('%d of %d shaders right on the board' % (len(CASES) - failed, len(CASES)))
    return failed


if __name__ == '__main__':
    if sys.argv[1] == '--data':
        data(sys.argv[2])
    else:
        sys.exit(1 if judge(sys.argv[1]) else 0)
