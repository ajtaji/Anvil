"""Every pair of tools/vulkan_stage_cases.py through real draws: two triangles into every attachment the pair has.

judge() rasterizes the same triangles, runs the reference on the vertices and on every pixel, and compares. Where the
chip's rounding of a corner to 1/64 of a pixel could tell, a pixel may be what the reference gives there or nearby.
RANDOM_PAIRS="COUNT SEED" draws with random fragment shaders of tools/vulkan_shader_random.py instead.
"""
import base64
import json
import math
import os
from pathlib import Path
import random
import struct
import spirv_reference as R
from vulkan_stage_cases import CASES
import vulkan_stage_check as K
import vulkan_shader_cases

MODULES = {n: base64.b64decode(s) for n, s in json.loads(Path(__file__).with_name('vulkan_stage_cases.json').read_text()).items()}
if os.environ.get('RANDOM_PAIRS'):
    import vulkan_shader_random
    CASES.clear(); MODULES = {'%s.%s' % n: m for n, m in vulkan_shader_random.pairs(*map(int, os.environ['RANDOM_PAIRS'].split())).items()}
W, H = 24, 16
FORMAT = {'rgba8': 37, 'bgra8': 44, 'rgba8ui': 41, 'rgba8i': 42, 'rg16f': 83, 'rgba16f': 97, 'r32f': 100, 'rgba32f': 109, 'rgba32ui': 107, 'rgba32i': 108, 'r8ui': 13}
BYTES = {37: 4, 44: 4, 41: 4, 42: 4, 83: 4, 97: 8, 100: 4, 109: 16, 107: 16, 108: 16, 13: 1}
WRAP = {'r': 0, 'm': 1, 'e': 2, 'b': 3}
FIRST, BASE = 2, 3                                    # the first vertex drawn and the first instance


def stores(name):
    """The bindings of a pair that are storage buffers."""
    out = set()
    for e in ('.vert', '.frag'):
        m = R.Module(MODULES[name + e])
        for g, (t, s, _) in m.globals.items():
            if s == 12 or s == 2 and 3 in m.dec.get(m.types[t][1][1], {}): out.add((m.dec[g].get(34, 0), m.dec[g].get(33, 0)))
    return out


def waves(im):
    """The same soft picture on every level: a chip may round the level it takes, but not the place."""
    for level in range(im.levels):
        w, h, d = im.size(level); out = bytearray()
        for l in range(im.slices):
            for z in range(d):
                for y in range(h):
                    for x in range(w): out += bytes(int(127.5 + 100 * math.sin(6.2832 * ((x + .5) / w + (k & 1) * (y + .5) / h + (z + .5) / d) + k * 1.7 + l)) for k in range(4))
        im.data[level][:] = out


def setup(name):
    """All a case needs: positions of six vertices in clip space, their other inputs, buffers and push constants."""
    r = random.Random('draw ' + name); m = R.Module(MODULES[name + '.vert']); types = K.kinds(m, 1); c = CASES[name]
    corner = [(-0.93, -0.9), (0.9, -0.95), (-0.88, 0.94), (0.92, -0.83), (0.96, 0.9), (-0.8, 0.97)]; tables = []
    for v in range(6):
        w = r.uniform(0.6, 2.0); x, y = corner[v]; t = {0: x * w, 1: y * w, 2: r.uniform(0.1, 0.9) * w, 3: w}; t = {k: R.bits(x) for k, x in t.items()}
        for key, how in types.items():
            if isinstance(key, int) and key > 3: t[key] = R.bits(r.uniform(-2, 2)) if how == 'f' else r.getrandbits(32)
        t.update({('b', 42, 0): FIRST + v, ('b', 43, 0): BASE}); tables.append(t)
    buffers, push = K.resources(name, [MODULES[name + '.vert'], MODULES[name + '.frag']], r)
    for x in buffers.values():
        if isinstance(x, tuple): waves(x[0])
    if len(push) >= 64: push = struct.pack('<16f', 0.98, 0.02, 0, 0, -0.01, 0.97, 0, 0, 0, 0, 0.9, 0, 0, 0, 0.05, 1) + push[64:]
    if len(push) == 20: push = push[:16] + struct.pack('<f', 5.0)            # a depth of a clear, between the planes
    return types, tables, buffers, push


