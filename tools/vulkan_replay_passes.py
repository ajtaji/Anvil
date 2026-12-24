"""Random render passes: subpasses, load and store operations, up to four colors of any format, depth and stencil, four
samples and resolves, blending, masks, culling, scissors, clears, instances, indices, indirect draws, render areas,
levels and layers. Everything drawn is a rectangle on whole pixels, so a model on plain arrays knows every sample.
"""
import base64
import json
import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import numpy as np

SCENES = int(os.environ.get('SCENES', 40)); FIRST = int(os.environ.get('FIRST', 0))
NEWER = int(os.environ.get('NEWER', 0))                    # the same scenes through what Vulkan 1.2 and 1.3 have for them
# format: kind (f fractions, h floats, w 32-bit floats, u and i whole numbers), bytes, bits of red, green, blue and alpha from the lowest up, order
F = {37: ('f', 4, (8, 8, 8, 8), 'rgba'), 44: ('f', 4, (8, 8, 8, 8), 'bgra'), 43: ('s', 4, (8, 8, 8, 8), 'rgba'), 50: ('s', 4, (8, 8, 8, 8), 'bgra'), 51: ('f', 4, (8, 8, 8, 8), 'rgba'), 9: ('f', 1, (8,), 'r'), 16: ('f', 2, (8, 8), 'rg'),
     2: ('f', 2, (4, 4, 4, 4), 'abgr'), 3: ('f', 2, (4, 4, 4, 4), 'argb'), 4: ('f', 2, (5, 6, 5), 'bgr'), 6: ('f', 2, (1, 5, 5, 5), 'abgr'), 7: ('f', 2, (1, 5, 5, 5), 'argb'), 8: ('f', 2, (5, 5, 5, 1), 'bgra'),
     64: ('f', 4, (10, 10, 10, 2), 'rgba'), 58: ('f', 4, (10, 10, 10, 2), 'bgra'), 76: ('h', 2, (16,), 'r'), 83: ('h', 4, (16, 16), 'rg'), 97: ('h', 8, (16,) * 4, 'rgba'), 122: ('p', 4, (11, 11, 10), 'rgb'),
     100: ('w', 4, (32,), 'r'), 103: ('w', 8, (32, 32), 'rg'), 109: ('w', 16, (32,) * 4, 'rgba'), 13: ('u', 1, (8,), 'r'), 20: ('u', 2, (8, 8), 'rg'), 41: ('u', 4, (8,) * 4, 'rgba'), 48: ('u', 4, (8,) * 4, 'bgra'), 42: ('i', 4, (8,) * 4, 'rgba'), 14: ('i', 1, (8,), 'r'),
     74: ('u', 2, (16,), 'r'), 81: ('u', 4, (16, 16), 'rg'), 95: ('u', 8, (16,) * 4, 'rgba'), 96: ('i', 8, (16,) * 4, 'rgba'), 98: ('u', 4, (32,), 'r'), 99: ('i', 4, (32,), 'r'), 101: ('u', 8, (32, 32), 'rg'), 107: ('u', 16, (32,) * 4, 'rgba'), 108: ('i', 16, (32,) * 4, 'rgba'), 68: ('u', 4, (10, 10, 10, 2), 'rgba')}
BLENDS = {'f', 's', 'h', 'p'}; DEPTHS = {124: 2, 125: 4, 126: 4, 129: 4}
CODE = Path(__file__).with_suffix('.json'); MODULES = json.loads(CODE.read_text()) if CODE.exists() else {}
VERT = '''#version 450
layout(push_constant) uniform P{vec2 size;}p;layout(location=0) in vec4 rect;layout(location=1) in float z;layout(location=2) in uvec4 c0;layout(location=3) in uvec4 c1;layout(location=4) in uvec4 c2;layout(location=5) in uvec4 c3;
layout(location=0) flat out uvec4 v0;layout(location=1) flat out uvec4 v1;layout(location=2) flat out uvec4 v2;layout(location=3) flat out uvec4 v3;
void main(){vec2 q=vec2(gl_VertexIndex&1,gl_VertexIndex>>1&1);gl_Position=vec4(mix(rect.xy,rect.zw,q)/p.size*2.0-1.0,z,1.0);v0=c0;v1=c1;v2=c2;v3=c3;}'''


def fragment(kinds, reads):
    """kinds: a letter for each color, '-' for one that is not there; reads: an input attachment is added to the first color."""
    s = '#version 450\n' + ('layout(input_attachment_index=0,set=0,binding=0) uniform subpassInput t;' if reads else '')
    for k, c in enumerate(kinds):
        s += 'layout(location=%d) flat in uvec4 v%d;' % (k, k)
        if c != '-': s += 'layout(location=%d) out %svec4 o%d;' % (k, {'u': 'u', 'i': 'i'}.get(c, ''), k)
    body = ''.join('o%d=%s;' % (k, {'u': 'v%d', 'i': 'ivec4(v%d)'}.get(c, 'uintBitsToFloat(v%d)') % k) for k, c in enumerate(kinds) if c != '-')
    return s + 'void main(){' + body + ('o0=o0*0.5+subpassLoad(t)*0.5;' if reads else '') + '}'


def samples_out(kind):
    """A compute shader that writes every sample of an image down; kind: f, u or i."""
    return '''#version 450
layout(local_size_x=8,local_size_y=8) in;layout(binding=0) uniform %ssampler2DMS t;layout(std430,binding=1) buffer B{uvec4 d[];};layout(push_constant) uniform P{uvec2 size;}p;
void main(){uvec2 i=gl_GlobalInvocationID.xy;if(any(greaterThanEqual(i,p.size)))return;for(int s=0;s<4;s++)d[(i.y*p.size.x+i.x)*4u+uint(s)]=%s(texelFetch(t,ivec2(i),s));}''' % ({'f': ''}.get(kind, kind), {'f': 'floatBitsToUint'}.get(kind, 'uvec4'))


def looked_at(s):
    """The attachments of a scene with four samples whose samples are read: (attachment, part)."""
    if s.samples == 1 or s.w * s.h > 400: return []
    used = {k for sub in s.subs for k in sub['colors'] if k >= 0} | ({len(s.formats)} if any(sub['depth'] for sub in s.subs) else set())
    return [(k, 0) for k in sorted(used) if s.att[k]['store'] == 0][:2] + ([(len(s.formats), 1)] if s.depth == 129 and len(s.formats) in used and s.att[len(s.formats)]['sstore'] == 0 else [])


def module(name, source, stage):
    if name not in MODULES:
        sdk = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'
        with tempfile.TemporaryDirectory() as tmp:
            src, spv = Path(tmp) / ('a.' + stage), Path(tmp) / 'a.spv'; src.write_text(source)
            for tool, args in (('glslangValidator', ['-V', '--target-env', 'vulkan1.0', '-g0', '-o', str(spv), str(src)]), ('spirv-val', ['--target-env', 'vulkan1.0', str(spv)])):
                r = subprocess.run([str(sdk / tool), *args], capture_output=True, text=True); assert r.returncode == 0, (name, r.stdout, r.stderr)
            MODULES[name] = base64.b64encode(spv.read_bytes()).decode()
    return base64.b64decode(MODULES[name])


# --- formats on arrays -----------------------------------------------------------------------------------------------------------
def fields(fmt, raw):
    """Raw texels to whole numbers by component; which components there are."""
    kind, size, bits, order = F[fmt]; a = np.frombuffer(bytes(raw), np.uint8).reshape(-1, size).astype(object); n = sum(a[:, k] << 8 * k for k in range(size)); out = {}; at = 0
    for b, c in zip(bits, order): out['rgba'.index(c)] = ((n >> at) & ((1 << b) - 1), b); at += b
    return out


