#!/usr/bin/env python3
"""A SPIR-V interpreter written from the specification: what a compute shader has to compute.

It shares nothing with Anvil's shader compiler, neither code nor method: composites stay composites, every
invocation walks the module's own blocks, and a workgroup's invocations take turns at its barriers. A scalar is its
32 bits as a whole number, a boolean True or False. Floating point results are rounded once from double precision;
GLSL functions are the C library's, so a comparison has to allow what Vulkan allows.
"""
import math
import struct
import vulkan_image_model as G


def f32(bits):
    return struct.unpack('<f', struct.pack('<I', bits & 0xFFFFFFFF))[0]


def bits(value):
    try:
        return struct.unpack('<I', struct.pack('<f', value))[0]
    except OverflowError:
        return 0x7F800000 if value > 0 else 0xFF800000


def signed(v):
    return v - (1 << 32) if v & 0x80000000 else v


def u32(v):
    return v & 0xFFFFFFFF


def fdiv(a, b):
    if math.isnan(a) or math.isnan(b) or (a == 0 and b == 0) or (math.isinf(a) and math.isinf(b)):
        return math.nan
    if b == 0:
        return math.copysign(math.inf, a) * math.copysign(1, b)
    return a / b


def fsqrt(a):
    return math.nan if a < 0 or math.isnan(a) else math.sqrt(a)


def fmod_floor(a, b):
    return a - b * math.floor(a / b) if b and math.isfinite(a) and math.isfinite(b) else math.nan


def rounded(v):
    return float(round(v)) if math.isfinite(v) else v


def whole(fn):
    return lambda v: float(fn(v)) if math.isfinite(v) else v


def to_int(v, lo, hi):
    if math.isnan(v):
        return 0
    return u32(max(lo, min(hi, int(v) if math.isfinite(v) else (hi if v > 0 else lo))))


def half(value):                                             # binary32 -> binary16 bits, to nearest even
    try:
        return struct.unpack('<H', struct.pack('<e', value))[0]
    except OverflowError:
        return 0x7C00 if value > 0 else 0xFC00


def unhalf(v):
    return struct.unpack('<e', struct.pack('<H', v & 0xFFFF))[0]


def fold(fn, *args):
    """fn over the scalars of equally shaped values."""
    if isinstance(args[0], list):
        return [fold(fn, *(a[i] if isinstance(a, list) else a for a in args)) for i in range(len(args[0]))]
    return fn(*args)


def copied(v):
    return [copied(x) for x in v] if isinstance(v, list) else v


def F(fn):
    return lambda *a: bits(fn(*(f32(x) for x in a)))


def C(fn):
    return lambda *a: bool(fn(*(f32(x) for x in a)))


def S(fn):
    return lambda *a: u32(fn(*(signed(x) for x in a)))


def sdiv(a, b):
    q = abs(a) // abs(b) if b else 0
    return -q if (a < 0) != (b < 0) else q


unordered = lambda fn: (lambda a, b: math.isnan(a) or math.isnan(b) or fn(a, b))
ordered = lambda fn: (lambda a, b: not (math.isnan(a) or math.isnan(b)) and fn(a, b))
CORE = {
    109: lambda a: to_int(f32(a), 0, 0xFFFFFFFF), 110: lambda a: to_int(f32(a), -(1 << 31), (1 << 31) - 1),
    111: lambda a: bits(float(signed(a))), 112: lambda a: bits(float(a)), 113: lambda a: a, 114: lambda a: a, 115: lambda a: a, 124: lambda a: a,
    116: lambda a: (a & 0x80000000) if abs(f32(a)) < 2.0 ** -14 else bits(unhalf(half(f32(a)))),
    126: lambda a: u32(-a), 127: lambda a: a ^ 0x80000000, 128: lambda a, b: u32(a + b), 129: F(lambda a, b: a + b), 130: lambda a, b: u32(a - b),
    131: F(lambda a, b: a - b), 132: lambda a, b: u32(a * b), 133: F(lambda a, b: a * b), 134: lambda a, b: a // b if b else 0,
    135: S(sdiv), 136: F(fdiv), 137: lambda a, b: a % b if b else 0, 138: S(lambda a, b: a - b * sdiv(a, b) if b else 0),
    139: S(lambda a, b: a % b if b else 0), 140: F(lambda a, b: math.fmod(a, b) if b else math.nan), 141: F(fmod_floor),
    156: C(math.isnan), 157: C(math.isinf), 164: lambda a, b: a == b, 165: lambda a, b: a != b, 166: lambda a, b: a or b, 167: lambda a, b: a and b,
    168: lambda a: not a, 170: lambda a, b: a == b, 171: lambda a, b: a != b, 172: lambda a, b: a > b, 173: lambda a, b: signed(a) > signed(b),
    174: lambda a, b: a >= b, 175: lambda a, b: signed(a) >= signed(b), 176: lambda a, b: a < b, 177: lambda a, b: signed(a) < signed(b),
    178: lambda a, b: a <= b, 179: lambda a, b: signed(a) <= signed(b),
    180: C(ordered(lambda a, b: a == b)), 181: C(unordered(lambda a, b: a == b)), 182: C(ordered(lambda a, b: a != b)), 183: C(unordered(lambda a, b: a != b)),
    184: C(ordered(lambda a, b: a < b)), 185: C(unordered(lambda a, b: a < b)), 186: C(ordered(lambda a, b: a > b)), 187: C(unordered(lambda a, b: a > b)),
    188: C(ordered(lambda a, b: a <= b)), 189: C(unordered(lambda a, b: a <= b)), 190: C(ordered(lambda a, b: a >= b)), 191: C(unordered(lambda a, b: a >= b)),
    194: lambda a, b: a >> (b & 31), 195: lambda a, b: u32(signed(a) >> (b & 31)), 196: lambda a, b: u32(a << (b & 31)),
    197: lambda a, b: a | b, 198: lambda a, b: a ^ b, 199: lambda a, b: a & b, 200: lambda a: u32(~a),
    204: lambda a: int('{:032b}'.format(a)[::-1], 2), 205: lambda a: a.bit_count(), 83: lambda a: a, 400: lambda a: a,
}


