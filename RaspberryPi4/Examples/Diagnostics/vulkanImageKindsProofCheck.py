#!/usr/bin/env python3
"""Data and judge of vulkanImageKindsProof.pi4: copies and clears between images of every kind.

  python vulkanImageKindsProofCheck.py --data vulkanImageKindsProofCases.pbi     before compiling the program
  python vulkanImageKindsProofCheck.py result.bin                                judges what the board returned

Every scene makes two or three images of random kinds, fills them, does a dozen random operations on them and
reads all of them back. The same operations on plain arrays here say what every byte has to be.
"""
import random
import struct
import sys
from pathlib import Path

SCENES, OPS = 40, 12
TYPE_1D, TYPE_2D, TYPE_3D = range(3)
# format: bytes of a texel or block, block size, how a clear value becomes one
F = {9: (1, 1, 'unorm8:1'), 10: (1, 1, 'snorm8:1'), 13: (1, 1, 'int8:1'), 16: (2, 1, 'unorm8:2'), 20: (2, 1, 'int8:2'), 4: (2, 1, '565'), 8: (2, 1, '1555'), 2: (2, 1, '4444'), 37: (4, 1, 'unorm8:4'), 41: (4, 1, 'int8:4'),
     44: (4, 1, 'bgra'), 64: (4, 1, 'a2'), 68: (4, 1, 'a2ui'), 70: (2, 1, 'unorm16:1'), 74: (2, 1, 'int16:1'), 76: (2, 1, 'half:1'), 83: (4, 1, 'half:2'), 91: (8, 1, 'unorm16:4'), 95: (8, 1, 'int16:4'), 97: (8, 1, 'half:4'), 98: (4, 1, 'int32:1'),
     101: (8, 1, 'int32:2'), 107: (16, 1, 'int32:4'), 109: (16, 1, 'int32:4'), 124: (2, 1, 'unorm16:1'), 126: (4, 1, 'int32:1'), 133: (8, 4, None), 137: (16, 4, None)}
MASK = 0xFFFFFFFF


def noise(seed, n):
    out = bytearray(); x = seed
    while len(out) < n:
        x = (x * 1103515245 + 12345) & MASK; out += struct.pack('<I', x ^ x >> 15)
    return out[:n]


def packed(how, v):
    """A clear value of four words as a texel's bytes. Fractions are k/255 and the like, so there is one right answer."""
    f = [struct.unpack('<f', struct.pack('<I', x))[0] for x in v]; q = lambda x, n: int(max(0.0, min(1.0, x)) * ((1 << n) - 1) + 0.5)
    if how == '565': return struct.pack('<H', q(f[0], 5) << 11 | q(f[1], 6) << 5 | q(f[2], 5))
    if how == '1555': return struct.pack('<H', q(f[3], 1) << 15 | q(f[0], 5) << 10 | q(f[1], 5) << 5 | q(f[2], 5))
    if how == '4444': return struct.pack('<H', q(f[0], 4) << 12 | q(f[1], 4) << 8 | q(f[2], 4) << 4 | q(f[3], 4))
    if how == 'bgra': return bytes((q(f[2], 8), q(f[1], 8), q(f[0], 8), q(f[3], 8)))
    if how == 'a2': return struct.pack('<I', q(f[3], 2) << 30 | q(f[2], 10) << 20 | q(f[1], 10) << 10 | q(f[0], 10))
    if how == 'a2ui': return struct.pack('<I', (v[3] & 3) << 30 | (v[2] & 1023) << 20 | (v[1] & 1023) << 10 | v[0] & 1023)
    kind, n = how.split(':'); n = int(n); out = b''
    for k in range(n):
        if kind == 'unorm8': out += bytes((q(f[k], 8),))
        elif kind == 'unorm16': out += struct.pack('<H', q(f[k], 16))
        elif kind == 'snorm8': out += struct.pack('<b', int(abs(f[k]) * 127 + 0.5) * (-1 if f[k] < 0 else 1))
        elif kind == 'half': out += struct.pack('<e', f[k])
        elif kind == 'int8': out += bytes((v[k] & 255,))
        elif kind == 'int16': out += struct.pack('<H', v[k] & 0xFFFF)
        else: out += struct.pack('<I', v[k])
    return out


