"""What primitives become: every vertex format, lists, strips and fans with restarts, lines and points of all widths,
draws that a buffer lists, and shaders that write to memory while they draw. Judged by geometry on exact numbers."""
import os
import random
import struct
from fractions import Fraction
from pathlib import Path
import numpy as np
import vulkan_replay_passes as P

SCENES = int(os.environ.get('SCENES', 1000)); FIRST = int(os.environ.get('FIRST', 0)); W, H = 32, 24
CODE = Path(__file__).with_suffix('.json'); HEAD = '#version 450\n'
VERTEX_FORMATS = [f for f in range(9, 58) if (f - 9) % 7 != 6] + list(range(58, 70)) + list(range(70, 98)) + list(range(98, 110))


def shape(f):
    """A vertex format: kind (0 unorm, 1 snorm, 2 uscaled, 3 sscaled, 4 uint, 5 sint, 6 float), bits a component, order."""
    if f < 58: k = (f - 9) // 7; return (f - 9) % 7, (8,) * (1, 2, 3, 3, 4, 4, 4)[k], ('r', 'rg', 'rgb', 'bgr', 'rgba', 'bgra', 'rgba')[k]
    if f < 70: return (f - 58) % 6, (10, 10, 10, 2), 'bgra' if f < 64 else 'rgba'
    if f < 98: return (f - 70) % 7, (16,) * ((f - 70) // 7 + 1), 'rgba'
    return (f - 98) % 3 + 4, (32,) * ((f - 98) // 3 + 1), 'rgba'


def fetched(f, raw):
    """What a vertex shader reads from these bytes, four numbers each."""
    kind, bits, order = shape(f); size = sum(bits) // 8; out = []
    for k in range(0, len(raw), size):
        word = int.from_bytes(raw[k:k + size], 'little'); v = [0, 0, 0, 1]; at = 0
        for b, c in zip(bits, order):
            x = word >> at & (1 << b) - 1; at += b
            if kind in (1, 3, 5) and x >> b - 1: x -= 1 << b
            if kind == 0: x = x / ((1 << b) - 1)
            elif kind == 1: x = max(x / ((1 << b - 1) - 1), -1.0)
            elif kind == 6: x = struct.unpack('<e' if b == 16 else '<f', x.to_bytes(b // 8, 'little'))[0]
            v['rgba'.index(c)] = x
        out.append(v)
    return out


class Formats:
    """Four vertex formats of one kind at a time, a point a vertex."""
    def __init__(self, k):
        r = self.r = random.Random('formats %d' % k); groups = [[f for f in VERTEX_FORMATS if (shape(f)[0] == 4, shape(f)[0] == 5) == c] for c in ((False, False), (True, False), (False, True))]
        rows = [g[i:i + 4] for g in groups for i in range(0, len(g), 4)]; self.formats = rows[k % len(rows)]; self.kind = {4: 'u', 5: 'i'}.get(shape(self.formats[0])[0], ''); self.data = []
        self.offsets = [r.randrange(4) * 4 for _ in self.formats]; self.strides = [sum(shape(f)[1]) // 8 + r.randrange(3) * 4 + o for f, o in zip(self.formats, self.offsets)]
        self.strides = [(s + 3) & ~3 for s in self.strides]
        for f, s, o in zip(self.formats, self.strides, self.offsets):
            kind, bits, _ = shape(f); size = sum(bits) // 8; rows_ = [struct.pack('<%d%s' % (len(bits), 'e' if bits[0] == 16 else 'f'), *(r.randrange(-2048, 2048) / 64 for _ in bits)) if kind == 6 else r.randbytes(size) for _ in range(40)]
            self.data.append((rows_, b''.join(bytes(o) + x + bytes(s - o - size) for x in rows_)))


VS = HEAD + '''layout(location=0) in vec2 at;layout(location=1) in float size;layout(location=2) in vec2 what;layout(location=0) flat out vec2 v;layout(location=1) out vec2 plain;
void main(){gl_Position=vec4(at/vec2(%d,%d)*2.0-1.0,0.5,1.0);v=what;plain=at;gl_PointSize=size;}''' % (W, H)
FS = HEAD + 'layout(location=0) flat in vec2 v;layout(location=1) in vec2 plain;layout(location=0) out vec4 o;void main(){o=vec4(1,v,0);}'
FS_POINT = HEAD + 'layout(location=0) flat in vec2 v;layout(location=0) out vec4 o;void main(){o=vec4(1,v.x,gl_PointCoord);}'
VS_STORE = HEAD + '''layout(location=0) in vec2 at;layout(location=1) in float size;layout(location=2) in vec2 what;layout(location=0) flat out vec2 v;layout(location=1) out vec2 plain;
layout(std430,binding=0) buffer B{uint count;uint pad[3];uint seen[%d];uint vertex[];};
void main(){gl_Position=vec4(at/vec2(%d,%d)*2.0-1.0,0.5,1.0);v=what;plain=at;gl_PointSize=size;vertex[gl_VertexIndex]=uint(gl_VertexIndex)*3u+7u;}''' % (W * H, W, H)
FS_STORE = HEAD + '''layout(location=0) flat in vec2 v;layout(location=1) in vec2 plain;layout(location=0) out vec4 o;layout(std430,binding=0) buffer B{uint count;uint pad[3];uint seen[%d];uint vertex[];};
void main(){uint n=atomicAdd(count,1u);uvec2 p=uvec2(gl_FragCoord.xy);atomicAdd(seen[p.y*%du+p.x],1u);if(p.x%%3u==2u)discard;o=vec4(1,v,0);}''' % (W * H, W)
LIST = {0: 'points', 1: 'lines', 2: 'line strip', 3: 'triangles', 4: 'strip', 5: 'fan'}


class Shapes:
    """Primitives of one topology with random corners; what each pixel's sum has to be."""
    def __init__(self, k):
        r = self.r = random.Random('shapes %d' % k); self.topology = k % 6; self.store = k % 5 == 4; self.indexed = r.random() < 0.7; self.restart = self.indexed and self.topology in (2, 4, 5) and r.random() < 0.8
        self.wide = r.random() < 0.6; self.how = r.choice(('direct', 'direct', 'indirect', 'many')); count = r.randrange(6, 20); self.instances = r.choice((1, 1, 2))
        q = r.choice((4, 2, 1)); spot = lambda: (Fraction(r.randrange(-3 * q, (W + 3) * q), q) + Fraction(1, 8), Fraction(r.randrange(-3 * q, (H + 3) * q), q) + Fraction(3, 8))
        if self.topology == 0: spot = lambda: (Fraction(r.randrange(8, (W - 1) * 8), 8), Fraction(r.randrange(8, (H - 1) * 8), 8))
        self.points = [spot() for _ in range(count)]; self.sizes = [Fraction(r.choice((8, 8, 12, 17, 24, 40, 65, 130)), 8) if self.wide else Fraction(1) for _ in range(count)]; self.what = [(1 + k, r.randrange(1, 64)) for k in range(count)]
        self.width = Fraction(r.choice((8, 12, 16, 20, 24, 40)), 8) if self.wide else Fraction(1)
        # parts of the index list, each drawn as a primitive list of its own
        most = 3 if self.restart else 1; self.parts = [[r.randrange(count) for _ in range(r.randrange(1, 9))] for _ in range(r.randrange(1, most + 1))]
        if not self.indexed: self.parts = [list(range(count))[:r.randrange(3, count + 1)]]
        fill = random.Random('fill %d' % k); self.fill = fill.choice((0, 1, 1, 2)) if self.topology > 2 and not self.store else 0      # triangles whole, as lines or as points
        self.wide_index = r.random() < 0.5; self.first = r.randrange(4); self.base = r.randrange(5)

    def indices(self):
        cut = 0xFFFFFFFF if self.wide_index else 0xFFFF; out = []
        for p in self.parts: out += ([cut] if out else []) + [i + self.base for i in p]
        return out

    def primitives(self):
        for p in self.parts:
            n = len(p); t = self.topology
            if t == 0: yield from ((i,) for i in p)
            elif t == 1: yield from (tuple(p[k:k + 2]) for k in range(0, n - 1, 2))
            elif t == 2: yield from (tuple(p[k:k + 2]) for k in range(n - 1))
            elif t == 3: yield from (tuple(p[k:k + 3]) for k in range(0, n - 2, 3))
            elif t == 4: yield from ((p[k], p[k + 1], p[k + 2]) for k in range(n - 2))
            else: yield from ((p[k + 1], p[k + 2], p[0]) for k in range(n - 2))


def kinds():
    rows = sum((len([f for f in VERTEX_FORMATS if (shape(f)[0] == 4, shape(f)[0] == 5) == c]) + 3) // 4 for c in ((False, False), (True, False), (False, True)))
    return ([('formats', k) for k in range(rows)] + [('shapes', k) for k in range(180)])[FIRST:FIRST + SCENES]


def scene(kind, k): return Formats(k) if kind == 'formats' else Shapes(k)


def record(vk):
    from vulkan_replay import At, Handle
    P.MODULES.clear(); P.MODULES.update(__import__('json').loads(CODE.read_text()) if CODE.exists() else {}); back, _, mapped = vk.buffer(262144, 2 | 0x20); stage, _, up = vk.buffer(262144, 1 | 0x40 | 0x80 | 0x100); shaders = {}

    def shader(name, source, kind):
        if name not in shaders: shaders[name] = vk.shader(P.module(name, source, kind))
        return shaders[name]
    sl = vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=1, pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=0, descriptorType=7, descriptorCount=1, stageFlags=17)]))
    layout = vk.make('vkCreatePipelineLayout', vk.S('VkPipelineLayoutCreateInfo', setLayoutCount=1, pSetLayouts=[sl])); dp = vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', maxSets=1, poolSizeCount=1, pPoolSizes=[vk.S('VkDescriptorPoolSize', type=7, descriptorCount=1)]))
    dset = vk.new(); vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=dp, descriptorSetCount=1, pSetLayouts=[sl]), vk.out(dset)[1])
    vk.vkUpdateDescriptorSets(vk.device, 1, vk.S('VkWriteDescriptorSet', dstSet=dset, dstBinding=0, descriptorCount=1, descriptorType=7, pBufferInfo=vk.S('VkDescriptorBufferInfo', buffer=back, offset=131072, range=8192)), 0, None)
    for n, (kind, k) in enumerate(kinds()):
        s = scene(kind, k); vk.scene(n); used = 0

        def room(data):
            nonlocal used
            at = used; vk.write(up, at, data); used = (at + len(data) + 15) & ~15; assert used < 262144; return at
        if kind == 'formats':
            fmt = {'': 109, 'u': 107, 'i': 108}[s.kind]; targets = [fmt] * len(s.formats); m = len(targets); t = s.kind + 'vec4'
            vs = HEAD + ''.join('layout(location=%d) in %s a%d;layout(location=%d) flat out %s v%d;' % (3 * i + 1, t, i, i, t, i) for i in range(m)) + 'void main(){gl_Position=vec4((vec2(gl_VertexIndex%%8,gl_VertexIndex/8)+0.5)/vec2(%d,%d)*2.0-1.0,0.0,1.0);gl_PointSize=1.0;' % (W, H) + ''.join('v%d=a%d;' % (i, i) for i in range(m)) + '}'
            fs = HEAD + ''.join('layout(location=%d) flat in %s v%d;layout(location=%d) out %s o%d;' % (i, t, i, i, t, i) for i in range(m)) + 'void main(){' + ''.join('o%d=v%d;' % (i, i) for i in range(m)) + '}'
            stages = [(1, shader('fv %s%d' % (s.kind, m), vs, 'vert')), (16, shader('ff %s%d' % (s.kind, m), fs, 'frag'))]
            binds = [vk.S('VkVertexInputBindingDescription', binding=5 + i, stride=s.strides[i]) for i in range(m)]; attributes = [vk.S('VkVertexInputAttributeDescription', location=3 * i + 1, binding=5 + i, format=s.formats[i], offset=s.offsets[i]) for i in range(m)]; blend = False
        else:
            targets = [97]; stages = [(1, shader('store v' if s.store else 'v', VS_STORE if s.store else VS, 'vert')), (16, shader('point' if s.topology == 0 else 'store f' if s.store else 'f', FS_POINT if s.topology == 0 else FS_STORE if s.store else FS, 'frag'))]
            binds = [vk.S('VkVertexInputBindingDescription', binding=0, stride=20)]; attributes = [vk.S('VkVertexInputAttributeDescription', location=i, binding=0, format=f, offset=o) for i, (f, o) in enumerate(((103, 0), (100, 8), (103, 12)))]; blend = s.topology > 0
        images = [vk.image(f, W, H, 0x11) for f in targets]; views = [vk.view(i, f) for (i, _), f in zip(images, targets)]; m = len(targets)
        rp = vk.make('vkCreateRenderPass', vk.S('VkRenderPassCreateInfo', attachmentCount=m, pAttachments=[vk.S('VkAttachmentDescription', format=f, samples=1, loadOp=1, storeOp=0, stencilLoadOp=2, stencilStoreOp=1, finalLayout=1) for f in targets], subpassCount=1,
                     pSubpasses=vk.S('VkSubpassDescription', colorAttachmentCount=m, pColorAttachments=[vk.S('VkAttachmentReference', attachment=i, layout=1) for i in range(m)])))
        fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=m, pAttachments=views, width=W, height=H, layers=1)); pipe = vk.new(); width = float(s.width) if kind == 'shapes' else 1.0
        vk.vkCreateGraphicsPipelines(vk.device, None, 1, vk.S('VkGraphicsPipelineCreateInfo', stageCount=2, pStages=[vk.S('VkPipelineShaderStageCreateInfo', stage=b, module=x, pName='main') for b, x in stages],
            pVertexInputState=vk.S('VkPipelineVertexInputStateCreateInfo', vertexBindingDescriptionCount=len(binds), pVertexBindingDescriptions=binds, vertexAttributeDescriptionCount=len(attributes), pVertexAttributeDescriptions=attributes),
            pInputAssemblyState=vk.S('VkPipelineInputAssemblyStateCreateInfo', topology=0 if kind == 'formats' else s.topology, primitiveRestartEnable=int(kind == 'shapes' and s.restart)),
            pViewportState=vk.S('VkPipelineViewportStateCreateInfo', viewportCount=1, pViewports=vk.S('VkViewport', width=float(W), height=float(H), maxDepth=1.0), scissorCount=1, pScissors=vk.S('VkRect2D', extent=vk.S('VkExtent2D', width=W, height=H))),
            pRasterizationState=vk.S('VkPipelineRasterizationStateCreateInfo', polygonMode=s.fill if kind == 'shapes' else 0, lineWidth=width), pMultisampleState=vk.S('VkPipelineMultisampleStateCreateInfo', rasterizationSamples=1),
            pColorBlendState=vk.S('VkPipelineColorBlendStateCreateInfo', attachmentCount=m, pAttachments=[vk.S('VkPipelineColorBlendAttachmentState', blendEnable=int(blend), srcColorBlendFactor=1, dstColorBlendFactor=1, srcAlphaBlendFactor=1, dstAlphaBlendFactor=1, colorWriteMask=15) for _ in targets]),
            layout=layout, renderPass=rp), None, vk.out(pipe)[1])
        vk.wipe(mapped, 0, 0, 262144); vk.begin()
        vk.vkCmdBeginRenderPass(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=vk.S('VkRect2D', extent=vk.S('VkExtent2D', width=W, height=H)), clearValueCount=m, pClearValues=bytes(16 * m)), 0)
        vk.vkCmdBindPipeline(vk.cmd, 0, pipe); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [dset], 0, None)
        if kind == 'formats':
            for i, (_, raw) in enumerate(s.data): vk.vkCmdBindVertexBuffers(vk.cmd, 5 + i, 1, [stage], struct.pack('<Q', room(raw)))
            vk.vkCmdDraw(vk.cmd, 40, 1, 0, 0)
        else:
            blob = b''.join(struct.pack('<5f', float(p[0]), float(p[1]), float(z), *map(float, w)) for p, z, w in zip(s.points, s.sizes, s.what)); vk.vkCmdBindVertexBuffers(vk.cmd, 0, 1, [stage], struct.pack('<Q', room(blob)))
            ids = s.indices(); size = 'I' if s.wide_index else 'H'
            if s.indexed:
                vk.vkCmdBindIndexBuffer(vk.cmd, stage, room(struct.pack('<%d%s' % (s.first + len(ids), size), *[0] * s.first, *ids)), int(s.wide_index)); each = [(len(ids), s.instances, s.first, -s.base, 3)]
            else: ids = ids[:len(s.parts[0])]; each = [(len(ids), s.instances, 0, 3)]
            if s.how == 'many': each = each + [(0,) + each[0][1:]] + each
            if s.how == 'direct': (vk.vkCmdDrawIndexed if s.indexed else vk.vkCmdDraw)(vk.cmd, *each[0])
            else:
                step = 32 if s.how == 'many' else 0; at = room(b''.join(struct.pack('<IIIiI' if s.indexed else '<IIII', *e).ljust(step or 20, b'\0') for e in each)); (vk.vkCmdDrawIndexedIndirect if s.indexed else vk.vkCmdDrawIndirect)(vk.cmd, stage, at, len(each), step)
        vk.vkCmdEndRenderPass(vk.cmd); vk.barrier(); at = 0; saves = []
        for i, ((img, _), f) in enumerate(zip(images, targets)):
            vk.vkCmdCopyImageToBuffer(vk.cmd, img, 1, back, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, layerCount=1), imageExtent=vk.S('VkExtent3D', width=W, height=8 if kind == 'formats' else H, depth=1)))
            size = W * (8 if kind == 'formats' else H) * P.F[f][1]; saves.append((at, size, n * 8 + i)); at += size
        if kind == 'shapes' and s.store: saves.append((131072, 16 + 4 * W * H + 4 * len(s.points), n * 8 + 7))
        vk.submit()
        for a in saves: vk.save(mapped, *a)
        vk.vkDestroyPipeline(vk.device, pipe, None); vk.vkDestroyFramebuffer(vk.device, fb, None); vk.vkDestroyRenderPass(vk.device, rp, None)
        for v in views: vk.vkDestroyImageView(vk.device, v, None)
        for i, x in images: vk.vkDestroyImage(vk.device, i, None); vk.vkFreeMemory(vk.device, x, None)
    CODE.write_text(__import__('json').dumps(P.MODULES, indent=0) + '\n')


