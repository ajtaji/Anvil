#!/usr/bin/env python3
"""Images and samplers as the Vulkan 1.0 specification describes them, and the lookup words of the V3D 4.2 texture unit.

Image and Sampler are the specification's side: texels in their formats, addressing, filtering, levels, comparison,
gathering. lookup() is the chip's side: it takes the three setup words and the registers a program wrote and says
what comes back. Texels are kept as bytes, so a store with the wrong packing shows.
"""
import math
import struct

f32 = lambda b: struct.unpack('<f', struct.pack('<I', b & 0xFFFFFFFF))[0]
u32 = lambda v: v & 0xFFFFFFFF
signed = lambda v: v - (1 << 32) if v >> 31 else v


def bits(v):
    try:
        return struct.unpack('<I', struct.pack('<f', v))[0]
    except OverflowError:
        return 0xFF800000 if v < 0 else 0x7F800000


def small_float(v, e, m):
    """A float of e exponent and m mantissa bits without a sign, as an unsigned 11-, 10-bit format has it."""
    ex, ma = v >> m, v & (1 << m) - 1
    if ex == (1 << e) - 1:
        return math.nan if ma else math.inf
    return math.ldexp(ma, 1 - 15 - m) if ex == 0 else math.ldexp(ma | 1 << m, ex - 15 - m)


half = lambda v: struct.unpack('<e', struct.pack('<H', v))[0]


def to_half(v):
    if math.isnan(v):
        return 0x7E00
    try:
        return struct.unpack('<H', struct.pack('<e', v))[0]
    except OverflowError:
        return 0xFC00 if v < 0 else 0x7C00


def even(v):
    return round(v)


# name: (SPIR-V image format or 0, components, bits of each, how, kind)
FORMATS = {'rgba32f': (1, 4, 32, 'raw', 'f'), 'rgba16f': (2, 4, 16, 'half', 'f'), 'r32f': (3, 1, 32, 'raw', 'f'), 'rgba8': (4, 4, 8, 'unorm', 'f'),
           'rgba8_snorm': (5, 4, 8, 'snorm', 'f'), 'rg32f': (6, 2, 32, 'raw', 'f'), 'rg16f': (7, 2, 16, 'half', 'f'), 'r16f': (9, 1, 16, 'half', 'f'),
           'rgba16': (10, 4, 16, 'unorm', 'f'), 'rg16': (12, 2, 16, 'unorm', 'f'), 'rg8': (13, 2, 8, 'unorm', 'f'), 'r16': (14, 1, 16, 'unorm', 'f'),
           'r8': (15, 1, 8, 'unorm', 'f'), 'rgba16_snorm': (16, 4, 16, 'snorm', 'f'), 'rgba32i': (21, 4, 32, 'raw', 'i'), 'rgba16i': (22, 4, 16, 'int', 'i'),
           'rgba8i': (23, 4, 8, 'int', 'i'), 'r32i': (24, 1, 32, 'raw', 'i'), 'rg16i': (26, 2, 16, 'int', 'i'), 'rgba32ui': (30, 4, 32, 'raw', 'u'),
           'rgba16ui': (31, 4, 16, 'int', 'u'), 'rgba8ui': (32, 4, 8, 'int', 'u'), 'r32ui': (33, 1, 32, 'raw', 'u'), 'rg32ui': (35, 2, 32, 'raw', 'u'),
           'r8ui': (39, 1, 8, 'int', 'u'), 'r11f_g11f_b10f': (8, 0, 32, 'r11', 'f'), 'rgb10_a2': (11, 0, 32, 'a2', 'f'), 'rgb10_a2ui': (34, 0, 32, 'a2', 'u'),
           'd16': (0, 1, 16, 'unorm', 'f'), 'd32f': (0, 1, 32, 'raw', 'f')}