def record(vk):
    back, _, mapped = vk.buffer(262144, 2); stage, _, up = vk.buffer(262144, 1 | 0x10 | 0x20 | 0x40 | 0x80); top = 0
    for n, name in enumerate(CASES):
        c = CASES[name]; types, tables, buffers, push = setup(name); vk.scene(n); formats = [FORMAT[f] for f in c['targets']]; used = 0

        def room(data):
            nonlocal used
            at = used; vk.write(up, at, data); used = at + len(data) + 255 & ~255; return at
        # vertices: every location its own numbers, four words each, the first two vertices nobody's
        locations = sorted({k >> 2 for k in types if isinstance(k, int)}); count = {l: 1 + max(k & 3 for k in types if isinstance(k, int) and k >> 2 == l) for l in locations}; stride = 16 * len(locations)
        blob = bytearray(random.Random(n).randbytes(stride * FIRST))
        for t in tables:
            for l in locations: blob += struct.pack('<4I', *(t.get(l * 4 + k, 0) for k in range(4)))
        vertices = room(blob); vk.begin(); images, layouts, sets, views = [], [], {}, {}
        for (s, b), x in sorted(buffers.items()):
            if not isinstance(x, tuple): sets.setdefault(s, []).append((b, None, None, room(x))); continue
            im, smp = x; f = FORMAT[im.fmt]; kind = {'2d': 1, 'cube': 1, '3d': 2}[im.dim]; i, m = vk.image(f, im.w, im.h, 6, d=im.d, layers=im.slices, levels=im.levels, kind=kind, flags=16 * (im.dim == 'cube')); images += [(i, m)]; vk.layout(i)
            for level in range(im.levels):
                w, h, d = im.size(level); at = room(im.data[level])
                vk.vkCmdCopyBufferToImage(vk.cmd, stage, i, 1, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, mipLevel=level, layerCount=im.slices), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=d)))
            v = vk.view(i, f, kind={'2d': 1, 'cube': 3, '3d': 2}[im.dim], levels=im.levels, layers=im.slices); views[v] = 1
            q = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo', magFilter=smp.mag == 'l', minFilter=smp.min == 'l', mipmapMode=smp.mip == 'l', addressModeU=WRAP[smp.wrap[0]], addressModeV=WRAP[smp.wrap[1]], addressModeW=WRAP[smp.wrap[2]], maxLod=15.0)); sets.setdefault(s, []).append((b, v, q, 0))
        vk.barrier()
        storage = lambda s, b: (s, b) in stores(name)
        for s in range(max(sets, default=-1) + 1):
            items = sets.get(s, []); kind = lambda b, v: 1 if v else 7 if storage(s, b) else 6
            layouts.append(vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=len(items), pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=b, descriptorType=kind(b, v), descriptorCount=1, stageFlags=17) for b, v, _, _ in items] or None)))
        layout = vk.make('vkCreatePipelineLayout', vk.S('VkPipelineLayoutCreateInfo', setLayoutCount=len(layouts), pSetLayouts=layouts or None, pushConstantRangeCount=int(bool(push)), pPushConstantRanges=[vk.S('VkPushConstantRange', stageFlags=17, size=len(push))] if push else None))
        pool = None
        if layouts:
            pool = vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', maxSets=4, poolSizeCount=3, pPoolSizes=[vk.S('VkDescriptorPoolSize', type=t, descriptorCount=8) for t in (1, 6, 7)]))
            got = [vk.new() for _ in layouts]; first = vk.room(8 * len(got))
            vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=pool, descriptorSetCount=len(layouts), pSetLayouts=layouts), type(vk.out()[1])(first)); got = [type(vk.device)(first + 8 * k) for k in range(len(got))]
            for s, items in sets.items():
                for b, v, q, at in items:
                    more = dict(pImageInfo=vk.S('VkDescriptorImageInfo', sampler=q, imageView=v, imageLayout=1)) if v else dict(pBufferInfo=vk.S('VkDescriptorBufferInfo', buffer=stage, offset=at, range=160 * 4))
                    vk.vkUpdateDescriptorSets(vk.device, 1, vk.S('VkWriteDescriptorSet', dstSet=got[s], dstBinding=b, descriptorCount=1, descriptorType=1 if v else 7 if storage(s, b) else 6, **more), 0, None)
        depth = c.get('depth'); every = formats + ([126] if depth else [])
        targets = [vk.image(f, W, H, 1 | (32 if f == 126 else 16)) for f in every]; tviews = [vk.view(i, f, aspect=2 if f == 126 else 1) for (i, _), f in zip(targets, every)]
        rp = vk.make('vkCreateRenderPass', vk.S('VkRenderPassCreateInfo', attachmentCount=len(every), pAttachments=[vk.S('VkAttachmentDescription', format=f, samples=1, loadOp=1, storeOp=0, stencilLoadOp=2, stencilStoreOp=1, finalLayout=1) for f in every] or None, subpassCount=1,
                     pSubpasses=vk.S('VkSubpassDescription', colorAttachmentCount=len(formats), pColorAttachments=[vk.S('VkAttachmentReference', attachment=k, layout=1) for k in range(len(formats))] or None, pDepthStencilAttachment=vk.S('VkAttachmentReference', attachment=len(formats), layout=1) if depth else None)))
        fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=len(every), pAttachments=tviews or None, width=W, height=H, layers=1)); mods = [vk.shader(MODULES[name + e]) for e in ('.vert', '.frag')]
        pipe = vk.new(); kinds = {l: any(types.get(l * 4 + k) == 'i' for k in range(4)) for l in locations}
        vk.vkCreateGraphicsPipelines(vk.device, None, 1, vk.S('VkGraphicsPipelineCreateInfo', stageCount=2, pStages=[vk.S('VkPipelineShaderStageCreateInfo', stage=s, module=x, pName='main') for s, x in zip((1, 16), mods)],
            pVertexInputState=vk.S('VkPipelineVertexInputStateCreateInfo', vertexBindingDescriptionCount=1, pVertexBindingDescriptions=[vk.S('VkVertexInputBindingDescription', binding=0, stride=stride)], vertexAttributeDescriptionCount=len(locations),
                pVertexAttributeDescriptions=[vk.S('VkVertexInputAttributeDescription', location=l, format=(98 if kinds[l] else 100) + (0, 0, 3, 6, 9)[count[l]], offset=16 * k) for k, l in enumerate(locations)]),
            pInputAssemblyState=vk.S('VkPipelineInputAssemblyStateCreateInfo', topology=3), pViewportState=vk.S('VkPipelineViewportStateCreateInfo', viewportCount=1, pViewports=vk.S('VkViewport', width=float(W), height=float(H), maxDepth=1.0), scissorCount=1, pScissors=vk.S('VkRect2D', extent=vk.S('VkExtent2D', width=W, height=H))),
            pRasterizationState=vk.S('VkPipelineRasterizationStateCreateInfo', lineWidth=1.0), pMultisampleState=vk.S('VkPipelineMultisampleStateCreateInfo', rasterizationSamples=1),
            pDepthStencilState=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=7) if depth else None,
            pColorBlendState=vk.S('VkPipelineColorBlendStateCreateInfo', attachmentCount=len(formats), pAttachments=[vk.S('VkPipelineColorBlendAttachmentState', colorWriteMask=15) for _ in formats] or None), layout=layout, renderPass=rp), None, type(vk.out()[1])(pipe.at))
        vk.vkCmdBeginRenderPass(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=vk.S('VkRect2D', extent=vk.S('VkExtent2D', width=W, height=H)), clearValueCount=len(every), pClearValues=struct.pack('<4I', *[0] * 4) * max(1, len(every))), 0)
        vk.vkCmdBindPipeline(vk.cmd, 0, pipe); vk.vkCmdBindVertexBuffers(vk.cmd, 0, 1, [stage], struct.pack('<Q', vertices))
        if layouts: vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, len(got), got, 0, None)
        if push: vk.vkCmdPushConstants(vk.cmd, layout, 17, 0, len(push), push)
        vk.vkCmdDraw(vk.cmd, 6, 1, FIRST, BASE); vk.vkCmdEndRenderPass(vk.cmd); vk.barrier(); at = 0
        for k, (f, (i, _)) in enumerate(zip(every, targets)):
            size = W * H * BYTES.get(f, 4); vk.wipe(mapped, at, 0xEE, size)
            vk.vkCmdCopyImageToBuffer(vk.cmd, i, 1, back, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=2 if f == 126 else 1, layerCount=1), imageExtent=vk.S('VkExtent3D', width=W, height=H, depth=1))); at += size
        vk.submit(); at = 0
        for k, f in enumerate(every): vk.save(mapped, at, W * H * BYTES.get(f, 4), n * 8 + k); at += W * H * BYTES.get(f, 4)
        vk.vkDestroyPipeline(vk.device, pipe, None); vk.vkDestroyFramebuffer(vk.device, fb, None); vk.vkDestroyRenderPass(vk.device, rp, None)
        for x in mods: vk.vkDestroyShaderModule(vk.device, x, None)
        for v in tviews + list(views): vk.vkDestroyImageView(vk.device, v, None)
        for i, m in targets + images: vk.vkDestroyImage(vk.device, i, None); vk.vkFreeMemory(vk.device, m, None)
        if pool: vk.vkDestroyDescriptorPool(vk.device, pool, None)
        vk.vkDestroyPipelineLayout(vk.device, layout, None)
        for l in layouts: vk.vkDestroyDescriptorSetLayout(vk.device, l, None)
        for items in sets.values():
            for _, v, q, _ in items:
                if q: vk.vkDestroySampler(vk.device, q, None)