def cover(s, ids, fill=0):
    """Which pixels a primitive covers: 1 yes, 0 no, -1 where an edge comes too close to say. And point coordinates."""
    out = np.zeros((H, W), int); x = [s.points[i] for i in ids]
    for py in range(H):
        for px in range(W):
            c = (px + Fraction(1, 2), py + Fraction(1, 2))
            if len(x) == 1:
                d = max(abs(c[0] - x[0][0]), abs(c[1] - x[0][1])); half = Fraction(1, 2) if fill else s.sizes[ids[0]] / 2; out[py, px] = -1 if abs(d - half) <= Fraction(1, 16) else int(d < half)
            elif len(x) == 2:
                (ax, ay), (bx, by) = x; dx, dy = bx - ax, by - ay
                if dx == 0 and dy == 0: out[py, px] = -1 if max(abs(c[0] - ax), abs(c[1] - ay)) <= s.width / 2 + 1 else 0; continue
                # a rectangle around the line, its ends square to it
                long = float(dx * dx + dy * dy) ** 0.5; along = float((c[0] - ax) * dx + (c[1] - ay) * dy) / long; across = abs(float((c[0] - ax) * dy - (c[1] - ay) * dx)) / long; room = min(along, long - along, float(s.width) / 2 - across)
                out[py, px] = -1 if abs(room) < 0.07 else int(room > 0)
            else:
                e = [(x[(i + 1) % 3][0] - x[i][0]) * (c[1] - x[i][1]) - (x[(i + 1) % 3][1] - x[i][1]) * (c[0] - x[i][0]) for i in range(3)]; area = (x[1][0] - x[0][0]) * (x[2][1] - x[0][1]) - (x[1][1] - x[0][1]) * (x[2][0] - x[0][0])
                if area == 0: continue
                if area < 0: e = [-v for v in e]
                out[py, px] = 0 if min(e) < 0 else 1 if min(e) > 0 else -1
    return out


