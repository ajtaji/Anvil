#!/usr/bin/env python3
"""Anvil's shader compiler against a reference: every shader of vulkan_shader_cases, compiled and run.

The compiler itself runs as a Zentaji program on the emulator, all shaders in one start. What it hands back is run
here, invocation by invocation, and every buffer is compared with what tools/spirv_reference.py computes from the
same module: whole numbers exactly, floats within the case's tolerance.
"""
import argparse
import base64
import json
import math
import os
from pathlib import Path
import random
import struct
import subprocess
import sys
import tempfile
from pmf_compiler import resolve_compiler
import spirv_reference as R
import vulkan_image_model as G
from vulkan_shader_cases import CASES

ROOT = Path(__file__).resolve().parents[1]
GUEST = r'''XIncludeFile "Zentaji/Board/console.pbi"
XIncludeFile "Anvil/Hal/hal.pbi"
XIncludeFile "Anvil/Core/format.pbi"
XIncludeFile "Zentaji/Board/memory.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_ir.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_module.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_math.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_translate.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/Shader/vsc_ssa.pbi"
@INCLUDES@
Global Dim arena.q[2097152]
Global Dim words.l[1048576]
Global Dim caseAt.i[512]
Global Dim caseBytes.i[512]
Global Dim caseStage.i[512]
Global Dim caseSpec.i[512]
Global Dim caseSpecCount.i[512]
Global caseCount.i,outTop.i
Global Dim outAt.i[512]
Global Dim outMicros.i[512]
Global Dim out.l[8388608]
Procedure Put(v.i)
 out[outTop]=v : outTop=outTop+1
EndProcedure
Procedure Dump()
 Protected k.i,i.i,n.i,*b.VscBlk,*d.VscIns,at.i
 Put(vscErr) : Put(vscErrOp) : Put(vscErrId) : Put(vscErrText) : Put(vscOrdCount) : Put(vscSharedBytes)
 Put(vscLocal[0]) : Put(vscLocal[1]) : Put(vscLocal[2]) : Put(vscResCount)
 If vscErr<>0 : ProcedureReturn : EndIf
 For k=0 To vscResCount-1 : For n=0 To 7 : Put(PeekL(vscRes+k*32+n*4)) : Next : Next
 at=outTop : Put(0)
 For i=1 To vscInsCount-1
  *d=vscInsAt(i) : If *d\op=#VSC_CONST : Put(i) : Put(*d\imm) : n=n+1 : EndIf
 Next
 out[at]=(outTop-at-1)/2
 For k=0 To vscOrdCount-1
  *b=vscBlkAt(vscL(vscOrd,k)) : Put(vscL(vscOrd,k)) : Put(*b\cond) : Put(*b\yes) : Put(*b\no) : Put(*b\loopEnd) : Put(*b\npred)
  For n=0 To *b\npred-1 : Put(vscP(*b\preds+n)) : Next
  at=outTop : Put(0) : i=*b\first
  While i<>0
   *d=vscInsAt(i) : Put(i) : Put(*d\op) : Put(*d\imm) : Put(*d\p) : Put(*d\q) : Put(*d\n)
   For n=0 To *d\n-1 : Put(vscP(*d\o+n)) : Next
   out[at]=out[at]+1 : i=*d\nxt
  Wend
 Next
EndProcedure
@PROCEDURES@
Procedure.i Main(table.i,source.i,context.i)
 Protected k.i,t.i
 If AnvilVscBind((@arena[0]+15)&~15,16777200)=0 : ProcedureReturn 1 : EndIf
 ; The compiler may not count on what its memory holds.
 For k=0 To 2097151 : arena[k]=$5A5B5C5D5E5F6061 : Next
 For k=0 To caseCount-1
  vscSpecMap=@words[caseSpec[k]] : vscSpecCount=caseSpecCount[k] : vscSpecData=vscSpecMap+vscSpecCount*16 : vscSpecBytes=vscSpecCount*4
  t=HwMicros()
  AnvilVscCompile(@words[caseAt[k]],caseBytes[k],caseStage[k],"main")
  outAt[k]=outTop : outMicros[k]=HwMicros()-t
  @EACH@
 Next
 ProcedureReturn 42
EndProcedure
'''
OPS = {v: k for k, v in dict(
    NOP=0, CONST=1, PHI=2, LDS=5, STS=6, IADD=10, ISUB=11, IMUL=12, AND=13, OR=14, XOR=15, NOT=16, SHL=17, SHR=18, ASR=19, IMIN=20, IMAX=21, UMIN=22, UMAX=23,
    CLZ=24, INEG=25, UMUL24=26, FADD=30, FSUB=31, FMUL=32, FMIN=33, FMAX=34, FNEG=35, FABS=36, FRCP=37, FRSQ=38, FEXP2=39, FLOG2=40, FSINPI=41, FFLOOR=42, FCEIL=43,
    FTRUNC=44, FROUND=45, FDX=46, FDY=47, F2I=50, F2U=51, I2F=52, U2F=53, PACKH=54, UNPKL=55, UNPKH=56, FEQ=60, FNE=61, FLT=62, FGE=63, IEQ=64, INE=65, ILT=66,
    IGE=67, ULT=68, UGE=69, SEL=70, UNIF=80, LOAD=90, RES=91, STORE=92, ATOM=93, BARRIER=94, MEMWAIT=95, INPUT=100, BUILTIN=101, OUTPUT=102, OUTBUILTIN=103,
    KILL=104, TEX=110, IMGLD=111, IMGST=112, IMGATOM=113).items()}
