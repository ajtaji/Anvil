#!/usr/bin/env python3
"""Vertex and fragment programs of the shader compiler, run on tools/v3d42_qpu_sim.py against tools/spirv_reference.py.

Every pair of tools/vulkan_stage_cases.py is compiled as the driver does it: the fragment shader first, then the vertex
shader twice, for binning and for rendering, with the numbers the fragment shader reads. 16 vertices and four squares of
pixels with random inputs go through the words the chip would execute.
"""
import argparse
import base64
import json
import math
from pathlib import Path
import random
import struct
from pmf_compiler import resolve_compiler
import spirv_reference as R
import v3d42_qpu_sim as Q
import vulkan_shader_check as K
import vulkan_shader_v3d_check as V
from vulkan_stage_cases import CASES

RAW = {'rgba32f', 'r32f', 'rg32f', 'rgba32ui', 'rgba32i', 'rgba16ui', 'rgba16i', 'rgba8ui', 'rgba8i', 'r32ui', 'r32i'}
PROCEDURES = V.PROCEDURES + r'''
Global Dim keyOf.i[4096]
Global Dim list.l[256]
Global Dim programAt.i[512]
Global listCount.i
Procedure Program()
 Protected k.i
 If vscErr=0 : Generate() : Else : Put(0) : Put(0) : Put(0) : Put(vscErr) : Put(vscErrId) : Put(vscErrText) : EndIf
 If vscErr : ProcedureReturn : EndIf
 Put(vscOutputWords) : Put(vsvReads) : Put(vsvWritesDepth) : Put(vsvSingle) : Put(vscResCount) : Put(vsvVaryCount)
 For k=0 To 31 : Put(vsvAttr[k]) : Next
 For k=0 To vsvVaryCount-1 : Put(PeekL(vsvVary+k*4)) : Next
 For k=0 To vscResCount*8-1 : Put(PeekL(vscRes+k*4)) : Next
EndProcedure
Procedure Stage(k.i)
 Protected j.i
 vscKey\samples=1 : vscKey\targets=keyOf[k*8] : vscKey\raw=keyOf[k*8+1] : vscKey\swapped=keyOf[k*8+2] : vscKey\points=keyOf[k*8+3]
 programAt[k]=outTop
 If caseStage[k]=4
  AnvilVscCompile(@words[caseAt[k]],caseBytes[k],4,"main") : Program() : listCount=vsvVaryCount : For j=0 To listCount-1 : list[j]=PeekL(vsvVary+j*4) & $FFFF : Next
 Else
  vscKey\list=@list[0] : vscKey\count=listCount : vscKey\coordinate=0 : AnvilVscCompile(@words[caseAt[k]],caseBytes[k],0,"main") : Program()
  vscKey\coordinate=1 : AnvilVscCompile(@words[caseAt[k]],caseBytes[k],0,"main") : Program()
 EndIf
EndProcedure
'''


class Program:
    def __init__(self, out, at, text):
        take = lambda n: struct.unpack_from('<%di' % n, out, at * 4)
        words, count, self.registers = take(3); at += 3
        if not words: self.error = '%d, %d, %s' % (*take(2), text(take(3)[2])); return
        self.error = None; self.code = struct.unpack_from('<%dQ' % words, out, at * 4); at += words * 2
        self.recipe = [struct.unpack_from('<3i', out, (at + 3 * k) * 4) for k in range(count)]; at += count * 3
        self.words, self.reads, self.depth, self.single, res, vary = take(6); at += 6; self.attributes = take(32); at += 32
        self.vary = take(vary) if vary else (); at += vary; self.resources = [struct.unpack_from('<8i', out, (at + 8 * k) * 4) for k in range(res)]; self.end = at + 8 * res


class Memory(K.Memory):
    VIEW = (100 * 128.0, 60 * 128.0, 0.5, 0.25, 0.0)

    def uniform(self, kind, p, q):
        return R.bits(self.VIEW[p]) if kind == 15 else super().uniform(kind, p, q)


def kinds(m, space):
    """The interface numbers of a storage class: key to 'f', 'i' for whole numbers."""
    out = {}

    def walk(t, keys):
        op, a = m.types[t]
        if isinstance(keys, list):
            for k, x in enumerate(keys): walk(a[k] if op == 30 else a[0], x)
        else: out[keys] = 'f' if op == 22 else 'i'
    for g, (t, s, _) in m.globals.items():
        if s == space: walk(m.types[t][1][1], R.interface(m, g, m.types[t][1][1]))
    return out