def judge(got):
    bad = []
    for n, (kind, k) in enumerate(kinds()):
        s = scene(kind, k); wrong = []
        if kind == 'formats':
            for i, f in enumerate(s.formats):
                raw = got.get(n * 8 + i)
                if raw is None: wrong.append('nothing came back'); continue
                t = {'': 'f', 'u': 'I', 'i': 'i'}[s.kind]; pixels = struct.unpack('<%d%s' % (W * 8 * 4, t), raw)
                for v, want in enumerate(fetched(f, b''.join(s.data[i][0]))):
                    at = (v // 8 * W + v % 8) * 4; have = pixels[at:at + 4]
                    if any(abs(a - b) > (0 if s.kind else 2e-7 * max(1, abs(b)) + (1.5e-3 / 255 if shape(f)[0] < 2 else 0)) for a, b in zip(have, want)): wrong.append('format %d, vertex %d: %s, not %s' % (f, v, have, want)); break
        else:
            raw = got.get(n * 8); have = np.frombuffer(raw, '<f2').reshape(H, W, 4).astype(np.float64) if raw else None; want = np.zeros((H, W, 4)); known = np.ones((H, W), bool); times = s.instances * (2 if s.how == 'many' else 1); ran = np.zeros((H, W), int)
            if have is None: bad.append('scene %d: nothing came back' % n); continue
            for ids in s.primitives():
                if len(ids) != (1, 2, 2, 3, 3, 3)[s.topology]: continue
                for part in ([ids] if not s.fill or len(set(s.points[i] for i in ids)) < 3 else [(ids[j], ids[(j + 1) % 3]) for j in range(3)] if s.fill == 1 else [(i,) for i in ids]):
                  c = cover(s, part, s.fill); known &= c >= 0; on = c == 1
                  if s.fill and not (cover(s, ids) > 0).any(): known &= ~on; continue                # the chip leaves out a triangle without a pixel's center in it
                  value = [1, *s.what[ids[0]], 0]; ran += on * times
                  if s.topology == 0:
                      x, y = s.points[ids[0]]; z = s.sizes[ids[0]]; gx, gy = np.meshgrid(np.arange(W) + .5, np.arange(H) + .5); value = np.stack([np.ones((H, W)), np.full((H, W), s.what[ids[0]][0]), (gx - float(x)) / float(z) + .5, (gy - float(y)) / float(z) + .5], -1); want[on] = value[on]
                      # an uncertain edge under a later point is known again
                      known |= on
                  else: want[on] += np.array(value, float) * times
            if s.store and s.topology: want[:, 2::3] = 0
            ok = (np.abs(have - want) <= (0.02 if s.topology == 0 else 0)).all(-1) | ~known
            if not ok.all(): y, x = np.argwhere(~ok)[0]; wrong.append('%d of %d pixels, first %d,%d: %s, not %s' % ((~ok).sum(), known.sum(), x, y, have[y, x], want[y, x]))
            if s.store:
                raw = got.get(n * 8 + 7); words = np.frombuffer(raw, '<u4'); seen = words[4:4 + W * H].reshape(H, W); vertex = words[4 + W * H:]
                if s.topology:
                    if words[0] != seen.sum(): wrong.append('%d shaders counted, %d pixels' % (words[0], seen.sum()))
                    if ((seen != ran) & known).any(): y, x = np.argwhere((seen != ran) & known)[0]; wrong.append('pixel %d,%d ran %d times, not %d' % (x, y, seen[y, x], ran[y, x]))
                missing = [i for i in sorted({i for ids in s.primitives() if len(set(ids)) == len(ids) for i in ids}) if vertex[i] != i * 3 + 7]
                if missing: wrong.append('vertices %s wrote nothing' % missing)
        if wrong: bad.append('scene %d (%s %d%s): %s' % (n + FIRST, kind, k, '' if kind == 'formats' else ', %s, %s, fill %d, width %s, restart %d, store %d, instances %d' % (LIST[s.topology], s.how, s.fill, s.width, s.restart, s.store, s.instances), '; '.join(wrong[:3])))
    print('  %d scenes' % len(kinds())); return bad