UNIFORM = {1: 'const', 2: 'push', 3: 'address', 4: 'at', 5: 'end', 17: 'outside', 6: 'size', 7: 'shared', 8: 'pushes', 9: 'groups', 14: 'scratch', 11: 'texture', 12: 'sampler', 13: 'extent'}
f32, bits, u32, signed, F, C, S = R.f32, R.bits, R.u32, R.signed, R.F, R.C, R.S
all_ones = lambda v: 0xFFFFFFFF if v else 0
PURE = dict(IADD=lambda a, b: u32(a + b), ISUB=lambda a, b: u32(a - b), IMUL=lambda a, b: u32(a * b), AND=lambda a, b: a & b, OR=lambda a, b: a | b, XOR=lambda a, b: a ^ b,
            NOT=lambda a: u32(~a), SHL=lambda a, b: u32(a << (b & 31)), SHR=lambda a, b: a >> (b & 31), ASR=lambda a, b: u32(signed(a) >> (b & 31)),
            IMIN=S(min), IMAX=S(max), UMIN=min, UMAX=max, CLZ=lambda a: 32 - a.bit_length(), INEG=lambda a: u32(-a), UMUL24=lambda a, b: u32((a & 0xFFFFFF) * (b & 0xFFFFFF)),
            FADD=F(lambda a, b: a + b), FSUB=F(lambda a, b: a - b), FMUL=F(lambda a, b: a * b), FMIN=F(min), FMAX=F(max), FNEG=lambda a: a ^ 0x80000000, FABS=lambda a: a & 0x7FFFFFFF,
            FRCP=F(lambda a: R.fdiv(1.0, a)), FRSQ=F(lambda a: R.fdiv(1.0, R.fsqrt(a))), FEXP2=F(R.safe(lambda a: 2.0 ** a)), FLOG2=F(lambda a: -math.inf if a == 0 else R.safe(math.log2)(a)),
            FSINPI=F(R.safe(lambda a: math.sin(math.pi * a))), FFLOOR=F(R.whole(math.floor)), FCEIL=F(R.whole(math.ceil)), FTRUNC=F(R.whole(math.trunc)), FROUND=F(R.rounded),
            F2I=R.CORE[110], F2U=R.CORE[109], I2F=R.CORE[111], U2F=R.CORE[112], PACKH=lambda a, b: R.half(f32(a)) | R.half(f32(b)) << 16, UNPKL=lambda a: bits(R.unhalf(a)),
            UNPKH=lambda a: bits(R.unhalf(a >> 16)), FEQ=lambda a, b: all_ones(f32(a) == f32(b)), FNE=lambda a, b: all_ones(f32(a) != f32(b)), FLT=lambda a, b: all_ones(f32(a) < f32(b)),
            FGE=lambda a, b: all_ones(f32(a) >= f32(b)), IEQ=lambda a, b: all_ones(a == b), INE=lambda a, b: all_ones(a != b), ILT=lambda a, b: all_ones(signed(a) < signed(b)),
            IGE=lambda a, b: all_ones(signed(a) >= signed(b)), ULT=lambda a, b: all_ones(a < b), UGE=lambda a, b: all_ones(a >= b), SEL=lambda c, a, b: a if c else b)
