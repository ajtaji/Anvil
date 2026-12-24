"""Blits and resolves between images of every kind: scaled, turned, soft or nearest, between formats, layers, slices and
levels, of depth and stencil. The model fetches the source the way the specification words it.
"""
import os
import random
import struct
import numpy as np
from vulkan_replay_passes import F, DEPTHS, decode, slack, noise_texels

SCENES = int(os.environ.get('SCENES', 60)); FIRST = int(os.environ.get('FIRST', 0))
SOURCES = {**F, 10: ('n', 1, (8,), 'r'), 38: ('n', 4, (8,) * 4, 'rgba'), 70: ('f', 2, (16,), 'r'), 91: ('f', 8, (16,) * 4, 'rgba')}


class Image:
    def __init__(self, r, formats, small=False):
        self.kind = r.choice((0, 1, 1, 1, 2)); self.fmt = r.choice(formats)
        if self.fmt in DEPTHS: self.kind = 1
        self.w, self.h, self.d = r.randrange(1, 40), 1 if self.kind == 0 else r.randrange(1, 30), r.randrange(1, 7) if self.kind == 2 else 1
        self.layers = 1 if self.kind == 2 else r.choice((1, 1, 3)); self.levels = r.randrange(1, max(self.w, self.h, self.d).bit_length() + 1); self.bytes = DEPTHS[self.fmt] if self.fmt in DEPTHS else SOURCES[self.fmt][1]

    def size(self, k): return max(1, self.w >> k), max(1, self.h >> k), max(1, self.d >> k)
    def count(self, k): return self.size(k)[2] if self.kind == 2 else self.layers


class Scene:
    def __init__(self, n):
        r = random.Random('blit %d' % n); self.n = n; whole = [f for f in F if F[f][0] == 'u']; signed = [f for f in F if F[f][0] == 'i']; soft = [f for f in F if F[f][0] in 'fshpw']; pick = r.random()
        if pick < 0.15: a = b = [r.choice(list(DEPTHS))]
        elif pick < 0.3: a = b = whole
        elif pick < 0.4: a = b = signed
        else: a, b = soft + [10, 38, 70, 91], soft
        self.src, self.dst = Image(r, a), Image(r, b); self.ops = []; deep = self.src.fmt in DEPTHS; kinds = SOURCES.get(self.src.fmt, 'd')[0]
        for _ in range(r.randrange(1, 4)):
            k, m = r.randrange(self.src.levels), r.randrange(self.dst.levels); s, d = self.src.size(k), self.dst.size(m); box = lambda q: [sorted(r.sample(range(x + 1), 2)) if x > 1 or r.random() else [0, 1] for x in q]
            p, q = box(s), box(d); filt = int(kinds in 'fshpn' and r.random() < 0.5); layers = 1; sl = dl = 0
            if self.src.kind != 2 and self.dst.kind != 2: layers = r.randrange(1, min(self.src.layers, self.dst.layers) + 1)
            if self.src.kind != 2: sl = r.randrange(self.src.layers - layers + 1); p[2] = [0, 1]
            if self.dst.kind != 2: dl = r.randrange(self.dst.layers - layers + 1); q[2] = [0, 1]
            for x in range(3):
                if r.random() < 0.3 and (x < 2 or self.src.kind == self.dst.kind == 2): p[x] = p[x][::-1]
            if r.random() < 0.3 and all(q[x][0] + abs(p[x][1] - p[x][0]) <= d[x] for x in range(3)): q = [[q[x][0], q[x][0] + abs(p[x][1] - p[x][0])] for x in range(3)]      # the same size
            self.ops.append(dict(k=k, m=m, p=p, q=q, sl=sl, dl=dl, layers=layers, filt=filt, aspect=r.choice((2, 4, 6)) if self.src.fmt == 129 else 2 if deep else 1))

    def fill(self, which):
        im = (self.src, self.dst)[which]; r = random.Random('blit texels %d %d' % (self.n, which)); out = []
        for k in range(im.levels):
            w, h, _ = im.size(k); count = w * h * im.count(k); few = 53
            if im.fmt == 124: parts = [struct.pack('<%dH' % few, *(r.randrange(65536) for _ in range(few)))]
            elif im.fmt == 126: parts = [struct.pack('<%df' % few, *(r.randrange(4097) / 4096 for _ in range(few)))]
            elif im.fmt in DEPTHS: parts = [struct.pack('<%dI' % few, *(r.randrange(1 << 24) for _ in range(few))), r.randbytes(few)]
            elif im.fmt in F: parts = [noise_texels(r, im.fmt, few)]
            else: parts = [r.randbytes(few * im.bytes)]
            out.append([(x, len(x) // few * count) for x in parts])
        return out


def record(vk):
    back, _, mapped = vk.buffer(1048576, 2); stage, _, up = vk.buffer(1048576, 1)
    for n in range(FIRST, FIRST + SCENES):
        s = Scene(n); vk.scene(n); used = 0; vk.begin(); made = []
        for which, im in enumerate((s.src, s.dst)):
            deep = im.fmt in DEPTHS; aspect = (6 if im.fmt == 129 else 2) if deep else 1; i, m = vk.image(im.fmt, im.w, im.h, 3 | (4 if which == 0 else 0), d=im.d, layers=im.layers, levels=im.levels, kind=im.kind); made.append((i, m)); vk.layout(i, aspect)
            for k, parts in enumerate(s.fill(which)):
                w, h, d = im.size(k)
                for (part, size), asp in zip(parts, (2, 4) if deep else (1,)):
                    if asp == 4 and im.fmt != 129: continue
                    vk.repeat(up, used, part, size); vk.vkCmdCopyBufferToImage(vk.cmd, stage, i, 1, 1, vk.S('VkBufferImageCopy', bufferOffset=used, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=asp, mipLevel=k, layerCount=im.layers), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=d))); used = used + size + 15 & ~15
        for o in s.ops:
            corner = lambda q, j: vk.S('VkOffset3D', x=q[0][j], y=q[1][j], z=q[2][j]); vk.barrier()
            vk.vkCmdBlitImage(vk.cmd, made[0][0], 1, made[1][0], 1, 1, vk.S('VkImageBlit', srcSubresource=vk.S('VkImageSubresourceLayers', aspectMask=o['aspect'], mipLevel=o['k'], baseArrayLayer=o['sl'], layerCount=o['layers']), srcOffsets=[corner(o['p'], 0), corner(o['p'], 1)],
                              dstSubresource=vk.S('VkImageSubresourceLayers', aspectMask=o['aspect'], mipLevel=o['m'], baseArrayLayer=o['dl'], layerCount=o['layers']), dstOffsets=[corner(o['q'], 0), corner(o['q'], 1)]), o['filt'])
        vk.barrier(); at = 0; im = s.dst; deep = im.fmt in DEPTHS; saves = []
        for part, asp in ((0, 2), (1, 4))[:2 if im.fmt == 129 else 1] if deep else ((0, 1),):
            begin = at
            for k in range(im.levels):
                w, h, d = im.size(k); vk.vkCmdCopyImageToBuffer(vk.cmd, made[1][0], 1, back, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=asp, mipLevel=k, layerCount=im.layers), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=d))); at = at + w * h * im.count(k) * (1 if part else im.bytes) + 15 & ~15
            saves.append((begin, at - begin, (n - FIRST) * 2 + part))
        vk.wipe(mapped, 0, 0xEE, at); vk.submit()
        for begin, size, tag in saves: vk.save(mapped, begin, size, tag)
        for i, m in made: vk.vkDestroyImage(vk.device, i, None); vk.vkFreeMemory(vk.device, m, None)


