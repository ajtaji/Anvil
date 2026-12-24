#!/usr/bin/env python3
"""A V3D 4.2 processor: runs a shader's instruction words over a memory, 16 lanes at a time.

Names and fields come from tools/v3d42_qpu_decode.py, which reads the words on its own; nothing of Anvil's encoder is
used. What the chip leaves undefined is filled with rubbish here - accumulators and flags after a thread switch,
registers never written, lanes without an invocation - so a program that relies on it fails. The special functions are
off by a few units in the last place, as the chip's are.
"""
import math
import random
import struct
import v3d42_qpu_decode as D
import spirv_reference as R
import vulkan_image_model as G

f32, bits, u32, signed = R.f32, R.bits, R.u32, R.signed
SMALL = {i: i if i < 16 else (i - 32) & 0xFFFFFFFF for i in range(32)} | {32 + i: bits(2.0 ** (i - 8)) for i in range(16)}
TYPES = {2: 2, 3: 3, 4: 4, 7: 1}


def flush(b):
    return b & 0x80000000 if not b & 0x7F800000 else b


def F(fn):
    def run(*a):
        r = fn(*(f32(flush(x)) for x in a))
        return flush(bits(r))
    return run


def unpack(code, v):
    return v if code == 1 else v & 0x7FFFFFFF if code == 0 else bits(R.unhalf(v if code == 2 else v >> 16))


def sfu(fn):
    """A special function: within 3 units in the last place, the way off depending on the operand."""
    def run(v):
        r = F(fn)(v)
        if r & 0x7FFFFFFF and (r >> 23 & 255) not in (0, 255) and r & 0x7FFFFF:
            r += (v * 2654435761 >> 13) % 7 - 3
        return u32(r)
    return run


def fcmp(a, b):
    x, y = f32(flush(a)), f32(flush(b))
    if math.isnan(x) or math.isnan(y):
        return 0x7FC00000, (False, False, False)
    return bits(x - y), (x == y, x < y, x <= y)


ONE = {'not': lambda a: u32(~a), 'neg': lambda a: u32(-a), 'recip': sfu(lambda a: R.fdiv(1.0, a)), 'rsqrt': sfu(lambda a: R.fdiv(1.0, R.fsqrt(a))),
       'exp': sfu(R.safe(lambda a: 2.0 ** a)), 'log': sfu(lambda a: -math.inf if a == 0 else R.safe(math.log2)(a)), 'sin': sfu(R.safe(lambda a: math.sin(math.pi * a))),
       'fround': F(R.rounded), 'ftrunc': F(R.whole(math.trunc)), 'ffloor': F(R.whole(math.floor)), 'fceil': F(R.whole(math.ceil)),
       'ftoin': lambda a: R.CORE[110](bits(R.rounded(f32(a)))), 'ftoiz': R.CORE[110], 'ftouz': R.CORE[109], 'itof': R.CORE[111], 'utof': R.CORE[112],
       'clz': lambda a: 32 - a.bit_length()}
TWO = {'fadd': F(lambda a, b: a + b), 'fsub': F(lambda a, b: a - b), 'fmin': F(lambda a, b: b if math.isnan(a) else a if math.isnan(b) else min(a, b)),
       'fmax': F(lambda a, b: b if math.isnan(a) else a if math.isnan(b) else max(a, b)), 'add': lambda a, b: u32(a + b), 'sub': lambda a, b: u32(a - b),
       'min': lambda a, b: u32(min(signed(a), signed(b))), 'max': lambda a, b: u32(max(signed(a), signed(b))), 'umin': min, 'umax': max,
       'shl': lambda a, b: u32(a << (b & 31)), 'shr': lambda a, b: a >> (b & 31), 'asr': lambda a, b: u32(signed(a) >> (b & 31)), 'and': lambda a, b: a & b,
       'or': lambda a, b: a | b, 'xor': lambda a, b: a ^ b, 'vfpack': lambda a, b: R.half(f32(a)) | R.half(f32(b)) << 16}