ATOMS = {1: lambda o, x: u32(o + x), 3: lambda o, x: x, 5: min, 6: max, 7: S(min), 8: S(max), 9: lambda o, x: o & x, 10: lambda o, x: o | x, 11: lambda o, x: o ^ x}


LOST = 2048                                              # writes beyond a buffer go here, reads find zeros at 0


class Memory:
    """The buffers of a dispatch at addresses of one flat memory, and what the uniform recipe says about them."""

    def __init__(self, resources, buffers, push, shared, groups, instances):
        self.ram, self.scratch = bytearray(4096), 0
        self.where, self.push, self.groups, self.resources = {}, push, groups, resources
        self.handles = {}                                     # state addresses: what stands behind them
        for key, b in buffers.items():
            for e, part in enumerate(b if isinstance(b, list) else [b]):
                if isinstance(part, tuple):
                    at = 0x40000000 + 64 * len(self.handles); self.handles[at] = part; self.where[key, e] = (at, part[0]); continue
                self.where[key, e] = (self.place(part), len(part))
        self.pushes = self.place(push + bytes(256))
        self.shared = self.place(bytes(shared * instances))

    def place(self, data):
        self.ram += bytes(-len(self.ram) % 256); at = len(self.ram); self.ram += data + bytes(64)
        return at

    def back(self, buffers):
        for key, b in buffers.items():
            for e, part in enumerate(b if isinstance(b, list) else [b]):
                if isinstance(part, tuple):
                    continue
                at, n = self.where[key, e]; part[:] = self.ram[at:at + n]
                assert not any(self.ram[at + n:at + n + 64]), 'the shader wrote behind buffer %s' % (key,)

    def uniform(self, kind, p, q):
        name = UNIFORM[kind]
        if name == 'const':
            return u32(p)
        if name == 'push':
            return struct.unpack_from('<I', self.push + bytes(256), p)[0]
        if name == 'shared':
            return self.shared
        if name == 'scratch':
            self.scratch = self.scratch or self.place(bytes(p * 32)); return self.scratch
        if name == 'pushes':
            return self.pushes
        if name == 'groups':
            return self.groups[p]
        r = self.resources[p & 0xFFFF]; at, size = self.where[(r[2], r[3]), p >> 16]; q = u32(q)
        if name == 'address':
            return at
        if name == 'texture':
            return at | q & 15
        if name == 'sampler':
            return at + 32 | q & 7
        if name == 'extent':
            return (size.w, size.h, size.d, size.layers, size.levels, size.samples)[q]
        if name == 'size':
            return size
        inside = size & ~3
        if name == 'at':
            return at + (q & 0xFFFFFF) if q & 0xFFFFFF < inside else LOST if q >> 31 else 0
        if name == 'end':
            return inside
        return u32((LOST if q else 0) - at)


    def lookup(self, p0, p1, p2, code, args, active, near=None):
        """One lane's image instruction: args in the order of the register codes. near: the coordinates of this lane and
        its neighbours right, left, below and above, for a lookup that finds its level itself."""
        img, smp = self.handles[p0 & ~31]; smp = self.handles[p1 & ~63][1] if p1 >> 3 else None; regs, data = {}, []
        for j, x in enumerate(args):
            c = code >> 4 * j & 15
            if c == G.D: data.append(x)
            else: regs[c] = x
        level = 0.0
        if near and all(math.isfinite(x) for p in near for x in p): level = R.gradient_level(img, near[0], *([p - q for p, q in zip(near[a], near[a + 1])] for a in (1, 3)))
        return G.lookup(img, smp, p0 & 15, p1, p2, regs, data, active, level)