def safe(fn):
    def run(*a):
        try:
            return fn(*a)
        except (ValueError, ZeroDivisionError):
            return math.nan
        except OverflowError:
            return math.inf
    return run


def fpow(x, y):
    return math.nan if x < 0 else (0.0 if x == 0 and y > 0 else safe(math.pow)(x, y))


def flog(x):
    return -math.inf if x == 0 else safe(math.log)(x)


def ldexp(a, e):
    return bits(safe(math.ldexp)(f32(a), max(-400, min(400, signed(e)))))


def smooth(a, b, x):
    t = max(0.0, min(1.0, fdiv(x - a, b - a)))
    return t * t * (3 - 2 * t)


SCALAR = {
    1: F(rounded), 2: F(rounded), 3: F(whole(math.trunc)), 4: lambda a: a & 0x7FFFFFFF, 5: S(abs), 6: F(lambda a: (a > 0) - (a < 0)), 7: S(lambda a: (a > 0) - (a < 0)),
    8: F(whole(math.floor)), 9: F(whole(math.ceil)), 10: F(lambda a: a - math.floor(a)), 11: F(math.radians), 12: F(math.degrees), 13: F(safe(math.sin)), 14: F(safe(math.cos)),
    15: F(safe(math.tan)), 16: F(safe(math.asin)), 17: F(safe(math.acos)), 18: F(math.atan), 19: F(safe(math.sinh)), 20: F(safe(math.cosh)), 21: F(math.tanh),
    22: F(math.asinh), 23: F(safe(math.acosh)), 24: F(safe(math.atanh)), 25: F(math.atan2), 26: F(fpow), 27: F(safe(math.exp)), 28: F(flog),
    29: F(safe(lambda a: 2.0 ** a)), 30: F(lambda a: -math.inf if a == 0 else safe(math.log2)(a)), 31: F(fsqrt), 32: F(lambda a: fdiv(1.0, fsqrt(a))),
    37: F(min), 38: min, 39: S(min), 40: F(max), 41: max, 42: S(max), 43: F(lambda x, a, b: min(max(x, a), b)), 44: lambda x, a, b: min(max(x, a), b),
    45: S(lambda x, a, b: min(max(x, a), b)), 46: F(lambda x, y, a: x * (1 - a) + y * a), 48: F(lambda e, x: 0.0 if x < e else 1.0), 49: F(smooth),
    50: F(lambda a, b, c: a * b + c), 53: ldexp, 73: lambda a: u32((a & -a).bit_length() - 1), 74: lambda a: u32((a ^ (0xFFFFFFFF if a >> 31 else 0)).bit_length() - 1),
    75: lambda a: u32(a.bit_length() - 1), 79: F(min), 80: F(max), 81: F(lambda x, a, b: min(max(x, a), b)),
}


def dot(a, b):
    return sum(f32(x) * f32(y) for x, y in zip(a, b))


def minor(m, c, r):
    return [[v for j, v in enumerate(col) if j != r] for i, col in enumerate(m) if i != c]