def resources(name, modules, r):
    """Contents for every buffer of both shaders, and the case's images."""
    small = lambda n: bytearray(struct.pack('<%df' % n, *(r.randrange(-1024, 1024) / 512 for _ in range(n)))); b = {}
    for blob in modules:
        m = R.Module(blob)
        for g, (t, s, _) in m.globals.items():
            d = m.dec.get(g, {})
            if s in (0, 2, 12) and 33 in d: b.setdefault((d.get(34, 0), d[33]), None)
    for key in b: b[key] = CASES[name]['images'][key](r) if key in CASES[name].get('images', {}) else small(160)
    return b, bytes(small(CASES[name].get('push', 0) // 4))


def near(p, q, c, half=False):
    """The same number for the case: p is right, q is what came out, both as 32 bits."""
    if p == q: return True
    x, y = R.f32(p), R.f32(q)
    return math.isnan(x) and math.isnan(y) or abs(x - y) <= max(c.get('absolute', 1e-5), (2e-3 if half else c.get('tolerance', 3e-5)) * abs(x))


def vertex_check(name, blob, program, binning, reads, seed):
    c = CASES[name]; r = random.Random('%s vertex %d' % (name, seed)); m = R.Module(blob); types = kinds(m, 1); outs = kinds(m, 3); tables = []
    buffers, push = resources(name, [blob], r); first, base = r.randrange(5), r.randrange(4)
    for v in range(16):
        t = {k: R.bits(r.uniform(-4, 4)) if how == 'f' else r.getrandbits(32) for k, how in types.items() if isinstance(k, int)}
        t[3] = R.bits(r.uniform(0.5, 3)); t.update({('b', 42, 0): first + v, ('b', 43, 0): base + (v & 1)}); tables.append(t)
    want = R.stage(blob, tables, buffers, push, model=0); bad = []
    for p, coordinate in ((program, False), (binning, True)):
        slots = [[v & 1 for v in range(16)]] * (p.reads & 1) + [[base] * 16] * (p.reads >> 1 & 1) + [[first + v for v in range(16)]] * (p.reads >> 2 & 1)
        for loc, n in enumerate(p.attributes):
            for k in range(n): slots.append([t.get(loc * 4 + k, 0) for t in tables])
        mem = Memory(p.resources, buffers, push, 0, (1, 1, 1), 1); stream = [mem.uniform(*u) & 0xFFFFFFFF for u in p.recipe]
        got = Q.vertices(p.code, stream, mem.ram, slots, p.single, seed, mem.lookup)
        assert len(got) == p.words, 'words %s of %d' % (len(got), p.words)
        for v in range(16):
            x, y, z, w = (R.f32(want[v]['b', 0, k]) for k in range(4)); place = [math.floor(x * mem.VIEW[0] / w), math.floor(y * mem.VIEW[1] / w)]; have = [g[v] for g in got]
            if coordinate:
                bad += [('clip', v, k, want[v]['b', 0, k], have[k]) for k in range(4) if not near(want[v]['b', 0, k], have[k], c)]; have = have[4:]
            bad += [('place', v, k, place[k], R.signed(have[k])) for k in range(2) if abs(place[k] - R.signed(have[k])) > 1]
            if coordinate: continue
            bad += [('depth', v, q, have[2 + k]) for k, q in enumerate((z * mem.VIEW[2] / w + mem.VIEW[3], 1 / w)) if not near(R.bits(q), have[2 + k], c)]
            for k, e in enumerate(reads):
                key = e & 0xFFFF; p_, q = want[v].get(key, 0), have[4 + k]
                if not (near(p_, q, c) if outs.get(key) == 'f' else p_ == q): bad.append(('number', v, key, hex(p_), hex(q)))
    return bad


def fragment_check(name, blob, program, seed):
    c = CASES[name]; r = random.Random('%s fragment %d' % (name, seed)); m = R.Module(blob); types = kinds(m, 1); outs = kinds(m, 3); buffers, push = resources(name, [blob], r); bad = []
    how = {e & 0xFFFF: e >> 16 for e in program.vary}; x, y, w, z, mask, back = [], [], [], [], [], []; tables = [{} for _ in range(16)]
    for q in range(4):
        px, py, b = r.randrange(400) * 2, r.randrange(300) * 2, r.randrange(2); a = [r.uniform(0.5, 2), r.uniform(-.02, .02), r.uniform(-.02, .02)]
        for k in range(4):
            x.append(px + (k & 1)); y.append(py + (k >> 1)); w.append(R.f32(R.bits(a[0] + a[1] * (k & 1) + a[2] * (k >> 1)))); z.append(R.f32(R.bits(r.uniform(0, 1)))); back.append(b); mask.append(15 if k == q or r.random() < 0.8 else 0)
        for key, kind in types.items():
            if not isinstance(key, int): continue
            s = c.get('spread', 0.05); p = [r.uniform(-2, 2), r.uniform(-s, s), r.uniform(-s, s)]; same = how.get(key, 0) & 3 == 1; i = r.getrandbits(32)
            for k in range(4): tables[q * 4 + k][key] = i if kind == 'i' else R.bits(p[0] + (0 if same else p[1] * (k & 1) + p[2] * (k >> 1)))
    for k in range(16):
        tables[k].update({('b', 15, 0): R.bits(x[k] + .5), ('b', 15, 1): R.bits(y[k] + .5), ('b', 15, 2): R.bits(z[k]), ('b', 15, 3): R.bits(1 / w[k]), ('b', 17, 0): not back[k], ('b', 20, 0): 1 if mask[k] else 0})
    want = R.stage(blob, tables, buffers, push, model=4); mem = Memory(program.resources, buffers, push, 0, (1, 1, 1), 1); stream = [mem.uniform(*u) & 0xFFFFFFFF for u in program.recipe]
    inputs = [(e >> 16, [t.get(e & 0xFFFF, 0) for t in tables]) for e in program.vary]
    colors, depth, cover = Q.pixels(program.code, stream, mem.ram, inputs, w, z, (x, y), mask, back, seed, mem.lookup)
    for k in range(16):
        left = mask[k] and not want[k].get('killed') and (('b', 20, 0) not in want[k] or want[k]['b', 20, 0] & 1)
        if bool(cover[k]) != bool(left): bad.append(('coverage', k, left, cover[k]))
        if not left: continue
        for rt, fmt in enumerate(c['targets']):
            for j in range(4):
                key = rt * 4 + j
                if key not in outs: continue
                a, b = want[k][key], colors[rt][(2 - j if j != 1 and j != 3 else j) if fmt.startswith('bgr') else j][k]
                if not (near(a, b, c, fmt not in RAW) if outs[key] == 'f' else a == b): bad.append(('color', rt, k, j, R.f32(a), R.f32(b)))
        if ('b', 22, 0) in want[k] and not near(want[k]['b', 22, 0], depth[k], c): bad.append(('depth', k, R.f32(want[k]['b', 22, 0]), R.f32(depth[k])))
    if (program.depth == 0) != (depth is None): bad.append('the depth is said to be %d' % program.depth)
    return bad


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--compiler'); ap.add_argument('--zen-tools', type=Path, required=True); ap.add_argument('--only', nargs='*')
    ap.add_argument('--show', action='store_true'); ap.add_argument('--seeds', type=int, default=3); ap.add_argument('--keep'); ap.add_argument('--registers', type=int, default=64)
    ap.add_argument('--random', type=int, metavar='COUNT', help='random fragment shaders instead, made from --seed'); ap.add_argument('--seed', type=int, default=1); a = ap.parse_args()
    if a.random:
        import vulkan_shader_random
        modules = {'%s.%s' % n: m for n, m in vulkan_shader_random.pairs(a.random, a.seed).items()}
    else:
        modules = {n: base64.b64decode(s) for n, s in json.loads((K.ROOT / 'tools/vulkan_stage_cases.json').read_text()).items()}
    chosen = [n for n in CASES if n + '.frag' in modules and (not a.only or n in a.only)]
    names, keys = [], []
    for n in chosen:
        t = CASES[n]['targets']; key = [(1 << len(t)) - 1, sum(1 << k for k, f in enumerate(t) if f in RAW), sum(1 << k for k, f in enumerate(t) if f.startswith('bgr')), 0, 0, 0, 0, 0]
        names += [n + '.frag', n + '.vert']; keys += key + key; K.CASES[n + '.frag'], K.CASES[n + '.vert'] = dict(stage=4), dict(stage=0)
    ram, sym = K.compile_all(resolve_compiler(a.compiler), a.zen_tools.resolve(), names, modules, V.INCLUDES, PROCEDURES, 'vsvLimit=%d : Stage(k)' % a.registers, a.keep, dict(keyOf=keys))
    out = memoryview(ram)[sym('out'):]; text = K.text_at(ram); failed = 0
    for k, n in enumerate(chosen):
        at = lambda j: struct.unpack_from('<q', ram, sym('programAt') + j * 8)[0]
        f = Program(out, at(2 * k), text); v = f if f.error else Program(out, at(2 * k + 1), text); b = v if v.error else Program(out, v.end, text); refused = f.error or v.error or b.error
        if refused: print('FAIL %s: refused, %s' % (n, refused)); failed += 1; continue
        if a.show:
            for what, p in (('fragment', f), ('vertex', v), ('binning', b)):
                print(what, p.recipe)
                for i, w in enumerate(p.code): print('%4d %016x %s' % (i, w, Q.D.describe(Q.D.decode_word(w, i))))
        bad = []
        for seed in range(a.seeds):
            try: bad += fragment_check(n, modules[n + '.frag'], f, seed) + vertex_check(n, modules[n + '.vert'], v, b, f.vary, seed)
            except (AssertionError, IndexError, NotImplementedError, KeyError) as e: bad.append('%s: %s' % (type(e).__name__, e)); break
        print('%s %s: fragment %d words, %d registers; vertex %d and %d words, %d registers%s' % ('FAIL' if bad else 'PASS', n, len(f.code), f.registers, len(v.code), len(b.code), v.registers, '; %d differ: %s' % (len(bad), bad[:4]) if bad else '')); failed += bool(bad)
    assert not failed, '%d pairs failed' % failed


if __name__ == '__main__':
    main()