def texel(raw, at, fmt):
    """A stored texel as four 32-bit words the way the shader wrote them."""
    if fmt in ('rgba32f', 'rgba32ui', 'rgba32i'): return struct.unpack_from('<4I', raw, at * 16)
    if fmt == 'rgba16f': return [R.bits(R.unhalf(x)) for x in struct.unpack_from('<4H', raw, at * 8)]
    if fmt == 'rg16f': return [R.bits(R.unhalf(x)) for x in struct.unpack_from('<2H', raw, at * 4)]
    if fmt == 'rgba8ui': return raw[at * 4:at * 4 + 4]
    x = [R.bits(v / 255) for v in raw[at * 4:at * 4 + 4]]; return [x[2], x[1], x[0], x[3]] if fmt == 'bgra8' else x


def judge(got):
    bad = []
    for n, name in enumerate(CASES):
        c = CASES[name]; types, tables, buffers, push = setup(name); vm, fm = R.Module(MODULES[name + '.vert']), R.Module(MODULES[name + '.frag']); wants = K.kinds(fm, 1); outs = K.kinds(fm, 3)
        V = R.stage(MODULES[name + '.vert'], tables, buffers, push, model=0); how = {}
        for g, (t, s, _) in fm.globals.items():
            if s != 1: continue
            d = fm.dec.get(g, {}); keys = []

            def flat(x): [flat(y) for y in x] if isinstance(x, list) else keys.append(x)
            flat(R.interface(fm, g, fm.types[t][1][1]))
            for key in keys: how[key] = 'flat' if 14 in d else 'line' if 13 in d else 'smooth'
        missing = [k for k in range(len(c['targets'])) if n * 8 + k not in got]
        if missing: bad.append('%s: attachment %s never came back' % (name, missing)); continue
        P = []
        for v in V:
            x, y, z, w = (R.f32(v['b', 0, k]) for k in range(4)); P.append((round(math.floor(x / w * W * 128) / 4) / 64 + W / 2, round(math.floor(y / w * H * 128) / 4) / 64 + H / 2, z / w, 1 / w))
        wrong, seen = [], 0
        def inside(t, px, py):
            a, b, q = (P[t * 3 + k] for k in range(3)); e = lambda u, v: (v[0] - u[0]) * (py - u[1]) - (v[1] - u[1]) * (px - u[0]); area = e(a, b) * 0 + (b[0] - a[0]) * (q[1] - a[1]) - (b[1] - a[1]) * (q[0] - a[0])
            l = [e(b, q) / area, e(q, a) / area, e(a, b) / area]; long = max(abs(b[0] - a[0]) + abs(b[1] - a[1]), abs(q[0] - a[0]) + abs(q[1] - a[1])); return l, area, long
        for qy in range(0, H, 2):
            for qx in range(0, W, 2):
                for t in (0, 1):
                    pixels = [(qx + (k & 1), qy + (k >> 1)) for k in range(4)]; bary = [inside(t, x + .5, y + .5) for x, y in pixels]; edge = [min(l[0]) for l in bary]
                    if max(edge) < 0: continue
                    runs = []
                    for dx, dy in ((0, 0), (.03, 0), (-.03, 0), (0, .03), (0, -.03)):
                        lanes = []
                        for x, y in pixels:
                            l, area, _ = inside(t, x + .5 + dx, y + .5 + dy); vs = range(t * 3, t * 3 + 3); w = sum(l[k] * P[v][3] for k, v in enumerate(vs)); z = sum(l[k] * P[v][2] for k, v in enumerate(vs)); one = {}
                            for key, kind in how.items():
                                if not isinstance(key, int): continue
                                a = [V[v].get(key, 0) for v in vs]
                                if kind == 'flat': one[key] = a[0]; continue
                                f = [R.f32(q) for q in a]; one[key] = R.bits(sum(l[k] * f[k] for k in range(3)) if kind == 'line' else sum(l[k] * f[k] * P[v][3] for k, v in enumerate(vs)) / w)
                            one.update({('b', 15, 0): R.bits(x + .5), ('b', 15, 1): R.bits(y + .5), ('b', 15, 2): R.bits(z), ('b', 15, 3): R.bits(w), ('b', 17, 0): area < 0, ('b', 20, 0): 1}); lanes.append(one)
                        runs.append(R.stage(MODULES[name + '.frag'], lanes, buffers, push, model=4))
                    for k, (x, y) in enumerate(pixels):
                        if edge[k] < 0.02: continue                       # too near an edge to say who owns it
                        seen += 1; states = {bool(q[k].get('killed') or ('b', 20, 0) in q[k] and not q[k]['b', 20, 0] & 1) for q in runs}
                        if len(states) > 1: continue
                        for rt, fmt in enumerate(c['targets']):
                            raw = got[n * 8 + rt]; have = texel(raw, y * W + x, fmt)
                            if states == {True}:
                                if any(raw[(y * W + x) * BYTES[FORMAT[fmt]]:][:BYTES[FORMAT[fmt]]]): wrong.append('pixel %d,%d of %d should have been dropped' % (x, y, rt))
                                continue
                            for j in range(len(have)):
                                key = rt * 4 + j
                                if key not in outs: continue
                                if outs[key] == 'i':
                                    if all(q[k][key] != have[j] for q in runs): wrong.append('pixel %d,%d color %d.%d is %x, not %x' % (x, y, rt, j, have[j], runs[0][k][key]))
                                    continue
                                f = [R.f32(q[k][key]) for q in runs]; g = R.f32(have[j])
                                if fmt in ('rgba8', 'bgra8'): f = [min(1.0, max(0.0, q)) for q in f]
                                slack = 1e-3 * (1 + abs(f[0])) + 1.5 * (max(f) - min(f)) + c.get('absolute', 0) + (0.006 if BYTES[FORMAT[fmt]] < 9 else 0)
                                if not abs(g - f[0]) <= slack: wrong.append('pixel %d,%d color %d.%d is %.5g, not %.5g (within %.2g)' % (x, y, rt, j, g, f[0], slack))
                        if c.get('depth'):
                            g = struct.unpack_from('<f', got[n * 8 + len(c['targets'])], (y * W + x) * 4)[0]; f = [R.f32(q[k].get(('b', 22, 0), 0)) for q in runs]
                            if not abs(g - f[0]) <= 1e-3 + 1.5 * (max(f) - min(f)): wrong.append('pixel %d,%d depth is %.5g, not %.5g' % (x, y, g, f[0]))
        if wrong: bad.append('%s: %d of %d pixels; %s' % (name, len(wrong), seen, '; '.join(wrong[:3])))
        else: print('  %s: %d pixels as the reference has them' % (name, seen))
    return bad