def few(fmt, c):
    """The texture unit widens fractions of less than eight bits to eight before they become floats."""
    kind, _, bits, order = SOURCES[fmt]; return kind in 'fs' and 'rgba'[c] in order and 1 < bits[order.index('rgba'[c])] < 8


def numbers(fmt, raw, part=0):
    """Texels as four numbers each, depth and stencil as the whole numbers they are."""
    if fmt in DEPTHS: a = np.frombuffer(raw, 'u1' if part else '<u2' if fmt == 124 else '<u4').astype(np.int64); return np.stack([a if fmt not in (125, 129) or part else a & 0xFFFFFF, a * 0, a * 0, a * 0], -1)
    if SOURCES[fmt][0] == 'n':
        a = np.frombuffer(raw, 'i1').reshape(-1, SOURCES[fmt][1]); v = np.zeros((len(a), 4)); v[:, 3] = 1; v[:, :a.shape[1]] = np.maximum(a / 127, -1); return v
    if fmt not in F: a = np.frombuffer(raw, '<u2').reshape(-1, SOURCES[fmt][1] // 2) / 65535; v = np.zeros((len(a), 4)); v[:, 3] = 1; v[:, :a.shape[1]] = a; return v
    return decode(fmt, raw)


def judge(got):
    bad = []
    for n in range(FIRST, FIRST + SCENES):
        s = Scene(n); wrong = []; A, B = s.src, s.dst; grid = {}
        for which, im in enumerate((A, B)):
            for k, parts in enumerate(s.fill(which)):
                w, h, _ = im.size(k)
                for part, (x, size) in enumerate(parts): grid[which, k, part] = numbers(im.fmt, (x * (size // len(x) + 1))[:size], part).reshape(im.count(k), h, w, 4)
        drawn = {(k, part): np.zeros((B.count(k),) + B.size(k)[1::-1], bool) for k in range(B.levels) for part in (0, 1)}; loose = {k: np.zeros(v.shape) for k, v in drawn.items()}
        for o in s.ops:
            for part in range(2 if B.fmt == 129 else 1):
                if B.fmt in DEPTHS and not o['aspect'] & (4 if part else 2): continue
                src, dst = grid[0, o['k'], part], grid[1, o['m'], part]; q, p = o['q'], o['p']; size = src.shape[2], src.shape[1], src.shape[0]; at = []
                for x in range(3): d = np.arange(q[x][0], q[x][1]); at.append((d + 0.5 - q[x][0]) * (p[x][1] - p[x][0]) / (q[x][1] - q[x][0]) + p[x][0])
                zs = [(o['dl'] + l, o['sl'] + l + 0.5, True) for l in range(o['layers'])] if A.kind != 2 or B.kind != 2 else [(q[2][0] + j, at[2][j], False) for j in range(len(at[2]))]
                if A.kind == 2 and B.kind != 2: zs = [(o['dl'], at[2][0], False)]
                if A.kind != 2 and B.kind == 2: zs = [(q[2][0] + j, o['sl'] + 0.5, True) for j in range(q[2][1] - q[2][0])]
                for z, sz, flat in zs:
                    near = lambda u, m, e: np.clip(np.floor(u + e).astype(int), 0, m - 1)
                    if o['filt']:
                        ax = [np.clip(at[0], .5, size[0] - .5) - .5, np.clip(at[1], .5, size[1] - .5) - .5]; i, j = (np.floor(a).astype(int) for a in ax); fx, fy = ax[0] - i, ax[1] - j
                        zz = min(max(sz - .5, 0), size[2] - 1) if not flat else int(sz); z0 = int(zz); parts = [(z0, 1 - (zz - z0)), (min(z0 + 1, size[2] - 1), zz - z0)]; v = 0; low, high = np.inf, -np.inf
                        for zi, wz in parts:
                            if wz == 0: continue
                            for dy, wy in ((0, 1 - fy), (1, fy)):
                                for dx, wx in ((0, 1 - fx), (1, fx)): t = src[zi][np.minimum(j + dy, size[1] - 1)][:, np.minimum(i + dx, size[0] - 1)]; v = v + t * (wy[:, None] * wx[None, :])[..., None] * wz; low, high = np.minimum(low, t), np.maximum(high, t)
                        spread = (high - low).max(-1) * 0.02                       # the filter's weights have eight bits
                    else: v = src[near(np.float64(sz), size[2], 0)][near(at[1], size[1], 0)][:, near(at[0], size[0], 0)]; spread = 0
                    if B.fmt in F and F[B.fmt][0] in 'ui':                          # what the target cannot hold is clamped
                        for c, w in zip(F[B.fmt][3], F[B.fmt][2]): c = 'rgba'.index(c); v = v.copy(); v[..., c] = np.clip(v[..., c], *((0, (1 << w) - 1) if F[B.fmt][0] == 'u' else (-1 << w - 1, (1 << w - 1) - 1)))
                    dst[z, q[1][0]:q[1][1], q[0][0]:q[0][1]] = v; drawn[o['m'], part][z, q[1][0]:q[1][1], q[0][0]:q[0][1]] = True; loose[o['m'], part][z, q[1][0]:q[1][1], q[0][0]:q[0][1]] = spread
        for part in range(2 if B.fmt == 129 else 1):
            raw = got.get((n - FIRST) * 2 + part); at = 0
            if raw is None: wrong.append('nothing came back'); continue
            for k in range(B.levels):
                w, h, _ = B.size(k); count = w * h * B.count(k); size = 1 if part else B.bytes; have = numbers(B.fmt, raw[at:at + count * size], part).reshape(B.count(k), h, w, 4); at = at + count * size + 15 & ~15; want = grid[1, k, part]; ok = np.ones(have.shape[:3], bool)
                for c in range(4):
                    if B.fmt in DEPTHS: ok &= have[..., c] == want[..., c]; continue
                    kind, _, bits, order = F[B.fmt]
                    if 'rgba'[c] not in order: continue
                    x, y = want[..., c], have[..., c]
                    if kind in 'fs': x = np.clip(x, 0, 1)
                    if kind == 'p': x = np.maximum(x, 0)
                    if kind == 's' and c < 3: enc = lambda v: np.where(v <= 0.0031308, 12.92 * v, 1.055 * np.maximum(v, 0) ** (1 / 2.4) - 0.055); x, y = enc(x), enc(y)
                    room = slack(B.fmt, c, x) + loose[k, part] * (4 if kind == 's' else 1) + (np.abs(x) * 2e-3 if kind == 'w' else 0) + (0 if kind in 'uiw' else 0.5 * slack(B.fmt, c, x)) + (0.0021 if kind in 'hw' and few(A.fmt, c) else 0); ok &= np.where(drawn[k, part], np.abs(x - y) <= room, np.abs(x - y) <= (0 if kind in 'uiwh' else 1e-6))
                if not ok.all(): z, y, x = np.argwhere(~ok)[0]; wrong.append('level %d%s: %d of %d texels, first %d,%d,%d%s: %s, not %s' % (k, ' stencil' if part else '', (~ok).sum(), ok.size, x, y, z, '' if drawn[k, part][z, y, x] else ' where nothing was blitted', have[z, y, x], want[z, y, x]))
        if wrong: bad.append('scene %d (%d to %d, kinds %d and %d): %s; %s' % (n, A.fmt, B.fmt, A.kind, B.kind, '; '.join(wrong[:2]), s.ops))
    print('  %d scenes' % SCENES); return bad