class Image:
    def __init__(self, r, fmt=None, bytes_=None):
        self.make(r, fmt, bytes_)
        while sum(len(x) for x in self.data) > 60000: self.make(r, fmt, bytes_)

    def make(self, r, fmt, bytes_):
        self.kind = r.choice((TYPE_1D, TYPE_2D, TYPE_2D, TYPE_2D, TYPE_3D))
        choice = [f for f, d in F.items() if (bytes_ is None or d[0] == bytes_) and (self.kind == TYPE_2D or (d[1] == 1 and f not in (124, 126)))]
        self.fmt = fmt or r.choice(choice); self.bytes, self.block, self.how = F[self.fmt]
        # small ones for the small tilings, and tall ones, whose columns the chip lays out in two ways
        top, high = r.choice(((8, 8), (40, 40), (100, 100), (70, 460), (40, 230))); size = lambda n: r.randrange(1, n)
        self.w, self.h, self.d = size(top) * (2 if self.kind == TYPE_1D else 1), 1 if self.kind == TYPE_1D else size(high), r.randrange(1, 14) if self.kind == TYPE_3D else 1
        self.layers = 1 if self.kind == TYPE_3D else r.choice((1, 1, 3, 7))
        # 0: only copies and sampling; 1: also a color attachment, 2: with plain rows - the two that keep to the driver's older images
        self.use = r.choice((0, 0, 0, 1, 2)) if self.fmt == 37 and self.kind == TYPE_2D else 0
        if self.use == 2: self.layers = 1
        if self.use: self.layers = min(self.layers, 3)
        full = max(self.w, self.h, self.d).bit_length(); self.levels = 1 if self.use else r.randrange(1, full + 1)
        self.seed = r.getrandbits(31); self.data = [bytearray(noise(self.seed + k, self.blocks(k)[0] * self.blocks(k)[1] * self.count(k) * self.bytes)) for k in range(self.levels)]

    def size(self, k): return max(1, self.w >> k), max(1, self.h >> k)
    def blocks(self, k): w, h = self.size(k); return (w + self.block - 1) // self.block, (h + self.block - 1) // self.block
    def count(self, k): return max(1, self.d >> k) if self.kind == TYPE_3D else self.layers
    def at(self, k, x, y, n): w, h = self.blocks(k); return ((n * h + y) * w + x) * self.bytes
    def words(self): return [self.kind, self.fmt, self.w, self.h, self.d, self.layers, self.levels, self.use, self.bytes, self.seed, self.block]


def scenes():
    out = []
    for s in range(SCENES):
        r = random.Random('image kinds %d' % s); images = [Image(r)]
        images += [Image(r, bytes_=images[0].bytes) for _ in range(r.randrange(1, 3))]; ops, strips = [], []
        while len(ops) < OPS:
            kind = r.choice((1, 1, 2, 3, 4)); a, b = r.randrange(len(images)), r.randrange(len(images)); I, J = images[a], images[b]
            k, m = r.randrange(I.levels), r.randrange(J.levels); w, h = I.blocks(k); u, v = J.blocks(m)
            if kind == 1:
                # a region of whole blocks that fits both, not inside one image
                if a == b: continue
                many = I.kind != TYPE_3D and J.kind != TYPE_3D or I.kind == J.kind; n = r.randrange(1, min(I.count(k), J.count(m)) + 1) if many else 1
                e, g = r.randrange(1, min(w, u) + 1), r.randrange(1, min(h, v) + 1)
                x, y, z, p, q, t = (r.randrange(0, lim + 1) for lim in (w - e, h - g, I.count(k) - n, u - e, v - g, J.count(m) - n))
                for l in range(n):
                    for row in range(g):
                        f, i = I.at(k, x, y + row, z + l), J.at(m, p, q + row, t + l); J.data[m][i:i + e * J.bytes] = I.data[k][f:f + e * I.bytes]
                # The extent counts the source's texels; at a level's edge a block may be cut off.
                W, H = I.size(k); ex, ey = min(e * I.block, W - x * I.block), min(g * I.block, H - y * I.block)
                ops.append([1, a, b, k, m, x * I.block, y * I.block, z, p * J.block, q * J.block, t, ex, ey, n, int(I.kind == TYPE_3D), int(J.kind == TYPE_3D)])
            elif kind == 2:
                if I.block > 1: continue
                if I.how.startswith('int') or I.how == 'a2ui': value = [r.getrandbits(32) for _ in range(4)] if 'int32' in I.how else [r.getrandbits(7) for _ in range(4)]
                elif I.how.startswith('half'): value = [struct.unpack('<I', struct.pack('<f', r.randrange(-512, 512) / 32))[0] for _ in range(4)]
                else: value = [struct.unpack('<I', struct.pack('<f', r.choice((0.0, 1.0, 1.0, 0.2, 0.6))))[0] for _ in range(4)]
                if I.fmt in (124, 126): value = [struct.unpack('<I', struct.pack('<f', r.choice((0.0, 1.0, 0.25))))[0], 0, 0, 0]
                n = r.randrange(1, I.levels - k + 1); l = r.randrange(I.layers); c = r.randrange(1, I.layers - l + 1); t = packed(I.how, value)
                for lev in range(k, k + n):
                    w, h = I.blocks(lev)
                    for z in range(I.count(lev)) if I.kind == TYPE_3D else range(l, l + c):
                        f = I.at(lev, 0, 0, z); I.data[lev][f:f + w * h * I.bytes] = t * (w * h)
                ops.append([2, a, int(I.fmt in (124, 126)), k, n, l, c, 0, *value, 0, 0, 0, 0])
            else:
                n = r.randrange(1, I.count(k) + 1); e, g = r.randrange(1, w + 1), r.randrange(1, h + 1); x, y, z = r.randrange(w - e + 1), r.randrange(h - g + 1), r.randrange(I.count(k) - n + 1)
                row, high = r.choice((0, e + r.randrange(4))), r.choice((0, g + r.randrange(3))); R_, H_ = row or e, high or g; W, H = I.size(k)
                span = ((H_ * (n - 1) + g - 1) * R_ + e) * I.bytes; seed = r.getrandbits(31)
                unit = max(4, I.bytes); off = r.randrange(0, 5) * unit
                src = noise(seed, span) if kind == 3 else bytearray(b'\xAD' * span)
                for l in range(n):
                    for q in range(g):
                        f, i = ((l * H_ + q) * R_) * I.bytes, I.at(k, x, y + q, z + l)
                        if kind == 3: I.data[k][i:i + e * I.bytes] = src[f:f + e * I.bytes]
                        else: src[f:f + e * I.bytes] = I.data[k][i:i + e * I.bytes]
                if kind == 4: strips.append(bytes(src))
                ops.append([kind, a, k, x * I.block, y * I.block, z, min(e * I.block, W - x * I.block), min(g * I.block, H - y * I.block), n, row * I.block, high * I.block, off, seed, span, int(I.kind == TYPE_3D), 0])
        out.append((images, ops, strips))
    return out