def det(m):
    return m[0][0] if len(m) == 1 else sum((-1) ** i * m[i][0] * det(minor(m, i, 0)) for i in range(len(m)))


class Pointer:
    """A place: a list or buffer, where in it, and for a buffer the type and the matrix layout."""
    __slots__ = ('home', 'at', 'type', 'space', 'matrix')

    def __init__(self, home, at, type_, space, matrix=(0, False)):
        self.home, self.at, self.type, self.space, self.matrix = home, at, type_, space, matrix


class Module:
    def __init__(self, blob, specialize=None):
        self.w = struct.unpack('<%dI' % (len(blob) // 4), blob)
        assert self.w[0] == 0x07230203
        self.types, self.const, self.dec, self.mdec, self.globals, self.functions, self.entry, self.ext = {}, {}, {}, {}, {}, {}, {}, {}
        self.local = [1, 1, 1]
        self.spec = specialize or {}
        at, fn = 5, None
        while at < len(self.w):
            n, op = self.w[at] >> 16, self.w[at] & 0xFFFF
            a = self.w[at + 1:at + n]
            at += n
            if op == 54:
                fn = self.functions[a[1]] = {'params': [], 'blocks': {}, 'first': None}
                block = None
            elif op == 56:
                fn = None
            elif fn is not None:
                if op == 55:
                    fn['params'].append(a[1])
                elif op == 248:
                    block = fn['blocks'][a[0]] = []
                    fn['first'] = fn['first'] or a[0]
                elif op not in (8, 317):
                    block.append((op, a))
            else:
                self.preamble(op, a)

    def preamble(self, op, a):
        if op == 71:
            self.dec.setdefault(a[0], {})[a[1]] = a[2] if len(a) > 2 else 1
        elif op == 72:
            self.mdec.setdefault((a[0], a[1]), {})[a[2]] = a[3] if len(a) > 3 else 1
        elif op == 15:
            self.entry[a[0]] = a[1]
        elif op == 16 and a[1] == 17:
            self.local = list(a[2:5])
        elif op == 11:
            self.ext[a[0]] = True
        elif 19 <= op <= 33:
            self.types[a[0]] = (op, a[1:])
        elif op == 59:
            self.globals[a[1]] = (a[0], a[2], a[3] if len(a) > 3 else None)
        elif op in (41, 48, 42, 49):
            v = op in (41, 48)
            self.const[a[1]] = bool(self.spec.get(self.dec.get(a[1], {}).get(1), v)) if op > 45 else v
        elif op in (43, 50):
            self.const[a[1]] = self.spec.get(self.dec.get(a[1], {}).get(1), a[2]) if op == 50 else a[2]
        elif op in (44, 51):
            self.const[a[1]] = [self.const[x] for x in a[2:]]
        elif op in (46, 1):
            self.const[a[1]] = self.zero(a[0])
        elif op == 52:
            self.const[a[1]] = compute(self, a[2], a[0], a[3:], self.const)
        if op in (44, 51, 41, 43, 48, 50) and self.dec.get(a[1], {}).get(11) == 25:
            self.local = list(self.const[a[1]])

    def zero(self, t):
        op, a = self.types[t]
        if op == 20:
            return False
        if op in (21, 22):
            return 0
        if op in (23, 24):
            return [self.zero(a[0]) for _ in range(a[1])]
        if op == 28:
            return [self.zero(a[0]) for _ in range(self.const[a[1]])]
        if op == 30:
            return [self.zero(x) for x in a]
        raise NotImplementedError('a value of type %d' % op)

    # buffers -------------------------------------------------------------------------------------------------------
    def step(self, p, i):
        """The pointer to part i of a buffer pointer."""
        op, a = self.types[p.type]
        stride, row = p.matrix
        if op == 30:
            d = self.mdec.get((p.type, i), {})
            return Pointer(p.home, p.at + d[35], a[i], p.space, (d.get(7, 0), 4 in d))
        if op in (28, 29):
            return Pointer(p.home, p.at + signed(i) * self.dec[p.type][6], a[0], p.space, p.matrix)
        if op == 24:
            return Pointer(p.home, p.at + signed(i) * (4 if row else stride), a[0], p.space, (stride, True) if row else (0, False))
        return Pointer(p.home, p.at + signed(i) * (stride if row else 4), a[0], p.space)

    def read(self, p):
        op, a = self.types[p.type]
        if op in (21, 22):
            return struct.unpack_from('<I', p.home, p.at)[0] if 0 <= p.at <= len(p.home) - 4 else 0
        n = {23: lambda: a[1], 24: lambda: a[1], 28: lambda: self.const[a[1]], 30: lambda: len(a)}[op]()
        return [self.read(self.step(p, i)) for i in range(n)]

    def write(self, p, v):
        if isinstance(v, list):
            for i, x in enumerate(v):
                self.write(self.step(p, i), x)
        elif 0 <= p.at <= len(p.home) - 4:
            struct.pack_into('<I', p.home, p.at, v)

    def inner(self, t, i):
        op, a = self.types[t]
        return a[i] if op == 30 else a[0]


def compute(m, op, typ, a, v):
    """The result of an instruction that depends on its operands only."""
    V = lambda k: v[a[k]]
    if op in CORE:
        return fold(CORE[op], *(v[x] for x in a))
    if op == 77:
        return V(0)[V(1) % len(V(0))]
    if op == 78:
        r = list(V(0)); r[V(2) % len(r)] = V(1); return r
    if op == 79:
        both = V(0) + V(1); return [both[i] if i != 0xFFFFFFFF else 0 for i in a[2:]]
    if op == 80:
        if m.types[typ][0] != 23:
            return [v[x] for x in a]
        r = []
        for x in a:
            r += v[x] if isinstance(v[x], list) else [v[x]]
        return r
    if op == 81:
        r = V(0)
        for i in a[1:]:
            r = r[i]
        return r
    if op == 82:
        def put(c, path):
            c = list(c); c[path[0]] = put(c[path[0]], path[1:]) if len(path) > 1 else V(0); return c
        return put(V(1), a[2:])
    if op == 84:
        return [list(r) for r in zip(*V(0))]
    if op in (142, 143):
        return fold(F(lambda x, y: x * y), V(0), V(1))
    if op == 144:
        return [bits(dot(V(0), c)) for c in V(1)]
    if op == 145:
        return [bits(sum(f32(c[r]) * f32(x) for c, x in zip(V(0), V(1)))) for r in range(len(V(0)[0]))]
    if op == 146:
        return [[bits(sum(f32(c[r]) * f32(x) for c, x in zip(V(0), col))) for r in range(len(V(0)[0]))] for col in V(1)]
    if op == 147:
        return [[bits(f32(x) * f32(y)) for x in V(0)] for y in V(1)]
    if op == 148:
        return bits(dot(V(0), V(1)))
    if op in (149, 150, 151, 152):
        fn = {149: lambda x, y: (u32(x + y), (x + y) >> 32), 150: lambda x, y: (u32(x - y), int(x < y)), 151: lambda x, y: (u32(x * y), x * y >> 32),
              152: lambda x, y: (u32(x * y), u32(signed(x) * signed(y) >> 32))}[op]
        if isinstance(V(0), list):
            r = [fn(x, y) for x, y in zip(V(0), V(1))]; return [[x[0] for x in r], [x[1] for x in r]]
        return list(fn(V(0), V(1)))
    if op == 154:
        return any(V(0))
    if op == 155:
        return all(V(0))
    if op == 169:
        if isinstance(V(0), list):
            return [y if c else z for c, y, z in zip(V(0), V(1), V(2))]
        return V(1) if V(0) else V(2)
    if op == 201:
        off, n = V(2), V(3); mask = u32(((1 << n) - 1) << off)
        return fold(lambda b, i: (b & ~mask) | (u32(i << off) & mask), V(0), V(1))
    if op in (202, 203):
        off, n = V(1), V(2)
        def cut(x):
            x = (x >> off) & ((1 << n) - 1)
            return u32(x - (1 << n)) if op == 202 and n and x >> (n - 1) else x
        return fold(cut, V(0))
    raise NotImplementedError('instruction %d' % op)


def glsl(m, f, typ, a, v, store):
    V = lambda k: v[a[k]]
    fl = lambda x: [f32(c) for c in x] if isinstance(x, list) else [f32(x)]
    if f in SCALAR:
        return fold(SCALAR[f], *(v[x] for x in a))
    if f == 33:
        return bits(det([[f32(x) for x in c] for c in V(0)]))
    if f == 34:
        c = [[f32(x) for x in col] for col in V(0)]; d = det(c); n = len(c)
        return [[bits(fdiv((-1) ** (i + j) * det(minor(c, j, i)), d)) for j in range(n)] for i in range(n)]
    if f in (35, 36):
        whole_ = fold(F(whole(math.trunc)), V(0)); part = fold(F(lambda x: x - math.trunc(x)), V(0))
        if f == 35:
            store(a[1], whole_); return part
        return [part, whole_]
    if f in (51, 52):
        exp = fold(lambda x: u32(math.frexp(f32(x))[1]), V(0)); part = fold(F(lambda x: math.frexp(x)[0]), V(0))
        if f == 51:
            store(a[1], exp); return part
        return [part, exp]
    if f in (54, 55, 56, 57):
        n, sign = (4 if f < 56 else 2), f in (54, 56); b = 32 // n; top = (1 << (b - sign)) - 1
        return u32(sum((round(f32(bits(max(-1.0 if sign else 0.0, min(1.0, x)) * top))) & ((1 << b) - 1)) << (b * i) for i, x in enumerate(fl(V(0)))))
    if f == 58:
        x = fl(V(0)); return half(x[0]) | half(x[1]) << 16
    if f in (60, 61, 63, 64):
        n, sign = (2 if f < 62 else 4), f in (60, 63); b = 32 // n; top = (1 << (b - sign)) - 1; r = []
        for i in range(n):
            x = V(0) >> (b * i) & ((1 << b) - 1)
            r.append(bits(max(-1.0, (x - (1 << b) if sign and x >> (b - 1) else x) / top)))
        return r
    if f == 62:
        return [bits(unhalf(V(0))), bits(unhalf(V(0) >> 16))]
    if f in (66, 67):
        x = fl(V(0)); y = fl(V(1)) if f == 67 else [0.0] * len(x)
        return bits(math.sqrt(sum((p - q) ** 2 for p, q in zip(x, y))))
    if f == 68:
        x, y = fl(V(0)), fl(V(1)); return [bits(x[(i + 1) % 3] * y[(i + 2) % 3] - y[(i + 1) % 3] * x[(i + 2) % 3]) for i in range(3)]
    back = (lambda r: [bits(x) for x in r]) if isinstance(V(0), list) else (lambda r: bits(r[0]))
    x = fl(V(0))
    if f == 69:
        n = math.sqrt(sum(p * p for p in x)); return back([fdiv(p, n) for p in x])
    y = fl(V(1)); d = sum(p * q for p, q in zip(x, y))
    if f == 70:
        return back([p if sum(s * t for s, t in zip(fl(V(2)), y)) < 0 else -p for p in x])
    if f == 71:
        return back([p - 2 * d * q for p, q in zip(x, y)])
    if f == 72:
        e = f32(V(2)); k = 1 - e * e * (1 - d * d); return back([0.0 if k < 0 else e * p - (e * d + math.sqrt(k)) * q for p, q in zip(x, y)])
    raise NotImplementedError('GLSL.std.450 function %d' % f)


class Texel:
    """A pointer to one texel."""

    def __init__(self, img, at):
        self.img, self.at = img, at


ATOMIC = {229: lambda o, x: x, 234: lambda o, x: u32(o + x), 235: lambda o, x: u32(o - x), 236: S(min), 237: min, 238: S(max), 239: max,
          240: lambda o, x: o & x, 241: lambda o, x: o | x, 242: lambda o, x: o ^ x}


def places(m, t, loc, comp=0, builtin=None):
    """A type's numbers as keys: location*4+component, or ('b', builtin, index). And the location behind it."""
    op, a = m.types[t]
    if builtin is not None:
        count = [0]
        def walk(t):
            op, a = m.types[t]
            if op in (23, 28): return [walk(a[0]) for _ in range(a[1] if op == 23 else m.const[a[1]])]
            count[0] += 1; return ('b', builtin, count[0] - 1)
        return walk(t), loc
    if op in (20, 21, 22): return loc * 4 + comp, loc + 1
    if op == 23: return [loc * 4 + comp + k for k in range(a[1])], loc + 1
    if op in (24, 28):
        out = []
        for _ in range(a[1] if op == 24 else m.const[a[1]]):
            p, loc = places(m, a[0], loc, comp); out.append(p)
        return out, loc
    assert op == 30; out = []
    for k, x in enumerate(a):
        d = m.mdec.get((t, k), {}); p, loc = places(m, x, d.get(30, loc), d.get(31, 0), d.get(11)); out.append(p)
    return out, loc


def interface(m, g, t):
    d = m.dec.get(g, {}); return places(m, t, d.get(30, 0), d.get(31, 0), d.get(11))[0]


def pick(keys, table):
    return [pick(k, table) for k in keys] if isinstance(keys, list) else table.get(keys, 0)


def spread(keys, value, table):
    if isinstance(keys, list):
        for k, x in zip(keys, value): spread(k, x, table)
    else: table[keys] = value


def stage(blob, inputs, buffers, push=b'', specialize=None, model=4, name=None):
    """Vertex (0) or fragment (4) invocations: inputs are tables by places()' keys, four of a fragment shader's together
    for one square of pixels. What each writes comes back the same way, with 'killed' for a pixel that was given up."""
    m = Module(blob, specialize); push = bytearray(push); outs = [{} for _ in inputs]; step = 4 if model == 4 else 1
    for q in range(0, len(inputs), step):
        live = {k: invocation(m, m.entry[model], inputs[k], {}, buffers, push, outs[k], k & 3) for k in range(q, min(q + step, len(inputs)))}; say = dict.fromkeys(live)
        while live:
            asked = {}
            for k in list(live):
                try: asked[k] = live[k].send(say[k])
                except StopIteration: del live[k]
            if live: say = dict.fromkeys(live, [asked.get(q + j, next(iter(asked.values()))) for j in range(4)])
    return outs


def slopes(values, k):
    """How something changes to the right and down inside the square of pixel k."""
    sub = lambda x, y: [sub(p, q) for p, q in zip(x, y)] if isinstance(x, list) else f32(x) - f32(y)
    return sub(values[k | 1], values[k & ~1]), sub(values[k | 2], values[k & ~2])


def invocation(m, entry, inputs, shared, buffers, push, outs=None, lane=0):
    """One invocation, as a generator that stops at every control barrier, and to hear what its neighbours have."""
    v = dict(m.const)
    private = {}

    def load(p):
        if isinstance(p, Texel):
            return p.img.output(p.img.read(*p.at))[0]
        if isinstance(p.home, bytearray):
            return m.read(p)
        if p.space == 0:
            return p.home[0]
        return copied(p.home[p.at])

    def store(ptr, value):
        p = v[ptr] if not isinstance(ptr, (Pointer, Texel)) else ptr
        if isinstance(p, Texel):
            p.img.write([value] * 4, *p.at); return
        if isinstance(p.home, bytearray):
            m.write(p, value)
        elif p.at < len(p.home):
            p.home[p.at] = copied(value)

    for g, (t, space, init) in m.globals.items():
        inner = m.types[t][1][1]
        if space == 1:
            v[g] = Pointer([inputs[m.dec[g][11]] if outs is None else pick(interface(m, g, inner), inputs)], 0, inner, space)
        elif space == 3:
            private[g] = [copied(v[init]) if init else m.zero(inner)]; v[g] = Pointer(private[g], 0, inner, space)
        elif space in (0, 2, 12, 9):
            if space == 9:
                v[g] = Pointer(push, 0, inner, space)
            else:
                d = m.dec[g]; v[g] = (d.get(34, 0), d.get(33, 0), inner, space)
        elif space == 4:
            v[g] = Pointer(shared.setdefault(g, [m.zero(inner)]), 0, inner, space)
        elif space == 6:
            private[g] = [copied(v[init]) if init else m.zero(inner)]; v[g] = Pointer(private[g], 0, inner, space)

    def chain(p, path):
        if isinstance(p, tuple):                              # a buffer, or an array of them
            s, b, t, space = p; element = 0
            while m.types[t][0] in (28, 29):
                n = m.const[m.types[t][1][1]] if m.types[t][0] == 28 else 1
                element = element * n + path[0]; path = path[1:]; t = m.types[t][1][0]
            home = buffers[(s, b)]
            if space == 0 or m.types[t][0] in (25, 26, 27):    # images and samplers are what a load gives
                x = home[element] if isinstance(home, list) else home; return Pointer([x], 0, t, 0)
            p = Pointer(home[element] if isinstance(home, list) else home, 0, t, space)
        for i in path:
            if isinstance(p.home, bytearray):
                p = m.step(p, i)
            else:
                inside = p.home[p.at] if p.at < len(p.home) else None
                p = Pointer(inside if inside is not None else [], i, m.inner(p.type, i), p.space)
        return p

    def finish():
        for g, (t, space, _) in m.globals.items():
            if space == 3: spread(interface(m, g, m.types[t][1][1]), private[g][0], outs)
    frames = [(entry, None, None)]
    fn = m.functions[entry]; label, came, at = fn['first'], None, 0
    while True:
        op, a = fn['blocks'][label][at]; at += 1
        if op == 245:                                         # all phis of a block read before any is written
            new = {}
            k = at - 1
            while fn['blocks'][label][k][0] == 245:
                b = fn['blocks'][label][k][1]; new[b[1]] = next(v[b[i]] for i in range(2, len(b), 2) if b[i + 1] == came); k += 1
            v.update(new); at = k
        elif op == 249:
            came, label, at = label, a[0], 0
        elif op == 250:
            came, label, at = label, a[1] if v[a[0]] else a[2], 0
        elif op == 251:
            to = next((a[i + 1] for i in range(2, len(a), 2) if a[i] == v[a[0]]), a[1]); came, label, at = label, to, 0
        elif op in (253, 254):
            value = v[a[0]] if op == 254 else None
            name, back, result = frames.pop()
            if back is None:
                if outs is not None: finish()
                return
            fn, label, came, at = back
            v[result] = value
        elif op == 57:
            callee = m.functions[a[2]]
            for p, x in zip(callee['params'], a[3:]):
                v[p] = v[x]
            frames.append((a[2], (fn, label, came, at), a[1]))
            fn, label, came, at = callee, callee['first'], None, 0
        elif op in (246, 247):
            pass
        elif op == 59:
            inner = m.types[a[0]][1][1]; v[a[1]] = Pointer([copied(v[a[3]]) if len(a) > 3 else m.zero(inner)], 0, inner, 7)
        elif op in (65, 66):
            v[a[1]] = chain(v[a[2]], [v[x] for x in a[3:]])
        elif op == 61:
            p = v[a[2]]; v[a[1]] = load(p if isinstance(p, Pointer) else chain(p, []))
        elif op == 62:
            store(chain(v[a[0]], []), v[a[1]])
        elif op == 63:
            store(chain(v[a[0]], []), load(chain(v[a[1]], [])))
        elif op == 68:
            p = chain(v[a[2]], []); q = m.step(p, a[3]); v[a[1]] = max(0, len(p.home) - q.at) // m.dec[q.type][6]
        elif op == 1:
            v[a[1]] = m.zero(a[0])
        elif op == 12:
            v[a[1]] = glsl(m, a[3], a[0], a[4:], v, store)
        elif op == 224:
            yield
        elif op == 225:
            pass
        elif op == 252:
            outs['killed'] = True; finish(); return
        elif op == 5380:
            outs['killed'] = True
        elif 207 <= op <= 215:
            d = slopes((yield v[a[2]]), lane); w = (op - 207) % 3; each = lambda x, y: [each(p, q) for p, q in zip(x, y)] if isinstance(x, list) else bits(abs(x) + abs(y)) if w == 2 else bits((x, y)[w])
            v[a[1]] = each(*d)
        elif op in (87, 89, 91, 93) and outs is not None:
            c = v[a[3]] if isinstance(v[a[3]], list) else [v[a[3]]]
            if op > 90: c = [bits(f32(x) / f32(c[-1])) for x in c[:-1]]
            image_op(m, op, a, v, slopes((yield c), lane))
        elif op == 227:
            v[a[1]] = load(v[a[2]])
        elif op == 228:
            store(a[0], v[a[3]])
        elif op == 60:
            img = load(chain(v[a[2]], []))[0]; c = [signed(x) for x in (v[a[3]] if isinstance(v[a[3]], list) else [v[a[3]]])]; n = {'1d': 1, 'buffer': 1, '2d': 2, 'cube': 2, '3d': 3}[img.dim]
            v[a[1]] = Texel(img, tuple(c[:n] + [0] * (3 - n) + [c[n] if len(c) > n else 0]))
        elif 86 <= op <= 107:
            image_op(m, op, a, v, None)
        elif op in ATOMIC or op in (230, 232, 233):
            p = v[a[2]]; old = load(p)
            if op == 230:
                new = v[a[6]] if old == v[a[7]] else old
            elif op in (232, 233):
                new = u32(old + (1 if op == 232 else -1))
            else:
                new = ATOMIC[op](old, v[a[5]])
            store(a[2], new); v[a[1]] = old
        elif op == 0:
            pass
        else:
            v[a[1]] = compute(m, op, a[0], a[2:], v)


def image_operands(a, k, v):
    """The operands behind the mask in word k: bias, level, gradients, offset, sample."""
    o = dict(bias=None, lod=None, grad=None, offset=(0, 0, 0), sample=0)
    if k < len(a):
        mask = a[k]; k += 1
        if mask & 1: o['bias'] = f32(v[a[k]]); k += 1
        if mask & 2: o['lod'] = v[a[k]]; k += 1
        if mask & 4: o['grad'] = v[a[k]], v[a[k + 1]]; k += 2
        if mask & 24: x = v[a[k]]; x = x if isinstance(x, list) else [x]; o['offset'] = tuple(signed(y) for y in x) + (0,) * (3 - len(x)); k += 1
        if mask & 32: o['four'] = [tuple(signed(y) for y in x) + (0,) * (3 - len(x)) for x in v[a[k]]]; k += 1
        if mask & 64: o['sample'] = v[a[k]]; k += 1
    return o


def gradient_level(img, coord, dx, dy):
    if img.dim == 'cube':                                     # the movement on the face, by small steps along the gradients
        f, s, t = G.face_of(*coord); out = []
        for d in (dx, dy):
            e = 1e-6; q = [c + e * g for c, g in zip(coord, d)]; ax = 'xyz'[[0, 0, 1, 1, 2, 2][f]]; k = 'xyz'.index(ax)
            others = [i for i in range(3) if i != k]; step = [(q[i] / abs(q[k]) - coord[i] / abs(coord[k])) / 2 / e * img.w for i in others]; out.append(math.hypot(*step))
    else:
        size = (img.w, img.h, img.d); out = [math.sqrt(sum((g * n) ** 2 for g, n in zip(d, size))) for d in (dx, dy)]
    return math.log2(max(out)) if max(out) > 0 else -math.inf


def image_op(m, op, a, v, texel):
    """An instruction on images; a are its words behind the opcode. texel: the slopes of the coordinates, for a lookup that finds its level itself."""
    L = lambda x: x if isinstance(x, list) else [x]
    if op == 99:
        img = v[a[0]][0]; c, x = L(v[a[1]]), L(v[a[2]]); o = image_operands(a, 3, v); n = {'1d': 1, 'buffer': 1, '2d': 2, 'cube': 2, '3d': 3}[img.dim]
        p = [signed(k) for k in c[:n]] + [0] * (3 - n); img.write(x + [0] * (4 - len(x)), *p, signed(c[n]) if len(c) > n else 0, o['sample']); return
    out, v_ = a[1], v[a[2]]
    if op == 86: v[out] = (v_[0], v[a[3]][1]); return
    if op == 100: v[out] = (v_[0], None); return
    img, smp = v_; n = {'1d': 1, 'buffer': 1, '2d': 2, 'cube': 3 if op not in (95, 98) else 2, '3d': 3}[img.dim]
    if op in (95, 98):
        c = [signed(x) for x in L(v[a[3]])]; o = image_operands(a, 4, v); p = [x + y for x, y in zip(c[:n] + [0] * (3 - n), o['offset'])]
        r = img.output(img.read(*p, c[n] if len(c) > n else 0, o['lod'] or 0, o['sample'])); v[out] = r if m.types[a[0]][0] == 23 else r[0]; return
    if op in (103, 104):
        w = img.size(v[a[3]] if op == 103 else 0); k = {'1d': 1, 'buffer': 1, '2d': 2, 'cube': 2, '3d': 3}[img.dim]; r = list(w[:k])
        if m.types[a[0]][0] == 23 and m.types[a[0]][1][1] > k: r.append(img.layers)
        v[out] = r if m.types[a[0]][0] == 23 else r[0]; return
    if op == 106: v[out] = img.levels; return
    if op == 107: v[out] = img.samples; return
    c = [f32(x) for x in L(v[a[3]])]; k = 4; dref = gather = None
    if op in (89, 90, 93, 94, 97): dref = f32(v[a[k]]); k += 1
    if op == 97: gather = 0
    if op == 96: gather = v[a[k]]; k += 1
    o = image_operands(a, k, v)
    if 91 <= op <= 94:
        q = c[-1]; c = [x / q for x in c[:-1]]; dref = dref / q if dref is not None else None
    lod = f32(o['lod']) if o['lod'] is not None else 0.0
    if texel: k = n if img.dim != 'cube' else 3; lod = gradient_level(img, c[:n], texel[0][:k], texel[1][:k]) + (o['bias'] or 0.0)
    if o['grad']: lod = gradient_level(img, c[:n], *([f32(x) for x in L(g)] for g in o['grad']))
    look = lambda offset: G.sample(img, smp, c[:n], c[n] if len(c) > n and not 91 <= op <= 94 else 0.0, lod, dref, offset, gather)
    r = img.output([look(x)[3] for x in o['four']] if 'four' in o else look(o['offset']))
    v[out] = r if m.types[a[0]][0] == 23 else r[0]


def dispatch(blob, buffers, groups=(1, 1, 1), push=b'', specialize=None, name=5):
    """Run a compute shader over buffers, {(set, binding): bytearray or list of them}, in place."""
    m = Module(blob, specialize); lx, ly, lz = m.local; push = bytearray(push)
    for z in range(groups[2]):
        for y in range(groups[1]):
            for x in range(groups[0]):
                shared, live = {}, []
                for i in range(lx * ly * lz):
                    l = [i % lx, i // lx % ly, i // (lx * ly)]
                    inputs = {24: list(groups), 25: [lx, ly, lz], 26: [x, y, z], 27: l, 28: [x * lx + l[0], y * ly + l[1], z * lz + l[2]], 29: i}
                    live.append(invocation(m, m.entry[name], inputs, shared, buffers, push))
                while live:
                    live = [g for g in live if next(g, 'end') != 'end']
    return m