class Program:
    def __init__(self, w, at, text):
        self.err, self.op, self.id, message, n, self.shared, *self.local, resources = struct.unpack_from('<10i', w, at * 4); at += 10
        self.message = text(message) if self.err else ''
        self.blocks, self.const, self.resources = [], {}, []
        if self.err:
            return
        take = lambda k: struct.unpack_from('<%di' % k, w, at * 4)
        for _ in range(resources):
            self.resources.append(take(8)); at += 8
        count = take(1)[0]; at += 1
        for _ in range(count):
            i, v = take(2); at += 2; self.const[i] = u32(v)
        for _ in range(n):
            b, cond, yes, no, end, preds = take(6); at += 6; came = take(preds); at += preds; k = take(1)[0]; at += 1; code = []
            for _ in range(k):
                i, op, imm, p, q, args = take(6); at += 6; code.append((i, OPS[op], imm, p, q, take(args))); at += args
            self.blocks.append((b, cond, yes, no, end, came, code))
        self.at = {b[0]: b for b in self.blocks}

    def text(self):
        for b, cond, yes, no, end, came, code in self.blocks:
            print('block %d%s from %s' % (b, ' loop' if end >= 0 else '', list(came)))
            for i, op, imm, p, q, args in code:
                print('  %5d %-8s %s %s' % (i, op, ' '.join(('$%x' % self.const[a]) if a in self.const else str(a) for a in args), (imm, p, q) if op in ('UNIF', 'LOAD', 'RES', 'STORE', 'ATOM', 'BUILTIN') else ''))
            print('  -> ' + str((cond, yes, no) if cond else yes))

    def invocation(self, m, group, number, index):
        v, came = dict(self.const), None
        b = self.blocks[0]
        while True:
            name, cond, yes, no, end, preds, code = b
            new = {i: v[a[preds.index(came)]] for i, op, _, _, _, a in code if op == 'PHI'}
            v.update(new)
            for i, op, imm, p, q, a in code:
                if op in PURE:
                    v[i] = PURE[op](*(v[x] for x in a))
                elif op == 'UNIF':
                    v[i] = m.uniform(imm, p, q)
                elif op == 'BUILTIN':
                    v[i] = {29: index, 26: group[p], 1000: number}[imm]
                elif op == 'LOAD':
                    v[i] = struct.unpack_from('<%dI' % p, m.ram, u32(v[a[0]] + v[a[1]]))
                elif op == 'RES':
                    v[i] = v[a[0]][imm]
                elif op == 'STORE':
                    struct.pack_into('<%dI' % p, m.ram, u32(v[a[0]] + v[a[1]]), *(v[x] for x in a[2:]))
                elif op == 'ATOM':
                    at = u32(v[a[0]] + v[a[1]]); v[i] = old = struct.unpack_from('<I', m.ram, at)[0]
                    struct.pack_into('<I', m.ram, at, (v[a[2]] if old == v[a[3]] else old) if imm == 4 else ATOMS[imm](old, v[a[2]]))
                elif op in ('TEX', 'IMGLD', 'IMGST', 'IMGATOM'):
                    p2 = {1: 0, 2: 1, 3: 2, 4: 3, 5: 4, 6: 5, 7: 6, 8: 7, 9: 8, 10: 9, 11: 10}[imm] << 20 if op == 'IMGATOM' else imm
                    p0 = v[a[0]] & ~15 | (1 << p) - 1; v[i] = m.lookup(p0, v[a[1]], p2, q & 0xFFFFFFFF, [v[x] for x in a[3:]], not a[2] or v[a[2]] != 0)
                elif op == 'BARRIER':
                    yield
                elif op not in ('PHI', 'MEMWAIT'):
                    raise NotImplementedError(op)
            if not yes:
                return
            came = name; b = self.at[yes if not cond or v[cond] else no]

    def run(self, buffers, push, groups):
        nx, ny, nz = groups; m = Memory(self.resources, buffers, push, self.shared, groups, nx * ny * nz); size = self.local[0] * self.local[1] * self.local[2]
        for g in range(nx * ny * nz):
            live = [self.invocation(m, (g % nx, g // nx % ny, g // (nx * ny)), g, i) for i in range(size)]
            while live:
                live = [x for x in live if next(x, 'end') != 'end']
        m.back(buffers)


def buffers(name, seed):
    c = CASES[name]; r = random.Random('%s %d' % (name, seed)); w = lambda n: bytearray(struct.pack('<%dI' % n, *(r.getrandbits(32) for _ in range(n))))
    small = lambda n: bytearray(struct.pack('<%df' % n, *(r.randrange(-4096, 4096) / 512 for _ in range(n))))
    n = c['groups'][0] * c['groups'][1] * c['groups'][2]
    b = {(0, 0): w(256), (0, 1): bytearray(8192 * n), (0, 2): bytearray(8192 * n)}
    if 'uniform' in c:
        b[c['uniform']] = small(128)
    if 'extra' in c:
        b[c['extra']] = bytearray(b[0, 0]) if c.get('same') else w(160)
    for key, make in c.get('images', {}).items():
        x = make(r); b[key] = x
    if 'array' in c:
        s, k, count = c['array']; b[s, k] = [w(64) for _ in range(count)]
    return b, bytes(small(c.get('push', 0) // 4))


def compare(name, want, got):
    c = CASES[name]; bad = []
    for key in want:
        if isinstance(want[key], tuple) or isinstance(want[key], list) and isinstance(want[key][0], tuple):
            for e, (a, b) in enumerate(zip(*(x if isinstance(x, list) else [x] for x in (want[key], got[key])))):
                if a[0] is not None:
                    bad += [(key, e, level, k, x, y) for level, (p, q) in enumerate(zip(a[0].data, b[0].data)) for k, (x, y) in enumerate(zip(p, q)) if x != y]
            continue
        if key == c.get('loose'):
            continue
        parts = zip(want[key], got[key]) if isinstance(want[key], list) else [(want[key], got[key])]
        for e, (a, b) in enumerate(parts):
            for k in range(len(a) // 4):
                x, y = a[k * 4:k * 4 + 4], b[k * 4:k * 4 + 4]
                if x == y:
                    continue
                p, q = struct.unpack('<f', x)[0], struct.unpack('<f', y)[0]
                if key == (0, 2) and (math.isnan(p) and math.isnan(q) or abs(p - q) <= max(c.get('absolute', 1e-30), c['tolerance'] * abs(p)) or (abs(p) < 1.2e-38 and abs(q) < 1.2e-38)):
                    continue
                bad.append((key, e, k, k % 32, p if key == (0, 2) else x[::-1].hex(), q if key == (0, 2) else y[::-1].hex()))
    return bad


def compile_all(cc, zt, names, modules, includes='', procedures='', each='Dump()', keep=None, extra=None):
    """The guest's memory after it compiled every module, and where its names are."""
    sys.path.insert(0, str(zt))
    import zen_native_fixture as FX, zasm_ref as A, zentaji_boot_image as B
    with tempfile.TemporaryDirectory(prefix='anvil-shader-') as tmp:
        td = Path(keep) if keep else Path(tmp); td.mkdir(parents=True, exist_ok=True); src, image = td / 'p.zentaji', td / 'p.zex'
        src.write_text(GUEST.replace('@INCLUDES@', includes).replace('@PROCEDURES@', procedures).replace('@EACH@', each), encoding='utf-8')
        r = subprocess.run([str(cc), '--compile', str(src), '-o', str(image)], cwd=ROOT, env=dict(os.environ, PMF_ROOT=str(ROOT)), capture_output=True, text=True, errors='replace')
        assert r.returncode == 0, "\n".join(x for x in r.stdout.splitlines() if "rror" in x or "ERROR" in x)[:6000]
        ref = A.Asm(); ref.assemble(Path(str(image) + '.asm').read_text(encoding='utf-8-sig'))
        wrapped, _, _, _ = B.pack(image.read_bytes(), zt / 'zasm.exe', source_map=json.loads(Path(str(image) + '.zmap').read_text(encoding='utf-8-sig')))
        m = FX.Fixture(ram_size=256 << 20, cores=2, display_modes=[(16, 16, 60000)]); m.load_image(wrapped)
        sym = lambda n: ref.sym['GLOBAL_' + n.upper()]
        at = 0; put = lambda n, k, v: struct.pack_into('<q', m.ram, sym(n) + k * 8, v)
        put('caseCount', 0, len(names))
        for n, values in (extra or {}).items():
            for j, x in enumerate(values): put(n, j, x)
        for k, n in enumerate(names):
            blob = modules[n]; put('caseAt', k, at); put('caseBytes', k, len(blob)); m.ram[sym('words') + at * 4:sym('words') + at * 4 + len(blob)] = blob; at += len(blob) // 4 + 3 & ~3
            put('caseStage', k, CASES[n].get('stage', 5) if n in CASES else 5)
            spec = CASES[n].get('specialize', {}) if n in CASES else {}
            data = b''.join(struct.pack('<IIQ', i, j * 4, 4) for j, i in enumerate(spec)) + struct.pack('<%dI' % len(spec), *spec.values())
            put('caseSpec', k, at); put('caseSpecCount', k, len(spec)); m.ram[sym('words') + at * 4:sym('words') + at * 4 + len(data)] = data; at += len(data) // 4 + 3 & ~3
        assert not FX.capture(m, str(td))
        r = subprocess.run([str(zt / 'zenemu.exe'), str(td / 'machine.txt'), '--max', '3000000000', '--ram', str(td / 'final.bin')], capture_output=True, text=True)
        end = next((x for x in r.stdout.splitlines() if x.startswith('END ')), r.stdout[-500:])
        assert ' exit=2A ' in end, end
        return (td / 'final.bin').read_bytes(), sym


def text_at(ram):
    return lambda at: ram[at:ram.index(b'\0', at)].decode('latin-1')


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--compiler'); ap.add_argument('--zen-tools', type=Path, required=True)
    ap.add_argument('--only', nargs='*'); ap.add_argument('--show', action='store_true'); ap.add_argument('--seeds', type=int, default=2); ap.add_argument('--keep')
    a = ap.parse_args(); modules = {n: base64.b64decode(s) for n, s in json.loads((ROOT / 'tools/vulkan_shader_cases.json').read_text()).items()}
    names = [n for n in CASES if not a.only or n in a.only]
    ram, sym = compile_all(resolve_compiler(a.compiler), a.zen_tools.resolve(), names, modules, keep=a.keep)
    failed = 0
    for k, n in enumerate(names):
        at, micros = (struct.unpack_from('<q', ram, sym(s) + k * 8)[0] for s in ('outAt', 'outMicros'))
        p = Program(memoryview(ram)[sym('out'):], at, text_at(ram))
        if p.err:
            print('FAIL %s: refused, %s (instruction %d, id %d)' % (n, p.message, p.op, p.id)); failed += 1; continue
        if a.show:
            p.text()
        bad = []
        for seed in range(a.seeds):
            want, push = buffers(n, seed); got, _ = buffers(n, seed); c = CASES[n]
            R.dispatch(modules[n], want, c['groups'], push, c.get('specialize'))
            try:
                p.run(got, push, c['groups'])
            except Exception as e:
                bad = ['%s: %s' % (type(e).__name__, e)]; break
            bad += compare(n, want, got)
        size = sum(len(b[6]) for b in p.blocks)
        print('%s %s: %d blocks, %d instructions, %d us to compile%s' % ('FAIL' if bad else 'PASS', n, len(p.blocks), size, micros, ' ; %d differ: %s' % (len(bad), bad[:4]) if bad else '')); failed += bool(bad)
    assert not failed, '%d shaders failed' % failed


if __name__ == '__main__':
    main()