def decode(fmt, raw):
    kind = F[fmt][0]; parts = fields(fmt, raw); n = len(raw) // F[fmt][1]; whole = kind in 'ui'; out = np.zeros((n, 4), np.int64 if whole else np.float64); out[:, 3] = 1
    for c, (v, b) in parts.items():
        v = v.astype(np.int64)
        if kind == 'i': v = np.where(v >> (b - 1), v - (1 << b), v)
        elif kind == 'w': v = v.astype(np.uint32).view(np.float32).astype(np.float64)
        elif kind == 'h': v = v.astype(np.uint16).view(np.float16).astype(np.float64)
        elif kind == 'p': e, m = v >> (b - 5), v & (1 << (b - 5)) - 1; v = np.where(e == 0, m * 2.0 ** (-14 - (b - 5)), (1 + m * 2.0 ** -(b - 5)) * 2.0 ** (e.astype(np.float64) - 15))
        elif kind in 'fs':
            v = v / float((1 << b) - 1)
            if kind == 's' and c < 3: v = np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)
        out[:, c] = v
    return out


def slack(fmt, c, value):
    """How far a component may be off: the format's own step, the tile buffer's, and rounding in between."""
    kind, _, bits, order = F[fmt]; b = bits[order.index('rgba'[c])]
    if kind in 'uiw': return np.zeros_like(value)
    if kind in 'hp': return 0.02 * np.abs(value) + (4e-3 if kind == 'h' else 3e-2)
    return np.full_like(value, (1.02 if b < 8 else 2.1) / ((1 << b) - 1) + (0.006 if b < 10 else 0.002))


def store(fmt, v):
    """What the tile buffer keeps of colors, as numbers."""
    kind = F[fmt][0]
    if kind == 'f' and max(F[fmt][2]) <= 8: return np.round(np.clip(v, 0, 1) * 255) / 255
    if kind in 'fs': return np.clip(v, 0, 1)
    return v


def in_memory(fmt, v):
    """Colors after they were stored in their format and loaded again."""
    kind, _, bits, order = F[fmt]
    if kind not in 'fsh': return v
    v = v.copy()
    for b, c in zip(bits, order):
        c = 'rgba'.index(c); top = float((1 << b) - 1)
        if kind == 'h': v[..., c] = v[..., c].astype(np.float16)
        elif kind == 's' and c < 3: e = np.where(v[..., c] <= 0.0031308, 12.92 * v[..., c], 1.055 * np.maximum(v[..., c], 0) ** (1 / 2.4) - 0.055); e = np.round(e * top) / top; v[..., c] = np.where(e <= 0.04045, e / 12.92, ((e + 0.055) / 1.055) ** 2.4)
        else: v[..., c] = np.round(v[..., c] * top) / top
    return v


def noise_texels(r, fmt, n):
    kind, size, bits, order = F[fmt]
    if kind == 'h': return struct.pack('<%de' % (n * len(bits)), *(r.randrange(-64, 64) / 16 for _ in range(n * len(bits))))
    if kind == 'w': return struct.pack('<%df' % (n * len(bits)), *(r.randrange(-4096, 4096) / 16 for _ in range(n * len(bits))))
    if kind == 'p': return struct.pack('<%dI' % n, *(r.randrange(64 * 12, 64 * 17) | r.randrange(64 * 12, 64 * 17) << 11 | r.randrange(32 * 12, 32 * 17) << 22 for _ in range(n)))
    return r.randbytes(n * size)