PORTS = {7, 8} | set(range(11, 47))               # where writes go to another unit
CARRY = {'sub': lambda a, b: a < b, 'min': lambda a, b: signed(a) > signed(b), 'add': lambda a, b: a + b > 0xFFFFFFFF}
MUL = {'fmul': F(lambda a, b: a * b), 'umul24': None, 'multop': None}
ATOMS = {0: lambda o, x: u32(o + x), 1: lambda o, x: u32(o - x), 2: lambda o, x: x, 4: min, 5: max, 6: R.S(min), 7: R.S(max), 8: lambda o, x: o & x, 9: lambda o, x: o | x, 10: lambda o, x: o ^ x}


def exact_name(i):
    """The operation where the decoder names a pair, and the operands' formats."""
    w = i.word; op = w >> 24 & 255; ua, ub = 1, 1; name = i.add_op
    if name in ('fadd/faddnf', 'fmin/fmax', 'fsub', 'fcmp', 'vfpack'):
        ua, ub = op >> 2 & 3, op & 3
        order = (ua << 3 | i.add_mux_a) > (ub << 3 | i.add_mux_b)
        name = {'fadd/faddnf': 'fadd', 'fmin/fmax': 'fmax' if order else 'fmin'}.get(name, name)
    elif name in ('fround/ftrunc', 'ffloor/fceil', 'itof/utof', 'fdx/fdy'):
        high = i.add_mux_b >> 2; name = name.split('/')[high]
        if i.add_mux_b == 7:
            name = {'ftrunc': 'ftoiz', 'fceil': 'ftoc'}[name]
        ua = 1 if name in ('itof', 'utof') else op >> 2 & 3
    return name, ua, ub


class Program:
    def __init__(self, words):
        self.code = []
        for at, w in enumerate(words):
            i = D.decode_word(w, at)
            if i.kind == 'branch':
                off = (w >> 35 & 0x1FFFFF) << 3 | (w >> 24 & 255) << 24
                self.code.append((i, None, None, dict(cond=w >> 32 & 7, offset=signed(off), ub=w >> 14 & 1, bdi=w >> 12 & 3, bdu=w >> 15 & 7, who=w >> 21 & 3))); continue
            c = 0 if i.signal_addr is not None else w >> 46 & 0x7F; ac = mc = apf = mpf = auf = muf = 0
            if c >> 6:
                mc = (c >> 4 & 3) + 1
                if c >> 2 & 3 == 0: ac = (c & 3) + 1
                else: auf = (c & 15) - 3
            elif c >> 4 == 3: mc, apf = (c >> 2 & 3) + 1, c & 3
            elif c >> 4 == 2: ac, mpf = (c >> 2 & 3) + 1, c & 3
            elif c >> 4 == 1:
                if c >> 2 & 3 == 0: mpf = c & 3
                else: muf = (c & 15) - 3
            elif c >> 2: auf = (c & 15) - 3
            else: apf = c
            self.code.append((i, exact_name(i), (ac, mc, apf, mpf, auf, muf), None))


PORTS = {34: 1, 35: 2, 36: 3, 37: 4, 38: 5, 39: 6, 33: 8, 41: 9, 40: 10, 42: 11}      # the texture unit's registers, by vsc_image.pbi's numbers