class Image:
    """dim is one of 1d, 2d, 3d, cube, buffer; layers counts cubes for a cube."""

    def __init__(self, dim, fmt, size, layers=1, levels=1, samples=1, fill=None):
        self.dim, self.fmt, self.layers, self.levels, self.samples = dim, fmt, layers, levels, samples
        self.w, self.h, self.d = (tuple(size) + (1, 1))[:3]
        _, self.n, self.bits, self.how, self.kind = FORMATS[fmt]
        self.bytes = max(1, (self.n or 1) * self.bits // 8); self.slices = layers * (6 if dim == 'cube' else 1)
        self.data = [bytearray(self.bytes * samples * w * h * d * self.slices) for w, h, d in (self.size(k) for k in range(levels))]
        if fill:
            for level in self.data:
                level[:] = fill(len(level), self)

    def size(self, level):
        return tuple(max(1, x >> level) for x in (self.w, self.h, self.d))

    def at(self, level, x, y, z, layer, sample=0):
        w, h, d = self.size(level); return self.bytes * (((((layer * d + z) * h + y) * w + x) * self.samples) + sample)

    def inside(self, level, x, y, z, layer):
        w, h, d = self.size(level) if 0 <= level < self.levels else (0, 0, 0)
        return 0 <= x < w and 0 <= y < h and 0 <= z < d and 0 <= layer < self.slices

    def decode(self, raw):
        """Four components as the shader gets them: floats as numbers, integers as 32 bits."""
        one = 1.0 if self.kind == 'f' else 1; zero = 0.0 if self.kind == 'f' else 0
        v = int.from_bytes(raw, 'little')
        if self.how == 'r11':
            return [small_float(v & 0x7FF, 5, 6), small_float(v >> 11 & 0x7FF, 5, 6), small_float(v >> 22, 5, 5), one]
        if self.how == 'a2':
            c = [v & 1023, v >> 10 & 1023, v >> 20 & 1023, v >> 30]; return c if self.kind == 'u' else [x / m for x, m in zip(c, (1023, 1023, 1023, 3))]
        out = []
        for k in range(self.n):
            x = v >> k * self.bits & (1 << self.bits) - 1; top = 1 << self.bits - 1
            if self.how == 'unorm': x = x / ((1 << self.bits) - 1)
            elif self.how == 'snorm': x = max(-1.0, (x - (x & top) * 2) / (top - 1))
            elif self.how == 'half': x = half(x)
            elif self.how == 'raw' and self.kind == 'f': x = f32(x)
            elif self.how == 'int' and self.kind == 'i': x = u32(x - (x & top) * 2)
            out.append(x)
        return out + [zero, zero, one][self.n - 1:] if self.n < 4 else out

    def encode(self, c):
        """The bytes of a texel with the components c, given as 32-bit patterns."""
        value = lambda k: f32(c[k]); v = 0
        clamp = lambda x, lo: 0.0 if math.isnan(x) else max(lo, min(1.0, x))
        if self.how == 'r11':
            for k, (at, cut) in enumerate(((0, 4), (11, 4), (22, 5))):
                x = value(k); v |= (to_half(0.0 if x < 0 else x) >> cut) << at
        elif self.how == 'a2':
            for k, m in enumerate((1023, 1023, 1023, 3)): v |= ((c[k] & m) if self.kind == 'u' else even(clamp(value(k), 0.0) * m)) << 10 * k
        else:
            for k in range(self.n):
                mask, top = (1 << self.bits) - 1, (1 << self.bits - 1) - 1
                x = {'raw': lambda: c[k], 'int': lambda: c[k], 'half': lambda: to_half(value(k)), 'unorm': lambda: even(clamp(value(k), 0.0) * mask),
                     'snorm': lambda: even(clamp(value(k), -1.0) * top)}[self.how]()
                v |= (x & mask) << k * self.bits
        return v.to_bytes(self.bytes, 'little')

    def read(self, x, y=0, z=0, layer=0, level=0, sample=0):
        if not self.inside(level, x, y, z, layer):
            return [0.0] * 4 if self.kind == 'f' else [0] * 4
        at = self.at(level, x, y, z, layer, sample); return self.decode(self.data[level][at:at + self.bytes])

    def write(self, c, x, y=0, z=0, layer=0, sample=0):
        if self.inside(0, x, y, z, layer):
            at = self.at(0, x, y, z, layer, sample); self.data[0][at:at + self.bytes] = self.encode(c)

    def output(self, c):
        return [bits(x) if self.kind == 'f' else u32(x) for x in c]


BORDER = {0: (0, 0, 0, 0), 1: (0, 0, 0, 1), 2: (1, 1, 1, 1)}


class Sampler:
    """wrap: r repeat, m mirrored repeat, e clamp to edge, b clamp to border, for each axis."""

    def __init__(self, mag='n', min='n', mip='n', wrap='eee', bias=0.0, lo=0.0, hi=15.0, border=0, compare=None):
        self.mag, self.min, self.mip, self.wrap, self.bias, self.lo, self.hi, self.border, self.compare = mag, min, mip, wrap, bias, lo, hi, border, compare

    def place(self, i, n, how):
        if how == 'r': return i % n
        if how == 'm': i %= 2 * n; return i if i < n else 2 * n - 1 - i
        if how == 'e': return max(0, min(n - 1, i))
        return i if 0 <= i < n else None


COMPARE = {0: lambda r, d: False, 1: lambda r, d: r < d, 2: lambda r, d: r == d, 3: lambda r, d: r <= d, 4: lambda r, d: r > d, 5: lambda r, d: r != d,
           6: lambda r, d: r >= d, 7: lambda r, d: True}


def face_of(x, y, z):
    """The face a direction points at and the place on it, 0..1."""
    ax, ay, az = abs(x), abs(y), abs(z)
    if az >= ax and az >= ay: f, sc, tc, ma = (4, x, -y, az) if z >= 0 else (5, -x, -y, az)
    elif ay >= ax: f, sc, tc, ma = (2, x, z, ay) if y >= 0 else (3, x, -z, ay)
    else: f, sc, tc, ma = (0, -z, -y, ax) if x >= 0 else (1, z, -y, ax)
    return f, (sc / ma + 1) / 2, (tc / ma + 1) / 2


def over_the_edge(f, i, j, n):
    """The face and texel that texel (i, j) of face f is when one of its places lies just outside the face."""
    s, t = (2 * i + 1) / n - 1, (2 * j + 1) / n - 1
    f, s, t = face_of(*((1, -t, -s), (-1, -t, s), (s, 1, t), (s, -1, -t), (s, -t, 1), (-s, -t, -1))[f]); at = lambda x: max(0, min(n - 1, math.floor(x * n))); return f, at(s), at(t)


def sample(img, smp, coord, layer=0.0, lod=0.0, dref=None, offset=(0, 0, 0), gather=None):
    """Four components for one lookup with a known level."""
    wrap = smp.wrap; coord = list(coord) + [0.5] * (3 - len(coord)); axes = {'1d': 1, '2d': 2, 'cube': 2, '3d': 3}[img.dim]
    slice_ = max(0, min(img.layers - 1, even(layer)))
    if img.dim == 'cube':
        f, s, t = face_of(*coord); coord, slice_, wrap = [s, t, 0.5], slice_ * 6 + f, 'eee'
    lod = max(smp.lo, min(smp.hi, lod + smp.bias)); near = lod <= 0
    how = 'l' if gather is not None else smp.mag if near else smp.min

    def texel(level, i, slice_=slice_):
        size = img.size(level); p = [smp.place(i[k] + offset[k], size[k], wrap[k]) if k < axes else 0 for k in range(3)]
        if None in p:
            c = BORDER[smp.border]; c = [float(x) for x in c] if img.kind == 'f' else list(c)
        else:
            c = img.read(p[0], p[1], p[2], slice_, level)
        if dref is not None:
            r = max(0.0, min(1.0, dref)) if img.how == 'unorm' else dref; c = [1.0 if COMPARE[smp.compare](r, c[0]) else 0.0, 0.0, 0.0, 1.0]
        return c

    def one(level):
        size = img.size(level); u = [coord[k] * size[k] for k in range(3)]
        if how == 'n':
            return texel(level, [math.floor(u[k]) if k < axes else 0 for k in range(3)])
        i = [math.floor(u[k] - 0.5) if k < axes else 0 for k in range(3)]; a = [u[k] - 0.5 - i[k] if k < axes else 0.0 for k in range(3)]
        if gather is not None:
            return [texel(level, [i[0] + dx, i[1] + dy, 0])[gather] for dx, dy in ((0, 1), (1, 1), (1, 0), (0, 0))]
        total = [0.0] * 4
        if img.dim == 'cube':
            # Neighbouring faces join without a seam; at a corner three texels meet, and the fourth is their average.
            n, corners = size[0], []
            for c in range(4):
                x, y = i[0] + (c & 1), i[1] + (c >> 1); out = (not 0 <= x < n) + (not 0 <= y < n); g = slice_ % 6
                if out == 1: g, x, y = over_the_edge(g, x, y, n)
                corners.append(None if out == 2 else texel(level, [x, y, 0], slice_ // 6 * 6 + g))
            there = [c for c in corners if c]; corners = [c or [sum(x[k] for x in there) / 3 for k in range(4)] for c in corners]
            return [sum((a[0] if c & 1 else 1 - a[0]) * (a[1] if c >> 1 else 1 - a[1]) * corners[c][k] for c in range(4)) for k in range(4)]
        for c in range(1 << axes):
            weight = math.prod(a[k] if c >> k & 1 else 1 - a[k] for k in range(axes))
            if weight:
                total = [t + weight * x for t, x in zip(total, texel(level, [i[k] + (c >> k & 1) for k in range(3)]))]
        return total
    top = img.levels - 1; level = max(0.0, min(top, lod))
    if gather is not None:
        return one(0)
    if smp.mip == 'n':
        return one(max(0, min(top, math.ceil(level + 0.5) - 1)))
    lower = math.floor(level); part = level - lower
    a = one(lower)
    return [x * (1 - part) + y * part for x, y in zip(a, one(min(top, lower + 1)))] if part else a


# The registers a program can write, by the numbers of vsc_image.pbi.
T, R, I, B, DREF, OFF, D, S, SF, SCM, SLOD = range(1, 12)
ATOMS = {0: lambda o, x: u32(o + x), 1: lambda o, x: u32(o - x), 2: lambda o, x: x, 4: min, 5: max, 6: lambda o, x: u32(min(signed(o), signed(x))),
         7: lambda o, x: u32(max(signed(o), signed(x))), 8: lambda o, x: o & x, 9: lambda o, x: o | x, 10: lambda o, x: o ^ x}
nibble = lambda v: (v & 15) - (v & 8) * 2


def lookup(img, smp, mask, p1, p2, regs, data, active=True, own=0.0):
    """What the unit gives for one lane: the words mask asks for. regs maps register numbers to 32 bits."""
    assert p1 & 1, 'a lookup with 16-bit results'
    op, start = p2 >> 20 & 15, next(r for r in (S, SF, SCM, SLOD) if r in regs); s = regs[start]
    axes = {'1d': 1, 'buffer': 1, '2d': 2, 'cube': 2, '3d': 3}[img.dim]
    if start == SF:
        x, y, z, layer = signed(s), signed(regs.get(T, 0)), signed(regs.get(R, 0)), signed(regs.get(I, 0)); sample_ = 0
        assert (T in regs) == (axes > 1) and (R in regs) == (axes > 2), 'coordinates %s for a %s image' % (sorted(regs), img.dim)
        if img.samples == 4:
            sample_ = (x & 1) | (y & 1) << 1; x >>= 1; y >>= 1
        if data or op != 15:
            assert p1 & 4, 'a write without the pixel mask'
            if not active: return [0xDEAD] * bin(mask).count('1')
            assert img.inside(0, x, y, z, layer), 'a write outside the image, at %s' % ((x, y, z, layer),)
            at = img.at(0, x, y, z, layer, sample_); old = int.from_bytes(img.data[0][at:at + img.bytes], 'little')
            if op == 15:
                assert len(data) == (img.bytes + 3) // 4, '%d words for a texel of %d bytes' % (len(data), img.bytes)
                img.data[0][at:at + img.bytes] = b''.join(struct.pack('<I', d) for d in data)[:img.bytes]; return []
            new = (data[1] if old == data[0] else old) if op == 3 else ATOMS[op](old, data[0])
            img.data[0][at:at + 4] = struct.pack('<I', new); return [old]
        c = img.output(img.read(x, y, z, layer, signed(regs.get(B, 0)), sample_)) if active else [0xDEAD] * 4
        return [c[k] for k in range(4) if mask >> k & 1]
    assert smp is not None and op == 15 and not data
    coord = [f32(s)] + [f32(regs[r]) for r in (T, R) if r in regs]; rubbish = [0xDEAD] * bin(mask).count('1')
    assert len(coord) == (3 if start == SCM else axes) and (start == SCM) == (img.dim == 'cube'), '%d coordinates for a %s image' % (len(coord), img.dim)
    assert bool(p2 & 2) == (start == SLOD or p2 & 128 != 0) or start == SCM, 'the level is not switched off or on as the lookup asks'
    if not active or not all(math.isfinite(x) for x in coord) or (start == SCM and abs(max(abs(x) for x in coord) - 1) > 1e-5):
        return rubbish                                        # lanes that do not run hand over anything
    off = [nibble(p2 >> 8 + 4 * k) for k in range(3)]
    if OFF in regs:
        off = [nibble(regs[OFF] >> 4 * k) for k in range(3)]
    lod = f32(regs.get(B, 0)) + (0.0 if p2 & 2 else own)          # own: the level the unit finds from its neighbours
    if math.isnan(lod) or not math.isfinite(f32(regs.get(I, 0))):
        return rubbish
    c = sample(img, smp, coord, f32(regs.get(I, 0)), lod, f32(regs[DREF]) if DREF in regs else None, off, (p2 >> 5 & 3) if p2 & 128 else None)
    c = img.output(c)
    if p2 & 128: c = [c[3], c[2], c[0], c[1]]                 # a square from its upper left on, row by row
    return [c[k] for k in range(4) if mask >> k & 1]


def random_texels(r):
    """A fill for Image: any bytes for whole numbers and fractions, small finite numbers for floats."""
    def fill(n, img):
        if img.how == 'half': return b''.join(struct.pack('<e', r.randrange(-512, 512) / 64) for _ in range(n // 2))
        if img.how == 'raw' and img.kind == 'f': return b''.join(struct.pack('<f', r.randrange(0, 1024) / 1024 if img.fmt == 'd32f' else r.randrange(-65536, 65536) / 256) for _ in range(n // 4))
        if img.how == 'r11': return b''.join(struct.pack('<I', r.randrange(0, 31 * 64) | r.randrange(0, 31 * 64) << 11 | r.randrange(0, 31 * 32) << 22) for _ in range(n // 4))
        return bytes(r.getrandbits(8) for _ in range(n))
    return fill