# --- a scene --------------------------------------------------------------------------------------------------------------------
class Scene:
    """What to draw, made from its number alone, so that recording and judging agree."""

    def __init__(self, n):
        r = self.r = random.Random('render pass %d' % n); self.w, self.h = r.choice(((8, 8), (24, 16), (24, 16), (33, 21), (33, 21), (70, 90))); self.samples = 4 if r.random() < 0.3 else 1
        many = r.randrange(1, 6 if self.w < 70 else 3); self.formats = [r.choice(list(F)) for _ in range(many)]; self.depth = r.choice((0, 124, 125, 126, 129, 129)); self.att = []
        for f in self.formats + ([self.depth] if self.depth else []):
            small = self.w < 30; levels = r.choice((1, 1, 1, 2 if self.w > 8 else 3)) if self.samples == 1 and small else 1; layers = r.choice((1, 1, 1, 3)) if small else 1; level = r.randrange(levels); a = dict(fmt=f, levels=levels, layers=layers, level=level, layer=r.randrange(layers), w=(self.w << level) + r.randrange(1 << level), h=(self.h << level) + r.randrange(1 << level), resolve=None)
            a['load'] = r.choice((0, 1, 1, 2)) if self.samples == 1 else r.choice((1, 1, 1, 2)); a['store'] = 0 if r.random() < 0.85 else 1; a['sload'] = r.choice((0, 1)) if self.samples == 1 else 1; a['sstore'] = 0 if r.random() < 0.85 else 1; a['clear'] = self.color(f)
            self.att.append(a)
        if self.samples == 4:
            for k, f in enumerate(self.formats):
                if r.random() < 0.8: self.att[k]['resolve'] = len(self.att); self.att.append(dict(fmt=f, levels=1, layers=1, level=0, layer=0, w=self.w, h=self.h, resolve=None, load=2, store=0, sload=2, sstore=1, clear=(0,) * 4))
        self.area = (0, 0, self.w, self.h)
        if r.random() < 0.35: x, y = r.randrange(self.w), r.randrange(self.h); self.area = (x, y, r.randrange(1, self.w - x + 1), r.randrange(1, self.h - y + 1))
        self.subs = []; left = set()
        for s in range(r.choice((1, 1, 2, 3))):
            pick = r.sample(range(many), min(many, r.randrange(0 if self.depth else 1, 5))); pick = [k if r.random() < 0.93 else -1 for k in pick]
            sub = dict(colors=pick, depth=bool(self.depth) and r.random() < 0.85, resolve=[-1] * len(pick), reads=-1, ops=[])
            # an attachment is resolved where it is drawn last
            if s and self.samples == 1:
                can = [k for k in range(many) if k not in pick and k in left and F[self.formats[k]][0] in 'fshpw']
                if can and pick and pick[0] >= 0 and F[self.formats[pick[0]]][0] in 'fsh' and r.random() < 0.7: sub['reads'] = r.choice(can)
            left |= set(pick)
            for _ in range(r.randrange(1, 5)): sub['ops'].append(self.clear(sub) if r.random() < 0.2 else self.draw(sub))
            self.subs.append(sub)
        for k in range(many):
            for sub in reversed(self.subs):
                if k in sub['colors']:
                    if self.att[k]['resolve'] is not None: sub['resolve'][sub['colors'].index(k)] = self.att[k]['resolve']
                    break
        # which way: a render pass of the second kind, with or without images in its framebuffer, or none at all
        r = random.Random('way %d' % n); self.way = None; self.flat = -1
        if NEWER:
            self.way = r.choice(('two', 'imageless', 'dynamic', 'dynamic')) if all(sub['reads'] < 0 for sub in self.subs) else r.choice(('two', 'imageless'))
            deep = [sub for sub in self.subs if sub['depth']]
            if self.samples == 4 and deep and r.random() < 0.8:
                self.flat = len(self.att); deep[-1]['flat'] = self.flat; self.att.append(dict(fmt=self.depth, levels=1, layers=1, level=0, layer=0, w=self.w, h=self.h, resolve=None, load=2, store=0, sload=2, sstore=0, clear=(0,) * 4))
            for sub in self.subs:
                for d in sub['ops']: d['more'] = d['kind'] == 'draw' and d['dynamic'] and r.random() < 0.8

    def color(self, f):
        """Four numbers a color of the format can be, as the 32 bits the API takes."""
        r = self.r
        if f in DEPTHS: return struct.unpack('<I', struct.pack('<f', r.choice((0.0, 1.0, 0.3125, 0.6875))))[0], r.randrange(256), 0, 0
        kind, _, bits, order = F[f]; out = []
        for c in 'rgba':
            b = bits[order.index(c)] if c in order else 8
            if kind == 'u': out.append(r.getrandbits(b))
            elif kind == 'i': out.append(r.randrange(-1 << b - 1, 1 << b - 1) & 0xFFFFFFFF)
            else: out.append(struct.unpack('<I', struct.pack('<f', r.randrange(0, 65) / 64 if kind in 'fsp' else r.randrange(0 if c == 'a' else -64, 65) / 16))[0])
        return tuple(out)

    def box(self, wide=4):
        r = self.r; x, y = sorted(r.sample(range(-wide, self.w + wide + 1), 2)), sorted(r.sample(range(-wide, self.h + wide + 1), 2)); return x[0], y[0], x[1], y[1]

    def clear(self, sub):
        r = self.r; ax, ay, aw, ah = self.area; x, y = r.randrange(aw), r.randrange(ah); rect = (ax + x, ay + y, r.randrange(1, aw - x + 1), r.randrange(1, ah - y + 1)); what = []
        for k, a in enumerate(sub['colors']):
            if a >= 0 and r.random() < 0.6: what.append((1, k, self.color(self.formats[a])))
        if sub['depth'] and r.random() < 0.6: what.append((r.choice((2, 4, 6)) if self.depth == 129 else 2, 0, self.color(self.depth)))
        return dict(kind='clear', rect=rect, what=what)

    def draw(self, sub):
        r = self.r; d = dict(kind='draw', topology=r.choice((5, 5, 3)), cull=r.choice((0, 0, 0, 1, 2)), front=r.randrange(2), scissor=(0, 0, self.w, self.h), mask=r.choice((15, 15, 15, r.randrange(1, 16))) if self.samples == 4 else 1, blend=[], rects=[], dynamic=r.random() < 0.5, reads=sub['reads'] >= 0 and r.random() < 0.7)
        if r.random() < 0.4: x, y = r.randrange(self.w), r.randrange(self.h); d['scissor'] = (x, y, r.randrange(1, self.w), r.randrange(1, self.h))
        d['constants'] = [r.randrange(17) / 16 for _ in range(4)]
        for a in sub['colors']:
            b = dict(on=a >= 0 and F[self.formats[a]][0] in BLENDS and r.random() < 0.6, mask=r.choice((15, 15, 15, r.randrange(16))))
            ops = (0,) if a >= 0 and F[self.formats[a]][0] == 'p' else (0, 0, 0, 1, 2, 3, 4); factor = lambda: r.choice((0, 1, 1, 2, 3, 4, 5, 6, 6, 7, 7, 8, 9, 10, 11, 12, 13))
            b.update(src=r.choice((factor(), 14)), dst=factor(), op=r.choice(ops), asrc=factor(), adst=factor(), aop=r.choice(ops)); d['blend'].append(b)
        d['test'], d['write'], d['compare'] = (r.random() < 0.8, r.random() < 0.7, r.randrange(8)) if sub['depth'] else (False, False, 7)
        d['stencil'] = None
        if sub['depth'] and self.depth == 129 and r.random() < 0.7: d['stencil'] = [dict(fail=r.randrange(8), passed=r.randrange(8), zfail=r.randrange(8), compare=r.randrange(8), cmask=r.choice((255, r.randrange(256))), wmask=r.choice((255, r.randrange(256))), ref=r.randrange(256)) for _ in range(2)]
        for _ in range(r.randrange(1, 5)):
            x0, y0, x1, y1 = self.box(); flip = r.random() < 0.4; d['rects'].append(((x1, y0, x0, y1) if flip else (x0, y0, x1, y1), r.randrange(0, 9) / 8, [self.color(self.formats[a]) if a >= 0 else (0,) * 4 for a in sub['colors']] + [(0,) * 4] * (4 - len(sub['colors']))))
        d['how'] = r.choice(('plain', 'indexed16', 'indexed32', 'indirect', 'indexed indirect')) if d['topology'] == 5 else r.choice(('indexed16', 'indexed32', 'indexed indirect')); d['first'] = r.randrange(3); d['base'] = r.choice((0, 5, 40)); d['query'] = r.random() < 0.3
        return d

    def initial(self, n, k):
        """What is in every level and layer of attachment k before the pass: a pattern, and how many bytes of it, for each part."""
        a = self.att[k]; r = random.Random('texels %d %d' % (n, k)); f = a['fmt']; out = []
        for l in range(a['levels']):
            count = max(1, a['w'] >> l) * max(1, a['h'] >> l) * a['layers']; few = 53
            if f == 124: parts = [struct.pack('<%dH' % few, *(r.randrange(65536) for _ in range(few)))]
            elif f == 126: parts = [struct.pack('<%df' % few, *(r.randrange(4097) / 4096 for _ in range(few)))]
            elif f in DEPTHS: parts = [struct.pack('<%dI' % few, *(r.randrange(1 << 24) for _ in range(few))), r.randbytes(few)]
            else: parts = [noise_texels(r, f, few)]
            out.append([(p, len(p) // few * count) for p in parts])
        return out

    def texels(self, n, k):
        whole = [[(p * (size // len(p) + 1))[:size] for p, size in level] for level in self.initial(n, k)]; return [tuple(x) if len(x) > 1 else x[0] for x in whole]


def number(s): return s if s else 0


def record(vk):
    from vulkan_replay import At, Handle
    back, _, mapped = vk.buffer(1048576, 2 | 0x20); stage, _, up = vk.buffer(1048576, 1 | 0x40 | 0x80 | 0x100); pool = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=0, queryCount=16)); shaders = {}

    def shader(name, source, kind):
        if name not in shaders: shaders[name] = vk.shader(module(name, source, kind))
        return shaders[name]
    look = dict(set=vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=2, pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=b, descriptorType=t, descriptorCount=1, stageFlags=32) for b, t in ((0, 1), (1, 7))])),
                pool=vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', maxSets=4, poolSizeCount=2, pPoolSizes=[vk.S('VkDescriptorPoolSize', type=t, descriptorCount=4) for t in (1, 7)])), sampler=vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')))
    look['layout'] = vk.make('vkCreatePipelineLayout', vk.S('VkPipelineLayoutCreateInfo', setLayoutCount=1, pSetLayouts=[look['set']], pushConstantRangeCount=1, pPushConstantRanges=[vk.S('VkPushConstantRange', stageFlags=32, size=8)]))
    for n in range(FIRST, FIRST + SCENES):
        s = Scene(n); vk.scene(n); used = 0; queries = 0

        def room(data, size=None):
            nonlocal used
            at = used; size = size or len(data); vk.write(up, at, data) if size == len(data) else vk.repeat(up, at, data, size); used = (at + size + 15) & ~15; assert used < 1048576; return at
        vk.begin(); vk.vkCmdResetQueryPool(vk.cmd, pool, 0, 16); images, views = [], []
        for k, a in enumerate(s.att):
            f = a['fmt']; deep = f in DEPTHS; samples = 1 if k >= len(s.formats) + bool(s.depth) else s.samples; aspect = (6 if f == 129 else 2) if deep else 1; read = any(sub['reads'] == k for sub in s.subs)
            i, m = vk.image(f, a['w'], a['h'], (3 if samples == 1 else 4 if any(k == q for q, _ in looked_at(s)) else 0) | (0x20 if deep else 0x10) | (0x80 if read else 0), layers=a['layers'], levels=a['levels'], samples=samples); images.append((i, m)); vk.layout(i, aspect)
            views.append(vk.view(i, f, aspect, level=a['level'], layer=a['layer']))
            if samples > 1 or k >= len(s.formats) + bool(s.depth) and not NEWER: continue
            for l, data in enumerate(s.initial(n, k)):
                for (part, size), asp in zip(data, (2, 4) if deep else (1,)):
                    if asp == 4 and f != 129: continue
                    vk.vkCmdCopyBufferToImage(vk.cmd, stage, i, 1, 1, vk.S('VkBufferImageCopy', bufferOffset=room(part, size), imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=asp, mipLevel=l, layerCount=a['layers']), imageExtent=vk.S('VkExtent3D', width=max(1, a['w'] >> l), height=max(1, a['h'] >> l), depth=1)))
        vk.barrier(); ref = lambda k: vk.S('VkAttachmentReference', attachment=k & 0xFFFFFFFF, layout=1); subs = []; use = [[k for k in sub['colors'] + sub['resolve'] + [sub['reads']] if k >= 0] + ([len(s.formats)] if sub['depth'] else []) for sub in s.subs]
        for q, sub in enumerate(s.subs):
            keep = [k for k in range(len(s.att)) if k not in use[q] and any(k in u for u in use[:q]) and any(k in u for u in use[q + 1:])]
            subs.append(vk.S('VkSubpassDescription', colorAttachmentCount=len(sub['colors']), pColorAttachments=[ref(k) for k in sub['colors']] or None, pResolveAttachments=[ref(k) for k in sub['resolve']] if any(k >= 0 for k in sub['resolve']) else None,
                             pDepthStencilAttachment=ref(len(s.formats)) if sub['depth'] else None, inputAttachmentCount=int(sub['reads'] >= 0), pInputAttachments=[ref(sub['reads'])] if sub['reads'] >= 0 else None, preserveAttachmentCount=len(keep), pPreserveAttachments=keep or None))
        if s.way is None:
            rp = vk.make('vkCreateRenderPass', vk.S('VkRenderPassCreateInfo', attachmentCount=len(s.att), pAttachments=[vk.S('VkAttachmentDescription', format=a['fmt'], samples=1 if k >= len(s.formats) + bool(s.depth) else s.samples, loadOp=a['load'], storeOp=a['store'], stencilLoadOp=a['sload'], stencilStoreOp=a['sstore'], initialLayout=1, finalLayout=1) for k, a in enumerate(s.att)],
                         subpassCount=len(subs), pSubpasses=subs, dependencyCount=max(0, len(subs) - 1), pDependencies=[vk.S('VkSubpassDependency', srcSubpass=k, dstSubpass=k + 1, srcStageMask=0x8000, dstStageMask=0x8000, srcAccessMask=0x10000, dstAccessMask=0x18000) for k in range(len(subs) - 1)] or None))
            fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=len(s.att), pAttachments=views, width=s.w, height=s.h, layers=1))
        elif s.way != 'dynamic':
            two = lambda k: vk.S('VkAttachmentReference2', attachment=k & 0xFFFFFFFF, layout=1, aspectMask=1); subs = []
            for q, sub in enumerate(s.subs):
                keep = [k for k in range(len(s.att)) if k not in use[q] and any(k in u for u in use[:q]) and any(k in u for u in use[q + 1:])]
                deep = vk.S('VkSubpassDescriptionDepthStencilResolve', depthResolveMode=1, stencilResolveMode=1, pDepthStencilResolveAttachment=two(sub['flat'])) if 'flat' in sub else None
                subs.append(vk.S('VkSubpassDescription2', pNext=deep, colorAttachmentCount=len(sub['colors']), pColorAttachments=[two(k) for k in sub['colors']] or None, pResolveAttachments=[two(k) for k in sub['resolve']] if any(k >= 0 for k in sub['resolve']) else None,
                                 pDepthStencilAttachment=two(len(s.formats)) if sub['depth'] else None, inputAttachmentCount=int(sub['reads'] >= 0), pInputAttachments=[two(sub['reads'])] if sub['reads'] >= 0 else None, preserveAttachmentCount=len(keep), pPreserveAttachments=keep or None))
            rp = vk.make('vkCreateRenderPass2', vk.S('VkRenderPassCreateInfo2', attachmentCount=len(s.att), pAttachments=[vk.S('VkAttachmentDescription2', format=a['fmt'], samples=1 if k >= len(s.formats) + bool(s.depth) else s.samples, loadOp=a['load'], storeOp=a['store'], stencilLoadOp=a['sload'], stencilStoreOp=a['sstore'], initialLayout=1, finalLayout=1) for k, a in enumerate(s.att)],
                         subpassCount=len(subs), pSubpasses=subs, dependencyCount=max(0, len(subs) - 1), pDependencies=[vk.S('VkSubpassDependency2', srcSubpass=k, dstSubpass=k + 1, srcStageMask=0x8000, dstStageMask=0x8000, srcAccessMask=0x10000, dstAccessMask=0x18000) for k in range(len(subs) - 1)] or None))
            empty = s.way == 'imageless'; about = [vk.S('VkFramebufferAttachmentImageInfo', usage=0x30, width=a['w'], height=a['h'], layerCount=1, viewFormatCount=1, pViewFormats=[a['fmt']]) for a in s.att]
            fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', pNext=vk.S('VkFramebufferAttachmentsCreateInfo', attachmentImageInfoCount=len(about), pAttachmentImageInfos=about) if empty else None, flags=int(empty), renderPass=rp, attachmentCount=len(s.att), pAttachments=None if empty else views, width=s.w, height=s.h, layers=1))
        else: rp = fb = None
        sl = vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=1, pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=0, descriptorType=10, descriptorCount=1, stageFlags=16)]))
        layout = vk.make('vkCreatePipelineLayout', vk.S('VkPipelineLayoutCreateInfo', setLayoutCount=1, pSetLayouts=[sl], pushConstantRangeCount=1, pPushConstantRanges=[vk.S('VkPushConstantRange', stageFlags=1, size=8)]))
        dp = vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', maxSets=4, poolSizeCount=1, pPoolSizes=[vk.S('VkDescriptorPoolSize', type=10, descriptorCount=4)])); pipes, sets = [], {}
        for q, sub in enumerate(s.subs):
            if sub['reads'] < 0: continue
            h = vk.new(); vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=dp, descriptorSetCount=1, pSetLayouts=[sl]), vk.out(h)[1]); sets[q] = h
            vk.vkUpdateDescriptorSets(vk.device, 1, vk.S('VkWriteDescriptorSet', dstSet=h, dstBinding=0, descriptorCount=1, descriptorType=10, pImageInfo=vk.S('VkDescriptorImageInfo', imageView=views[sub['reads']], imageLayout=1)), 0, None)
        clears = b''.join(struct.pack('<4I', *a['clear']) for a in s.att); ax, ay, aw, ah = s.area
        area = vk.S('VkRect2D', offset=vk.S('VkOffset2D', x=ax, y=ay), extent=vk.S('VkExtent2D', width=aw, height=ah)); deepest = len(s.formats)
        if s.way is None: vk.vkCmdBeginRenderPass(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=area, clearValueCount=len(s.att), pClearValues=clears), 0)
        elif s.way != 'dynamic': vk.vkCmdBeginRenderPass2(vk.cmd, vk.S('VkRenderPassBeginInfo', pNext=vk.S('VkRenderPassAttachmentBeginInfo', attachmentCount=len(views), pAttachments=views) if s.way == 'imageless' else None, renderPass=rp, framebuffer=fb, renderArea=area, clearValueCount=len(s.att), pClearValues=clears), vk.S('VkSubpassBeginInfo', contents=0))

        def rendering(q, sub):
            """What a subpass is without a render pass: its attachments, loaded and stored as if it were one."""
            def of(k, part=0, into=-1):
                if k < 0: return vk.S('VkRenderingAttachmentInfo')
                a = s.att[k]; load, store = (a['sload'], a['sstore']) if part else (a['load'], a['store'])
                return vk.S('VkRenderingAttachmentInfo', imageView=views[k], imageLayout=1, loadOp=0 if any(k in u for u in use[:q]) else load, storeOp=0 if any(k in u for u in use[q + 1:]) else store, clearValue=struct.pack('<4I', *a['clear']),
                            **(dict(resolveMode=1 if k == deepest or F[a['fmt']][0] in 'ui' else 2, resolveImageView=views[into], resolveImageLayout=1) if into >= 0 else {}))
            deep = of(deepest, 0, sub.get('flat', -1)) if sub['depth'] else None; stencil = of(deepest, 1, sub.get('flat', -1)) if sub['depth'] and s.depth == 129 else None
            vk.vkCmdBeginRendering(vk.cmd, vk.S('VkRenderingInfo', renderArea=area, layerCount=1, colorAttachmentCount=len(sub['colors']), pColorAttachments=[of(k, 0, into) for k, into in zip(sub['colors'], sub['resolve'])] or None, pDepthAttachment=deep, pStencilAttachment=stencil))
        vk.vkCmdPushConstants(vk.cmd, layout, 1, 0, 8, struct.pack('<2f', s.w, s.h))
        for q, sub in enumerate(s.subs):
            if s.way == 'dynamic':
                if q: vk.vkCmdEndRendering(vk.cmd)
                rendering(q, sub)
            elif q and s.way: vk.vkCmdNextSubpass2(vk.cmd, vk.S('VkSubpassBeginInfo', contents=0), vk.S('VkSubpassEndInfo'))
            elif q: vk.vkCmdNextSubpass(vk.cmd, 0)
            if q in sets: vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [sets[q]], 0, None)
            for d in sub['ops']:
                if d['kind'] == 'clear':
                    if not d['what']: continue
                    x, y, w, h = d['rect']; vk.vkCmdClearAttachments(vk.cmd, len(d['what']), [vk.S('VkClearAttachment', aspectMask=a, colorAttachment=k, clearValue=struct.pack('<4I', *c)) for a, k, c in d['what']], 1, vk.S('VkClearRect', rect=vk.S('VkRect2D', offset=vk.S('VkOffset2D', x=x, y=y), extent=vk.S('VkExtent2D', width=w, height=h)), layerCount=1)); continue
                kinds = ''.join(F[s.formats[a]][0] if a >= 0 else '-' for a in sub['colors']); kinds = ''.join('f' if c in 'shpw' else c for c in kinds); fs = shader('f' + kinds + ('+' if d['reads'] else ''), fragment(kinds, d['reads']), 'frag')
                st = d['stencil']; face = lambda o: vk.S('VkStencilOpState', failOp=o['fail'], passOp=o['passed'], depthFailOp=o['zfail'], compareOp=o['compare'], compareMask=o['cmask'], writeMask=o['wmask'], reference=o['ref']); dyn = [0, 1, 4] + ([6, 7, 8] if st else []) if d['dynamic'] else []; more = d.get('more'); swap = lambda right, wrong: wrong if more else right
                if more: dyn = [1000267003, 1000267004, 4] + ([6, 7, 8] if st else []) + [1000267000 + k for k in (0, 1, 2, 5, 6, 7, 8, 10, 11)] + [1000377001, 1000377002, 1000377004]
                there = vk.S('VkPipelineRenderingCreateInfo', colorAttachmentCount=len(sub['colors']), pColorAttachmentFormats=[s.formats[k] if k >= 0 else 0 for k in sub['colors']] or None, depthAttachmentFormat=s.depth if sub['depth'] else 0, stencilAttachmentFormat=129 if sub['depth'] and s.depth == 129 else 0) if s.way == 'dynamic' else None
                x, y, w, h = d['scissor']; port = vk.S('VkViewport', width=float(s.w), height=float(s.h), maxDepth=1.0); cut = vk.S('VkRect2D', offset=vk.S('VkOffset2D', x=x, y=y), extent=vk.S('VkExtent2D', width=w, height=h)); p = vk.new(); pipes.append(p)
                vk.vkCreateGraphicsPipelines(vk.device, None, 1, vk.S('VkGraphicsPipelineCreateInfo', pNext=there, stageCount=2, pStages=[vk.S('VkPipelineShaderStageCreateInfo', stage=1, module=shader('vert', VERT, 'vert'), pName='main'), vk.S('VkPipelineShaderStageCreateInfo', stage=16, module=fs, pName='main')],
                    pVertexInputState=vk.S('VkPipelineVertexInputStateCreateInfo', vertexBindingDescriptionCount=1, pVertexBindingDescriptions=[vk.S('VkVertexInputBindingDescription', binding=3, stride=swap(96, 0), inputRate=1)], vertexAttributeDescriptionCount=6,
                        pVertexAttributeDescriptions=[vk.S('VkVertexInputAttributeDescription', location=k, binding=3, format=f, offset=o) for k, (f, o) in enumerate(((109, 0), (100, 16), (107, 32), (107, 48), (107, 64), (107, 80)))]),
                    pInputAssemblyState=vk.S('VkPipelineInputAssemblyStateCreateInfo', topology=swap(4 if d['topology'] == 5 else 3, 5), primitiveRestartEnable=swap(0, 1)), pViewportState=vk.S('VkPipelineViewportStateCreateInfo', viewportCount=swap(1, 0), pViewports=None if dyn else port, scissorCount=swap(1, 0), pScissors=None if dyn else cut),
                    pRasterizationState=vk.S('VkPipelineRasterizationStateCreateInfo', lineWidth=1.0, cullMode=swap(d['cull'], 3), frontFace=swap(d['front'], 1 - d['front']), rasterizerDiscardEnable=swap(0, 1), depthBiasEnable=swap(0, 1), depthBiasConstantFactor=swap(0.0, 1000.0)), pMultisampleState=vk.S('VkPipelineMultisampleStateCreateInfo', rasterizationSamples=s.samples, pSampleMask=[d['mask']]),
                    pDepthStencilState=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=swap(int(d['test']), int(not d['test'])), depthWriteEnable=swap(int(d['write']), 1), depthCompareOp=swap(d['compare'], 0), stencilTestEnable=swap(int(bool(st)), int(not st)), **(dict(front=face(st[0]), back=face(st[1])) if st and not more else {})) if sub['depth'] else None,
                    pColorBlendState=vk.S('VkPipelineColorBlendStateCreateInfo', attachmentCount=len(d['blend']), blendConstants=d['constants'], pAttachments=[vk.S('VkPipelineColorBlendAttachmentState', blendEnable=int(b['on']), srcColorBlendFactor=b['src'], dstColorBlendFactor=b['dst'], colorBlendOp=b['op'], srcAlphaBlendFactor=b['asrc'], dstAlphaBlendFactor=b['adst'], alphaBlendOp=b['aop'], colorWriteMask=b['mask']) for b in d['blend']] or None),
                    pDynamicState=vk.S('VkPipelineDynamicStateCreateInfo', dynamicStateCount=len(dyn), pDynamicStates=dyn) if dyn else None, layout=layout, renderPass=rp, subpass=q), None, vk.out(p)[1])
                vk.vkCmdBindPipeline(vk.cmd, 0, p)
                if more:
                    vk.vkCmdSetCullMode(vk.cmd, d['cull']); vk.vkCmdSetFrontFace(vk.cmd, d['front']); vk.vkCmdSetPrimitiveTopology(vk.cmd, 4 if d['topology'] == 5 else 3); vk.vkCmdSetDepthTestEnable(vk.cmd, int(d['test'])); vk.vkCmdSetDepthWriteEnable(vk.cmd, int(d['write'])); vk.vkCmdSetDepthCompareOp(vk.cmd, d['compare'])
                    vk.vkCmdSetStencilTestEnable(vk.cmd, int(bool(st))); vk.vkCmdSetRasterizerDiscardEnable(vk.cmd, 0); vk.vkCmdSetDepthBiasEnable(vk.cmd, 0); vk.vkCmdSetPrimitiveRestartEnable(vk.cmd, 0)
                    for k in (0, 1): o = st[k] if st else dict(fail=2, passed=2, zfail=2, compare=0); vk.vkCmdSetStencilOp(vk.cmd, 1 << k, o['fail'], o['passed'], o['zfail'], o['compare'])
                if dyn:
                    if more: vk.vkCmdSetViewportWithCount(vk.cmd, 1, port); vk.vkCmdSetScissorWithCount(vk.cmd, 1, cut)
                    else: vk.vkCmdSetViewport(vk.cmd, 0, 1, port); vk.vkCmdSetScissor(vk.cmd, 0, 1, cut)
                    vk.vkCmdSetBlendConstants(vk.cmd, [float(c) for c in d['constants']])
                    if st:
                        for k in (0, 1): vk.vkCmdSetStencilCompareMask(vk.cmd, 1 << k, st[k]['cmask']); vk.vkCmdSetStencilWriteMask(vk.cmd, 1 << k, st[k]['wmask']); vk.vkCmdSetStencilReference(vk.cmd, 1 << k, st[k]['ref'])
                blob = bytes(96 * d['first']) + b''.join(struct.pack('<5f12x16I', *rect, z, *sum(colors, ())) for rect, z, colors in d['rects']); where = room(blob)
                if more: vk.vkCmdBindVertexBuffers2(vk.cmd, 3, 1, [stage], struct.pack('<Q', where), struct.pack('<Q', len(blob)), struct.pack('<Q', 96))
                else: vk.vkCmdBindVertexBuffers(vk.cmd, 3, 1, [stage], struct.pack('<Q', where))
                order = (0, 1, 2, 3) if d['topology'] == 5 else (0, 1, 2, 2, 1, 3); base = d['base']; count = len(order); many = len(d['rects']); wide = 'indexed32' == d['how'] or d['how'] == 'indexed indirect'
                if 'indexed' in d['how']: vk.vkCmdBindIndexBuffer(vk.cmd, stage, room(struct.pack('<%d%s' % (count + 2, 'I' if wide else 'H'), 7, 7, *(v + base for v in order))), int(wide))
                if d['query'] and queries < 16: vk.vkCmdBeginQuery(vk.cmd, pool, queries, 0)
                if d['how'] == 'plain': vk.vkCmdDraw(vk.cmd, count, many, 0, d['first'])
                elif d['how'] == 'indirect': vk.vkCmdDrawIndirect(vk.cmd, stage, room(struct.pack('<4I', count, many, 0, d['first'])), 1, 16)
                elif d['how'] == 'indexed indirect': vk.vkCmdDrawIndexedIndirect(vk.cmd, stage, room(struct.pack('<3IiI', count, many, 2, -base, d['first'])), 1, 20)
                else: vk.vkCmdDrawIndexed(vk.cmd, count, many, 2, -base, d['first'])
                if d['query'] and queries < 16: vk.vkCmdEndQuery(vk.cmd, pool, queries); queries += 1
        vk.vkCmdEndRendering(vk.cmd) if s.way == 'dynamic' else vk.vkCmdEndRenderPass2(vk.cmd, vk.S('VkSubpassEndInfo')) if s.way else vk.vkCmdEndRenderPass(vk.cmd)
        if os.environ.get('INSIDE') == str(n): vk.submit(); vk.inside(0, 4096, 9000); vk.inside(1, 4096, 9001); vk.begin()
        vk.barrier(); at = 0; saves = []
        for k, a in enumerate(s.att):
            f = a['fmt']; deep = f in DEPTHS
            if s.samples == 4 and k < len(s.formats) + bool(s.depth): continue
            for part, asp, size in ((0, 2, DEPTHS[f]), (1, 4, 1))[:2 if f == 129 else 1] if deep else ((0, 1, F[f][1]),):
                start = at
                for l in range(a['levels']):
                    w, h = max(1, a['w'] >> l), max(1, a['h'] >> l); vk.vkCmdCopyImageToBuffer(vk.cmd, images[k][0], 1, back, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=asp, mipLevel=l, layerCount=a['layers']), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=1))); at = (at + w * h * a['layers'] * size + 15) & ~15
                saves.append((start, at - start, (n - FIRST) * 32 + k * 2 + part))
        looks = []
        for k, part in looked_at(s):
            kind = 'u' if part else 'f' if s.att[k]['fmt'] in DEPTHS else F[s.att[k]['fmt']][0]; kind = kind if kind in 'ui' else 'f'; aspect = 4 if part else 2 if s.att[k]['fmt'] in DEPTHS else 1; size = s.w * s.h * 64; at = (at + 255) & ~255
            if kind not in look: look[kind] = vk.new(); vk.vkCreateComputePipelines(vk.device, None, 1, vk.S('VkComputePipelineCreateInfo', stage=vk.S('VkPipelineShaderStageCreateInfo', stage=32, module=shader('samples ' + kind, samples_out(kind), 'comp'), pName='main'), layout=look['layout']), None, vk.out(look[kind])[1])
            v = vk.view(images[k][0], s.att[k]['fmt'], aspect, layer=s.att[k]['layer']); h = vk.new(); looks += [(v, h)]; vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=look['pool'], descriptorSetCount=1, pSetLayouts=[look['set']]), vk.out(h)[1])
            vk.vkUpdateDescriptorSets(vk.device, 2, [vk.S('VkWriteDescriptorSet', dstSet=h, dstBinding=0, descriptorCount=1, descriptorType=1, pImageInfo=vk.S('VkDescriptorImageInfo', sampler=look['sampler'], imageView=v, imageLayout=1)), vk.S('VkWriteDescriptorSet', dstSet=h, dstBinding=1, descriptorCount=1, descriptorType=7, pBufferInfo=vk.S('VkDescriptorBufferInfo', buffer=back, offset=at, range=size))], 0, None)
            vk.vkCmdBindPipeline(vk.cmd, 1, look[kind]); vk.vkCmdBindDescriptorSets(vk.cmd, 1, look['layout'], 0, 1, [h], 0, None); vk.vkCmdPushConstants(vk.cmd, look['layout'], 32, 0, 8, struct.pack('<2I', s.w, s.h)); vk.vkCmdDispatch(vk.cmd, (s.w + 7) // 8, (s.h + 7) // 8, 1); vk.barrier()
            saves.append((at, size, (n - FIRST) * 32 + 24 + len(looks))); at += size
        if queries: vk.vkCmdCopyQueryPoolResults(vk.cmd, pool, 0, queries, back, at, 4, 2); saves.append((at, queries * 4, (n - FIRST) * 32 + 31)); at += 64
        assert at <= 1048576; vk.wipe(mapped, 0, 0xEE, at); vk.submit()

        for start, size, tag in saves: vk.save(mapped, start, size, tag)
        if looks: vk.vkResetDescriptorPool(vk.device, look['pool'], 0)
        for v, _ in looks: vk.vkDestroyImageView(vk.device, v, None)
        for p in pipes: vk.vkDestroyPipeline(vk.device, p, None)
        if s.way != 'dynamic': vk.vkDestroyFramebuffer(vk.device, fb, None); vk.vkDestroyRenderPass(vk.device, rp, None)
        vk.vkDestroyDescriptorPool(vk.device, dp, None); vk.vkDestroyPipelineLayout(vk.device, layout, None); vk.vkDestroyDescriptorSetLayout(vk.device, sl, None)
        for v in views: vk.vkDestroyImageView(vk.device, v, None)
        for i, m in images: vk.vkDestroyImage(vk.device, i, None); vk.vkFreeMemory(vk.device, m, None)
    CODE.write_text(json.dumps(MODULES, indent=0) + '\n')


# --- the model ------------------------------------------------------------------------------------------------------------------
as_float = lambda v: struct.unpack('<4f', struct.pack('<4I', *v))
COMPARE = (lambda a, b: np.zeros_like(b, bool), lambda a, b: a < b, lambda a, b: a == b, lambda a, b: a <= b, lambda a, b: a > b, lambda a, b: a != b, lambda a, b: a >= b, lambda a, b: np.ones_like(b, bool))
def stencil_op(op, old, ref):
    return (old, old * 0, old * 0 + ref, np.minimum(old + 1, 255), np.maximum(old - 1, 0), 255 - old, old + 1 & 255, old - 1 & 255)[op]


def value(f, v):
    kind = F[f][0]
    if kind == 'u': return np.array(v, np.int64)
    if kind == 'i': return np.array([x - (1 << 32) if x >> 31 else x for x in v], np.int64)
    return np.array(as_float(v), np.float64)


def blend(b, constants, f, src, dst):
    has = set(F[f][3]); d = dst.copy()
    if 'a' not in has: d[..., 3] = 1.0
    s = np.broadcast_to(src, d.shape); sa, da = s[..., 3:4], d[..., 3:4]; c = np.array(constants)
    fac = lambda n: (s * 0, s * 0 + 1, s, 1 - s, d, 1 - d, sa + s * 0, 1 - sa + s * 0, da + s * 0, 1 - da + s * 0, c + s * 0, 1 - c + s * 0, c[3] + s * 0, 1 - c[3] + s * 0, np.concatenate([np.repeat(np.minimum(sa, 1 - da), 3, -1), sa * 0 + 1], -1))[n]
    def do(op, x, y, a, z): return (a * x + z * y, a * x - z * y, z * y - a * x, np.minimum(a, z), np.maximum(a, z))[op]
    out = do(b['op'], fac(b['src']), fac(b['dst']), s, d); alpha = do(b['aop'], fac(b['asrc']), fac(b['adst']), s, d); out[..., 3] = alpha[..., 3]; return out


def judge(got):
    bad = []
    for n in range(FIRST, FIRST + SCENES):
        s = Scene(n); real = len(s.formats) + bool(s.depth); shape = (s.h, s.w, s.samples); T, D = {}, {}; ax, ay, aw, ah = s.area; inside = np.zeros(shape, bool); inside[ay:ay + ah, ax:ax + aw] = True; start = {}; counts = []; wrong = []
        for k, a in enumerate(s.att):
            f = a['fmt']; deep = f in DEPTHS
            if s.samples == 4 and k < real or k >= real and not NEWER: T[k] = (np.zeros(shape), np.zeros(shape, np.int64)) if deep else np.zeros(shape + (4,), np.int64 if F[f][0] in 'ui' else np.float64); D[k] = [np.zeros(shape, bool), np.zeros(shape, bool)]; continue
            data = s.texels(n, k); start[k] = data; w, h = max(1, a['w'] >> a['level']), max(1, a['h'] >> a['level']); cut = lambda x: x.reshape((a['layers'], h, w) + x.shape[1:])[a['layer'], :s.h, :s.w][:, :, None].copy()
            if deep:
                raw = data[a['level']]; z = np.frombuffer(raw, '<u2') / 65535.0 if f == 124 else np.frombuffer(raw, '<f4').astype(np.float64) if f == 126 else np.frombuffer(raw[0], '<u4') / 16777215.0
                T[k] = cut(z), cut(np.frombuffer(raw[1], np.uint8).astype(np.int64)) if f in (125, 129) else np.zeros(shape, np.int64)
            else: T[k] = cut(decode(f, data[a['level']]))
            D[k] = [np.ones(shape, bool), np.ones(shape, bool)]
        begun = set()
        for sub in s.subs:
            here = [k for k in sub['colors'] if k >= 0] + ([len(s.formats)] if sub['depth'] else []) + ([sub['reads']] if sub['reads'] >= 0 else [])
            for k in here:
                if k in begun: continue
                begun.add(k); a = s.att[k]; f = a['fmt']
                if f in DEPTHS:
                    z, st = T[k]
                    if a['load'] == 1: z[inside] = as_float(a['clear'])[0]; D[k][0][inside] = True
                    elif a['load'] == 2: D[k][0][inside] = False
                    if a['sload'] == 1: st[inside] = a['clear'][1]; D[k][1][inside] = True
                    elif a['sload'] == 2: D[k][1][inside] = False
                elif a['load'] == 1: T[k][inside] = in_memory(f, store(f, value(f, a['clear']))); D[k][0][inside] = True
                elif a['load'] == 2: D[k][0][inside] = False
            for d in sub['ops']:
                if d['kind'] == 'clear':
                    x, y, w, h = d['rect']; box = np.zeros(shape, bool); box[y:y + h, x:x + w] = True
                    for asp, c, v in d['what']:
                        if asp == 1: k = sub['colors'][c]; T[k][box] = in_memory(s.formats[k], store(s.formats[k], value(s.formats[k], v))); D[k][0][box] = True
                        else:
                            k = len(s.formats)
                            if asp & 2: T[k][0][box] = as_float(v)[0]; D[k][0][box] = True
                            if asp & 4: T[k][1][box] = v[1]; D[k][1][box] = True
                    continue
                passed = 0; sure = True; sx, sy, sw, sh = d['scissor']
                for rect, z, colors in d['rects']:
                    x0, x1 = sorted(rect[::2]); y0, y1 = sorted(rect[1::2]); clockwise = rect[0] < rect[2]; front = clockwise == (d['front'] == 1)
                    if d['cull'] & (1 if front else 2): continue
                    box = np.zeros(shape, bool); box[max(0, y0, sy, ay):max(0, min(y1, sy + sh, ay + ah)), max(0, x0, sx, ax):max(0, min(x1, sx + sw, ax + aw))] = True
                    for j in range(s.samples):
                        if not d['mask'] >> j & 1: box[:, :, j] = False
                    live = box
                    if sub['depth']:
                        k = len(s.formats); depth, st = T[k]; okz = COMPARE[d['compare']](z, depth) if d['test'] else np.ones(shape, bool); knownz = D[k][0] | (not d['test']) | (d['compare'] in (0, 7)); known = knownz.copy()
                        if d['stencil']:
                            o = d['stencil'][0 if front else 1]; oks = COMPARE[o['compare']](o['ref'] & o['cmask'], st & o['cmask']); known &= D[k][1] | (o['compare'] in (0, 7)); fresh = np.where(~oks, stencil_op(o['fail'], st, o['ref']), np.where(okz, stencil_op(o['passed'], st, o['ref']), stencil_op(o['zfail'], st, o['ref'])))
                            st[box] = (st & ~o['wmask'] | fresh & o['wmask'])[box]; D[k][1][box] &= known[box] | (o['wmask'] == 0); live = box & oks & okz
                        else: live = box & okz
                        if d['write'] and d['test']: depth[live] = z; D[k][0][box] = np.where(known[box], D[k][0][box] | live[box], False)
                        unsure = box & ~known; sure &= not unsure.any()
                    else: unsure = np.zeros(shape, bool)
                    passed += int(live.sum())
                    for c, k in enumerate(sub['colors']):
                        if k < 0: continue
                        f = s.formats[k]; b = d['blend'][c]; src = value(f, colors[c]); before = T[k]; whole = np.ones(shape, bool)
                        if c == 0 and d['reads']: src = np.broadcast_to(src * 0.5, before.shape) + T[sub['reads']] * 0.5; whole = D[sub['reads']][0].copy()
                        if F[f][0] in 'fs': src = np.clip(src, 0, 1)
                        new = store(f, blend(b, d['constants'], f, src, before)) if b['on'] else np.broadcast_to(store(f, src), before.shape); mix = before.copy()
                        for j in range(4):
                            if b['mask'] >> j & 1: mix[..., j] = np.where(live, new[..., j], before[..., j])
                        T[k] = mix; plain = not b['on'] and all(b['mask'] >> 'rgba'.index(q) & 1 for q in F[f][3]); D[k][0] = np.where(live, whole & (D[k][0] | plain), D[k][0]) & ~unsure
                if d['query'] and len(counts) < 16: counts.append((passed, sure))
            for k in set(sub['colors']) - {-1}: T[k] = in_memory(s.formats[k], T[k])
            here = inside[:, :, :1]
            for c, k in enumerate(sub['resolve']):
                if k < 0: continue
                m = sub['colors'][c]; new = T[m].mean(2, keepdims=True) if F[s.formats[m]][0] not in 'ui' else T[m][:, :, :1]; known = D[m][0].all(2, keepdims=True)
                if NEWER: T[k] = np.where(here[..., None], new, T[k]); D[k] = [np.where(here, known, D[k][0]), None]
                else: T[k] = new; D[k] = [known, None]
            if 'flat' in sub:
                k = sub['flat']; m = len(s.formats); T[k] = tuple(np.where(here, T[m][q][:, :, :1], T[k][q]) for q in (0, 1)); D[k] = [np.where(here, D[m][q][:, :, :1], D[k][q]) for q in (0, 1)]
        for k, a in enumerate(s.att):
            if s.samples == 4 and k < real: continue
            f = a['fmt']; deep = f in DEPTHS; tag = (n - FIRST) * 32 + k * 2
            for part in range(2 if f == 129 else 1):
                raw = got.get(tag + part); size = 1 if part else DEPTHS[f] if deep else F[f][1]; at = 0
                if raw is None: wrong.append('attachment %d never came back' % k); continue
                for l in range(a['levels']):
                    w, h = max(1, a['w'] >> l), max(1, a['h'] >> l); block = raw[at:at + w * h * a['layers'] * size]; at = (at + len(block) + 15) & ~15; old = start.get(k); first = old and (old[l][part] if isinstance(old[l], tuple) else old[l])
                    have = np.frombuffer(block, np.uint8).reshape(a['layers'], h, w, size); was = np.frombuffer(first, np.uint8).reshape(a['layers'], h, w, size) if first else None
                    for y in range(a['layers']):
                        if l != a['level'] or y != a['layer']:
                            if was is not None and (have[y] != was[y]).any(): wrong.append('attachment %d: level %d layer %d changed, and nobody drew there' % (k, l, y))
                            continue
                        if was is not None and ((have[y, s.h:] != was[y, s.h:]).any() or (have[y, :, s.w:] != was[y, :, s.w:]).any()): wrong.append('attachment %d: changed outside the framebuffer' % k)
                        if (a['sstore'] if part else a['store']) and k in begun: continue
                        if k not in begun and k < real: ok = (have[y, :s.h, :s.w] == was[y, :s.h, :s.w]).all(-1); mine = None
                        elif k not in begun and not D[k][0].any(): continue
                        else:
                            flat = have[y, :s.h, :s.w].reshape(-1, size).tobytes()
                            if part: mine = T[k][1][:, :, 0]; theirs = np.frombuffer(flat, np.uint8).reshape(s.h, s.w); ok = mine == theirs
                            elif deep: mine = T[k][0][:, :, 0]; theirs = (np.frombuffer(flat, '<u2') / 65535 if f == 124 else np.frombuffer(flat, '<f4') if f == 126 else (np.frombuffer(flat, '<u4') & 0xFFFFFF) / 16777215).reshape(s.h, s.w); ok = np.abs(mine - theirs) < (2e-5 if f == 124 else 2e-7)
                            else:
                                mine = T[k][:, :, 0]; theirs = decode(f, flat).reshape(s.h, s.w, 4); ok = np.ones((s.h, s.w), bool)
                                for c in range(4):
                                    if 'rgba'[c] not in F[f][3]: continue
                                    p, q = mine[..., c], theirs[..., c]
                                    if F[f][0] == 's' and c < 3: enc = lambda v: np.where(v <= 0.0031308, 12.92 * v, 1.055 * np.maximum(v, 0) ** (1 / 2.4) - 0.055); p, q = enc(p), enc(q)
                                    if F[f][0] == 'p': p = np.maximum(p, 0)
                                    ok &= np.abs(p - q) <= slack(f, c, p) * (len(s.subs) + 1 if F[f][0] not in 'uiw' else 1) + (1e-4 * np.abs(p) if F[f][0] == 'w' else 0)
                            ok = ok | ~D[k][1 if part else 0][:, :, 0]
                        if not ok.all():
                            if os.environ.get('MAP'): print('scene %d attachment %d\n' % (n, k) + '\n'.join(''.join('.#'[int(not q)] for q in row) for row in ok))
                            yy, xx = np.argwhere(~ok)[0]; wrong.append('attachment %d (format %d%s, load %d): %d of %d pixels, first %d,%d: %s, not %s' % (k, f, ' stencil' if part else '', a['sload' if part else 'load'], (~ok).sum(), ok.size, xx, yy, theirs[yy, xx] if mine is not None else 'changed', mine[yy, xx] if mine is not None else 'as before'))
        for j, (k, part) in enumerate(looked_at(s)):
            raw = got.get((n - FIRST) * 32 + 25 + j); f = s.att[k]['fmt']
            if raw is None: wrong.append('the samples of attachment %d never came back' % k); continue
            v = np.frombuffer(raw, '<u4').reshape(s.h, s.w, 4, 4); ok = np.ones(shape, bool)
            if f in DEPTHS: mine, theirs = (T[k][1], v[..., 0]) if part else (T[k][0], v.view('<f4')[..., 0].astype(np.float64)); ok = np.abs(mine - theirs) <= (0 if part else 2e-5)
            else:
                mine = T[k]; kind = F[f][0]; theirs = v.astype(np.int64) if kind == 'u' else v.view('<i4').astype(np.int64) if kind == 'i' else v.view('<f4').astype(np.float64)
                for c in range(4):
                    if 'rgba'[c] in F[f][3]: ok &= np.abs((np.maximum(mine[..., c], 0) if kind == 'p' else mine[..., c]) - theirs[..., c]) <= slack(f, c, mine[..., c]) * (len(s.subs) + 1 if kind not in 'uiw' else 1) * (3 if kind == 's' else 1) + (1e-4 * np.abs(mine[..., c]) if kind == 'w' else 0)
            ok |= ~D[k][part]
            if not ok.all(): y, x, q = np.argwhere(~ok)[0]; wrong.append('attachment %d (format %d%s): %d of %d samples, first %d of %d,%d: %s, not %s' % (k, f, ' stencil' if part else '', (~ok).sum(), ok.size, q, x, y, theirs[y, x, q], mine[y, x, q]))
        if counts:
            raw = got.get((n - FIRST) * 32 + 31); have = struct.unpack('<%dI' % len(counts), raw[:4 * len(counts)]) if raw else ()
            if os.environ.get('MAP'): print('scene', n, 'queries', [(h, c, u) for h, (c, u) in zip(have, counts)])
            for j, (c, sure) in enumerate(counts):
                if sure and (j >= len(have) or bool(have[j]) != bool(c)): wrong.append('query %d says %s of %d samples' % (j, have[j] if j < len(have) else 'nothing', c))
        if wrong: bad.append('scene %d (%dx%d, %d samples, area %s, %d subpasses): %s' % (n, s.w, s.h, s.samples, s.area, len(s.subs), '; '.join(wrong[:3])))
    print('  %d scenes' % SCENES); return bad