class Thread:
    def __init__(self, program, uniforms, memory, payload, mask, rubbish, number=0, lookup=None, vertex=(), vary=(), pixel=None, back=None, single=False):
        # vertex: the words of the vertex memory; vary: slope and constant part of every input; pixel: x and y; back: 1 for a back side
        self.vertex, self.vary, self.pixel, self.back, self.single, self.out, self.tile, self.five = vertex, list(vary), pixel, back, single, {}, [], None
        self.lookup, self.setup, self.tex = lookup, [], []
        self.number = number
        self.p, self.u, self.m, self.mask, self.r = program.code, uniforms, memory, mask, rubbish
        self.rf = [self.junk() for _ in range(64)]; self.acc = [self.junk() for _ in range(6)]
        for r, v in payload.items():
            self.rf[r] = v
        self.a, self.b = ([rubbish.random() < 0.5 for _ in range(16)] for _ in range(2))
        self.data, self.fifo, self.steps, self.rtop, self.upper = [], [], 0, self.junk(), False

    def junk(self):
        return [self.r.getrandbits(32) for _ in range(16)]

    def lanes(self, cond):
        return {0: lambda k: True, 1: lambda k: self.a[k], 2: lambda k: self.b[k], 3: lambda k: not self.a[k], 4: lambda k: not self.b[k]}[cond]

    def access(self, addr, on, word):
        kind, op, pixel = TYPES[word & 7], word >> 3 & 15, word >> 7 & 1
        square = not pixel and op == 15 and self.pixel is not None      # for whole squares of pixels
        assert word >> 8 == 0xFFFFFF and (pixel or square), 'memory word %08x' % word
        kind = 1 if op == 3 and kind == 2 else 0 if op == 3 else kind       # a compare and swap: two words in, one out
        assert kind, 'a compare and swap of one word'
        out = [self.junk() for _ in range(kind)]
        for k in range(16):
            if not on(k) or not (any(self.mask[k & ~3:(k | 3) + 1]) if square else self.mask[k]):
                continue
            at = addr[k]
            assert at % 4 == 0 and (at & 15) + 4 * kind <= 16, 'lane %d: %d words at %08x' % (k, kind, at)
            assert 4096 <= at < len(self.m) - 16 or at < 4096, 'lane %d reads or writes outside the memory, at %08x' % (k, at)
            old = struct.unpack_from('<%dI' % kind, self.m, at)
            if self.data:
                if op == 15: new = [d[k] for d in self.data]
                elif op == 3: new = [self.data[1][k] if old[0] == self.data[0][k] else old[0]]    # the word to compare with, then the new one
                else: new = [ATOMS[op](old[0], self.data[0][k])]
                assert len(new) == kind, 'the memory unit got %d words for %d' % (len(new), kind)
                if at >= 4096:
                    struct.pack_into('<%dI' % kind, self.m, at, *new)
            for c in range(kind):
                out[c][k] = old[c]
        if not self.data or op != 15:
            self.fifo += out
        self.data = []

    def image(self, on):
        assert 1 < len(self.setup) < 4 and len(self.tex) + len(self.data) <= 8, 'a lookup with %d setup words and %d registers' % (len(self.setup), len(self.tex) + len(self.data))
        p2 = self.setup[2] if len(self.setup) > 2 else 15 << 20; out = []
        order = self.tex[:-1] + [(7, d) for d in self.data] + self.tex[-1:]; code = sum(c << 4 * k for k, (c, _) in enumerate(order))
        r = dict(order); start = next((c for c in (G.S, G.SCM) if c in r), None)              # a lookup that finds its level itself
        auto = None if p2 & 130 or start is None else [[f32(x) for x in r[c]] for c in (start, G.T, G.R) if c in r]
        for k in range(16):
            out.append(self.lookup(self.setup[0], self.setup[1], p2, code, [v[k] for _, v in order], on(k) and self.mask[k], *([[[a[j] for a in auto] for j in (k, k | 1, k & ~1, k | 2, k & ~2)]] if auto else [])))
        n = bin(self.setup[0] & 15).count('1') if (p2 >> 20 & 15) != 15 or not self.data else 0
        self.fifo += [[o[c] for o in out] for c in range(n)]; self.setup, self.tex, self.data = [], [], []

    def run(self):
        ip, u, link, slots, switch, end, last, seen = 0, 0, None, 0, None, None, False, -9
        while True:
            i, name, flags, br = self.p[ip]; self.steps += 1
            assert self.steps < 2000000, 'the program does not end'
            if br:
                assert br['ub'] and br['bdi'] == 1 and br['bdu'] == 1
                go = {0: lambda: True, 2: lambda: self.a[0], 3: lambda: not self.a[0], 4: lambda: all(self.a), 5: lambda: not all(self.a), 6: lambda: any(a and (br['who'] == 0 or any(self.mask[k & ~3:(k | 3) + 1])) for k, a in enumerate(self.a)), 7: lambda: not any(self.a)}[br['cond']]()
                assert br['who'] in (0, 2) and (br['who'] == 0 or br['cond'] == 6)
                step = signed(self.u[u]); u += 1
                if go:
                    link = (ip + 4 + br['offset'] // 8, u + step // 4); slots = 3
                ip += 1; continue
            sig = i.signals; late = []
            word = lambda: self.u[u]
            imm = 'smimm' in sig
            def source(m, code=1):
                v = self.acc[m] if m < 6 else self.rf[i.raddr_a] if m == 6 else [SMALL[i.raddr_b]] * 16 if imm else self.rf[i.raddr_b]
                return v if code == 1 else [unpack(code, x) for x in v]
            ac, mc, apf, mpf, auf, muf = flags; newa = None
            def push(v, z, n, c, pf, uf):
                nonlocal newa
                if pf:
                    newa = ('p', [(z, n, c)[pf - 1][k] for k in range(16)])
                if uf:
                    t = (z, n, c)[(uf - 1) // 4]; how = (uf - 1) % 4
                    newa = ('u', [(self.a[k] and t[k], self.a[k] and not t[k], not (self.a[k] or not t[k]), not (self.a[k] or t[k]))[how] for k in range(16)])
            op, ua, ub = name; result = None
            units = sum(x in sig for x in ('ldtmu', 'wrtmuc', 'ldtlb', 'ldtlbu')) + (op in ('ldvpmv_in', 'stvpmv', 'tmuwt', 'vpmwt', 'recip', 'rsqrt', 'exp', 'log', 'sin')) + (op not in ('nop', 'stvpmv') and i.add_magic and i.add_waddr in PORTS) + (i.mul_op != 'nop' and i.mul_magic and i.mul_waddr in PORTS)
            assert units < 2, 'instruction %d uses %d units' % (ip, units)
            if op != 'nop':
                if op in TWO or op == 'fcmp':
                    x, y = source(i.add_mux_a, ua), source(i.add_mux_b, ub)
                    if op == 'fcmp':
                        both = [fcmp(p, q) for p, q in zip(x, y)]; result = [b[0] for b in both]; z, n, c = zip(*(b[1] for b in both))
                    else:
                        result = [TWO[op](p, q) for p, q in zip(x, y)]
                        z, n = [v & (0x7FFFFFFF if op[0] == 'f' else 0xFFFFFFFF) == 0 for v in result], [v >> 31 == 1 for v in result]
                        c = [CARRY[op](p, q) for p, q in zip(x, y)] if op in CARRY else [False] * 16
                        assert op in CARRY or (apf != 3 and auf < 9), 'carry of ' + op
                elif op in ONE:
                    result = [ONE[op](v) for v in source(i.add_mux_a, ua)]; z, n, c = [v == 0 for v in result], [v >> 31 == 1 for v in result], None
                elif op == 'msf':
                    result = [int(b) for b in self.mask]; z, n, c = [v == 0 for v in result], [False] * 16, None
                elif op in ('tidx', 'eidx'):
                    result = [self.number] * 16 if op == 'tidx' else list(range(16)); z = n = c = None
                elif op in ('fdx', 'fdy'):
                    x = source(i.add_mux_a, ua); s = 1 if op == 'fdx' else 2; result = [TWO['fsub'](x[k | s], x[k & ~s]) for k in range(16)]; z = n = c = None
                elif op == 'setmsf':
                    x = source(i.add_mux_a); on = self.lanes(ac); self.mask = [x[k] & 15 if on(k) else self.mask[k] for k in range(16)]; result = [0] * 16; z = n = c = None
                elif op in ('fxcd', 'fycd', 'xcd', 'ycd'):
                    v = self.pixel[op[-3] == 'y']; result = [bits(p + 0.5) if op[0] == 'f' else p for p in v]; z = n = c = None
                elif op == 'revf': result = list(self.back); z = n = c = None
                elif op == 'ldvpmv_in':
                    at = source(i.add_mux_a); assert len(set(at)) == 1 and at[0] < len(self.vertex), 'vertex word %s of %d' % (at[0], len(self.vertex)); result = list(self.vertex[at[0]]); z = n = c = None
                elif op == 'stvpmv':
                    at = source(i.add_mux_a); assert len(set(at)) == 1 and at[0] not in self.out, 'a result word twice'
                    self.out[at[0]] = list(source(i.add_mux_b)); result = [0] * 16; z = n = c = None
                elif op in ('tmuwt', 'barrierid', 'vpmwt'):
                    result = [0] * 16; z = n = c = None
                else:
                    raise NotImplementedError(op)
                if apf or auf:
                    push(result, z, n, c, apf, auf)
            if i.mul_op != 'nop':
                x = source(i.mul_mux_a, 1 if i.mul_op != 'fmul' else i.word >> 60 & 3)
                if i.mul_op == 'fmul':
                    product = [MUL['fmul'](p, q) for p, q in zip(x, source(i.mul_mux_b, i.word >> 58 & 3))]
                elif i.mul_op == 'multop':
                    y = source(i.mul_mux_b); self.upper = True; self.rtop = [u32((p >> 16) * (q & 0xFFFF) + (p & 0xFFFF) * (q >> 16)) for p, q in zip(x, y)]; product = None
                elif i.mul_op == 'umul24':
                    y = source(i.mul_mux_b); was, self.upper = self.upper, False
                    product = [u32((p & 0xFFFF) * (q & 0xFFFF) + (t << 16)) if was else u32((p & 0xFFFFFF) * (q & 0xFFFFFF)) for p, q, t in zip(x, y, self.rtop)]
                elif i.mul_op == 'fmov':
                    product = [flush(v) for v in source(i.mul_mux_a, i.mul_mux_b & 3)]
                elif i.mul_op in ('add', 'sub'):
                    product = [u32(p + q if i.mul_op == 'add' else p - q) for p, q in zip(x, source(i.mul_mux_b))]
                else:
                    assert i.mul_op == 'mov', i.mul_op; product = list(x)
                assert not muf, 'flags of a multiplication'
                if mpf:
                    y = source(i.mul_mux_b) if i.mul_op in ('add', 'sub') else None; assert mpf < 3 or y, 'carry of ' + i.mul_op
                    push(product, [v & 0xFFFFFFFF == 0 for v in product], [v >> 31 == 1 for v in product], [CARRY[i.mul_op](p, q) for p, q in zip(x, y)] if y else None, mpf, 0)
                if product:
                    late.append((i.mul_waddr, i.mul_magic, product, mc))
            if op not in ('nop', 'tmuwt', 'setmsf', 'stvpmv', 'vpmwt'):
                late.append((i.add_waddr, i.add_magic, result, ac))
            if 'ldunif' in sig:
                late.append((5, True, [word()] * 16, 0)); u += 1
            if 'ldunifrf' in sig:
                late.append((i.signal_addr, i.signal_magic, [word()] * 16, 0)); u += 1
            r5, self.five = self.five, None
            if 'ldvary' in sig:
                slope, rest = self.vary.pop(0); late.append((i.signal_addr if i.signal_addr is not None else 3, i.signal_magic if i.signal_addr is not None else True, slope, 0)); self.five = rest
            if 'wrtmuc' in sig:
                self.setup.append(word()); u += 1
            if 'ldtmu' in sig:
                late.append((i.signal_addr, i.signal_magic, self.fifo.pop(0), 0))
            wait = False
            for waddr, magic, value, cond in late:
                on = self.lanes(cond)
                if not magic:
                    self.rf[waddr] = [value[k] if on(k) else self.rf[waddr][k] for k in range(16)]
                elif waddr < 6:
                    self.acc[waddr] = [value[k] if on(k) else self.acc[waddr][k] for k in range(16)]
                elif waddr == 11: self.data.append(value)
                elif waddr == 12: self.access(value, on, 0xFFFFFFFF)
                elif waddr == 13: self.access(value, on, word()); u += 1
                elif waddr in (7, 8):
                    assert last, 'a color before the last switch'
                    self.tile.append((word() if waddr == 8 else None, list(value), list(self.mask))); u += waddr == 8
                elif waddr == 18: wait = True
                elif waddr == 32: self.setup.append(value[0])
                elif waddr in PORTS:
                    self.tex.append((PORTS[waddr], value))
                    if waddr in (33, 40, 41, 42): self.image(on)
                else: assert waddr == 6, 'a write to unit %d' % waddr
            if r5: self.acc[5] = list(r5)
            if newa:
                if newa[0] == 'p': self.b = self.a
                self.a = newa[1]
            if 'thrsw' in sig:
                assert slots == 0, 'a thread switch behind a branch'
                if (last or self.single) and ip > seen + 1: end = 3
                elif ip == seen + 1: last = True
                else: switch = 2
                seen = ip
            elif switch is not None:
                switch -= 1
                if switch == 0:
                    self.acc = [self.junk() for _ in range(6)]; self.a, self.b = ([self.r.random() < 0.5 for _ in range(16)] for _ in range(2)); switch = None
            if end is not None:
                if end == 0:
                    assert not self.fifo and not self.data, 'the program leaves words in the memory unit'
                    return
                end -= 1
            if wait:
                yield
            ip += 1
            if slots:
                slots -= 1
                if slots == 0:
                    ip, u = link


def compute(words, uniforms, memory, groups, local, seed=0, lookup=None):
    """Run a dispatch. uniforms(group) gives the stream as numbers; memory is changed in place. Instructions run."""
    p = Program(words); lx, ly, lz = local; size = lx * ly * lz; nx, ny, nz = groups; steps = 0; shift = 32 - (6 if size <= 64 else 7 if size <= 128 else 8)
    for g in range(nx * ny * nz):
        x, y, z = g % nx, g // nx % ny, g // (nx * ny); live = []
        for t in range((size + 15) // 16):
            lane = [t * 16 + k for k in range(16)]; r = random.Random('%d %d %d' % (seed, g, t))
            payload = {0: [x | y << 16] * 16, 2: [z | (g & (1 << shift - 16) - 1) << 16 | u32(n << shift) for n in lane]}
            live.append(Thread(p, uniforms(g), memory, payload, [n < size for n in lane], r, (g * 5 + t * 3) % 32, lookup))
        runs = [(t, t.run()) for t in live]
        while runs:
            runs = [(t, r) for t, r in runs if next(r, 'end') != 'end']
        steps += sum(t.steps for t in live)
    return steps


def vertices(words, uniforms, memory, inputs, single, seed=0, lookup=None):
    """A vertex program for 16 vertices; inputs are the words of the vertex memory, a list of 16 each. The words it hands on."""
    r = random.Random('vertices %d' % seed); t = Thread(Program(words), uniforms, memory, {}, [15] * 16, r, 5, lookup, vertex=inputs, single=single)
    assert next(t.run(), 'end') == 'end'; return [t.out[k] for k in sorted(t.out)] if sorted(t.out) == list(range(len(t.out))) else t.out


def pixels(words, uniforms, memory, inputs, w, z, pixel, mask, back, seed=0, lookup=None):
    """A fragment program for four squares of pixels. inputs: (interpolation, 16 numbers) in the program's order. Its colors
    {attachment: four lists}, depth or None, and the coverage in the end."""
    r = random.Random('pixels %d' % seed); vary = []
    for how, v in inputs:
        c = r.uniform(-1, 1)
        if how & 3 == 1: vary.append(([r.getrandbits(32) for _ in v], list(v)))
        else: vary.append(([bits((f32(x) - c) / (1 if how & 3 == 2 else p)) for x, p in zip(v, w)], [bits(c)] * 16))
    lanes = lambda v: [bits(x) for x in v]
    t = Thread(Program(words), uniforms, memory, {0: lanes(w), 1: lanes(w), 2: lanes(z)}, list(mask), r, 9, lookup, vary=vary, pixel=pixel, back=back)
    assert next(t.run(), 'end') == 'end' and not t.vary, 'inputs left over'; colors, depth, k = {}, None, 0
    while k < len(t.tile):
        config, value, m = t.tile[k]; assert config is not None and config >> 8 == 0xFFFFFF, 'a color without its word'; kind = config >> 6 & 3
        if kind == 2:
            assert not colors and config in (0xFFFFFF8C, 0xFFFFFF84); depth = value if config == 0xFFFFFF8C else 'own'; k += 1; continue
        n = 2 if kind == 3 else (config & 3) + 1; part = t.tile[k:k + n]; assert all(p[0] is None for p in part[1:]) and len(part) == n; k += n
        colors[7 - (config >> 3 & 7)] = [p[1] for p in part] if kind == 0 else [[bits(R.unhalf(x >> 16 * h)) for x in p[1]] for p in part for h in (0, 1)]
    return colors, depth, t.mask
