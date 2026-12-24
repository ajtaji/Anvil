#!/usr/bin/env python3
"""The shader compiler's V3D 4.2 programs, run on tools/v3d42_qpu_sim.py against tools/spirv_reference.py.

Same shaders and comparisons as vulkan_shader_check.py; here the words the chip would execute are what runs, with the
uniform stream filled from the recipe the compiler hands out with them. --random makes shaders with loops and branches in
each other instead; with --registers 14 most of their values have to go to memory and back.
"""
import argparse
import base64
import json
from pathlib import Path
import struct
from pmf_compiler import resolve_compiler
import spirv_reference as R
import v3d42_qpu_sim as Q
import vulkan_shader_check as K
from vulkan_shader_cases import CASES

INCLUDES = 'XIncludeFile "Anvil/Graphics/V3D42/qpu_encode.pbi"\nXIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_v3d42.pbi"'
PROCEDURES = r'''Global outMicros2.i
Global Dim code.q[65536]
Procedure Generate()
 Protected n.i,k.i,at.i,t.i
 at=outTop : outTop=outTop+3
 If vscErr=0 : t=HwMicros() : n=AnvilVscGenerate(@code[0],524288) : outMicros2=HwMicros()-t : EndIf
 out[at]=n/8 : out[at+1]=vsvUniCount : out[at+2]=vsvRegisters
 If n=0 : out[at+1]=0 : Put(vscErr) : Put(vscErrId) : Put(vscErrText) : ProcedureReturn : EndIf
 For k=0 To n/4-1 : Put(PeekL(@code[0]+k*4)) : Next
 For k=0 To vsvUniCount*3-1 : Put(PeekL(vsvUni+k*4)) : Next
EndProcedure
Global Dim codeAt.i[512]
Global Dim codeMicros.i[512]
'''


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--compiler'); ap.add_argument('--zen-tools', type=Path, required=True)
    ap.add_argument('--only', nargs='*'); ap.add_argument('--show', action='store_true'); ap.add_argument('--seeds', type=int, default=1); ap.add_argument('--keep')
    ap.add_argument('--registers', type=int, default=64, help='make do with fewer registers')
    ap.add_argument('--random', type=int, metavar='COUNT', help='random shaders instead, made from --seed'); ap.add_argument('--seed', type=int, default=1)
    a = ap.parse_args()
    if a.random:
        import vulkan_shader_random
        modules = vulkan_shader_random.programs(a.random, a.seed)
    else:
        modules = {n: base64.b64decode(s) for n, s in json.loads((K.ROOT / 'tools/vulkan_shader_cases.json').read_text()).items()}
    names = [n for n in modules if not a.only or n in a.only]
    ram, sym = K.compile_all(resolve_compiler(a.compiler), a.zen_tools.resolve(), names, modules, INCLUDES, PROCEDURES, 'vsvLimit=%d : Dump() :' % a.registers + ' codeAt[k]=outTop : Generate() : codeMicros[k]=outMicros2', a.keep)
    out = memoryview(ram)[sym('out'):]; text = K.text_at(ram); failed = 0; total = 0
    for k, n in enumerate(names):
        at, first, micros, more = (struct.unpack_from('<q', ram, sym(s) + k * 8)[0] for s in ('outAt', 'codeAt', 'outMicros', 'codeMicros'))
        p = K.Program(out, at, text)
        words, count, registers = struct.unpack_from('<3i', out, first * 4); at = first * 4 + 12
        if p.err or not words:
            err, ident, message = struct.unpack_from('<3i', out, at) if not p.err else (p.err, p.id, 0)
            print('FAIL %s: refused, %s (%d, %d)' % (n, p.message or text(message), err, ident)); failed += 1; continue
        code = struct.unpack_from('<%dQ' % words, out, at); recipe = list(struct.iter_unpack('<3i', out[at + words * 8:at + words * 8 + count * 12]))
        if a.show:
            p.text()
            for i, w in enumerate(code):
                d = Q.D.decode_word(w, i); print('%4d %016x %s' % (i, w, Q.D.describe(d)))
        bad = []; steps = 0; c = CASES[n]
        for seed in range(a.seeds):
            want, push = K.buffers(n, seed); got, _ = K.buffers(n, seed)
            R.dispatch(modules[n], want, c['groups'], push, c.get('specialize'))
            m = K.Memory(p.resources, got, push, p.shared, c['groups'], c['groups'][0] * c['groups'][1] * c['groups'][2])
            try:
                stream = [m.uniform(*u) & 0xFFFFFFFF for u in recipe]
                steps += Q.compute(code, lambda g: stream, m.ram, c['groups'], p.local, seed, m.lookup)
            except (AssertionError, IndexError, NotImplementedError, KeyError) as e:
                bad = ['%s: %s' % (type(e).__name__, e)]; break
            m.back(got); bad += K.compare(n, want, got)
        total += steps
        print('%s %s: %d words, %d uniforms, %d registers, %d steps, %d+%d us to compile%s' % (
            'FAIL' if bad else 'PASS', n, words, count, registers, steps // a.seeds, micros, more, ' ; %d differ: %s' % (len(bad), bad[:4]) if bad else '')); failed += bool(bad)
    print('%d instructions run' % total)
    assert not failed, '%d shaders failed' % failed


if __name__ == '__main__':
    main()