def data(path):
    words = [SCENES]
    for images, ops, _ in scenes():
        words += [len(images), len(ops)] + sum((i.words() for i in images), []) + sum(ops, [])
    text = '\n'.join('  Data.l ' + ','.join('$%08X' % (x & MASK) for x in words[k:k + 16]) for k in range(0, len(words), 16))
    Path(path).write_text('; Written by vulkanImageKindsProofCheck.py.\nDataSection\nkindScenes:\n%s\nEndDataSection\n' % text); print('%d scenes, %d words' % (SCENES, len(words)))


def judge(path):
    raw = Path(path).read_bytes(); head = struct.unpack_from('<16I', raw); bad = 0
    assert head[0] == head[15] == 0x31504656 and head[2] == 12, 'no finished report: %s' % (head,)
    got = {}
    for k in range(head[6]):
        e = struct.unpack_from('<IiIiIIIi', raw, 64 + 32 * k)
        if e[0] == 255: print('the driver said: %s' % raw[e[5]:e[5] + e[6]].decode('latin-1'))
        else: got[e[0], e[1]] = raw[e[5]:e[5] + e[6]]
    if head[1]: print('stopped at step %d in scene %d, code %d' % (head[1], head[8], *struct.unpack_from('<i', raw, 12))); bad = 1
    images_, ops_ = 0, 0
    for s, (images, ops, strips) in enumerate(scenes()):
        ops_ += len(ops)
        for n, want in enumerate([b''.join(bytes(x) + bytes(-len(x) % 4) for x in i.data) for i in images] + [x + bytes(-len(x) % 4) for x in strips]):
            have = got.get((s, n)); images_ += 1; what = 'image %d of %s' % (n, images[n].words()) if n < len(images) else 'strip %d' % (n - len(images))
            if have != want:
                wrong = 'not returned' if have is None else '%d of %d bytes differ, from %d on' % (sum(a != b for a, b in zip(have, want)), len(want), next((k for k, (a, b) in enumerate(zip(have, want)) if a != b), -1))
                print('FAIL scene %d, %s: %s; operations %s' % (s, what, wrong, ops if n < len(images) else '')) if bad < 6 else None; bad += 1
    print('%s: %d scenes, %d operations, %d results compared' % ('FAIL, %d wrong' % bad if bad else 'Pi 4 Vulkan images of every kind PASS', SCENES, ops_, images_)); sys.exit(bool(bad))


if __name__ == '__main__':
    data(sys.argv[2]) if sys.argv[1] == '--data' else judge(sys.argv[1])
