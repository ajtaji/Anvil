"""What Vulkan 1.1, 1.2 and 1.3 added, function by function: every test records the calls and says what has to be in
memory afterwards, computed here. The random render passes run through the newer calls with NEWER=1, in their own suite."""
import base64
import json
import math
import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile
from vulkan_replay import TYPES, At, Handle, Replay

ONLY = os.environ.get('ONLY', ''); CODE = Path(__file__).with_suffix('.json'); MODULES = json.loads(CODE.read_text()) if CODE.exists() else {}
HEAD = '#version 460\n'; ALL = 0x10000; READ, WRITE = 0x8000, 0x10000; INLINE = 1000138000; WAITING = 1000207000; ROOM = 4 << 20; NOTES = '// with all a debugger wants\n'
CHECKS, TESTS = {}, []


def module(source, stage, env='vulkan1.3'):
    name = stage + ' ' + env + ' ' + source
    if name not in MODULES:
        sdk = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'
        with tempfile.TemporaryDirectory() as tmp:
            src, spv = Path(tmp) / ('a.' + stage), Path(tmp) / 'a.spv'; src.write_text(source)
            for tool, args in (('glslangValidator', ['-V', '--target-env', env, '-gVS' if NOTES in source else '-g0', '-o', str(spv), str(src)]), ('spirv-val', ['--target-env', env, '--scalar-block-layout', str(spv)])):
                r = subprocess.run([str(sdk / tool), *args], capture_output=True, text=True); assert r.returncode == 0, (source, r.stdout, r.stderr)
            MODULES[name] = base64.b64encode(spv.read_bytes()).decode()
    return base64.b64decode(MODULES[name])


def words(raw, kind='I'): return struct.unpack('<%d%s' % (len(raw) // 4, kind), raw)
def pack(values, kind='I'): return struct.pack('<%d%s' % (len(values), kind), *values)
def bits(x): return struct.unpack('<I', struct.pack('<f', x))[0]


def same(want):
    want = want if isinstance(want, bytes) else pack([w & 0xFFFFFFFF for w in want])

    def look(raw):
        a, b = words(raw), words(want); wrong = [k for k in range(len(b)) if a[k] != b[k]]
        if wrong: return '%d of %d words are wrong, the first at %d: %#x, not %#x' % (len(wrong), len(b), wrong[0], a[wrong[0]], b[wrong[0]])
    return look


def values(name, raw):
    out = {}
    for field, kind, count, at in TYPES.fields(name)[0]:
        if kind in TYPES.SIZE: v = struct.unpack_from('<%d%s' % (count, {'l': 'I', 'i': 'Q', 'q': 'Q', 'f': 'f', 'a': 'B', 'b': 'B'}[kind]), raw, at); out[field] = v if count > 1 else v[0]
        elif kind != '*' and count == 1: out[field] = values(kind, raw[at:])
    return out


class Bench:
    """One buffer all tests share, what is to be fetched after a submission, and short ways to pipelines."""
    def __init__(self, vk):
        self.vk = vk; self.used = 0; self.wanted = []; self.shaders = {}; self.test = ''
        usage = 0x1 | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x80 | 0x100 | 0x20000
        self.mem = vk.make('vkCreateBuffer', vk.S('VkBufferCreateInfo', size=ROOM, usage=usage)); self.memory = vk.make('vkAllocateMemory', vk.S('VkMemoryAllocateInfo', pNext=vk.S('VkMemoryAllocateFlagsInfo', flags=2), allocationSize=ROOM, memoryTypeIndex=0))
        vk.vkBindBufferMemory2(vk.device, 1, vk.S('VkBindBufferMemoryInfo', buffer=self.mem, memory=self.memory, memoryOffset=0)); self.up = vk.new(); vk.vkMapMemory(vk.device, self.memory, 0, ROOM, 0, vk.out(self.up)[1])

    def room(self, data, align=256):
        """A place in the buffer: for these bytes, or for so many that are all 0xEE."""
        at = (self.used + align - 1) & -align; size = data if isinstance(data, int) else len(data); self.used = at + size; assert self.used <= ROOM, 'the buffer is full'
        if isinstance(data, int): self.vk.wipe(self.up, at, 0xEE, (size + 3) & ~3)
        elif size: self.vk.write(self.up, at, data)
        return at

    def expect(self, what, at, size, check): self.wanted.append((what, at, (size + 3) & ~3, check))

    def said(self, what, at, size, check):
        """The same for something a call answered into the block."""
        tag = len(CHECKS); CHECKS[tag] = ('%s: %s' % (self.test, what), check); self.vk.keep(at, (size + 3) & ~3, tag)

    def answer(self, what, name, *args, want=0):
        h = self.vk.new(); getattr(self.vk, name)(*args, answer=h); self.said(what, h.at, 4, lambda raw: None if words(raw)[0] == want & 0xFFFFFFFF else 'the answer is %d, not %d' % (struct.unpack('<i', raw)[0], want))

    def fetch(self):
        for what, at, size, check in self.wanted: tag = len(CHECKS); CHECKS[tag] = ('%s: %s' % (self.test, what), check); self.vk.save(self.up, at, size, tag)
        self.wanted = []

    def run(self): self.vk.submit(); self.fetch()

    def shader(self, source, stage, env='vulkan1.3'):
        key = source, stage, env
        if key not in self.shaders: self.shaders[key] = self.vk.shader(module(source, stage, env))
        return self.shaders[key]

    def commands(self, n, level=0):
        at = self.vk.room(8 * n); self.vk.vkAllocateCommandBuffers(self.vk.device, self.vk.S('VkCommandBufferAllocateInfo', commandPool=self.vk.pool, level=level, commandBufferCount=n), At(at)); return [Handle(at + 8 * k) for k in range(n)]

    def set_layout(self, binds, stages):
        vk = self.vk; return vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=len(binds), pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=b, descriptorType=t, descriptorCount=len(what) if t == INLINE else 1, stageFlags=stages) for b, t, what in binds] or None))

    def sets(self, layout, binds, n=1):
        vk = self.vk; kinds = sorted({t for _, t, _ in binds}); count = lambda t: sum(len(w) if t == INLINE else 1 for _, u, w in binds if u == t) * n; blocks = sum(t == INLINE for _, t, _ in binds) * n
        dp = vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', pNext=vk.S('VkDescriptorPoolInlineUniformBlockCreateInfo', maxInlineUniformBlockBindings=blocks) if blocks else None, maxSets=n, poolSizeCount=len(kinds), pPoolSizes=[vk.S('VkDescriptorPoolSize', type=t, descriptorCount=count(t)) for t in kinds]))
        at = vk.room(8 * n); vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=dp, descriptorSetCount=n, pSetLayouts=[layout] * n), At(at)); return [Handle(at + 8 * k) for k in range(n)]

    def write(self, dset, binds):
        vk = self.vk
        for b, t, what in binds:
            if what is None: continue
            info = dict(descriptorCount=1)
            if t == INLINE: info = dict(descriptorCount=len(what), pNext=vk.S('VkWriteDescriptorSetInlineUniformBlock', dataSize=len(what), pData=what))
            elif t in (6, 7): info['pBufferInfo'] = vk.S('VkDescriptorBufferInfo', buffer=self.mem, offset=what[0], range=what[1])
            else: sampler, view, layout = (*what, 1)[:3] if isinstance(what, tuple) else (None, what, 1); info['pImageInfo'] = vk.S('VkDescriptorImageInfo', sampler=sampler, imageView=view, imageLayout=layout)
            vk.vkUpdateDescriptorSets(vk.device, 1, vk.S('VkWriteDescriptorSet', dstSet=dset, dstBinding=b, descriptorType=t, **info), 0, None)

    def layout(self, set_layouts, stages=32, push=0):
        vk = self.vk; return vk.make('vkCreatePipelineLayout', vk.S('VkPipelineLayoutCreateInfo', setLayoutCount=len(set_layouts), pSetLayouts=set_layouts or None, pushConstantRangeCount=int(push > 0), pPushConstantRanges=[vk.S('VkPushConstantRange', stageFlags=stages, size=push)] if push else None))

    def program(self, source, layout, spec=None, flags=0, stage=None, env='vulkan1.3', stage_flags=0):
        vk = self.vk; special = vk.S('VkSpecializationInfo', mapEntryCount=len(spec), pMapEntries=[vk.S('VkSpecializationMapEntry', constantID=c, offset=4 * k, size=4) for k, c in enumerate(spec)], dataSize=4 * len(spec), pData=pack(list(spec.values()))) if spec else None; p = vk.new()
        vk.vkCreateComputePipelines(vk.device, None, 1, vk.S('VkComputePipelineCreateInfo', flags=flags, stage=vk.S('VkPipelineShaderStageCreateInfo', pNext=stage, flags=stage_flags, stage=32, module=self.shader(source, 'comp', env), pName='main', pSpecializationInfo=special), layout=layout), None, vk.out(p)[1]); return p

    def compute(self, source, binds, groups=(1, 1, 1), push=None, **more):
        """A dispatch of a new program with new descriptors, into the open command buffer."""
        vk = self.vk; sl = self.set_layout(binds, 32); size = 0 if push is None else 16 if isinstance(push, At) else len(push); layout = self.layout([sl], 32, size); p = self.program(source, layout, **more); dset = self.sets(sl, binds)[0]; self.write(dset, binds)
        vk.vkCmdBindPipeline(vk.cmd, 1, p); vk.vkCmdBindDescriptorSets(vk.cmd, 1, layout, 0, 1, [dset], 0, None)
        if size: vk.vkCmdPushConstants(vk.cmd, layout, 32, 0, size, push)
        if groups: vk.vkCmdDispatch(vk.cmd, *groups); self.barrier()
        return p, layout, dset

    def barrier(self, *images):
        """Everything before it is done and seen; images are (image, aspect, before, after)."""
        vk = self.vk; where = lambda aspect: vk.S('VkImageSubresourceRange', aspectMask=aspect, levelCount=-1, layerCount=-1)
        vk.vkCmdPipelineBarrier2(vk.cmd, vk.S('VkDependencyInfo', memoryBarrierCount=1, pMemoryBarriers=vk.S('VkMemoryBarrier2', srcStageMask=ALL, srcAccessMask=WRITE, dstStageMask=ALL, dstAccessMask=READ | WRITE), imageMemoryBarrierCount=len(images),
                                                             pImageMemoryBarriers=[vk.S('VkImageMemoryBarrier2', srcStageMask=ALL, srcAccessMask=WRITE, dstStageMask=ALL, dstAccessMask=READ | WRITE, oldLayout=a, newLayout=b, srcQueueFamilyIndex=-1, dstQueueFamilyIndex=-1, image=i, subresourceRange=where(asp)) for i, asp, a, b in images] or None))

    def out(self, image, w, h, size, layers=1, what='image', check=None, aspect=1, depth=1, layout=1):
        """An image's texels into the report, by the second kind of copy."""
        vk = self.vk; n = w * h * layers * depth * size; at = self.room(n)
        vk.vkCmdCopyImageToBuffer2(vk.cmd, vk.S('VkCopyImageToBufferInfo2', srcImage=image, srcImageLayout=layout, dstBuffer=self.mem, regionCount=1, pRegions=vk.S('VkBufferImageCopy2', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=aspect, layerCount=layers), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=depth)))); self.expect(what, at, n, check)

    def fill(self, image, w, h, data, layers=1):
        vk = self.vk; vk.vkCmdCopyBufferToImage2(vk.cmd, vk.S('VkCopyBufferToImageInfo2', srcBuffer=self.mem, dstImage=image, dstImageLayout=1, regionCount=1, pRegions=vk.S('VkBufferImageCopy2', bufferOffset=self.room(data), imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, layerCount=layers), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=1)))); self.barrier()

    def pipeline(self, vs, fs, w, h, formats=(98,), layout=None, views=0, depth=0, stencil=0, samples=1, topology=3, dynamic=(), viewport=None, render_pass=None, subpass=0, flags=0, more=None, **parts):
        vk = self.vk; stages = [vk.S('VkPipelineShaderStageCreateInfo', stage=1, module=self.shader(vs, 'vert'), pName='main')] + ([vk.S('VkPipelineShaderStageCreateInfo', stage=16, module=self.shader(fs, 'frag'), pName='main')] if fs else []); layout = layout or self.layout([]); p = vk.new()
        x, y, pw, ph = viewport or (0, 0, w, h); there = vk.S('VkPipelineRenderingCreateInfo', pNext=more, viewMask=views, colorAttachmentCount=len(formats), pColorAttachmentFormats=list(formats) or None, depthAttachmentFormat=depth, stencilAttachmentFormat=stencil) if render_pass is None else more
        vk.vkCreateGraphicsPipelines(vk.device, None, 1, vk.S('VkGraphicsPipelineCreateInfo', pNext=there, flags=flags, stageCount=len(stages), pStages=stages, pVertexInputState=vk.S('VkPipelineVertexInputStateCreateInfo'), pInputAssemblyState=vk.S('VkPipelineInputAssemblyStateCreateInfo', topology=topology),
            pViewportState=vk.S('VkPipelineViewportStateCreateInfo', viewportCount=1, pViewports=vk.S('VkViewport', x=float(x), y=float(y), width=float(pw), height=float(ph), maxDepth=1.0), scissorCount=1, pScissors=self.rect(0, 0, w, h)), pRasterizationState=vk.S('VkPipelineRasterizationStateCreateInfo', lineWidth=1.0, **parts.get('raster', {})),
            pMultisampleState=vk.S('VkPipelineMultisampleStateCreateInfo', rasterizationSamples=samples, **parts.get('coverage', {})), pDepthStencilState=parts.get('deep'), pColorBlendState=vk.S('VkPipelineColorBlendStateCreateInfo', attachmentCount=len(formats), pAttachments=[vk.S('VkPipelineColorBlendAttachmentState', colorWriteMask=15) for _ in formats] or None),
            pDynamicState=vk.S('VkPipelineDynamicStateCreateInfo', dynamicStateCount=len(dynamic), pDynamicStates=list(dynamic)) if dynamic else None, layout=layout, renderPass=render_pass, subpass=subpass), None, vk.out(p)[1]); return p

    def rect(self, x, y, w, h): vk = self.vk; return vk.S('VkRect2D', offset=vk.S('VkOffset2D', x=x, y=y), extent=vk.S('VkExtent2D', width=w, height=h))

    def attachment(self, view, load=0, store=0, clear=(0, 0, 0, 0), layout=1, **more): return self.vk.S('VkRenderingAttachmentInfo', imageView=view, imageLayout=layout, loadOp=load, storeOp=store, clearValue=struct.pack('<4I', *(c & 0xFFFFFFFF for c in clear)), **more)

    def begin_rendering(self, w, h, colors, layers=1, views=0, flags=0, cmd=None, area=None, depth=None, stencil=None):
        vk = self.vk; vk.vkCmdBeginRendering(cmd or vk.cmd, vk.S('VkRenderingInfo', flags=flags, renderArea=area or self.rect(0, 0, w, h), layerCount=layers, viewMask=views, colorAttachmentCount=len(colors), pColorAttachments=colors or None, pDepthAttachment=depth, pStencilAttachment=stencil))


def test(f): TESTS.append(f); return f


# --- what the device says --------------------------------------------------------------------------------------------------------
NEEDED = {11: 'multiview', 12: 'uniformBufferStandardLayout shaderSubgroupExtendedTypes imagelessFramebuffer hostQueryReset timelineSemaphore separateDepthStencilLayouts bufferDeviceAddress vulkanMemoryModel vulkanMemoryModelDeviceScope subgroupBroadcastDynamicId',
          13: 'robustImageAccess inlineUniformBlock pipelineCreationCacheControl privateData shaderDemoteToHelperInvocation shaderTerminateInvocation subgroupSizeControl computeFullSubgroups synchronization2 shaderZeroInitializeWorkgroupMemory dynamicRendering shaderIntegerDotProduct maintenance4'}
OTHERS = {'VkPhysicalDeviceMultiviewFeatures': 'multiview', 'VkPhysicalDeviceTimelineSemaphoreFeatures': 'timelineSemaphore', 'VkPhysicalDeviceDynamicRenderingFeatures': 'dynamicRendering', 'VkPhysicalDeviceSynchronization2Features': 'synchronization2',
          'VkPhysicalDeviceInlineUniformBlockFeatures': 'inlineUniformBlock', 'VkPhysicalDeviceBufferDeviceAddressFeatures': 'bufferDeviceAddress', 'VkPhysicalDevicePrivateDataFeatures': 'privateData', 'VkPhysicalDeviceMaintenance4Features': 'maintenance4'}


def chain(b, names):
    """Structures to be filled in, one behind the other; the place of each."""
    vk = b.vk; places = {}; last = None
    for name in reversed(names):
        kind = getattr(vk, 'VK_STRUCTURE_TYPE_' + {'11': 'PHYSICAL_DEVICE_VULKAN_1_1_', '12': 'PHYSICAL_DEVICE_VULKAN_1_2_', '13': 'PHYSICAL_DEVICE_VULKAN_1_3_'}[name[22:24]] + name[24:].upper()) if name.startswith('VkPhysicalDeviceVulkan1') else None
        at = vk.pointer(vk.S(name, pNext=last, **({'sType': kind} if kind else {}))); last = At(at); places[name] = at
    return last, places


@test
def features(b):
    vk = b.vk; names = ['VkPhysicalDeviceFeatures2'] + ['VkPhysicalDeviceVulkan1%dFeatures' % k for k in (1, 2, 3)] + list(OTHERS); first, places = chain(b, names); vk.vkGetPhysicalDeviceFeatures2(vk.physical, first)
    for k, wanted in NEEDED.items():
        name = 'VkPhysicalDeviceVulkan%dFeatures' % k
        def look(raw, name=name, wanted=wanted):
            v = values(name, raw); print('  %s: %s' % (name[16:], ', '.join(f for f, x in v.items() if x and f != 'sType'))); lacks = [f for f in wanted.split() if not v[f]]; return 'lacks ' + ', '.join(lacks) if lacks else None
        b.said(name, places[name], TYPES.fields(name)[1], look)
    for name, field in OTHERS.items(): b.said(name, places[name], TYPES.fields(name)[1], lambda raw, n=name, f=field: None if values(n, raw)[f] else 'lacks ' + f)
    # a device made with exactly these, its queue, and one made with something the device has not
    ask = lambda f: vk.S('VkDeviceCreateInfo', pNext=f, queueCreateInfoCount=1, pQueueCreateInfos=vk.S('VkDeviceQueueCreateInfo', queueCount=1, pQueuePriorities=[1.0]))
    d, q = vk.new(), vk.new(); vk.vkCreateDevice(vk.physical, ask(first), None, vk.out(d)[1]); vk.vkGetDeviceQueue2(d, vk.S('VkDeviceQueueInfo2'), vk.out(q)[1]); b.said('the second device has a queue', q.at, 8, lambda raw: None if any(raw) else 'no queue'); vk.vkDestroyDevice(d, None)
    b.answer('a feature the device lacks', 'vkCreateDevice', vk.physical, ask(vk.S('VkPhysicalDeviceVulkan12Features', sType=vk.VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, shaderInt8=1)), None, vk.out(vk.new())[1], want=-8)


LIMITS = {11: dict(maxMultiviewViewCount=6, maxMultiviewInstanceIndex=(1 << 27) - 1, maxPerSetDescriptors=1024, maxMemoryAllocationSize=1 << 30), 12: dict(maxTimelineSemaphoreValueDifference=(1 << 31) - 1, framebufferIntegerColorSampleCounts=1),
          13: dict(maxInlineUniformBlockSize=256, maxPerStageDescriptorInlineUniformBlocks=4, maxPerStageDescriptorUpdateAfterBindInlineUniformBlocks=4, maxDescriptorSetInlineUniformBlocks=4, maxDescriptorSetUpdateAfterBindInlineUniformBlocks=4, maxInlineUniformTotalSize=256, maxBufferSize=1 << 30, minSubgroupSize=1, maxSubgroupSize=1, maxComputeWorkgroupSubgroups=1)}


@test
def properties(b):
    vk = b.vk; names = ['VkPhysicalDeviceProperties2'] + ['VkPhysicalDeviceVulkan1%dProperties' % k for k in (1, 2, 3)]; first, places = chain(b, names); vk.vkGetPhysicalDeviceProperties2(vk.physical, first); old = vk.room(TYPES.fields('VkPhysicalDeviceProperties')[1]); vk.vkGetPhysicalDeviceProperties(vk.physical, At(old))
    for k, least in LIMITS.items():
        name = 'VkPhysicalDeviceVulkan%dProperties' % k; b.said(name, places[name], TYPES.fields(name)[1], lambda raw, n=name, least=least: ', '.join('%s is %d' % (f, values(n, raw)[f]) for f, v in least.items() if values(n, raw)[f] < v) or None)
    n = TYPES.fields('VkPhysicalDeviceProperties')[1]; one = []
    b.said('the old structure', old, n, lambda raw: one.append(raw)); b.said('the old structure in the new one', places[names[0]] + 16, n, lambda raw: None if raw == one[0] else 'differs')
    b.said('subgroups', places['VkPhysicalDeviceVulkan11Properties'], TYPES.fields('VkPhysicalDeviceVulkan11Properties')[1], lambda raw: None if values('VkPhysicalDeviceVulkan11Properties', raw)['subgroupSupportedStages'] & 32 and values('VkPhysicalDeviceVulkan11Properties', raw)['subgroupSupportedOperations'] & 1 else 'no basic operations in compute shaders')
    for f in (37, 98, 129):
        first, places = chain(b, ['VkFormatProperties2', 'VkFormatProperties3']); vk.vkGetPhysicalDeviceFormatProperties2(vk.physical, f, first); old = vk.room(16); vk.vkGetPhysicalDeviceFormatProperties(vk.physical, f, At(old)); two = []
        b.said('format %d' % f, old, 12, lambda raw, two=two: two.append(raw)); b.said('format %d in 64 bits' % f, places['VkFormatProperties3'] + 16, 24, lambda raw, two=two: None if all((x & 0xFFFFFFFF) & y == y for x, y in zip(struct.unpack('<3Q', raw), words(two[0]))) else 'lacks what the 32 bits have')
    n = vk.put(pack([1])); first, places = chain(b, ['VkPhysicalDeviceMemoryProperties2']); vk.vkGetPhysicalDeviceMemoryProperties2(vk.physical, first); group, at = chain(b, ['VkPhysicalDeviceGroupProperties']); vk.vkEnumeratePhysicalDeviceGroups(vk.instance, At(n), group); b.said('one device a group', at['VkPhysicalDeviceGroupProperties'] + 16, 4, same([1]))
    n = vk.put(pack([9])); vk.vkGetPhysicalDeviceToolProperties(vk.physical, At(n), None); b.said('no tools', n, 4, same([0])); v = vk.room(4); vk.vkEnumerateInstanceVersion(At(v)); b.said('version', v, 4, lambda raw: None if words(raw)[0] >= 1 << 22 | 3 << 12 else 'is %#x' % words(raw))


# --- memory, copies, descriptors ---------------------------------------------------------------------------------------------------
@test
def memory(b):
    vk = b.vk; info = vk.S('VkBufferCreateInfo', size=5000, usage=3); x = vk.make('vkCreateBuffer', info); first, places = chain(b, ['VkMemoryRequirements2', 'VkMemoryDedicatedRequirements']); vk.vkGetBufferMemoryRequirements2(vk.device, vk.S('VkBufferMemoryRequirementsInfo2', buffer=x), first)
    second, there = chain(b, ['VkMemoryRequirements2']); vk.vkGetDeviceBufferMemoryRequirements(vk.device, vk.S('VkDeviceBufferMemoryRequirements', pCreateInfo=info), second); one = []
    b.said('a buffer', places['VkMemoryRequirements2'] + 16, 20, lambda raw: one.append(raw) if struct.unpack_from('<Q', raw)[0] >= 5000 else 'too small'); b.said('one not made yet', there['VkMemoryRequirements2'] + 16, 20, lambda raw: None if raw == one[0] else 'needs something else')
    info = vk.S('VkImageCreateInfo', imageType=1, format=37, extent=vk.S('VkExtent3D', width=70, height=40, depth=1), mipLevels=3, arrayLayers=2, samples=1, usage=7); i = vk.make('vkCreateImage', info); first, places = chain(b, ['VkMemoryRequirements2', 'VkMemoryDedicatedRequirements']); two = []
    vk.vkGetImageMemoryRequirements2(vk.device, vk.S('VkImageMemoryRequirementsInfo2', image=i), first); second, there = chain(b, ['VkMemoryRequirements2']); vk.vkGetDeviceImageMemoryRequirements(vk.device, vk.S('VkDeviceImageMemoryRequirements', pCreateInfo=info), second)
    b.said('an image', places['VkMemoryRequirements2'] + 16, 20, lambda raw: two.append(raw)); b.said('one not made yet', there['VkMemoryRequirements2'] + 16, 20, lambda raw: None if raw == two[0] else 'needs something else')
    both = [vk.make('vkAllocateMemory', vk.S('VkMemoryAllocateInfo', pNext=vk.S('VkMemoryDedicatedAllocateInfo', **own), allocationSize=n, memoryTypeIndex=0)) for own, n in ((dict(buffer=x), 8192), (dict(image=i), 131072))]
    vk.vkBindBufferMemory2(vk.device, 1, vk.S('VkBindBufferMemoryInfo', buffer=x, memory=both[0])); vk.vkBindImageMemory2(vk.device, 1, vk.S('VkBindImageMemoryInfo', image=i, memory=both[1])); vk.vkDestroyBuffer(vk.device, x, None); vk.vkDestroyImage(vk.device, i, None)
    for m in both: vk.vkFreeMemory(vk.device, m, None)
    vk.vkTrimCommandPool(vk.device, vk.pool, 0)


@test
def copies(b):
    vk = b.vk; r = random.Random(1); data = r.randbytes(24 * 16 * 4); a, _ = vk.image(37, 24, 16, 3); c, _ = vk.image(37, 24, 16, 3); d, _ = vk.image(37, 12, 8, 3); m, _ = vk.image(37, 24, 16, 0x13, samples=4); z = lambda: vk.S('VkImageSubresourceLayers', aspectMask=1, layerCount=1)
    corner = lambda x, y, k=0: vk.S('VkOffset3D', x=x, y=y, z=k); at = lambda raw, x, y, w=24: raw[(y * w + x) * 4:(y * w + x) * 4 + 4]; vk.begin(); b.barrier(*((i, 1, 0, 1) for i in (a, c, d, m))); source = b.room(data); second = b.room(len(data))
    vk.vkCmdCopyBuffer2(vk.cmd, vk.S('VkCopyBufferInfo2', srcBuffer=b.mem, dstBuffer=b.mem, regionCount=2, pRegions=[vk.S('VkBufferCopy2', srcOffset=source, dstOffset=second + 768, size=768), vk.S('VkBufferCopy2', srcOffset=source + 768, dstOffset=second, size=768)])); b.expect('two regions of a buffer', second, 1536, same(data[768:] + data[:768]))
    b.fill(a, 24, 16, data); region = vk.S('VkImageCopy2', srcSubresource=z(), srcOffset=corner(3, 2), dstSubresource=z(), dstOffset=corner(0, 0), extent=vk.S('VkExtent3D', width=20, height=9, depth=1)); vk.vkCmdCopyImage2(vk.cmd, vk.S('VkCopyImageInfo2', srcImage=a, srcImageLayout=1, dstImage=c, dstImageLayout=1, regionCount=1, pRegions=region)); b.barrier()
    b.out(c, 20, 9, 4, what='an image into another', check=same(b''.join(at(data, x + 3, y + 2) for y in range(9) for x in range(20))))
    vk.vkCmdBlitImage2(vk.cmd, vk.S('VkBlitImageInfo2', srcImage=a, srcImageLayout=1, dstImage=d, dstImageLayout=1, regionCount=1, pRegions=vk.S('VkImageBlit2', srcSubresource=z(), srcOffsets=[corner(24, 0), corner(0, 15, 1)], dstSubresource=z(), dstOffsets=[corner(0, 0), corner(8, 5, 1)]))); b.barrier()
    b.out(d, 8, 5, 4, what='a third as large and turned over', check=same(b''.join(at(data, 22 - 3 * x, 3 * y + 1) for y in range(5) for x in range(8))))
    vk.vkCmdClearColorImage(vk.cmd, m, 1, pack([0.25, 0.5, 0.75, 1.0], 'f'), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=1)); b.barrier()
    vk.vkCmdResolveImage2(vk.cmd, vk.S('VkResolveImageInfo2', srcImage=m, srcImageLayout=1, dstImage=c, dstImageLayout=1, regionCount=1, pRegions=vk.S('VkImageResolve2', srcSubresource=z(), dstSubresource=z(), extent=vk.S('VkExtent3D', width=24, height=16, depth=1)))); b.barrier(); b.out(c, 24, 16, 4, what='four samples into one', check=same([0xFFBF8040] * 384)); b.run()


@test
def resolve_layers(b):
    """Every layer of a multisampled image has its own samples."""
    vk = b.vk; m, _ = vk.image(37, 24, 16, 0x13, samples=4, layers=4); c, _ = vk.image(37, 24, 16, 3, layers=5); z = lambda first, n: vk.S('VkImageSubresourceLayers', aspectMask=1, baseArrayLayer=first, layerCount=n); vk.begin()
    everything = vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=-1); vk.vkCmdPipelineBarrier(vk.cmd, 0x10000, 0x10000, 0, 0, None, 0, None, 2, [vk.S('VkImageMemoryBarrier', dstAccessMask=0x10000, oldLayout=0, newLayout=1, srcQueueFamilyIndex=-1, dstQueueFamilyIndex=-1, image=i, subresourceRange=everything) for i in (m, c)])
    for k in range(4): vk.vkCmdClearColorImage(vk.cmd, m, 1, pack([(k + 1) / 255, 0.0, 1.0, k / 255], 'f'), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, baseArrayLayer=k, layerCount=1))
    vk.vkCmdClearColorImage(vk.cmd, c, 1, pack([1.0, 1.0, 1.0, 1.0], 'f'), 1, everything); vk.barrier()
    vk.vkCmdResolveImage(vk.cmd, m, 1, c, 1, 2, [vk.S('VkImageResolve', srcSubresource=z(first, n), dstSubresource=z(into, n), extent=vk.S('VkExtent3D', width=24, height=16, depth=1)) for first, n, into in ((1, 2, 0), (3, 1, 3))]); vk.barrier()
    for k, want in enumerate((0x01FF0002, 0x02FF0003, 0xFFFFFFFF, 0x03FF0004, 0xFFFFFFFF)):
        at = b.room(24 * 16 * 4); vk.vkCmdCopyImageToBuffer(vk.cmd, c, 1, b.mem, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=z(k, 1), imageExtent=vk.S('VkExtent3D', width=24, height=16, depth=1))); b.expect('layer %d' % k, at, 24 * 16 * 4, same([want] * 384))
    b.run()


@test
def depth_levels(b):
    """Every level of a picture with depth and stencil in one word, each part copied by itself; and what a draw reads of them."""
    vk = b.vk; r = random.Random(7)
    for fmt, w, h, levels in ((129, 16, 16, 5), (129, 37, 21, 6), (125, 16, 16, 5)):
        i, _ = vk.image(fmt, w, h, 7, levels=levels); vk.begin(); b.barrier((i, 6 if fmt == 129 else 2, 0, 1)); parts = [(2, 4)] + ([(4, 1)] if fmt == 129 else []); regions, wants = [], []
        for aspect, size in parts:
            for k in range(levels):
                x, y = max(1, w >> k), max(1, h >> k); data = b''.join(struct.pack('<I', r.getrandbits(24)) if size == 4 else bytes([r.getrandbits(8)]) for _ in range(x * y)); wants.append((aspect, k, x, y, size, data))
                regions.append(vk.S('VkBufferImageCopy', bufferOffset=b.room(data), imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=aspect, mipLevel=k, layerCount=1), imageExtent=vk.S('VkExtent3D', width=x, height=y, depth=1)))
        vk.vkCmdCopyBufferToImage(vk.cmd, b.mem, i, 1, len(regions), regions); vk.barrier()
        for aspect, k, x, y, size, data in wants:
            at = b.room(x * y * size); vk.vkCmdCopyImageToBuffer(vk.cmd, i, 1, b.mem, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=aspect, mipLevel=k, layerCount=1), imageExtent=vk.S('VkExtent3D', width=x, height=y, depth=1)))
            b.expect('format %d, %d by %d, aspect %d, level %d' % (fmt, w, h, aspect, k), at, (x * y * size + 3) & -4, lambda raw, want=data, x=x, size=size: next(('texel %d, %d is %s, not %s' % (n // size % x, n // size // x, raw[n // size * size:][:size].hex(), want[n // size * size:][:size].hex()) for n in range(len(want)) if raw[n] != want[n]), None))
        b.run()


@test
def old_names(b):
    """Extensions that are Vulkan now, asked for by name, more than once, and their functions; a name nobody has."""
    vk = b.vk; ask = lambda *names: vk.S('VkDeviceCreateInfo', queueCreateInfoCount=1, pQueueCreateInfos=vk.S('VkDeviceQueueCreateInfo', queueCount=1, pQueuePriorities=[1.0]), enabledExtensionCount=len(names), ppEnabledExtensionNames=list(names)); d = vk.new(); places = [vk.new() for _ in range(6)]
    vk.vkCreateDevice(vk.physical, ask('VK_KHR_synchronization2', 'VK_KHR_maintenance1', 'VK_KHR_synchronization2'), None, vk.out(d)[1])
    for h, get, of, name in zip(places, ['vkGetDeviceProcAddr'] * 4 + ['vkGetInstanceProcAddr'] * 2, (d, d, d, vk.device, vk.instance, vk.instance), ('vkCmdPipelineBarrier2', 'vkCmdPipelineBarrier2KHR', 'vkCmdCopyBuffer2KHR', 'vkCmdPipelineBarrier2KHR', 'vkCmdPipelineBarrier2KHR', 'vkGetPhysicalDeviceFeatures2KHR')):
        getattr(vk, get)(of, name, answer=h)
    def look(raw):
        core, old, other, without, instance, never = struct.unpack('<6Q', raw)
        return None if core and core == old == instance and not (other or without or never) else 'the addresses are ' + ' '.join('%x' % x for x in struct.unpack('<6Q', raw))
    b.said('a function under both names, without its extension, and of one not enabled', places[0].at, 48, look); vk.vkDestroyDevice(d, None)
    b.answer('an extension nobody has', 'vkCreateDevice', vk.physical, ask('VK_KHR_maintenance1', 'VK_KHR_swapchain'), None, vk.out(vk.new())[1], want=-7)


@test
def full_queue(b):
    """More submissions than the queue keeps, behind one that takes its time, and more semaphores than one submission has."""
    vk = b.vk; slow = 'layout(local_size_x=16,local_size_y=16) in;layout(std430,binding=0) buffer O{uint n;uint x;};layout(push_constant) uniform P{uint turns;};void main(){uint v=gl_LocalInvocationIndex;for(uint k=0u;k<turns;k++)v=v*1664525u+k;if(v==7u)x=v;if(gl_LocalInvocationIndex==0u)atomicAdd(n,1u);}'
    at = b.room(pack([0, 0])); binds = [(0, 7, (at, 8))]; sl = b.set_layout(binds, 32); layout = b.layout([sl], 32, 4); program = b.program(HEAD + slow, layout); dset = b.sets(sl, binds)[0]; b.write(dset, binds); first, small = b.commands(2)
    for one, turns, groups in ((first, 200000, 16), (small, 1, 1)):
        vk.vkBeginCommandBuffer(one, vk.S('VkCommandBufferBeginInfo', flags=4)); vk.vkCmdBindPipeline(one, 1, program); vk.vkCmdBindDescriptorSets(one, 1, layout, 0, 1, [dset], 0, None); vk.vkCmdPushConstants(one, layout, 32, 0, 4, pack([turns])); vk.vkCmdDispatch(one, groups, 1, 1)
        vk.vkCmdPipelineBarrier(one, ALL, ALL, 0, 1, vk.S('VkMemoryBarrier', srcAccessMask=WRITE, dstAccessMask=READ | WRITE), 0, None, 0, None); vk.vkEndCommandBuffer(one)
    submit = lambda one, wait=(), signal=(): vk.S('VkSubmitInfo', waitSemaphoreCount=len(wait), pWaitSemaphores=list(wait) or None, pWaitDstStageMask=pack([ALL] * len(wait)) if wait else None, commandBufferCount=1, pCommandBuffers=[one], signalSemaphoreCount=len(signal), pSignalSemaphores=list(signal) or None)
    vk.vkQueueSubmit(vk.queue, 1, submit(first), None)
    for _ in range(150): vk.vkQueueSubmit(vk.queue, 1, submit(small), None)
    s = [vk.make('vkCreateSemaphore', vk.S('VkSemaphoreCreateInfo')) for _ in range(60)]
    vk.vkQueueSubmit(vk.queue, 4, [submit(small, (), s[:30]), submit(small, s[:30], s[30:]), submit(small, s[30:], s[:30]), submit(small, s[:30])], None); vk.vkQueueWaitIdle(vk.queue)
    b.expect('every submission ran once', at, 4, same([16 + 150 + 4])); b.fetch()


@test
def templates(b):
    vk = b.vk; source = HEAD + 'layout(local_size_x=4) in;layout(std430,binding=0) buffer O{uint o[];};layout(std430,binding=1) readonly buffer I{uint v[];}i[3];layout(std430,binding=4) readonly buffer J{uint w[];};void main(){uint k=gl_LocalInvocationID.x;o[k]=i[0].v[k]*1000000u+i[1].v[k]*10000u+i[2].v[k]*100u+w[k];}'
    sl = vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=3, pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=k, descriptorType=7, descriptorCount=n, stageFlags=32) for k, n in ((0, 1), (1, 3), (4, 1))]))
    layout = b.layout([sl]); p = b.program(source, layout); dset = b.sets(sl, [(k, 7, None) for k in range(5)])[0]; each = TYPES.fields('VkDescriptorBufferInfo')[1]; into = b.room(16); rooms = [b.room(pack([k * 10 + j for j in range(4)])) for k in range(4)]
    t = vk.make('vkCreateDescriptorUpdateTemplate', vk.S('VkDescriptorUpdateTemplateCreateInfo', descriptorUpdateEntryCount=2, pDescriptorUpdateEntries=[vk.S('VkDescriptorUpdateTemplateEntry', dstBinding=0, descriptorCount=1, descriptorType=7, offset=8, stride=0), vk.S('VkDescriptorUpdateTemplateEntry', dstBinding=1, descriptorCount=4, descriptorType=7, offset=8 + each, stride=each + 8)], templateType=0, descriptorSetLayout=sl))
    data = vk.room(8 + each + 4 * (each + 8))
    for k, at in enumerate([into] + rooms): vk.fill(data + 8 + (each + (k - 1) * (each + 8) if k else 0), vk.S('VkDescriptorBufferInfo', buffer=b.mem, offset=at, range=16))
    vk.vkUpdateDescriptorSetWithTemplate(vk.device, dset, t, At(data)); vk.vkDestroyDescriptorUpdateTemplate(vk.device, t, None)
    vk.begin(); vk.vkCmdBindPipeline(vk.cmd, 1, p); vk.vkCmdBindDescriptorSets(vk.cmd, 1, layout, 0, 1, [dset], 0, None); vk.vkCmdDispatch(vk.cmd, 1, 1, 1); b.barrier(); b.expect('five buffers', into, 16, same([j * 1000000 + (10 + j) * 10000 + (20 + j) * 100 + 30 + j for j in range(4)])); b.run()
    good, at = chain(b, ['VkDescriptorSetLayoutSupport']); vk.vkGetDescriptorSetLayoutSupport(vk.device, vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=1, pBindings=vk.S('VkDescriptorSetLayoutBinding', binding=0, descriptorType=7, descriptorCount=9, stageFlags=32)), good); b.said('nine buffers in a set', at['VkDescriptorSetLayoutSupport'] + 16, 4, same([1]))


BLOCK = HEAD + 'layout(local_size_x=16) in;layout(std430,binding=0) buffer O{uint o[];};layout(binding=3) uniform U{uvec4 v[15];uint a,b,c,d;}u;layout(push_constant) uniform P{uint at;};void main(){uint k=gl_LocalInvocationID.x;o[at+k]=(k<15u?u.v[k].x^u.v[k].y^u.v[k].z^u.v[k].w:u.a^u.b^u.c^u.d);}'


@test
def inline_blocks(b):
    vk = b.vk; r = random.Random(2); one = [r.getrandbits(32) for _ in range(64)]; two = [r.getrandbits(32) for _ in range(64)]; fold = lambda v: [v[k] ^ v[k + 1] ^ v[k + 2] ^ v[k + 3] for k in range(0, 64, 4)]; into = b.room(192); binds = [(0, 7, (into, 192)), (3, INLINE, pack(one))]
    sl = b.set_layout(binds, 32); layout = b.layout([sl], 32, 4); p = b.program(BLOCK, layout); x, y, z = b.sets(sl, binds, 3); b.write(x, binds); b.write(y, [binds[0], (3, INLINE, pack(two))]); b.write(z, [binds[0], (3, INLINE, pack(two))]); part = pack(one[8:20])
    vk.vkUpdateDescriptorSets(vk.device, 1, vk.S('VkWriteDescriptorSet', dstSet=y, dstBinding=3, dstArrayElement=32, descriptorCount=48, descriptorType=INLINE, pNext=vk.S('VkWriteDescriptorSetInlineUniformBlock', dataSize=48, pData=part)), 1, vk.S('VkCopyDescriptorSet', srcSet=x, srcBinding=3, srcArrayElement=100, dstSet=z, dstBinding=3, dstArrayElement=60, descriptorCount=40))
    vk.begin(); vk.vkCmdBindPipeline(vk.cmd, 1, p)
    for k, s in enumerate((x, y, z)): vk.vkCmdBindDescriptorSets(vk.cmd, 1, layout, 0, 1, [s], 0, None); vk.vkCmdPushConstants(vk.cmd, layout, 32, 0, 4, pack([16 * k])); vk.vkCmdDispatch(vk.cmd, 1, 1, 1)
    b.barrier(); b.expect('whole, in part and copied', into, 192, same(fold(one) + fold(two[:8] + one[8:20] + two[20:]) + fold(two[:15] + one[25:35] + two[25:]))); b.run()


@test
def private_data(b):
    vk = b.vk; one, two = (vk.make('vkCreatePrivateDataSlot', vk.S('VkPrivateDataSlotCreateInfo')) for _ in range(2)); at = [vk.put(b'\xff' * 8) for _ in range(4)]; vk.vkSetPrivateData(vk.device, 9, b.mem, one, 1234567); vk.vkSetPrivateData(vk.device, 9, b.mem, two, 89); vk.vkSetPrivateData(vk.device, 8, b.memory, one, 5)
    for a, (kind, h, slot) in zip(at, ((9, b.mem, one), (9, b.mem, two), (8, b.memory, one), (8, b.memory, two))): vk.vkGetPrivateData(vk.device, kind, h, slot, At(a))
    for a, want in zip(at, (1234567, 89, 5, 0)): b.said('a number kept beside an object', a, 8, same([want, 0]))
    for s in (one, two): vk.vkDestroyPrivateDataSlot(vk.device, s, None)


# --- waiting ------------------------------------------------------------------------------------------------------------------------
def copy_word(b, cmd, source, into): vk = b.vk; vk.vkCmdCopyBuffer2(cmd, vk.S('VkCopyBufferInfo2', srcBuffer=b.mem, dstBuffer=b.mem, regionCount=1, pRegions=vk.S('VkBufferCopy2', srcOffset=source, dstOffset=into, size=4)))


@test
def timelines(b):
    vk = b.vk; s = vk.make('vkCreateSemaphore', vk.S('VkSemaphoreCreateInfo', pNext=vk.S('VkSemaphoreTypeCreateInfo', semaphoreType=1, initialValue=5))); now = [vk.room(8) for _ in range(5)]; value = lambda k: vk.vkGetSemaphoreCounterValue(vk.device, s, At(now[k])); value(0)
    vk.vkSignalSemaphore(vk.device, vk.S('VkSemaphoreSignalInfo', semaphore=s, value=7)); value(1); first, behind = b.commands(2); x, y, z = b.room(pack([1])), b.room(pack([2])), b.room(pack([3]))
    # Both stand still until the host says ten: a queue goes on in order, whatever the second one waits for.
    for c, a, into in ((first, x, y), (behind, y, z)): vk.vkBeginCommandBuffer(c, vk.S('VkCommandBufferBeginInfo', flags=1)); copy_word(b, c, a, into); vk.vkEndCommandBuffer(c)
    point = lambda v: vk.S('VkSemaphoreSubmitInfo', semaphore=s, value=v, stageMask=ALL); work = lambda c, wait, done: vk.S('VkSubmitInfo2', waitSemaphoreInfoCount=int(wait > 0), pWaitSemaphoreInfos=point(wait) if wait else None, commandBufferInfoCount=1, pCommandBufferInfos=vk.S('VkCommandBufferSubmitInfo', commandBuffer=c), signalSemaphoreInfoCount=1, pSignalSemaphoreInfos=point(done))
    vk.vkQueueSubmit2(vk.queue, 2, [work(first, 10, 15), work(behind, 0, 20)], None); value(2); ask = lambda v: vk.S('VkSemaphoreWaitInfo', semaphoreCount=1, pSemaphores=[s], pValues=struct.pack('<Q', v)); b.answer('nobody has signaled it', 'vkWaitSemaphores', vk.device, ask(20), 0, want=2)
    vk.write(b.up, x, pack([77])); vk.vkSignalSemaphore(vk.device, vk.S('VkSemaphoreSignalInfo', semaphore=s, value=10)); vk.vkWaitSemaphores(vk.device, ask(20), -1); value(3)
    for k, want in enumerate((5, 7, 7, 20)): b.said('the count %d' % k, now[k], 8, same([want, 0]))
    b.expect('the first one', y, 4, same([77])); b.expect('and the one behind it', z, 4, same([77])); b.fetch()
    # The same through the older structure, which a host signal sets going.
    more, = b.commands(1); vk.vkBeginCommandBuffer(more, vk.S('VkCommandBufferBeginInfo', flags=1)); copy_word(b, more, y, x); vk.vkEndCommandBuffer(more); vk.write(b.up, y, pack([99]))
    vk.vkQueueSubmit(vk.queue, 1, vk.S('VkSubmitInfo', pNext=vk.S('VkTimelineSemaphoreSubmitInfo', waitSemaphoreValueCount=1, pWaitSemaphoreValues=struct.pack('<Q', 30), signalSemaphoreValueCount=1, pSignalSemaphoreValues=struct.pack('<Q', 31)), waitSemaphoreCount=1, pWaitSemaphores=[s], pWaitDstStageMask=[ALL], commandBufferCount=1, pCommandBuffers=[more], signalSemaphoreCount=1, pSignalSemaphores=[s]), vk.fence)
    b.answer('the fence stands open', 'vkGetFenceStatus', vk.device, vk.fence, want=1); vk.vkSignalSemaphore(vk.device, vk.S('VkSemaphoreSignalInfo', semaphore=s, value=30)); vk.vkWaitForFences(vk.device, 1, [vk.fence], 1, -1); vk.vkResetFences(vk.device, 1, [vk.fence]); value(4); b.said('the last count', now[4], 8, same([31, 0])); b.expect('after the host', x, 4, same([99])); b.fetch()
    vk.vkDestroySemaphore(vk.device, s, None)


@test
def events_and_times(b):
    vk = b.vk; e = vk.make('vkCreateEvent', vk.S('VkEventCreateInfo')); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=2, queryCount=4)); vk.vkResetQueryPool(vk.device, q, 0, 4); one, two = b.commands(2); x, y = b.room(pack([41])), b.room(8); s = vk.make('vkCreateSemaphore', vk.S('VkSemaphoreCreateInfo'))
    b.answer('no time taken yet', 'vkGetQueryPoolResults', vk.device, q, 0, 1, 8, At(vk.room(8)), 8, 1, want=1); dep = lambda: vk.S('VkDependencyInfo', memoryBarrierCount=1, pMemoryBarriers=vk.S('VkMemoryBarrier2', srcStageMask=ALL, srcAccessMask=WRITE, dstStageMask=ALL, dstAccessMask=READ | WRITE))
    vk.vkBeginCommandBuffer(one, vk.S('VkCommandBufferBeginInfo')); vk.vkCmdWriteTimestamp2(one, 0x1, q, 0); copy_word(b, one, x, y); vk.vkCmdSetEvent2(one, e, dep()); vk.vkEndCommandBuffer(one)
    vk.vkBeginCommandBuffer(two, vk.S('VkCommandBufferBeginInfo')); vk.vkCmdWaitEvents2(two, 1, [e], dep()); copy_word(b, two, y, y + 4); vk.vkCmdResetEvent2(two, e, ALL); vk.vkCmdWriteTimestamp2(two, 0x2000, q, 1); vk.vkEndCommandBuffer(two)
    point = lambda: vk.S('VkSemaphoreSubmitInfo', semaphore=s, stageMask=ALL); each = lambda c: vk.S('VkCommandBufferSubmitInfo', commandBuffer=c)
    vk.vkQueueSubmit2(vk.queue, 2, [vk.S('VkSubmitInfo2', commandBufferInfoCount=1, pCommandBufferInfos=each(one), signalSemaphoreInfoCount=1, pSignalSemaphoreInfos=point()), vk.S('VkSubmitInfo2', waitSemaphoreInfoCount=1, pWaitSemaphoreInfos=point(), commandBufferInfoCount=1, pCommandBufferInfos=each(two))], vk.fence); vk.vkWaitForFences(vk.device, 1, [vk.fence], 1, -1); vk.vkResetFences(vk.device, 1, [vk.fence])
    b.expect('two copies in order', y, 8, same([41, 41])); b.fetch(); b.answer('the event is down again', 'vkGetEventStatus', vk.device, e, want=4); t = vk.room(16); vk.vkGetQueryPoolResults(vk.device, q, 0, 2, 16, At(t), 8, 1); b.said('time goes on', t, 16, lambda raw: None if 0 < struct.unpack('<2Q', raw)[0] < struct.unpack('<2Q', raw)[1] else 'from %d to %d' % struct.unpack('<2Q', raw))
    vk.vkResetQueryPool(vk.device, q, 0, 4); b.answer('taken back by the host', 'vkGetQueryPoolResults', vk.device, q, 0, 1, 8, At(vk.room(8)), 8, 1, want=1)


@test
def many_events(b):
    """A wait for two events made 64 apart, and one for 300 with one named twice: neither is over before the last event is set."""
    vk = b.vk; events = [vk.make('vkCreateEvent', vk.S('VkEventCreateInfo')) for _ in range(300)]; commands = b.commands(2)
    for c, name, some in zip(commands, ('two', 'three hundred'), (events[3:68:64], events[:200] + events[199:])):
        x, y = b.room(pack([len(some)])), b.room(pack([0])); vk.vkBeginCommandBuffer(c, vk.S('VkCommandBufferBeginInfo')); vk.vkCmdWaitEvents(c, len(some), some, 0x4000, ALL, 0, None, 0, None, 0, None); copy_word(b, c, x, y); vk.vkEndCommandBuffer(c)
        vk.vkQueueSubmit(vk.queue, 1, vk.S('VkSubmitInfo', commandBufferCount=1, pCommandBuffers=[c]), vk.fence)
        for e in some[:-1]: vk.vkSetEvent(vk.device, e)
        b.answer(name + ', the last one missing', 'vkGetFenceStatus', vk.device, vk.fence, want=1); vk.vkSetEvent(vk.device, some[-1]); vk.vkWaitForFences(vk.device, 1, [vk.fence], 1, -1); vk.vkResetFences(vk.device, 1, [vk.fence]); b.expect(name + ', what comes behind the wait', y, 4, same([len(some)])); b.fetch()
        for e in some: vk.vkResetEvent(vk.device, e)


# --- shaders --------------------------------------------------------------------------------------------------------------------------
@test
def pointers(b):
    vk = b.vk; head = HEAD + '''#extension GL_EXT_buffer_reference : require
#extension GL_EXT_buffer_reference_uvec2 : require
layout(local_size_x=16) in;layout(buffer_reference) buffer Node;layout(buffer_reference,std430,buffer_reference_align=4) buffer Words{uint v[];};layout(buffer_reference,std430,buffer_reference_align=8) buffer Node{Node next;uint value;uint pad;};layout(push_constant) uniform P{uvec2 base;};uvec2 at(uint n){return uvec2(base.x+n,base.y);}
'''
    a = vk.new(); vk.vkGetBufferDeviceAddress(vk.device, vk.S('VkBufferDeviceAddressInfo', buffer=b.mem), answer=a); assert b.used < 1 << 21; nodes, into = 3 << 20, (3 << 20) + 4096; vk.wipe(b.up, nodes, 0xEE, 8192); vk.begin()
    b.compute(head + 'void main(){uint k=gl_LocalInvocationID.x;Node n=Node(at(%uu+k*16u));n.next=Node(at(%uu+((k*5u+3u)%%16u)*16u));n.value=k*7u+1u;n.pad=0u;}' % (nodes, nodes), [], push=At(a.at))
    b.compute(head + 'void main(){uint k=gl_LocalInvocationID.x;Node n=Node(at(%uu));for(uint j=0u;j<k;j++)n=n.next;Words w=Words(at(%uu));w.v[k]=n.value;atomicAdd(w.v[16u+(n.value&1u)],n.value);w.v[32u+k]=uvec2(n.next).x-base.x;}' % (nodes, into), [], push=At(a.at)); vk.wipe(b.up, into + 64, 0, 8)
    want, k = [], 0
    for _ in range(16): want.append(k); k = (k * 5 + 3) % 16
    b.expect('along a chain of nodes', into, 64, same([k * 7 + 1 for k in want])); b.expect('added up', into + 64, 8, same([sum(k * 7 + 1 for k in want if (k * 7 + 1) % 2 == o) for o in (0, 1)])); b.expect('pointers as numbers', into + 128, 64, same([nodes + (k * 5 + 3) % 16 * 16 for k in want])); b.run()


@test
def subgroups(b):
    vk = b.vk; vk.begin()
    for n, groups in ((64, 5), (20, 7), (1, 40), (256, 2)):
        at = b.room(n * groups * 32); b.compute(HEAD + '#extension GL_KHR_shader_subgroup_basic : require\nlayout(local_size_x=%d) in;layout(std430,binding=0) buffer O{uint o[];};void main(){uint k=gl_GlobalInvocationID.x*8u;subgroupBarrier();o[k]=gl_SubgroupSize;o[k+1u]=gl_NumSubgroups;o[k+2u]=gl_SubgroupID;o[k+3u]=gl_SubgroupInvocationID;o[k+4u]=uint(subgroupElect());o[k+5u]=gl_LocalInvocationIndex;subgroupMemoryBarrier();}' % n, [(0, 7, (at, n * groups * 32))], (groups, 1, 1))

        def look(raw, n=n, groups=groups):
            w = words(raw); many = (n + 15) // 16
            for g in range(groups):
                rows = [w[(g * n + k) * 8:(g * n + k) * 8 + 6] for k in range(n)]
                if any(x[0] != 16 or x[1] != many or x[2] >= many or x[3] >= 16 for x in rows): return 'workgroup %d: %s' % (g, rows[:3])
                if len({x[2:4] for x in rows}) != n: return 'workgroup %d has an invocation twice' % g
                if any(sum(x[4] for x in rows if x[2] == s) != 1 for s in range(many)): return 'workgroup %d elects another number than one in a subgroup' % g
        b.expect('%d invocations' % n, at, n * groups * 32, look)
    b.run()


@test
def zeroed(b):
    vk = b.vk; vk.begin(); at = b.room(32 * 24 * 4); source = HEAD + '''#extension GL_EXT_null_initializer : require
struct S{uvec3 a;float f[5];};layout(local_size_x=32) in;layout(std430,binding=0) buffer O{uint o[];};shared uint a[900]={};shared S s[4]={};layout(push_constant) uniform P{uint first;};
void main(){uint k=gl_LocalInvocationID.x,x=0u;for(uint j=k;j<900u;j+=32u)x|=a[j];for(uint j=0u;j<4u;j++)x|=s[j].a.x|s[j].a.y|s[j].a.z|floatBitsToUint(s[j].f[k%5u]);o[first+gl_GlobalInvocationID.x]=x|256u;barrier();for(uint j=k;j<900u;j+=32u)a[j]=0xFFFFFFFFu;s[k%4u].a=uvec3(9);s[k%4u].f[k%5u]=2.0;}'''
    p, layout, _ = b.compute(source, [(0, 7, (at, 3072))], (12, 1, 1), push=pack([0])); vk.vkCmdPushConstants(vk.cmd, layout, 32, 0, 4, pack([384])); vk.vkCmdDispatch(vk.cmd, 12, 1, 1); b.barrier(); b.expect('shared memory that begins as zeros', at, 3072, same([256] * 768)); b.run()


@test
def dot_products(b):
    vk = b.vk; r = random.Random(3); n = 256; small = lambda: r.choice((0, 1, 2 ** 32 - 1, r.getrandbits(32) & 0x7FFF, (-r.randrange(32768)) & 0xFFFFFFFF, r.getrandbits(14))); rows = [[small() for _ in range(8)] + [r.getrandbits(32), r.getrandbits(32), r.choice((0x7FFFFFF0, 0x80000008, 0xFFFFFFF0, r.getrandbits(32))), 0] for _ in range(n)]
    out = 12; into = b.room(n * out * 4); vk.begin()
    b.compute(HEAD + '''#extension GL_EXT_integer_dot_product : require
struct R{ivec4 a;ivec4 b;uint p,q,acc,pad;};layout(local_size_x=64) in;layout(std430,binding=0) buffer O{uint o[];};layout(std430,binding=1) readonly buffer I{R r[];};
void main(){uint k=gl_GlobalInvocationID.x,t=k*12u;R x=r[k];o[t]=uint(dotEXT(x.a,x.b));o[t+1u]=uint(dotEXT(x.a.xyz,x.b.xyz));o[t+2u]=dotEXT(uvec2(x.a.xy)&0x7FFFu,uvec2(x.b.xy)&0x7FFFu);o[t+3u]=uint(dotPacked4x8EXT(int(x.p),int(x.q)));o[t+4u]=dotPacked4x8EXT(x.p,x.q);o[t+5u]=uint(dotPacked4x8EXT(int(x.p),x.q));
o[t+6u]=uint(dotPacked4x8AccSatEXT(int(x.p),int(x.q),int(x.acc)));o[t+7u]=dotPacked4x8AccSatEXT(x.p,x.q,x.acc);o[t+8u]=uint(dotPacked4x8AccSatEXT(int(x.p),x.q,int(x.acc)));o[t+9u]=uint(dotAccSatEXT(x.a.xy,x.b.xy,int(x.acc)));o[t+10u]=dotAccSatEXT(uvec3(x.a.xyz)&0x7FFFu,uvec3(x.b.xyz)&0x7FFFu,x.acc);o[t+11u]=uint(dotAccSatEXT(x.a.xy,uvec2(x.b.xy)&0x7FFFu,int(x.acc)));}''', [(0, 7, (into, n * out * 4)), (1, 7, (b.room(b''.join(pack(x) for x in rows)), n * 48))], (n // 64, 1, 1))
    s = lambda v, w=32: v - (1 << w) if v >> w - 1 else v; dot = lambda p, q: sum(x * y for x, y in zip(p, q)); signed = lambda v: max(-1 << 31, min((1 << 31) - 1, v)); unsigned = lambda v: min((1 << 32) - 1, v); want = []
    for x in rows:
        a, c = [s(v) for v in x[:4]], [s(v) for v in x[4:8]]; p, q = [x[8] >> k & 255 for k in (0, 8, 16, 24)], [x[9] >> k & 255 for k in (0, 8, 16, 24)]; sp, sq = [s(v, 8) for v in p], [s(v, 8) for v in q]; m = lambda v: [t & 0x7FFF for t in v]
        want += [dot(a, c), dot(a[:3], c[:3]), dot(m(a[:2]), m(c[:2])), dot(sp, sq), dot(p, q), dot(sp, q), signed(dot(sp, sq) + s(x[10])), unsigned(dot(p, q) + x[10]), signed(dot(sp, q) + s(x[10])), signed(dot(a[:2], c[:2]) + s(x[10])), unsigned(dot(m(a[:3]), m(c[:3])) + x[10]), signed(dot(a[:2], m(c[:2])) + s(x[10]))]
    b.expect('twelve kinds', into, n * out * 4, same(want)); b.run()


@test
def layouts(b):
    vk = b.vk; r = random.Random(4); one = [r.getrandbits(31) for _ in range(40)]; std140 = [0] * 24
    # S: vec3 a; float b; uint c[3]; mat2 m, whose members stand elsewhere in a uniform block than in a storage block
    for k, v in enumerate(one[:4]): std140[k] = v
    for k in range(3): std140[4 + 4 * k] = one[4 + k]
    for k in range(4): std140[16 + 4 * (k // 2) + k % 2] = one[7 + k]
    into = b.room(12 * 4); scalar = b.room(31 * 4); vk.begin(); S = 'struct S{uvec3 a;uint b;uint c[3];uvec2 m[2];};'
    b.compute(HEAD + S + 'layout(local_size_x=1) in;layout(std430,binding=0) buffer O{S o;};layout(std140,binding=1) uniform U{S u;};void main(){o=u;}', [(0, 7, (into, 48)), (1, 6, (b.room(pack(std140)), 96))])
    b.expect('a structure into one laid out otherwise', into, 48, lambda raw: None if words(raw)[:7] == tuple(one[:7]) and words(raw)[8:12] == tuple(one[7:11]) else '%s, not %s' % (words(raw), one[:11]))
    b.compute(HEAD + '#extension GL_EXT_scalar_block_layout : require\nstruct T{uint a;uvec3 b;uint c[2];};layout(local_size_x=1) in;layout(scalar,binding=0) buffer O{uint first;T o[2];uvec3 last[2];uvec2 z;uint tail[10];};layout(scalar,binding=1) uniform U{uint u[40];};void main(){first=u[0];for(int k=0;k<2;k++){o[k].a=u[1+k*6];o[k].b=uvec3(u[2+k*6],u[3+k*6],u[4+k*6]);for(int j=0;j<2;j++)o[k].c[j]=u[5+j+k*6];last[k]=uvec3(u[13+k*3],u[14+k*3],u[15+k*3]);}z=uvec2(u[19],u[20]);for(int k=0;k<10;k++)tail[k]=u[21+k];}',
              [(0, 7, (scalar, 124)), (1, 6, (b.room(pack(one)), 160))]); b.expect('packed without gaps', scalar, 124, same(one[:31]))
    tight = b.room(64); b.compute(HEAD + '#extension GL_EXT_scalar_block_layout : require\nlayout(local_size_x=16) in;layout(std430,binding=0) buffer O{uint o[];};layout(std430,binding=1) uniform U{uint u[40];};void main(){uint k=gl_LocalInvocationID.x;o[k]=u[k*2u+3u];}', [(0, 7, (tight, 64)), (1, 6, (b.room(pack(one)), 160))]); b.expect('words of a uniform block side by side', tight, 64, same(one[3:35:2])); b.run()


@test
def memory_model(b):
    vk = b.vk; into = b.room(128 * 8); flag = b.room(pack([0] * 8)); vk.begin()
    b.compute(HEAD + '''#pragma use_vulkan_memory_model
#extension GL_KHR_memory_scope_semantics : require
layout(local_size_x=64) in;layout(std430,binding=0) workgroupcoherent buffer O{uint o[];};layout(std430,binding=1) devicecoherent buffer F{uint sum;uint most;uint pad[6];};shared uint t[64];
void main(){uint k=gl_LocalInvocationID.x,g=gl_WorkGroupID.x*64u;o[g+k]=k*3u;t[k]=k+100u;controlBarrier(gl_ScopeWorkgroup,gl_ScopeWorkgroup,gl_StorageSemanticsBuffer|gl_StorageSemanticsShared,gl_SemanticsAcquireRelease);
uint v=o[g+(k+1u)%64u]+t[(k+7u)%64u];o[128u+g+k]=v;atomicAdd(sum,v,gl_ScopeDevice,gl_StorageSemanticsBuffer,gl_SemanticsAcquireRelease);atomicMax(most,v,gl_ScopeDevice,0,0);memoryBarrier(gl_ScopeDevice,gl_StorageSemanticsBuffer,gl_SemanticsRelease|gl_SemanticsMakeAvailable);}''', [(0, 7, (into, 1024)), (1, 7, (flag, 32))], (2, 1, 1))
    want = [(k + 1) % 64 * 3 + (k + 7) % 64 + 100 for k in range(64)]; b.expect('what the neighbors wrote', into + 512, 512, same(want * 2)); b.expect('counted by the whole device', flag, 8, same([2 * sum(want), max(want)]))
    i, _ = vk.image(98, 64, 2, 0x0F); b.barrier((i, 1, 0, 1)); at = b.room(64 * 8); sampler = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')); v = vk.view(i, 98)
    b.compute(HEAD + '''#pragma use_vulkan_memory_model
#extension GL_KHR_memory_scope_semantics : require
layout(local_size_x=64) in;layout(std430,binding=0) buffer O{uint o[];};layout(binding=1,r32ui) workgroupcoherent uniform uimage2D i;layout(binding=2) uniform usampler2D t;
void main(){int k=int(gl_LocalInvocationID.x);imageStore(i,ivec2(k,0),uvec4(k*5+2));imageStore(i,ivec2(k,1),uvec4(1));controlBarrier(gl_ScopeWorkgroup,gl_ScopeWorkgroup,gl_StorageSemanticsImage,gl_SemanticsAcquireRelease);
o[k]=imageLoad(i,ivec2((k+9)%64,0)).x;imageAtomicAdd(i,ivec2(3,1),uint(k),gl_ScopeDevice,gl_StorageSemanticsImage,gl_SemanticsAcquireRelease);controlBarrier(gl_ScopeWorkgroup,gl_ScopeWorkgroup,gl_StorageSemanticsImage,gl_SemanticsAcquireRelease);o[64+k]=imageAtomicLoad(i,ivec2(k&3,1),gl_ScopeDevice,gl_StorageSemanticsImage,gl_SemanticsAcquire)+textureSize(t,0).x;}''', [(0, 7, (at, 512)), (1, 3, v), (2, 1, (sampler, v))])
    b.expect('images the neighbors see', at, 512, same([(k + 9) % 64 * 5 + 2 for k in range(64)] + [64 + (1 + 63 * 32 if k & 3 == 3 else 1) for k in range(64)])); b.run()


@test
def workgroups(b):
    vk = b.vk; vk.begin(); size = 3 * 2 * 2 * 24 * 32; at = b.room(size); source = HEAD + 'layout(local_size_x_id=4,local_size_y=2) in;layout(std430,binding=0) buffer O{uint o[];};layout(constant_id=9) const uint more=1u;void main(){uvec3 g=gl_WorkGroupID-uvec3(5,60000,2);uint k=((g.z*2u+g.y)*3u+g.x)*24u+gl_LocalInvocationIndex;k*=8u;o[k]=gl_WorkGroupID.x;o[k+1u]=gl_WorkGroupID.y;o[k+2u]=gl_WorkGroupID.z;o[k+3u]=gl_NumWorkGroups.x*more;o[k+4u]=gl_GlobalInvocationID.x;o[k+5u]=gl_GlobalInvocationID.y;o[k+6u]=gl_WorkGroupSize.x;o[k+7u]=gl_LocalInvocationID.x;}'
    b.compute(source, [(0, 7, (at, size))], None, spec={4: 12, 9: 11}, flags=0x10, stage=vk.S('VkPipelineShaderStageRequiredSubgroupSizeCreateInfo', requiredSubgroupSize=16)); vk.vkCmdDispatchBase(vk.cmd, 5, 60000, 2, 3, 2, 2); b.barrier()
    b.expect('not from zero, of a size told late', at, size, same([v for z in range(2) for y in range(2) for x in range(3) for j in range(2) for i in range(12) for v in (5 + x, 60000 + y, 2 + z, 33, (5 + x) * 12 + i, (60000 + y) * 2 + j, 12, i)])); b.run()


@test
def outside_images(b):
    vk = b.vk; r = random.Random(5); vk.begin()
    for fmt, size, kind, glsl, layers in ((37, 4, 1, 'rgba8', 1), (98, 4, 1, 'r32ui', 1), (109, 16, 1, 'rgba32f', 1), (37, 4, 5, 'rgba8', 3)):
        i, _ = vk.image(fmt, 5, 3, 0x0F, layers=layers); v = vk.view(i, fmt, kind=kind, layers=layers); b.barrier((i, 1, 0, 1)); data = r.randbytes(5 * 3 * layers * size) if fmt != 109 else pack([r.randrange(1, 100) / 4 for _ in range(60)], 'f'); b.fill(i, 5, 3, data, layers); u = 'u' if fmt == 98 else ''; at = b.room(12 * 8 * 5 * 32); c = 'ivec3(p)' if kind == 5 else 'p.xy'
        sampler = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')); b.compute(HEAD + 'layout(local_size_x=12,local_size_y=8) in;layout(std430,binding=0) buffer O{uvec4 o[];};layout(binding=1,%s) uniform %simage2D%s i;layout(binding=2) uniform %ssampler2D%s t;void main(){ivec3 p=ivec3(gl_GlobalInvocationID)-ivec3(3,2,1);if(%d==1)p.z=0;uint k=(gl_WorkGroupID.z*96u+gl_LocalInvocationIndex)*2u;%svec4 a=imageLoad(i,%s),b=texelFetch(t,%s,0);o[k]=%s(a);o[k+1u]=%s(b);barrier();if(any(lessThan(p,ivec3(0)))||any(greaterThanEqual(p,ivec3(5,3,%d))))imageStore(i,%s,%svec4(1));}' % (
            glsl, u, 'Array' if kind == 5 else '', u, 'Array' if kind == 5 else '', layers, u, c, c, *(['uvec4'] * 2 if u else ['floatBitsToUint'] * 2), layers, c, u), [(0, 7, (at, 12 * 8 * 5 * 32)), (1, 3, v), (2, 1, (sampler, v))], (1, 1, 5))

        def look(raw, fmt=fmt, data=data, layers=layers, size=size):
            w = words(raw)
            for k in range(480):
                x, y, z = k % 12 - 3, k // 12 % 8 - 2, k // 96 - 1; inside = 0 <= x < 5 and 0 <= y < 3 and (0 <= z < layers or layers == 1)
                if layers == 1 and inside: z = 0
                for part, name in ((w[k * 8:k * 8 + 4], 'load'), (w[k * 8 + 4:k * 8 + 8], 'fetch')):
                    if not inside:
                        if part not in ((0, 0, 0, 0), (0, 0, 0, bits(1.0)), (0, 0, 0, 1)): return '%s at %d %d %d gives %s' % (name, x, y, z, part)
                        continue
                    t = data[((z * 3 + y) * 5 + x) * size:][:size]; want = tuple(bits(q / 255) for q in t) if fmt == 37 else (*words(t), 0, 0, 1) if fmt == 98 else words(t)
                    if any(abs(p - q) > (1 if fmt == 37 else 0) for p, q in zip(part, want)): return '%s at %d %d %d gives %s, not %s' % (name, x, y, z, part, want)
        b.expect('format %d, %d layers' % (fmt, layers), at, 12 * 8 * 5 * 32, look); b.out(i, 5, 3, size, layers, 'format %d after stores beside it' % fmt, same(data))
    b.run()


@test
def mirrored_once(b):
    vk = b.vk; vk.begin(); w, h = 5, 4; data = pack([k * 257 + 3 for k in range(w * h)]); i, _ = vk.image(98, w, h, 6); b.barrier((i, 1, 0, 1)); b.fill(i, w, h, data); s = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo', addressModeU=4, addressModeV=4, addressModeW=4)); at = b.room(64 * 32 * 4)
    b.compute(HEAD + 'layout(local_size_x=64,local_size_y=1) in;layout(std430,binding=0) buffer O{uint o[];};layout(binding=1) uniform usampler2D t;void main(){uvec2 g=gl_GlobalInvocationID.xy;o[g.y*64u+g.x]=textureLod(t,(vec2(g)-vec2(31.5,15.5))/vec2(16,8),0.0).x;}', [(0, 7, (at, 8192)), (1, 1, (s, vk.view(i, 98)))], (1, 32, 1))
    place = lambda u, n: min(n - 1, int(abs(u) * n)); b.expect('coordinates from -2 to 2', at, 8192, same([(place((y - 15.5) / 8, h) * w + place((x - 31.5) / 16, w)) * 257 + 3 for y in range(32) for x in range(64)])); b.run()


# --- drawing ----------------------------------------------------------------------------------------------------------------------------
FULL = HEAD + 'void main(){gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0,0.5,1);}'


@test
def views(b):
    vk = b.vk; W, H, L = 20, 12, 5; mask = 0b10110; vs = HEAD + '#extension GL_EXT_multiview : require\nlayout(location=0) flat out uint which;void main(){float left=float(gl_ViewIndex)*4.0/20.0*2.0-1.0;gl_Position=vec4(gl_VertexIndex==1?left+4.0:left,gl_VertexIndex==2?3.0:-1.0,0.5,1);which=uint(gl_ViewIndex)*100u;}'
    fs = HEAD + '#extension GL_EXT_multiview : require\nlayout(location=0) flat in uint which;layout(location=0) out uint o;void main(){o=which+uint(gl_ViewIndex)+uint(gl_FragCoord.x)*10000u;}'; i, _ = vk.image(98, W, H, 0x13, layers=L); v = vk.view(i, 98, kind=5, layers=L); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=0, queryCount=8)); vk.begin(); vk.vkCmdResetQueryPool(vk.cmd, q, 0, 8)
    b.barrier((i, 1, 0, 1)); vk.vkCmdClearColorImage(vk.cmd, i, 1, pack([9, 0, 0, 0]), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=L)); b.barrier(); p = b.pipeline(vs, fs, W, H, views=mask); b.begin_rendering(W, H, [b.attachment(v, 1, 0, (5, 0, 0, 0))], views=mask); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBeginQuery(vk.cmd, q, 2, 1); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndQuery(vk.cmd, q, 2); vk.vkCmdEndRendering(vk.cmd); b.barrier()
    want = [(5 if x < k * 4 else k * 101 + x * 10000) if mask >> k & 1 else 9 for k in range(L) for y in range(H) for x in range(W)]; b.out(i, W, H, 4, L, 'three views of five layers', same(want)); at = b.room(12); vk.vkCmdCopyQueryPoolResults(vk.cmd, q, 2, 3, b.mem, at, 4, 2)
    b.expect('samples counted in all views', at, 12, lambda raw: None if sum(words(raw)) == sum((W - 4 * k) * H for k in (1, 2, 4)) else 'counts %s' % (words(raw),)); b.run()
    # a render pass whose subpasses have views of their own; a view is loaded where it is first used
    ref = lambda k: vk.S('VkAttachmentReference2', attachment=k, layout=1, aspectMask=1); rp = vk.make('vkCreateRenderPass2', vk.S('VkRenderPassCreateInfo2', attachmentCount=1, pAttachments=vk.S('VkAttachmentDescription2', format=98, samples=1, loadOp=1, storeOp=0, stencilLoadOp=2, stencilStoreOp=1, initialLayout=1, finalLayout=1), subpassCount=2, pSubpasses=[vk.S('VkSubpassDescription2', viewMask=m, colorAttachmentCount=1, pColorAttachments=ref(0)) for m in (0b00011, 0b00110)],
        dependencyCount=1, pDependencies=vk.S('VkSubpassDependency2', srcSubpass=0, dstSubpass=1, srcStageMask=ALL, dstStageMask=ALL, srcAccessMask=WRITE, dstAccessMask=READ | WRITE, dependencyFlags=3), correlatedViewMaskCount=0))
    fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=1, pAttachments=[v], width=W, height=H, layers=1)); vk.begin(); vk.vkCmdClearColorImage(vk.cmd, i, 1, pack([9, 0, 0, 0]), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=L)); b.barrier(); ps = [b.pipeline(vs, fs, W, H, render_pass=rp, subpass=k) for k in (0, 1)]
    vk.vkCmdBeginRenderPass2(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=b.rect(0, 0, W, H), clearValueCount=1, pClearValues=pack([6, 0, 0, 0])), vk.S('VkSubpassBeginInfo')); vk.vkCmdBindPipeline(vk.cmd, 0, ps[0]); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdNextSubpass2(vk.cmd, vk.S('VkSubpassBeginInfo'), vk.S('VkSubpassEndInfo')); vk.vkCmdBindPipeline(vk.cmd, 0, ps[1])
    vk.vkCmdClearAttachments(vk.cmd, 1, vk.S('VkClearAttachment', aspectMask=1, colorAttachment=0, clearValue=pack([8, 0, 0, 0])), 1, vk.S('VkClearRect', rect=b.rect(0, 0, W, 3), layerCount=1)); vk.vkCmdEndRenderPass2(vk.cmd, vk.S('VkSubpassEndInfo')); b.barrier(); drawn = lambda k, x: 6 if x < k * 4 else k * 101 + x * 10000
    b.out(i, W, H, 4, L, 'views by subpass', same([drawn(k, x) if k == 0 else (8 if y < 3 else drawn(k, x)) if k == 1 else (8 if y < 3 else 6) if k == 2 else 9 for k in range(L) for y in range(H) for x in range(W)])); b.run()


@test
def layers(b):
    vk = b.vk; W, H, L = 18, 9, 4; fs = HEAD + 'layout(location=0) out uint o;void main(){o=500u;}'
    for flat in (False, True):                                 # an array, and the slices of a volume
        i, _ = vk.image(98, W, H, 0x13, layers=1 if flat else L, d=L if flat else 1, kind=2 if flat else 1, flags=0x20 if flat else 0); v = vk.view(i, 98, kind=5, layer=1, layers=3); vk.begin(); b.barrier((i, 1, 0, 1)); vk.vkCmdClearColorImage(vk.cmd, i, 1, pack([9, 0, 0, 0]), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=1 if flat else L)); b.barrier()
        b.begin_rendering(W, H, [b.attachment(v, 1, 0, (5, 0, 0, 0))], 3); vk.vkCmdClearAttachments(vk.cmd, 1, vk.S('VkClearAttachment', aspectMask=1, colorAttachment=0, clearValue=pack([8, 0, 0, 0])), 1, vk.S('VkClearRect', rect=b.rect(2, 1, 7, 5), baseArrayLayer=1, layerCount=2)); vk.vkCmdBindPipeline(vk.cmd, 0, b.pipeline(FULL, fs, W, 2)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
        want = [9 if k == 0 else 500 if k == 1 and y < 2 else 8 if k >= 2 and 2 <= x < 9 and 1 <= y < 6 else 5 for k in range(L) for y in range(H) for x in range(W)]; b.out(i, W, H, 4, 1 if flat else L, 'slices of a volume' if flat else 'layers', same(want), depth=L if flat else 1); b.run()


@test
def parts_of_a_rendering(b):
    vk = b.vk; W, H = 70, 66; i, _ = vk.image(98, W, H, 0x13); v = vk.view(i, 98); fs = HEAD + 'layout(push_constant) uniform P{uint n;};layout(location=0) out uint o;void main(){o=n;}'; layout = b.layout([], 16, 4); p = b.pipeline(FULL, fs, W, H, layout=layout, dynamic=(1,)); cmds = b.commands(3); second, = b.commands(1, 1); there = lambda f, c: b.begin_rendering(W, H, [b.attachment(v, 1, 0, (3, 0, 0, 0))], flags=f, cmd=c)
    def draw(c, n, x, y, w, h): vk.vkCmdBindPipeline(c, 0, p); vk.vkCmdSetScissor(c, 0, 1, b.rect(x, y, w, h)); vk.vkCmdPushConstants(c, layout, 16, 0, 4, pack([n])); vk.vkCmdDraw(c, 3, 1, 0, 0)
    vk.vkBeginCommandBuffer(second, vk.S('VkCommandBufferBeginInfo', flags=2, pInheritanceInfo=vk.S('VkCommandBufferInheritanceInfo', pNext=vk.S('VkCommandBufferInheritanceRenderingInfo', colorAttachmentCount=1, pColorAttachmentFormats=[98], rasterizationSamples=1)))); draw(second, 40, 30, 30, 40, 36); vk.vkEndCommandBuffer(second)
    for k, (c, flags) in enumerate(zip(cmds, (2, 7, 4))):                # suspended; resumed, by a secondary command buffer, and suspended; resumed
        vk.vkBeginCommandBuffer(c, vk.S('VkCommandBufferBeginInfo'))
        if k == 0: b.vk.vkCmdPipelineBarrier2(c, vk.S('VkDependencyInfo', imageMemoryBarrierCount=1, pImageMemoryBarriers=vk.S('VkImageMemoryBarrier2', srcStageMask=ALL, srcAccessMask=WRITE, dstStageMask=ALL, dstAccessMask=READ | WRITE, newLayout=1, srcQueueFamilyIndex=-1, dstQueueFamilyIndex=-1, image=i, subresourceRange=vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=1))))
        there(flags, c)
        if k == 1: vk.vkCmdExecuteCommands(c, 1, [second])
        else: draw(c, 10 + k, 5 + 20 * k, 7, 25, 50)
        vk.vkCmdEndRendering(c); vk.vkEndCommandBuffer(c)
    vk.vkQueueSubmit2(vk.queue, 1, vk.S('VkSubmitInfo2', commandBufferInfoCount=3, pCommandBufferInfos=[vk.S('VkCommandBufferSubmitInfo', commandBuffer=c) for c in cmds]), None); vk.begin(); b.barrier(); inside = lambda x, y, a, c, w, h: a <= x < a + w and c <= y < c + h
    b.out(i, W, H, 4, what='three command buffers and a secondary one', check=same([12 if inside(x, y, 45, 7, 25, 50) else 40 if inside(x, y, 30, 30, 40, 36) else 10 if inside(x, y, 5, 7, 25, 50) else 3 for y in range(H) for x in range(W)])); b.run()


@test
def counted_draws(b):
    vk = b.vk; W, H = 16, 8; vs = HEAD + 'layout(location=0) flat out uint n;void main(){uint k=uint(gl_VertexIndex);gl_Position=vec4((vec2(k%16u,k/16u)+0.5)/vec2(8,4)-1.0,0.5,1);gl_PointSize=1.0;n=k+1000u*uint(gl_InstanceIndex);}'; fs = HEAD + 'layout(location=0) flat in uint n;layout(location=0) out uint o;void main(){o=n;}'
    i, _ = vk.image(98, W, H, 0x13); v = vk.view(i, 98); p = b.pipeline(vs, fs, W, H, topology=0); vk.begin(); b.barrier((i, 1, 0, 1)); rows = b''.join(pack([1, 1, k, k + 1, 7]) for k in range(40)); indexed = b''.join(pack([1, 1, k, 60, k + 3]) for k in range(40)); at, more, index = b.room(rows), b.room(indexed), b.room(pack(list(range(40, 0, -1)))); counts = b.room(pack([0, 11, 99]))
    b.begin_rendering(W, H, [b.attachment(v, 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDrawIndirectCount(vk.cmd, b.mem, at, b.mem, counts + 4, 40, 20); vk.vkCmdDrawIndirectCount(vk.cmd, b.mem, at + 15 * 20, b.mem, counts + 8, 5, 20); vk.vkCmdDrawIndirectCount(vk.cmd, b.mem, at + 30 * 20, b.mem, counts, 5, 20); vk.vkCmdBindIndexBuffer(vk.cmd, b.mem, index, 1); vk.vkCmdDrawIndexedIndirectCount(vk.cmd, b.mem, more, b.mem, counts + 4, 10, 20); vk.vkCmdEndRendering(vk.cmd); b.barrier()
    want = [0] * (W * H)
    for k in [*range(11), *range(15, 20)]: want[k] = k + 1000 * (k + 1)
    for k in range(10): n = 40 - k + 60; want[n] = n + 1000 * (k + 3)
    b.out(i, W, H, 4, what='as many as a buffer says, and not more than asked', check=same(want)); b.run()


@test
def helpers(b):
    vk = b.vk; W, H = 24, 10; vk.begin(); i, _ = vk.image(107, W, H, 0x13); b.barrier((i, 1, 0, 1)); seen = b.room(pack([0] * W * H)); sl = b.set_layout([(0, 7, None)], 16); layout = b.layout([sl]); s = b.sets(sl, [(0, 7, None)])[0]; b.write(s, [(0, 7, (seen, W * H * 4))])
    fs = HEAD + '''#extension GL_EXT_demote_to_helper_invocation : require
#extension GL_EXT_terminate_invocation : require
layout(location=0) out uvec4 o;layout(std430,binding=0) buffer B{uint seen[];};void main(){uvec2 p=uvec2(gl_FragCoord.xy);float f=gl_FragCoord.x*3.0+gl_FragCoord.y*5.0;if((p.x+p.y)%3u==0u)demote;bool gone=helperInvocationEXT();float dx=dFdx(f*2.0),dy=dFdy(f*2.0);if(p.y==9u)terminateInvocation;atomicAdd(seen[p.y*24u+p.x],1u);o=uvec4(uint(dx),uint(dy),uint(gone)+1u,uint(gl_HelperInvocation)+7u);}'''
    p = b.pipeline(FULL, fs, W, H, (107,), layout); b.begin_rendering(W, H, [b.attachment(vk.view(i, 107), 1, 0, (4, 4, 4, 4))]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier(); lives = lambda x, y: (x + y) % 3 != 0 and y != 9
    b.out(i, W, H, 16, what='slopes beside pixels that are gone', check=same([v for y in range(H) for x in range(W) for v in ((6, 10, 1, 7) if lives(x, y) else (4, 4, 4, 4))])); b.expect('what they store', seen, W * H * 4, same([int(lives(x, y)) for y in range(H) for x in range(W)])); b.run()


@test
def upside_down(b):
    vk = b.vk; W, H = 16, 12; i, _ = vk.image(98, W, H, 0x13); vk.begin(); b.barrier((i, 1, 0, 1)); fs = HEAD + 'layout(location=0) out uint o;void main(){o=uint(gl_FragCoord.y)*100u+uint(gl_FrontFacing);}'; vs = HEAD + 'void main(){gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?1.0:-1.0/3.0-float(gl_VertexIndex)*0.0,0.5,1);gl_Position.y=gl_VertexIndex==2?6.0:-1.0/3.0;}'
    b.begin_rendering(W, H, [b.attachment(vk.view(i, 98), 1)])
    for k, box in enumerate(((0, 0, 8, 12), (8, 12, 8, -12))): vk.vkCmdBindPipeline(vk.cmd, 0, b.pipeline(vs, fs, W, H, viewport=box, dynamic=(1,))); vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(8 * k, 0, 8, H)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0)
    vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 4, what='a viewport of negative height', check=lambda raw: turned(words(raw), W, H)); b.run()


def turned(w, W, H):
    left = [w[y * W + 1] for y in range(H)]; right = [w[y * W + 9] for y in range(H)]; face = {v % 100 for v in left if v}, {v % 100 for v in right if v}
    if [v // 100 for v in left] != [0] * 4 + list(range(4, 12)): return 'upright: %s' % left
    if [v // 100 for v in right] != list(range(8)) + [0] * 4: return 'turned: %s' % right
    if face[0] | face[1] != {0, 1} or len(face[0]) != 1: return 'faces %s' % (face,)


@test
def depth_and_layouts(b):
    vk = b.vk; W, H = 33, 17; ds, _ = vk.image(129, W, H, 0x23 | 4, flags=0); color, _ = vk.image(98, W, H, 0x13); new = dict(DEPTH=1000241000, DEPTH_READ=1000241001, STENCIL=1000241002, STENCIL_READ=1000241003, READ=1000314000, ANY=1000314001); vk.begin()
    b.barrier((ds, 2, 0, new['DEPTH']), (ds, 4, 0, new['STENCIL']), (color, 1, 0, new['ANY'])); v, cv = vk.view(ds, 129, 6), vk.view(color, 98); face = vk.S('VkStencilOpState', passOp=3, compareOp=7, compareMask=255, writeMask=255); fs = HEAD + 'layout(location=0) out uint o;void main(){o=1u+uint(gl_FragCoord.x);}'
    deep = vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=1, stencilTestEnable=1, front=face, back=face); p = b.pipeline(FULL, fs, W, H, (98,), depth=129, stencil=129, deep=deep, dynamic=(1,))
    b.begin_rendering(W, H, [b.attachment(cv, 1, layout=new['ANY'])], depth=b.attachment(v, 1, 0, (bits(0.75), 0, 0, 0), new['DEPTH']), stencil=b.attachment(v, 1, 0, (0, 20, 0, 0), new['STENCIL'])); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(0, 0, 20, 10)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(10, 5, 20, 10)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd)
    b.barrier((ds, 2, new['DEPTH'], new['READ']), (ds, 4, new['STENCIL'], 6), (color, 1, new['ANY'], 6)); first = lambda x, y: x < 20 and y < 10; again = lambda x, y: 10 <= x < 30 and 5 <= y < 15
    b.out(color, W, H, 4, what='less than before, once', check=same([1 + x if first(x, y) or again(x, y) else 0 for y in range(H) for x in range(W)]), layout=6); n = W * H; at = b.room((n + 3) & ~3); vk.vkCmdCopyImageToBuffer(vk.cmd, ds, 6, b.mem, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=4, layerCount=1), imageExtent=vk.S('VkExtent3D', width=W, height=H, depth=1)))
    # the depth test fails in the overlap, whose stencil stays; 21 where drawn
    b.expect('stencil', at, (n + 3) & ~3, lambda raw: None if raw[:n] == bytes(21 if first(x, y) or again(x, y) else 20 for y in range(H) for x in range(W)) else 'is %s' % list(raw[:40])); b.run()


@test
def ways_to_be_read(b):
    """Every layout an image can be read in, for the aspects it lets a shader read: new values each time."""
    vk = b.vk; W, H = 20, 12; ds, _ = vk.image(129, W, H, 7, flags=0); i, _ = vk.image(98, W, H, 7); s = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')); data = pack([x * 1000 + 7 for x in range(W * H)]); READ_ONLY = 1000314000
    def read(name, view, layout, kind, value, want):
        at = b.room(4 * W * H); b.compute(HEAD + 'layout(local_size_x=4,local_size_y=4) in;layout(std430,binding=0) buffer O{uint v[];};layout(binding=1) uniform %s t;void main(){ivec2 g=ivec2(gl_GlobalInvocationID.xy);v[g.y*%d+g.x]=%s;}' % (kind, W, value % 'texelFetch(t,g,0).x'), [(0, 7, (at, 4 * W * H)), (1, 1, (s, view, layout))], (W // 4, H // 4, 1)); b.expect(name, at, 4 * W * H, same(want))
    vk.begin(); b.barrier((ds, 6, 0, 1), (i, 1, 0, 1)); b.fill(i, W, H, data); b.barrier((i, 1, 1, READ_ONLY)); read('color, only to be read', vk.view(i, 98), READ_ONLY, 'usampler2D', '%s', data); depth, stencil = vk.view(ds, 129, 2), vk.view(ds, 129, 4)
    for n, (name, layout, aspects) in enumerate((('for everything', 1, 6), ('for shaders', 5, 6), ('both read', 4, 6), ('only to be read', READ_ONLY, 6), ('depth read, stencil drawn', 1000117000, 2), ('depth drawn, stencil read', 1000117001, 4), ('depth alone', 1000241001, 2), ('stencil alone', 1000241003, 4))):
        moved = aspects if layout > 1000241000 and layout != READ_ONLY else 6; vk.vkCmdClearDepthStencilImage(vk.cmd, ds, 1, struct.pack('<fI', (n + 1) / 16, 17 * n + 3), 1, vk.S('VkImageSubresourceRange', aspectMask=6, levelCount=1, layerCount=1)); b.barrier((ds, moved, 1, layout))
        if aspects & 2: read('depth in the layout ' + name, depth, layout, 'sampler2D', 'uint(round(%s*4096.0))', [256 * (n + 1)] * (W * H))
        if aspects & 4: read('stencil in the layout ' + name, stencil, layout, 'usampler2D', '%s', [17 * n + 3] * (W * H))
        b.barrier((ds, moved, layout, 1))
    b.run()


@test
def steps_of_a_filter(b):
    """How finely the device filters is what it says: between two texels and between two levels, 0 on one side and 1 on the other."""
    vk = b.vk; N = 4096; i, _ = vk.image(76, 2, 1, 7, levels=2); s = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo', magFilter=1, minFilter=1, mipmapMode=1, addressModeU=2, addressModeV=2, maxLod=1.0)); vk.begin(); b.barrier((i, 1, 0, 1)); half = lambda x: struct.pack('<e', x)
    for level, w, data in ((0, 2, half(0) + half(1)), (1, 1, half(1) + half(0))): vk.vkCmdCopyBufferToImage(vk.cmd, b.mem, i, 1, 1, vk.S('VkBufferImageCopy', bufferOffset=b.room(data), imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, mipLevel=level, layerCount=1), imageExtent=vk.S('VkExtent3D', width=w, height=1, depth=1)))
    b.barrier(); v = vk.view(i, 76, levels=2)
    def look(raw, name=''):
        got = words(raw, 'f'); far = max(abs(x - k / N) for k, x in enumerate(got)); print('  %s: %d different values, at most %.5f (1/%.0f) from the exact one' % (name, len(set(got)), far, 1 / far)); return None if far <= 1 / 256 + 1 / 2048 else '%.5f off, more than a step of 1/256' % far
    for name, where in (('between texels', 'vec2(0.25+x*0.5,0.5),0.0'), ('between levels', 'vec2(0.0,0.5),x')):
        at = b.room(4 * N); b.compute(HEAD + 'layout(local_size_x=64) in;layout(std430,binding=0) buffer O{float v[];};layout(binding=1) uniform sampler2D t;void main(){uint k=gl_GlobalInvocationID.x;float x=float(k)/%d.0;v[k]=textureLod(t,%s).x;}' % (N, where), [(0, 7, (at, 4 * N)), (1, 1, (s, v))], (N // 64, 1, 1)); b.expect(name, at, 4 * N, lambda raw, name=name: look(raw, name))
    b.run()


@test
def made_or_not(b):
    vk = b.vk; layout = b.layout([]); p = vk.put(b'\xff' * 8); source = HEAD + 'layout(local_size_x=1) in;void main(){}'; info = lambda flags, more=None: vk.S('VkComputePipelineCreateInfo', pNext=more, flags=flags, stage=vk.S('VkPipelineShaderStageCreateInfo', stage=32, module=b.shader(source, 'comp'), pName='main'), layout=layout)
    b.answer('only if it need not be compiled', 'vkCreateComputePipelines', vk.device, None, 1, info(0x100), None, At(p), want=1000297000); b.said('and then none', p, 8, same([0, 0])); told = [vk.room(16) for _ in range(2)]
    q = vk.new(); vk.vkCreateComputePipelines(vk.device, None, 1, info(0, vk.S('VkPipelineCreationFeedbackCreateInfo', pPipelineCreationFeedback=At(told[0]), pipelineStageCreationFeedbackCount=1, pPipelineStageCreationFeedbacks=At(told[1]))), None, vk.out(q)[1]); b.said('how long it took', told[0], 16, lambda raw: None if words(raw)[0] & 1 and struct.unpack_from('<Q', raw, 8)[0] else 'says %s' % (words(raw),))
    vk.make('vkCreatePipelineCache', vk.S('VkPipelineCacheCreateInfo', flags=1)); m = vk.room(8); vk.vkGetDeviceGroupPeerMemoryFeatures; b.said('nothing', m, 8, same([0, 0]))


@test
def blocks_as_numbers(b):
    """Compressed images seen as numbers, a number a block, at every level: stored to, drawn into, read."""
    vk = b.vk; r = random.Random(6)
    for fmt, size, plain, glsl, w, h in ((147, 8, 101, 'rg32ui', 28, 20), (151, 16, 107, 'rgba32ui', 65, 34), (147, 8, 101, 'rg32ui', 130, 67), (151, 16, 107, 'rgba32ui', 300, 133)):
        levels = max(w, h).bit_length(); i, _ = vk.image(fmt, w, h, 0x1F, levels=levels, flags=0x8 | 0x80 | 0x100); vk.begin(); b.barrier((i, 1, 0, 1)); kind = 'uvec2' if size == 8 else 'uvec4'
        for l in range(levels):
            lw, lh = max(1, w >> l), max(1, h >> l); bw, bh = (lw + 3) // 4, (lh + 3) // 4; n = bw * bh * size; data = r.randbytes(n); v = vk.make('vkCreateImageView', vk.S('VkImageViewCreateInfo', pNext=vk.S('VkImageViewUsageCreateInfo', usage=0x1C), image=i, viewType=1, format=plain, subresourceRange=vk.S('VkImageSubresourceRange', aspectMask=1, baseMipLevel=l, levelCount=1, layerCount=1)))
            region = lambda at: vk.S('VkBufferImageCopy2', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, mipLevel=l, layerCount=1), imageExtent=vk.S('VkExtent3D', width=lw, height=lh, depth=1)); into, back = b.room(n), b.room(n + 16)
            if l % 3 == 2:                              # drawn: every block says where it is
                fs = HEAD + 'layout(location=0) out uvec4 o;void main(){o=uvec4(gl_FragCoord.xy,7,9);}'; vk.vkCmdBindPipeline(vk.cmd, 0, b.pipeline(FULL, fs, bw, bh, (plain,))); b.begin_rendering(bw, bh, [b.attachment(v, 1, 0, (5, 5, 5, 5))]); vk.vkCmdBindPipeline(vk.cmd, 0, b.pipeline(FULL, fs, bw, bh, (plain,))); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
                data = b''.join(pack([x, y, 7, 9][:size // 4]) for y in range(bh) for x in range(bw))
            else: b.compute(HEAD + 'layout(local_size_x=8,local_size_y=8) in;layout(std430,binding=0) buffer I{%s v[];};layout(binding=1,%s) uniform writeonly uimage2D i;void main(){uvec2 g=gl_GlobalInvocationID.xy;if(g.x<%du&&g.y<%du)imageStore(i,ivec2(g),uvec4(v[g.y*%du+g.x]%s));}' % (kind, glsl, bw, bh, bw, ',0,0' if size == 8 else ''), [(0, 7, (b.room(data), n)), (1, 3, v)], ((bw + 7) // 8, (bh + 7) // 8, 1))
            vk.vkCmdCopyImageToBuffer2(vk.cmd, vk.S('VkCopyImageToBufferInfo2', srcImage=i, srcImageLayout=1, dstBuffer=b.mem, regionCount=1, pRegions=region(into))); b.expect('level %d of %dx%d in format %d' % (l, w, h, fmt), into, n, same(data)); sampler = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo'))
            b.compute(HEAD + 'layout(local_size_x=8,local_size_y=8) in;layout(std430,binding=0) buffer O{uvec4 size;%s v[];};layout(binding=1) uniform usampler2D t;void main(){uvec2 g=gl_GlobalInvocationID.xy;size=uvec4(textureSize(t,0),0,0);if(g.x<%du&&g.y<%du)v[g.y*%du+g.x]=%s(texelFetch(t,ivec2(g),0));}' % (kind, bw, bh, bw, kind), [(0, 7, (back, n + 16)), (1, 1, (sampler, v))], ((bw + 7) // 8, (bh + 7) // 8, 1))
            b.expect('level %d of %dx%d in format %d, read again' % (l, w, h, fmt), back, n + 16, same(pack([bw, bh, 0, 0]) + data))
        b.run()


@test
def its_own_input(b):
    """A subpass that reads what it has drawn: a barrier in between, and a query that goes on across it."""
    vk = b.vk; W, H = 40, 25; i, _ = vk.image(98, W, H, 0x93); v = vk.view(i, 98); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=0, queryCount=2)); vk.vkResetQueryPool(vk.device, q, 0, 2); ref = vk.S('VkAttachmentReference', attachment=0, layout=1)
    rp = vk.make('vkCreateRenderPass', vk.S('VkRenderPassCreateInfo', attachmentCount=1, pAttachments=vk.S('VkAttachmentDescription', format=98, samples=1, loadOp=1, storeOp=0, stencilLoadOp=2, stencilStoreOp=1, initialLayout=1, finalLayout=1), subpassCount=1, pSubpasses=vk.S('VkSubpassDescription', inputAttachmentCount=1, pInputAttachments=ref, colorAttachmentCount=1, pColorAttachments=ref),
        dependencyCount=1, pDependencies=vk.S('VkSubpassDependency', srcStageMask=0x400, dstStageMask=0x80, srcAccessMask=0x100, dstAccessMask=0x10, dependencyFlags=1)))
    fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=1, pAttachments=[v], width=W, height=H, layers=1)); binds = [(0, 10, v)]; sl = b.set_layout(binds, 16); layout = b.layout([sl]); s = b.sets(sl, binds)[0]; b.write(s, binds)
    first = b.pipeline(FULL, HEAD + 'layout(location=0) out uint o;void main(){o=uint(gl_FragCoord.x)+uint(gl_FragCoord.y)*100u+1u;}', W, H, layout=layout, render_pass=rp); second = b.pipeline(FULL, HEAD + 'layout(input_attachment_index=0,binding=0) uniform usubpassInput i;layout(location=0) out uint o;void main(){o=subpassLoad(i).x*3u+1u;}', W, H, layout=layout, render_pass=rp, dynamic=(1,))
    vk.begin(); b.barrier((i, 1, 0, 1)); vk.vkCmdBeginRenderPass(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=b.rect(0, 0, W, H), clearValueCount=1, pClearValues=pack([6, 0, 0, 0])), 0); vk.vkCmdBindPipeline(vk.cmd, 0, first); vk.vkCmdBeginQuery(vk.cmd, q, 0, 1); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdBindPipeline(vk.cmd, 0, second); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None)
    for box in ((5, 3, 30, 20), (20, 0, 10, 10)): vk.vkCmdPipelineBarrier(vk.cmd, 0x400, 0x80, 1, 1, vk.S('VkMemoryBarrier', srcAccessMask=0x100, dstAccessMask=0x10), 0, None, 0, None); vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(*box)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0)
    vk.vkCmdEndQuery(vk.cmd, q, 0); vk.vkCmdEndRenderPass(vk.cmd); b.barrier(); at = b.room(4); vk.vkCmdCopyQueryPoolResults(vk.cmd, q, 0, 1, b.mem, at, 4, 2); b.expect('all three draws are counted', at, 4, same([W * H + 700]))

    def value(x, y):
        n = x + y * 100 + 1
        for a, c, w, h in ((5, 3, 30, 20), (20, 0, 10, 10)): n = n * 3 + 1 if a <= x < a + w and c <= y < c + h else n
        return n
    b.out(i, W, H, 4, what='drawn from what was there', check=same([value(x, y) for y in range(H) for x in range(W)])); b.run()


@test
def second_hands(b):
    """Secondary command buffers with renderings and dispatches of their own, used twice, and queries around them."""
    vk = b.vk; W, H = 30, 20; i, _ = vk.image(98, W, H, 0x13); v = vk.view(i, 98); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=0, queryCount=3)); layout = b.layout([], 16, 4); p = b.pipeline(FULL, HEAD + 'layout(push_constant) uniform P{uint n;};layout(location=0) out uint o;void main(){o=n;}', W, H, layout=layout, dynamic=(1,)); whole, inside = b.commands(2, 1)
    def draw(c, n, x, y, w, h): vk.vkCmdBindPipeline(c, 0, p); vk.vkCmdSetScissor(c, 0, 1, b.rect(x, y, w, h)); vk.vkCmdPushConstants(c, layout, 16, 0, 4, pack([n])); vk.vkCmdDraw(c, 3, 1, 0, 0)
    vk.vkBeginCommandBuffer(whole, vk.S('VkCommandBufferBeginInfo', flags=4, pInheritanceInfo=vk.S('VkCommandBufferInheritanceInfo', occlusionQueryEnable=1, queryFlags=1))); mine = vk.cmd; vk.cmd = whole; count = b.room(pack([0])); b.compute(HEAD + 'layout(local_size_x=1) in;layout(std430,binding=0) buffer B{uint n;};void main(){n+=5u;}', [(0, 7, (count, 4))]); vk.cmd = mine
    b.begin_rendering(W, H, [b.attachment(v, 0)], cmd=whole, area=b.rect(2, 2, 20, 10)); draw(whole, 70, 2, 2, 7, 5); vk.vkCmdEndRendering(whole); vk.vkEndCommandBuffer(whole)
    vk.vkBeginCommandBuffer(inside, vk.S('VkCommandBufferBeginInfo', flags=6, pInheritanceInfo=vk.S('VkCommandBufferInheritanceInfo', pNext=vk.S('VkCommandBufferInheritanceRenderingInfo', colorAttachmentCount=1, pColorAttachmentFormats=[98], rasterizationSamples=1), occlusionQueryEnable=1, queryFlags=1))); draw(inside, 80, 5, 5, 4, 4)
    vk.vkCmdClearAttachments(inside, 1, vk.S('VkClearAttachment', aspectMask=1, colorAttachment=0, clearValue=pack([90, 0, 0, 0])), 1, vk.S('VkClearRect', rect=b.rect(20, 15, 5, 5), layerCount=1)); vk.vkEndCommandBuffer(inside)
    vk.begin(); b.barrier((i, 1, 0, 1)); vk.vkCmdResetQueryPool(vk.cmd, q, 0, 3); vk.vkCmdClearColorImage(vk.cmd, i, 1, pack([9, 0, 0, 0]), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=1)); b.barrier(); vk.vkCmdBeginQuery(vk.cmd, q, 0, 1); vk.vkCmdExecuteCommands(vk.cmd, 2, [whole, whole]); vk.vkCmdEndQuery(vk.cmd, q, 0); b.barrier()
    b.begin_rendering(W, H, [b.attachment(v, 0)], flags=1); vk.vkCmdBeginQuery(vk.cmd, q, 1, 1); vk.vkCmdExecuteCommands(vk.cmd, 1, [inside]); vk.vkCmdEndQuery(vk.cmd, q, 1); vk.vkCmdEndRendering(vk.cmd); b.barrier(); vk.vkCmdBeginQuery(vk.cmd, q, 2, 0)
    for n in (1, 2): b.begin_rendering(W, H, [b.attachment(v, 0)]); draw(vk.cmd, n * 11, 12 + n, 6, 2, 3); vk.vkCmdEndRendering(vk.cmd); b.barrier()
    vk.vkCmdEndQuery(vk.cmd, q, 2); at = b.room(12); vk.vkCmdCopyQueryPoolResults(vk.cmd, q, 0, 3, b.mem, at, 4, 2); b.expect('counted around passes, through a secondary, and around two', at, 12, same([70, 16, 12])); b.expect('dispatched twice', count, 4, same([10])); hit = lambda x, y, a, c, w, h: a <= x < a + w and c <= y < c + h
    b.out(i, W, H, 4, what='what was drawn', check=same([22 if hit(x, y, 14, 6, 2, 3) else 11 if hit(x, y, 13, 6, 2, 3) else 90 if hit(x, y, 20, 15, 5, 5) else 80 if hit(x, y, 5, 5, 4, 4) else 70 if hit(x, y, 2, 2, 7, 5) else 9 for y in range(H) for x in range(W)])); b.run()


@test
def odd_places(b):
    """Copies between images and buffers at every offset a texel allows, with rows of any length."""
    vk = b.vk; r = random.Random(7); vk.begin()
    for fmt, size in ((9, 1), (13, 1), (16, 2), (74, 2), (4, 2), (37, 4), (101, 8)):
        W, H = 11, 7; i, _ = vk.image(fmt, W, H, 3); b.barrier((i, 1, 0, 1)); row, rows = W + 3, H + 2; data = r.randbytes(row * rows * size + 64); at = b.room(data); back = b.room(len(data)); a, c = size * 5, size * 3; old = b'\xEE' * len(data)
        part = lambda place, x, y, w, h: vk.S('VkBufferImageCopy', bufferOffset=place, bufferRowLength=row, bufferImageHeight=rows, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=1, layerCount=1), imageOffset=vk.S('VkOffset3D', x=x, y=y), imageExtent=vk.S('VkExtent3D', width=w, height=h, depth=1))
        vk.vkCmdCopyBufferToImage(vk.cmd, b.mem, i, 1, 1, part(at + a, 0, 0, W, H)); b.barrier(); vk.vkCmdCopyImageToBuffer(vk.cmd, i, 1, b.mem, 1, part(back + c, 1, 2, 9, 4)); want = bytearray(old)
        for y in range(4): p = c + y * row * size; f = a + ((y + 2) * row + 1) * size; want[p:p + 9 * size] = data[f:f + 9 * size]
        b.expect('format %d' % fmt, back, len(data), same(bytes(want[:len(data) & ~3])))
    b.run()


@test
def arrays_of_resources(b):
    """An element chosen while the shader runs, of buffers, images and samplers."""
    vk = b.vk; r = random.Random(8); N = 5; vk.begin(); into = b.room(4096); ubo = [[r.getrandbits(32) for _ in range(8)] for _ in range(N)]; ssbo = [[r.getrandbits(32) for _ in range(8)] for _ in range(N)]; pictures = [r.randbytes(16 * 4) for _ in range(N)]; stores = []; views = []
    nearest = [vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo', addressModeU=2 if k % 2 else 0, addressModeV=2)) for k in range(N)]
    for k in range(N): i, _ = vk.image(98, 4, 4, 6); b.barrier((i, 1, 0, 1)); b.fill(i, 4, 4, pictures[k]); views.append(vk.view(i, 98)); s, _ = vk.image(98, 4, 4, 0xB); b.barrier((s, 1, 0, 1)); b.fill(s, 4, 4, bytes(64)); stores.append((s, vk.view(s, 98)))
    kinds = {0: 7, 1: 6, 2: 7, 3: 1, 4: 3, 5: 2, 6: 0}; count = lambda k: 1 if k == 0 else N; sl = vk.make('vkCreateDescriptorSetLayout', vk.S('VkDescriptorSetLayoutCreateInfo', bindingCount=7, pBindings=[vk.S('VkDescriptorSetLayoutBinding', binding=k, descriptorType=t, descriptorCount=count(k), stageFlags=32) for k, t in kinds.items()]))
    dp = vk.make('vkCreateDescriptorPool', vk.S('VkDescriptorPoolCreateInfo', maxSets=1, poolSizeCount=6, pPoolSizes=[vk.S('VkDescriptorPoolSize', type=t, descriptorCount=2 * N) for t in sorted(set(kinds.values()))])); s = vk.new(); vk.vkAllocateDescriptorSets(vk.device, vk.S('VkDescriptorSetAllocateInfo', descriptorPool=dp, descriptorSetCount=1, pSetLayouts=[sl]), vk.out(s)[1])
    buffers = lambda rows: [vk.S('VkDescriptorBufferInfo', buffer=b.mem, offset=b.room(pack(x)), range=32) for x in rows]; image = lambda k, v: vk.S('VkDescriptorImageInfo', sampler=nearest[k], imageView=v, imageLayout=1)
    infos = {0: dict(pBufferInfo=[vk.S('VkDescriptorBufferInfo', buffer=b.mem, offset=into, range=4096)]), 1: dict(pBufferInfo=buffers(ubo)), 2: dict(pBufferInfo=buffers(ssbo)), 3: dict(pImageInfo=[image(k, views[k]) for k in range(N)]), 4: dict(pImageInfo=[image(k, stores[k][1]) for k in range(N)]), 5: dict(pImageInfo=[image(k, views[N - 1 - k]) for k in range(N)]), 6: dict(pImageInfo=[image(k, views[k]) for k in range(N)])}
    vk.vkUpdateDescriptorSets(vk.device, 7, [vk.S('VkWriteDescriptorSet', dstSet=s, dstBinding=k, descriptorType=t, descriptorCount=count(k), **infos[k]) for k, t in kinds.items()], 0, None)
    layout = b.layout([sl], 32, 4); p = b.program(HEAD + '''layout(local_size_x=16) in;layout(push_constant) uniform P{uint n;};layout(std430,binding=0) buffer O{uint o[];};layout(binding=1) uniform U{uvec4 v[2];}u[5];layout(std430,binding=2) buffer B{uint v[];}s[5];
layout(binding=3) uniform usampler2D t[5];layout(binding=4,r32ui) uniform uimage2D i[5];layout(binding=5) uniform utexture2D x[5];layout(binding=6) uniform sampler m[5];
void main(){uint k=gl_LocalInvocationID.x,at=n*96u+k;ivec2 c=ivec2(k&3u,k>>2);o[at]=u[n].v[k>>3][k&3u];o[at+16u]=s[(n+2u)%5u].v[k&7u];o[at+32u]=texelFetch(t[n],c,0).x;o[at+48u]=textureLod(usampler2D(x[n],m[(n+1u)%5u]),(vec2(c)+0.5)/4.0+vec2(1.0,0.0),0.0).x;imageStore(i[n],c,uvec4(k+n*100u));
memoryBarrier();barrier();o[at+64u]=imageLoad(i[n],ivec2(3-c.x,c.y)).x;for(uint j=0u;j<5u;j++)if(j%2u==n%2u)o[at+80u]+=u[j].v[0].x^texelFetch(t[j],c,0).x;}''', layout)
    vk.wipe(b.up, into, 0, 4096); vk.vkCmdBindPipeline(vk.cmd, 1, p); vk.vkCmdBindDescriptorSets(vk.cmd, 1, layout, 0, 1, [s], 0, None); want = []
    for n in range(N):
        vk.vkCmdPushConstants(vk.cmd, layout, 32, 0, 4, pack([n])); vk.vkCmdDispatch(vk.cmd, 1, 1, 1); b.barrier(); t = [words(x) for x in pictures]; wrap = lambda k, m: k if m % 2 == 0 else (k | 3)            # one to the right: repeated, or held at the edge
        want += [ubo[n][(k >> 3) * 4 + (k & 3)] for k in range(16)] + [ssbo[(n + 2) % 5][k & 7] for k in range(16)] + list(t[n]) + [t[N - 1 - n][wrap(k, (n + 1) % 5)] for k in range(16)] + [(k ^ 3) + n * 100 for k in range(16)] + [sum(ubo[j][0] ^ t[j][k] for j in range(5) if j % 2 == n % 2) & 0xFFFFFFFF for k in range(16)]
    b.expect('six ways', into, len(want) * 4, same(want))
    for k, (i, _) in enumerate(stores): b.out(i, 4, 4, 4, what='stored image %d' % k, check=same([j + k * 100 for j in range(16)]))
    b.run()


@test
def tests_before_shaders(b):
    """A shader that asks for the depth and stencil tests first stores nothing for pixels that fail them, and its depth is
    written though it throws the pixel away. And how long hidden layers take."""
    vk = b.vk
    for W, H, grows in ((64, 64, 0), (130, 70, 0), (130, 70, 1)):
        ds, _ = vk.image(129, W, H, 0x21); i, _ = vk.image(98, W, H, 0x13); v, cv = vk.view(ds, 129, 6), vk.view(i, 98); seen = b.room(pack([0] * W * H)); sl = b.set_layout([(0, 7, None)], 16); layout = b.layout([sl], 16, 4); s = b.sets(sl, [(0, 7, None)])[0]; b.write(s, [(0, 7, (seen, W * H * 4))]); compare = 4 if grows else 1
        vs = HEAD + 'layout(constant_id=0) const uint n=0u;void main(){gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0,0.25*float(1+gl_InstanceIndex),1);}'; body = 'layout(location=0) out uint o;layout(push_constant) uniform P{uint n;};layout(std430,binding=0) buffer B{uint seen[];};void main(){uvec2 p=uvec2(gl_FragCoord.xy);atomicAdd(seen[p.y*%du+p.x],n);if(n==16u&&p.x%%2u==0u)discard;o=n;}' % W
        deep = vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=compare); p = b.pipeline(vs, HEAD + 'layout(early_fragment_tests) in;' + body, W, H, (98,), layout, depth=129, stencil=129, deep=deep, dynamic=(1,)); vk.begin(); b.barrier((ds, 6, 0, 1), (i, 1, 0, 1))
        b.begin_rendering(W, H, [b.attachment(cv, 1)], depth=b.attachment(v, 1, 0, (bits(0.0 if grows else 1.0), 0, 0, 0)), stencil=b.attachment(v, 1, 0)); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None)
        # near the eye on the left, then farther away everywhere: hidden on the left; then nearest, thrown away in every other column; then in between
        order = ((1, 1, (0, 0, W // 2, H)), (4, 0, (0, 0, W, H)), (16, 2, (0, 0, W, H // 2)), (64, 1, (0, 0, W, H))) if grows else ((1, 1, (0, 0, W // 2, H)), (4, 2, (0, 0, W, H)), (16, 0, (0, 0, W, H // 2)), (64, 1, (0, 0, W, H)))
        depth = [[0.0 if grows else 1.0] * W for _ in range(H)]; count = [[0] * W for _ in range(H)]; color = [[0] * W for _ in range(H)]
        for n, layer, box in order:
            vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(*box)); vk.vkCmdPushConstants(vk.cmd, layout, 16, 0, 4, pack([n])); vk.vkCmdDraw(vk.cmd, 3, 1, 0, layer); z = 0.25 * (1 + layer)
            for y in range(box[1], box[1] + box[3]):
                for x in range(box[0], box[0] + box[2]):
                    if z > depth[y][x] if grows else z < depth[y][x]:
                        depth[y][x] = z; count[y][x] += n
                        if n != 16 or x % 2: color[y][x] = n
        vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 4, what='colors, %dx%d' % (W, H), check=same(sum(color, []))); b.expect('what the shaders counted, %dx%d' % (W, H), seen, W * H * 4, same(sum(count, []))); b.run()
    # thirty layers over a whole screen, from the front to the back and the other way round
    W, H = 640, 480; ds, _ = vk.image(126, W, H, 0x20); i, _ = vk.image(37, W, H, 0x11); v, cv = vk.view(ds, 126, 2), vk.view(i, 37); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=2, queryCount=4)); vk.vkResetQueryPool(vk.device, q, 0, 4); times = []; vk.begin(); b.barrier((ds, 2, 0, 1), (i, 1, 0, 1))
    fs = HEAD + 'layout(location=0) out vec4 o;void main(){vec2 p=gl_FragCoord.xy*0.01;for(int k=0;k<6;k++)p=sin(p.yx*1.7+vec2(k,0.3));o=vec4(p,0,1);}'; deep = vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=1)
    for k, sign in enumerate((1, -1)):
        vs = HEAD + 'void main(){float z=0.02*float(gl_InstanceIndex+1);gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0,%s,1);}' % ('z' if sign > 0 else '0.9-z'); p = b.pipeline(vs, fs, W, H, (37,), depth=126, deep=deep); vk.vkCmdWriteTimestamp2(vk.cmd, ALL, q, 2 * k)
        b.begin_rendering(W, H, [b.attachment(cv, 1)], depth=b.attachment(v, 1, 1, (bits(1.0), 0, 0, 0))); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, 3, 30, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier(); vk.vkCmdWriteTimestamp2(vk.cmd, ALL, q, 2 * k + 1)
    b.run(); t = vk.room(32); vk.vkGetQueryPoolResults(vk.device, q, 0, 4, 32, At(t), 8, 1)

    def look(raw):
        t = struct.unpack('<4Q', raw); near, far = t[1] - t[0], t[3] - t[2]; print('  thirty layers: %d us from the front, %d us from the back' % (near, far)); return None if near * 3 < far else 'hidden layers cost time: %d us against %d us' % (near, far)
    b.said('hidden layers', t, 32, look)


@test
def one_after_another(b):
    """Hundreds of draws in the same state, which share a record: each with its own numbers, the later over the earlier. In the
    primary, in a secondary that runs twice, and with indices, where a plain draw and a new state come in between."""
    vk = b.vk; W, H = 40, 25; vs = HEAD + 'layout(location=0) flat out uint n;void main(){uint k=uint(gl_VertexIndex);gl_Position=vec4((vec2(k%40u,k/40u)+0.5)/vec2(20,12.5)-1.0,0.5,1);gl_PointSize=1.0;n=k+1000u*uint(gl_InstanceIndex);}'; fs = HEAD + 'layout(location=0) flat in uint n;layout(location=0) out uint o;void main(){o=n;}'
    images = [vk.image(98, W, H, 0x13)[0] for _ in range(4)]; views = [vk.view(i, 98) for i in images]; p = b.pipeline(vs, fs, W, H, topology=0, dynamic=(1,)); index = b.room(pack([999 - k for k in range(1000)])); inside, = b.commands(1, 1)
    def paint(want, points, first, instances):
        for n in range(first, first + instances):
            for k in points:
                if k < W * H: want[k] = k + 1000 * n
    def plain(c, want):
        vk.vkCmdBindPipeline(c, 0, p); vk.vkCmdSetScissor(c, 0, 1, b.rect(0, 0, W, H))
        for k in range(700): count, instances, first, instance = 1 + k % 3, 1 + (k % 5 == 0), k * 7 % 1000, 1 + k % 9; vk.vkCmdDraw(c, count, instances, first, instance); paint(want, range(first, first + count), instance, instances)
        return want
    def indexed(c, want):
        vk.vkCmdBindPipeline(c, 0, p); vk.vkCmdSetScissor(c, 0, 1, b.rect(0, 0, W, H)); vk.vkCmdBindIndexBuffer(c, b.mem, index, 1)
        for k in range(600):
            count, instances, first, more, instance = 1 + k % 4, 1 + (k % 7 == 0), k, (k * 11) % 200 - 100, 2 + k % 5
            if 999 - first - count + 1 + more < 0: more = 0
            vk.vkCmdDrawIndexed(c, count, instances, first, more, instance); paint(want, [999 - n + more for n in range(first, first + count)], instance, instances)
            if k % 100 == 50: vk.vkCmdDraw(c, 5, 1, k, 77); paint(want, range(k, k + 5), 77, 1)
            if k % 150 == 90: vk.vkCmdSetScissor(c, 0, 1, b.rect(0, 0, W, H))
        return want
    vk.vkBeginCommandBuffer(inside, vk.S('VkCommandBufferBeginInfo', flags=6, pInheritanceInfo=vk.S('VkCommandBufferInheritanceInfo', pNext=vk.S('VkCommandBufferInheritanceRenderingInfo', colorAttachmentCount=1, pColorAttachmentFormats=[98], rasterizationSamples=1)))); wants = [None, plain(inside, [0] * (W * H)), None, None]; wants[2] = wants[1]; vk.vkEndCommandBuffer(inside)
    vk.begin(); b.barrier(*[(i, 1, 0, 1) for i in images])
    for n in range(4):
        b.begin_rendering(W, H, [b.attachment(views[n], 1)], flags=int(n in (1, 2)))
        if n in (1, 2): vk.vkCmdExecuteCommands(vk.cmd, 1, [inside])
        else: wants[n] = (plain if n == 0 else indexed)(vk.cmd, [0] * (W * H))
        vk.vkCmdEndRendering(vk.cmd); b.barrier()
    for n, name in enumerate(('in the primary', 'in a secondary', 'in the secondary again', 'with indices')): b.out(images[n], W, H, 4, what=name, check=same(wants[n]))
    b.run()


@test
def tests_after_shaders(b):
    """A shader that stores runs for every pixel, also where the depth or stencil test then keeps it out of the picture."""
    vk = b.vk; W, H = 48, 36; face = lambda op: vk.S('VkStencilOpState', failOp=0, passOp=0, depthFailOp=0, compareOp=op, compareMask=255, writeMask=255, reference=3); left = lambda x, y: x < 20
    for name, depth, stencil, drawn in (('nearer', 1, None, left), ('never by depth', 0, None, lambda x, y: False), ('equal', 2, None, lambda x, y: False), ('never by stencil', 7, 0, lambda x, y: False), ('by an equal stencil', 7, 2, left)):
        ds, _ = vk.image(129, W, H, 0x22, flags=0); i, _ = vk.image(98, W, H, 0x13); v, cv = vk.view(ds, 129, 6), vk.view(i, 98); seen = b.room(pack([0] * W * H)); binds = [(0, 7, (seen, W * H * 4))]; sl = b.set_layout(binds, 16); layout = b.layout([sl]); s = b.sets(sl, binds)[0]; b.write(s, binds)
        fs = HEAD + 'layout(location=0) out uint o;layout(std430,binding=0) buffer B{uint seen[];};void main(){uvec2 p=uvec2(gl_FragCoord.xy);atomicAdd(seen[p.y*%du+p.x],1u);o=5u;}' % W; more = dict(stencilTestEnable=1, front=face(stencil), back=face(stencil)) if stencil is not None else {}
        p = b.pipeline(FULL, fs, W, H, (98,), layout, depth=129, stencil=129, deep=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=depth, **more)); vk.begin(); b.barrier((ds, 6, 0, 1), (i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(cv, 1)], depth=b.attachment(v, 1, 0, (bits(0.25), 0, 0, 0)), stencil=b.attachment(v, 1, 0, (0, 1, 0, 0)))
        vk.vkCmdClearAttachments(vk.cmd, 1, vk.S('VkClearAttachment', aspectMask=6, clearValue=struct.pack('<fI', 0.75, 3)), 1, vk.S('VkClearRect', rect=b.rect(0, 0, 20, H), layerCount=1)); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
        b.expect('%s: every pixel stored' % name, seen, W * H * 4, same([1] * (W * H))); b.out(i, W, H, 4, what='%s: what was drawn' % name, check=same([5 if drawn(x, y) else 0 for y in range(H) for x in range(W)])); b.run()


@test
def tests_before_nothing(b):
    """The tests first, and then a shader that throws every pixel away, or draws no color at all: it stores for the pixels that
    pass, and their depth and stencil are written; the depth it names itself is not."""
    vk = b.vk; W, H = 48, 36; face = vk.S('VkStencilOpState', failOp=0, passOp=3, depthFailOp=0, compareOp=7, compareMask=255, writeMask=255)
    for name, body, formats in (('all thrown away', 'layout(location=0) out uint o;%satomicAdd(seen[p.y*%du+p.x],1u);gl_FragDepth=0.1;o=5u;discard;}', (98,)), ('all thrown away, floats', 'layout(location=0) out vec4 o;%satomicAdd(seen[p.y*%du+p.x],1u);o=vec4(1);discard;}', (37,)), ('no color', '%satomicAdd(seen[p.y*%du+p.x],1u);}', (98,)), ('no attachment', '%satomicAdd(seen[p.y*%du+p.x],1u);gl_FragDepth=0.1;}', ())):
        ds, _ = vk.image(129, W, H, 0x23, flags=0); v = vk.view(ds, 129, 6); colors = [(vk.image(f, W, H, 0x13)[0], f) for f in formats]; seen = b.room(pack([0] * W * H)); binds = [(0, 7, (seen, W * H * 4))]; sl = b.set_layout(binds, 16); layout = b.layout([sl]); s = b.sets(sl, binds)[0]; b.write(s, binds)
        fs = HEAD + 'layout(early_fragment_tests) in;layout(std430,binding=0) buffer B{uint seen[];};' + body % ('void main(){uvec2 p=uvec2(gl_FragCoord.xy);', W); p = b.pipeline(FULL, fs, W, H, formats, layout, depth=129, stencil=129, deep=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=1, stencilTestEnable=1, front=face, back=face))
        vk.begin(); b.barrier((ds, 6, 0, 1), *[(i, 1, 0, 1) for i, _ in colors]); b.begin_rendering(W, H, [b.attachment(vk.view(i, f), 1) for i, f in colors], depth=b.attachment(v, 1, 0, (bits(0.25), 0, 0, 0)), stencil=b.attachment(v, 1, 0, (0, 1, 0, 0)))
        vk.vkCmdClearAttachments(vk.cmd, 1, vk.S('VkClearAttachment', aspectMask=6, clearValue=struct.pack('<fI', 0.75, 3)), 1, vk.S('VkClearRect', rect=b.rect(0, 0, 20, H), layerCount=1)); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
        b.expect('%s: stored where the tests pass' % name, seen, W * H * 4, same([int(x < 20) for y in range(H) for x in range(W)])); b.out(ds, W, H, 1, what='%s: stencil' % name, aspect=4, check=lambda raw: None if raw == bytes(4 if x < 20 else 1 for y in range(H) for x in range(W)) else 'is %s' % list(raw[:24]))
        b.out(ds, W, H, 4, what='%s: depth' % name, aspect=2, check=lambda raw: None if all(abs((d & 0xFFFFFF) / 0xFFFFFF - (0.5 if k % W < 20 else 0.25)) < 1e-6 for k, d in enumerate(words(raw))) else 'is %s' % [round((d & 0xFFFFFF) / 0xFFFFFF, 4) for d in words(raw)[:24]])
        for i, _ in colors: b.out(i, W, H, 4, what='%s: color' % name, check=same([0] * (W * H)))
        b.run()


@test
def counted_without_images(b):
    """A pass without attachments has the samples of its pipeline, and a query counts them."""
    vk = b.vk; W, H = 70, 40; q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=0, queryCount=2)); vk.begin(); vk.vkCmdResetQueryPool(vk.cmd, q, 0, 2)
    for n, samples in enumerate((1, 4)):
        p = b.pipeline(FULL, HEAD + 'void main(){}', W, H, (), samples=samples, dynamic=(1,)); b.begin_rendering(W, H, []); vk.vkCmdBeginQuery(vk.cmd, q, n, 1); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(3, 5, 41, 23)); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndQuery(vk.cmd, q, n); vk.vkCmdEndRendering(vk.cmd); b.barrier()
    at = b.room(8); vk.vkCmdCopyQueryPoolResults(vk.cmd, q, 0, 2, b.mem, at, 4, 2); b.expect('with one sample and with four', at, 8, same([41 * 23, 4 * 41 * 23])); b.run()


@test
def draw_parameters(b):
    """A draw's first vertex, its first instance and its number, said to the vertex shader."""
    vk = b.vk; W, H = 16, 8; body = 'layout(location=0) flat out uvec4 n;void main(){uint k=uint(gl_VertexIndex);gl_Position=vec4((vec2(k%16u,k/16u)+0.5)/vec2(8,4)-1.0,0.5,1);gl_PointSize=1.0;n=uvec4(gl_BaseVertex,gl_BaseInstance,gl_DrawID,gl_InstanceIndex);}'
    fs = HEAD + 'layout(location=0) flat in uvec4 n;layout(location=0) out uvec4 o;void main(){o=n+1u;}'; i, _ = vk.image(107, W, H, 0x13); v = vk.view(i, 107); p = b.pipeline(HEAD + body, fs, W, H, (107,), topology=0); vk.begin(); b.barrier((i, 1, 0, 1)); want = [[0] * 4 for _ in range(W * H)]
    many = b.room(b''.join(pack([2, 1, k * 3, 10 + k]) for k in range(12))); index = b.room(pack([0, 1])); counted = b.room(b''.join(pack([2, 1, 0, 50 + k * 2, 5]) for k in range(9))); n = b.room(pack([7])); b.begin_rendering(W, H, [b.attachment(v, 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, 3, 1, 100, 4); vk.vkCmdDraw(vk.cmd, 3, 1, 110, 6); vk.vkCmdDrawIndirect(vk.cmd, b.mem, many, 12, 16)
    vk.vkCmdBindIndexBuffer(vk.cmd, b.mem, index, 1); vk.vkCmdDrawIndexed(vk.cmd, 2, 1, 0, 120, 8); vk.vkCmdDrawIndexedIndirectCount(vk.cmd, b.mem, counted, b.mem, n, 9, 20); vk.vkCmdEndRendering(vk.cmd); b.barrier()
    for k in range(3): want[100 + k] = [101, 5, 1, 5]; want[110 + k] = [111, 7, 1, 7]
    for k in range(12): want[k * 3] = want[k * 3 + 1] = [k * 3 + 1, 11 + k, k + 1, 11 + k]
    want[120] = want[121] = [121, 9, 1, 9]
    for k in range(7): want[50 + 2 * k] = want[51 + 2 * k] = [51 + k * 2, 6, k + 1, 6]
    b.out(i, W, H, 16, what='all kinds of draws', check=same(sum(want, []))); b.run()


@test
def clip_planes(b):
    """Planes that cut triangles, lines and points; the fragment shader reads the distances too."""
    vk = b.vk; W, H = 40, 30; vk.begin()
    for name, topology, n, count in (('a triangle', 3, 3, 3), ('one of eight', 3, 8, 3), ('lines', 1, 2, 2 * H), ('points', 0, 1, W * H)):
        i, _ = vk.image(107, W, H, 0x13); b.barrier((i, 1, 0, 1)); place = {3: 'vec2(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0)', 1: 'vec2(gl_VertexIndex%%2==0?-1.0:1.0,(float(gl_VertexIndex/2)+0.5)/%d.0*2.0-1.0)' % H, 0: '(vec2(gl_VertexIndex%%%d,gl_VertexIndex/%d)+0.5)/vec2(%d,%d)*2.0-1.0' % (W, W, W, H)}[topology]
        # pixels: x>=8.25, y>=5.25, x+y<=50.25, and the others never cut
        planes = ['p.x-8.25', 'p.y-5.25', '50.25-p.x-p.y', '1.0', '2.0', 'p.x+100.0', '3.0', '33.25-p.x'][:n]
        vs = HEAD + 'out gl_PerVertex{vec4 gl_Position;float gl_PointSize;float gl_ClipDistance[%d];};layout(location=0) out float plain;void main(){vec2 q=%s;gl_Position=vec4(q,0.5,1);gl_PointSize=1.0;vec2 p=(q+1.0)*0.5*vec2(%d,%d);plain=p.x;%s}' % (n, place, W, H, ''.join('gl_ClipDistance[%d]=%s;' % (k, p) for k, p in enumerate(planes)))
        fs = HEAD + 'layout(location=0) in float plain;in float gl_ClipDistance[%d];layout(location=0) out uvec4 o;void main(){o=uvec4(gl_ClipDistance[0]*4.0+0.5,gl_ClipDistance[%d]*4.0+0.5,plain*2.0+0.5,1);}' % (n, n - 1); p = b.pipeline(vs, fs, W, H, (107,), topology=topology); b.begin_rendering(W, H, [b.attachment(vk.view(i, 107), 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, count, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()

        def pixel(x, y):
            v = {'p': type('', (), dict(x=x + .5, y=y + .5))}; d = [eval(q, {}, v) for q in planes]
            return (int(d[0] * 4 + .5), int(d[-1] * 4 + .5), int((x + .5) * 2 + .5), 1) if min(d) >= 0 else (0,) * 4
        want = [pixel(x, y) for y in range(H) for x in range(W)]

        def look(raw, want=want, topology=topology):
            w = words(raw); have = [w[k * 4:k * 4 + 4] for k in range(W * H)]; wrong = [k for k in range(W * H) if any(abs(p - q) > (1 if q else 0) for p, q in zip(have[k], want[k]))]
            if topology == 1: wrong = [k for k in wrong if 0 < k % W < W - 1]                # a line's ends
            if wrong: k = wrong[0]; return '%d pixels are wrong, the first %d,%d: %s, not %s' % (len(wrong), k % W, k // W, have[k], want[k])
        b.out(i, W, H, 16, what=name, check=look)
    b.run()


@test
def faces(b):
    """Only triangles are culled. A line and a point are always seen from the front, by the fragment shader and by the stencil test."""
    vk = b.vk; W, H = 16, 12; vk.begin(); side = lambda n: vk.S('VkStencilOpState', passOp=2, compareOp=7, compareMask=255, writeMask=255, reference=n)
    deep = vk.S('VkPipelineDepthStencilStateCreateInfo', stencilTestEnable=1, front=side(1), back=side(2)); fs = HEAD + 'layout(location=0) out uint o;void main(){o=gl_FrontFacing?1u:2u;}'
    rows = 'vec2(gl_VertexIndex%%2==0?-1.0:1.0,(float(gl_VertexIndex/2)+0.5)/%d.0*2.0-1.0)' % H; places = {3: 'vec2(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0)', 1: rows, 2: rows, 0: '(vec2(gl_VertexIndex%%%d,gl_VertexIndex/%d)+0.5)/vec2(%d,%d)*2.0-1.0' % (W, W, W, H)}
    for name, topology, count, times in (('a triangle', 3, 3, 1), ('lines', 1, 2 * H, 1), ('strips', 2, 2, H), ('points', 0, W * H, 1)):
        vs = HEAD + 'void main(){gl_Position=vec4(%s,0.5,1);gl_PointSize=1.0;}' % places[topology]; p = b.pipeline(vs, fs, W, H, (98,), depth=129, stencil=129, topology=topology, deep=deep, dynamic=(1000267000, 1000267001))
        for cull in range(4):
            for clockwise in range(2):
                ds, _ = vk.image(129, W, H, 0x21); i, _ = vk.image(98, W, H, 0x13); b.barrier((ds, 6, 0, 1), (i, 1, 0, 1)); v = vk.view(ds, 129, 6)
                b.begin_rendering(W, H, [b.attachment(vk.view(i, 98), 1)], depth=b.attachment(v, 1), stencil=b.attachment(v, 1)); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdSetCullMode(vk.cmd, cull); vk.vkCmdSetFrontFace(vk.cmd, clockwise)
                for k in range(times): vk.vkCmdDraw(vk.cmd, count, 1, 2 * k, 0)
                vk.vkCmdEndRendering(vk.cmd); b.barrier(); front = topology < 3 or clockwise == 1; want = 0 if topology == 3 and cull & (1 if front else 2) else 1 if front else 2          # the triangle runs clockwise on the screen
                inside = [k for k in range(W * H) if topology not in (1, 2) or 0 < k % W < W - 1]                # without a line's ends

                def look(raw, size, want=want, inside=inside):
                    have = words(raw) if size == 4 else raw; wrong = [k for k in inside if have[k] != want]
                    if wrong: return '%d of %d pixels are wrong, the first %d,%d: %d, not %d' % (len(wrong), len(inside), wrong[0] % W, wrong[0] // W, have[wrong[0]], want)
                what = '%s, cull %d, front %d' % (name, cull, clockwise); b.out(i, W, H, 4, what=what, check=lambda raw, look=look: look(raw, 4)); b.out(ds, W, H, 1, what=what + ', stencil', check=lambda raw, look=look: look(raw, 1), aspect=4)
    b.run()


@test
def rows_of_nothing(b):
    """Hundreds of draws in a row that make no triangle, between draws that do: too few corners, only restarts, no area."""
    vk = b.vk; W, H = 40, 30; n = W * H; i, _ = vk.image(98, W, H, 0x13); v = vk.view(i, 98); RESTART = 1000377004
    vs = HEAD + 'layout(location=0) flat out uint n;void main(){uint k=uint(gl_VertexIndex)%4u,c=uint(gl_VertexIndex)/4u;gl_Position=vec4((vec2(c%40u,c/40u)+vec2(k&1u,k>>1))/vec2(20,15)-1.0,0.5,1);n=c+1u;}'; fs = HEAD + 'layout(location=0) flat in uint n;layout(location=0) out uint o;void main(){o=n;}'
    p = b.pipeline(vs, fs, W, H, topology=4, dynamic=(RESTART,)); index = b.room(struct.pack('<8H', 0, 1, 0xFFFF, 0xFFFF, 0xFFFF, 2, 0xFFFF, 3)); rows = b.room(pack([2, 1, 0, 0]) * 300); vk.begin(); b.barrier((i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(v, 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdSetPrimitiveRestartEnable(vk.cmd, 1); vk.vkCmdBindIndexBuffer(vk.cmd, b.mem, index, 0); want = [0] * n; at = 0
    for empty in (lambda k: vk.vkCmdDraw(vk.cmd, 2, 1, k, 0), lambda k: vk.vkCmdDraw(vk.cmd, 1, 1, k, 0), lambda k: vk.vkCmdDrawIndexed(vk.cmd, 4, 1, 4 * (k & 1), k, 0), lambda k: vk.vkCmdDrawIndirect(vk.cmd, b.mem, rows, 300, 16) if k % 300 == 0 else None, lambda k: vk.vkCmdDraw(vk.cmd, 2 + k % 2 * 300, 1, 4 * n + 4000, 0)):
        for k in range(3): vk.vkCmdDraw(vk.cmd, 4, 1, 4 * at, 0); want[at] = at + 1; at += 7
        for k in range(600): empty(k)
    vk.vkCmdDraw(vk.cmd, 4, 1, 4 * at, 0); want[at] = at + 1; vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 4, what='the draws around them', check=same(want)); b.run()


@test
def inputs_and_times_of_views(b):
    """A subpass with views reads an input attachment: each view its own layer. A time taken in it is taken for every view."""
    vk = b.vk; W, H, L = 13, 9, 4; mask = 0b1010; source, _ = vk.image(98, W, H, 0x83, layers=L); i, _ = vk.image(98, W, H, 0x13, layers=L); sv, v = vk.view(source, 98, kind=5, layers=L), vk.view(i, 98, kind=5, layers=L); ref = lambda k: vk.S('VkAttachmentReference2', attachment=k, layout=1, aspectMask=1)
    rp = vk.make('vkCreateRenderPass2', vk.S('VkRenderPassCreateInfo2', attachmentCount=2, pAttachments=[vk.S('VkAttachmentDescription2', format=98, samples=1, loadOp=0, storeOp=0, stencilLoadOp=2, stencilStoreOp=1, initialLayout=1, finalLayout=1)] * 2, subpassCount=1, pSubpasses=vk.S('VkSubpassDescription2', viewMask=mask, inputAttachmentCount=1, pInputAttachments=ref(1), colorAttachmentCount=1, pColorAttachments=ref(0))))
    fb = vk.make('vkCreateFramebuffer', vk.S('VkFramebufferCreateInfo', renderPass=rp, attachmentCount=2, pAttachments=[v, sv], width=W, height=H, layers=1)); binds = [(0, 10, sv)]; sl = b.set_layout(binds, 16); layout = b.layout([sl]); s = b.sets(sl, binds)[0]; b.write(s, binds); data = [k * 1000 + y * W + x + 1 for k in range(L) for y in range(H) for x in range(W)]
    p = b.pipeline(FULL, HEAD + '#extension GL_EXT_multiview : require\nlayout(input_attachment_index=0,binding=0) uniform usubpassInput i;layout(location=0) out uint o;void main(){o=subpassLoad(i).x+100000u*uint(gl_ViewIndex);}', W, H, layout=layout, render_pass=rp); q = vk.make('vkCreateQueryPool', vk.S('VkQueryPoolCreateInfo', queryType=2, queryCount=5)); vk.vkResetQueryPool(vk.device, q, 0, 5)
    vk.begin(); b.barrier((source, 1, 0, 1), (i, 1, 0, 1)); b.fill(source, W, H, pack(data), L); vk.vkCmdClearColorImage(vk.cmd, i, 1, pack([9, 0, 0, 0]), 1, vk.S('VkImageSubresourceRange', aspectMask=1, levelCount=1, layerCount=L)); b.barrier(); vk.vkCmdBeginRenderPass2(vk.cmd, vk.S('VkRenderPassBeginInfo', renderPass=rp, framebuffer=fb, renderArea=b.rect(0, 0, W, H)), vk.S('VkSubpassBeginInfo'))
    vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [s], 0, None); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdWriteTimestamp(vk.cmd, 0x2000, q, 1); vk.vkCmdEndRenderPass2(vk.cmd, vk.S('VkSubpassEndInfo')); vk.vkCmdWriteTimestamp(vk.cmd, 0x2000, q, 4); b.barrier()
    b.out(i, W, H, 4, L, 'a layer for every view', same([data[k * W * H + n] + 100000 * k if mask >> k & 1 else 9 for k in range(L) for n in range(W * H)])); b.run(); t = vk.room(80); vk.vkGetQueryPoolResults(vk.device, q, 0, 5, 80, At(t), 16, 1 | 4)
    def look(raw): x = struct.unpack('<10Q', raw); return None if x[1::2] == (0, 1, 1, 0, 1) and 0 < x[2] <= x[4] <= x[8] else 'are %s' % (x,)
    b.said('two times for two views', t, 80, look)


@test
def tests_of_no_part(b):
    """A pass with only the depth or only the stencil: the test of the other always passes and changes nothing."""
    vk = b.vk; W, H = 21, 11; never = vk.S('VkStencilOpState', failOp=1, passOp=1, depthFailOp=1, compareOp=0, compareMask=255, writeMask=255, reference=77); fs = HEAD + 'layout(location=0) out uint o;void main(){o=uint(gl_FragCoord.x)+5u;}'; RANGE = vk.S('VkImageSubresourceRange', aspectMask=6, levelCount=1, layerCount=1)
    for name, fmt, aspects, parts, compare in (('no stencil in the format', 125, 2, 1, 1), ('no stencil in the pass', 129, 6, 1, 1), ('no depth in the pass', 129, 6, 2, 0)):
        for how in (0, 1):
            ds, _ = vk.image(fmt, W, H, 0x23, flags=0); i, _ = vk.image(98, W, H, 0x13); v, cv = vk.view(ds, fmt, aspects), vk.view(i, 98); face = never if parts == 1 else vk.S('VkStencilOpState', passOp=2, compareOp=7, compareMask=255, writeMask=255, reference=33); states = (1000267006, 1000267010) if how else ()
            p = b.pipeline(FULL, fs, W, H, (98,), depth=fmt if parts & 1 else 0, stencil=fmt if parts & 2 else 0, dynamic=states, deep=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=compare, stencilTestEnable=1, front=face, back=face)); vk.begin(); b.barrier((ds, aspects, 0, 1), (i, 1, 0, 1)); one = vk.S('VkImageSubresourceRange', aspectMask=aspects, levelCount=1, layerCount=1)
            vk.vkCmdClearDepthStencilImage(vk.cmd, ds, 1, struct.pack('<fI', 0.75, 20), 1, one); b.barrier(); a = b.attachment(v, 0); b.begin_rendering(W, H, [b.attachment(cv, 1)], depth=a if parts & 1 else None, stencil=a if parts & 2 else None); vk.vkCmdBindPipeline(vk.cmd, 0, p)
            if how: vk.vkCmdSetDepthTestEnable(vk.cmd, 1); vk.vkCmdSetStencilTestEnable(vk.cmd, 1)
            vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 4, what=name + (', by command' if how else ''), check=same([x + 5 for y in range(H) for x in range(W)]))
            if aspects & 4:
                n = W * H; at = b.room((n + 3) & ~3); vk.vkCmdCopyImageToBuffer(vk.cmd, ds, 1, b.mem, 1, vk.S('VkBufferImageCopy', bufferOffset=at, imageSubresource=vk.S('VkImageSubresourceLayers', aspectMask=4, layerCount=1), imageExtent=vk.S('VkExtent3D', width=W, height=H, depth=1)))
                b.expect('its stencil, ' + name, at, (n + 3) & ~3, lambda raw, n=n, w=20 if parts == 1 else 33: None if raw[:n] == bytes([w]) * n else 'is %s' % list(raw[:12]))
            b.run()


@test
def covered_by_alpha(b):
    """Alpha to coverage with one sample: a pixel is there from an alpha of one half on, in the picture and in the depth."""
    vk = b.vk; W, H = 32, 8; ds, _ = vk.image(129, W, H, 0x20, flags=0); i, _ = vk.image(109, W, H, 0x13); v, cv = vk.view(ds, 129, 6), vk.view(i, 109); deep = vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=1)
    made = lambda z, color, on: b.pipeline(FULL, HEAD + 'layout(location=0) out vec4 o;void main(){gl_FragDepth=%s;o=%s;}' % (z, color), W, H, (109,), depth=129, stencil=129, deep=deep, coverage=dict(alphaToCoverageEnable=on))
    vk.begin(); b.barrier((ds, 6, 0, 1), (i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(cv, 1)], depth=b.attachment(v, 1, 0, (bits(1.0), 0, 0, 0)), stencil=b.attachment(v, 1)); alpha = lambda x: x / 31.0
    for p in (made('0.25', 'vec4(2.0,0,0,floor(gl_FragCoord.x)/31.0)', 1), made('0.75', 'vec4(3.0,0,0,1)', 0)): vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0)
    vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 16, what='from one half on', check=lambda raw: None if [x for x in words(raw, 'f')[::4]] == [2.0 if alpha(x) >= 0.5 else 3.0 for y in range(H) for x in range(W)] else 'row %s' % (words(raw, 'f')[:4 * W:4],)); b.run()


@test
def far_powers(b):
    """ldexp with exponents far beyond what a float has: zero below, the exact number where there is one."""
    r = random.Random(12); cases = [(x, e) for x in (1.0, -1.5, 1.7e38, -3.1e38, 2.0 ** -126, 3.3e-20) for e in (0, 1, -1, 23, -126, -127, -149, -200, -252, -253, -254, -260, -275, -300, -400, -9999, -2 ** 31, 2 ** 31 - 1, 127, 252)] + [(r.uniform(1, 2) * 2.0 ** r.randint(-126, 126) * r.choice((1, -1)), r.randint(-400, 254)) for _ in range(300)]
    n = len(cases); xs = b.room(struct.pack('<%df' % n, *(x for x, _ in cases))); es = b.room(pack([e for _, e in cases], 'i')); out = b.room(4 * n); vk = b.vk; vk.begin()
    b.compute(HEAD + 'layout(local_size_x=1) in;layout(std430,binding=0) buffer X{float x[];};layout(std430,binding=1) buffer E{int e[];};layout(std430,binding=2) buffer O{float o[];};void main(){uint n=gl_GlobalInvocationID.x;o[n]=ldexp(x[n],e[n]);}', [(0, 7, (xs, 4 * n)), (1, 7, (es, 4 * n)), (2, 7, (out, 4 * n))], (n, 1, 1))
    def look(raw):
        bad = []
        for (x, e), got in zip(cases, words(raw, 'f')):
            x = struct.unpack('<f', struct.pack('<f', x))[0]; exact = x * 2.0 ** max(e, -900) if e < 800 else math.inf
            if abs(exact) >= 2.0 ** 128 or got == exact or (abs(exact) < 2.0 ** -126 and (got == 0 or abs(got - exact) <= 2.0 ** -149)): continue
            bad.append('ldexp(%g, %d) is %g' % (x, e, got))
        return '%d wrong: %s' % (len(bad), bad[:3]) if bad else None
    b.expect('every result', out, 4 * n, look); b.run()


@test
def notes_for_tools(b):
    """A shader with a print in it, which means nothing to the driver, and does its work; and one with everything a debugger
    wants to know, most of it in front of its functions and between them."""
    vk = b.vk; vk.begin(); out = b.room(16); b.compute(HEAD + '#extension GL_EXT_debug_printf : require\nlayout(local_size_x=1) in;layout(std430,binding=0) buffer O{uint o[];};void main(){uint n=gl_GlobalInvocationID.x;debugPrintfEXT("at %u of %f",n,float(n)*0.5);o[n]=n*3u+1u;}', [(0, 7, (out, 16))], (4, 1, 1)); b.expect('what it stores', out, 16, same([1, 4, 7, 10]))
    out = b.room(16); b.compute(HEAD + NOTES + 'layout(local_size_x=1) in;layout(std430,binding=0) buffer O{uint o[];};uint f(uint n){uint s=0u;for(uint k=0u;k<n;k++)s+=k;return s;}void main(){uint n=gl_GlobalInvocationID.x;o[n]=f(n+2u);}', [(0, 7, (out, 16))], (4, 1, 1)); b.expect('with a function', out, 16, same([1, 3, 6, 10])); b.run()


@test
def what_is_said_of_memory(b):
    """The memory of a small buffer is whole pieces of sixteen bytes; what cannot be drawn into is no input of a pass."""
    vk = b.vk
    for size in (1, 4, 16, 17, 100):
        h = vk.make('vkCreateBuffer', vk.S('VkBufferCreateInfo', size=size, usage=0x30)); at = vk.room(24); vk.vkGetBufferMemoryRequirements(vk.device, h, At(at)); b.said('a buffer of %d' % size, at, 24, lambda raw, size=size: None if struct.unpack('<Q', raw[:8])[0] == (size + 15) & ~15 else 'needs %d' % struct.unpack('<Q', raw[:8]))
    for fmt, good in ((37, 1), (129, 1), (98, 1), (71, 0), (91, 0), (92, 0), (131, 0), (38, 0)): b.answer('format %d as an input' % fmt, 'vkGetPhysicalDeviceImageFormatProperties', vk.physical, fmt, 1, 0, 0x80, 0, At(vk.room(32)), want=0 if good else -11)


@test
def loops_without_registers(b):
    """Loops over more values than there are registers, counters too, in a vertex shader with six vertices and in pixels at the
    edge of a triangle; and all sixteen locations handed on."""
    vk = b.vk; W, H = 32, 32; points = 'vec4((vec2[6](vec2(-1,-1),vec2(-1,1),vec2(1,1),vec2(-1,-1),vec2(1,-1),vec2(1,1)))[gl_VertexIndex],0,1)'; whole = lambda x: (x + 2 ** 31) % 2 ** 32 - 2 ** 31
    def total(n, more):
        x = 0
        for k in range(n): x = whole(x * 3 + k + more)
        return x
    loop = lambda n, more: 'ivec4 t[%d];for(int i=0;i<%d;i++)t[i]=ivec4(i+%s);ivec4 s=ivec4(0);for(int i=0;i<%d;i++)s=s*3+t[i];' % (n, n, more, n)
    for name, vs, fs, want in (('sixteen locations', 'layout(location=0) flat out ivec4 d[16];void main(){gl_Position=%s;for(int i=0;i<16;i++)d[i]=ivec4(i)*ivec4(1,2,3,4);}' % points, 'layout(location=0) flat in ivec4 d[16];layout(location=0) out uint o;void main(){uint n=0u;for(int i=0;i<16;i++)if(d[i]==ivec4(i)*ivec4(1,2,3,4))n+=1u<<i;o=n;}', lambda x, y: 0xFFFF),
                               ('in the vertex shader', 'layout(location=0) flat out ivec4 d;void main(){gl_Position=%s;%sd=s;}' % (points, loop(17, '7')), 'layout(location=0) flat in ivec4 d;layout(location=0) out uint o;void main(){o=uint(d.x+d.w);}', lambda x, y: 2 * total(17, 7)),
                               ('in pixels at an edge', 'void main(){gl_Position=vec4(gl_VertexIndex==1?0.9:-0.9,gl_VertexIndex==2?0.8:-0.9,0,1);}', 'layout(location=0) out uint o;void main(){int more=int(gl_FragCoord.x);%so=uint(s.x+s.w);}' % loop(17, 'more'), None)):
        i, _ = vk.image(98, W, H, 0x13); p = b.pipeline(HEAD + vs, HEAD + fs, W, H); vk.begin(); b.barrier((i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(vk.view(i, 98), 1)]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, 6 if want else 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
        def edge(raw):
            w = words(raw); inside = [k for k in range(W * H) if w[k]]; wrong = [k for k in inside if w[k] != 2 * total(17, k % W) & 0xFFFFFFFF]
            return '%d of %d pixels are wrong' % (len(wrong), len(inside)) if wrong or not 300 < len(inside) < 500 else None
        b.out(i, W, H, 4, what=name, check=same([want(x, y) for y in range(H) for x in range(W)]) if want else edge); b.run()


@test
def vertices_alone(b):
    """A vertex shader that writes to a buffer runs for every vertex, also when nothing of its draw can reach the picture; the draw behind it does."""
    vk = b.vk; W, H, N = 16, 12, 12; vk.begin(); fs = HEAD + 'layout(location=0) out uint o;void main(){o=%du;}'
    vs = HEAD + 'layout(std430,set=0,binding=0) buffer B{uint seen[];};void main(){int k=gl_InstanceIndex*%d+gl_VertexIndex;seen[k]=uint(k)*7u+3u;gl_PointSize=4.0;gl_Position=vec4(k%%2==0?-0.9:0.9,float(k%%5)*0.4-0.8,0.5,1);}' % N
    full = b.pipeline(HEAD + 'void main(){gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0,0.5,1);}', fs % 5, W // 2, H)
    for topology in (3, 1, 0):
        for what, parts, command in (('no rasterization', dict(raster=dict(rasterizerDiscardEnable=1)), None), ('no rasterization by command', dict(dynamic=(1000377001,)), lambda: vk.vkCmdSetRasterizerDiscardEnable(vk.cmd, 1)),
                                     ('an empty scissor', dict(dynamic=(1,)), lambda: vk.vkCmdSetScissor(vk.cmd, 0, 1, b.rect(3, 3, 0, 0))), ('no sample', dict(coverage=dict(pSampleMask=[0])), None)):
            at = b.room(4 * 2 * N); binds = [(0, 7, (at, 4 * 2 * N))]; sl = b.set_layout(binds, 1); layout = b.layout([sl], 1); dset = b.sets(sl, binds)[0]; b.write(dset, binds)
            p = b.pipeline(vs, None if 'raster' in parts else fs % 1, W, H, layout=layout, topology=topology, **parts); i, _ = vk.image(98, W, H, 0x13); b.barrier((i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(vk.view(i, 98), 1)])
            vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdBindDescriptorSets(vk.cmd, 0, layout, 0, 1, [dset], 0, None)
            if command: command()
            vk.vkCmdDraw(vk.cmd, N, 2, 0, 0); vk.vkCmdBindPipeline(vk.cmd, 0, full); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier()
            name = '%s, %s' % ({3: 'triangles', 1: 'lines', 0: 'points'}[topology], what); b.expect(name + ': the vertices', at, 4 * 2 * N, same([k * 7 + 3 for k in range(2 * N)])); b.out(i, W, H, 4, what=name + ': the picture', check=same([5 if x < W // 2 else 0 for y in range(H) for x in range(W)]))
    b.run()


SPOTS = ((0.375, 0.125), (0.875, 0.375), (0.125, 0.625), (0.625, 0.875))


@test
def by_sample(b):
    """A shader for every sample: its number, its place, inputs there, and inputs asked for somewhere else in the pixel."""
    vk = b.vk; W, H = 18, 14; corners = ((-1.0, -1.0, 1.0), (3.0, -1.0, 2.5), (-1.0, 3.0, 0.7)); values_ = (3.0, 40.0, -11.0)

    def at(x, y, flat=False):
        """The input at a place on the screen, with the weights of perspective."""
        u, v = x / W * 2 - 1, y / H * 2 - 1; c = ((u + 1) / 4, (v + 1) / 4); part = (1 - c[0] - c[1], c[0], c[1]); w = [p / (1 if flat else q[2]) for p, q in zip(part, corners)]; return sum(p * q for p, q in zip(w, values_)) / sum(w)
    vs = HEAD + 'layout(location=0) out float near;layout(location=1) out float here;layout(location=2) noperspective out float plain;void main(){vec3 c[3]=vec3[3](%s);float v[3]=float[3](%s);vec3 p=c[gl_VertexIndex];gl_Position=vec4(p.xy*p.z,0.5*p.z,p.z);near=here=plain=v[gl_VertexIndex];}' % (','.join('vec3(%r,%r,%r)' % c for c in corners), ','.join(map(repr, values_)))
    head = HEAD + 'layout(location=0) in float near;layout(location=1) %s in float here;layout(location=2) noperspective in float plain;layout(location=0) out vec4 o;layout(location=1) out vec4 q;'
    for name, samples, asked, fs in (('for every sample', 4, 0, head % 'sample' + 'void main(){o=vec4(here,gl_SampleID,gl_SamplePosition);q=vec4(interpolateAtOffset(near,vec2(0.25,-0.375)),interpolateAtSample(near,(gl_SampleID+1)%4),interpolateAtCentroid(plain),gl_FragCoord.x);}'),
                                     ('because the pipeline says so', 4, 1, head % '' + 'void main(){o=vec4(gl_FragCoord.xy,0,gl_SampleMaskIn[0]);q=vec4(interpolateAtSample(near,2),interpolateAtSample(plain,3),0,0);}'),
                                     ('for every pixel of four samples', 4, 0, head % '' + 'void main(){o=vec4(gl_FragCoord.xy,here,gl_SampleMaskIn[0]);q=vec4(interpolateAtOffset(near,vec2(-0.5,0.4375)),interpolateAtSample(near,1),interpolateAtCentroid(near),interpolateAtOffset(plain,vec2(0.25,0.25)));}'),
                                     ('for every pixel of one', 1, 0, head % 'sample' + 'void main(){o=vec4(here,gl_SampleID,gl_SamplePosition);q=vec4(interpolateAtOffset(near,vec2(-0.5,0.4375)),interpolateAtSample(near,0),interpolateAtCentroid(near),interpolateAtOffset(plain,vec2(0.25,0.25)));}')):
        images = [vk.image(109, W, H, 0x14, samples=samples)[0] for _ in range(2)]; v = [vk.view(i, 109) for i in images]; vk.begin(); b.barrier(*((i, 1, 0, 1) for i in images)); stages = [vk.S('VkPipelineShaderStageCreateInfo', stage=s, module=b.shader(x, k), pName='main') for s, x, k in ((1, vs, 'vert'), (16, fs, 'frag'))]; p = vk.new()
        vk.vkCreateGraphicsPipelines(vk.device, None, 1, vk.S('VkGraphicsPipelineCreateInfo', pNext=vk.S('VkPipelineRenderingCreateInfo', colorAttachmentCount=2, pColorAttachmentFormats=[109, 109]), stageCount=2, pStages=stages, pVertexInputState=vk.S('VkPipelineVertexInputStateCreateInfo'), pInputAssemblyState=vk.S('VkPipelineInputAssemblyStateCreateInfo', topology=3),
            pViewportState=vk.S('VkPipelineViewportStateCreateInfo', viewportCount=1, pViewports=vk.S('VkViewport', width=float(W), height=float(H), maxDepth=1.0), scissorCount=1, pScissors=b.rect(0, 0, W, H)), pRasterizationState=vk.S('VkPipelineRasterizationStateCreateInfo', lineWidth=1.0), pMultisampleState=vk.S('VkPipelineMultisampleStateCreateInfo', rasterizationSamples=samples, sampleShadingEnable=asked, minSampleShading=float(asked)),
            pColorBlendState=vk.S('VkPipelineColorBlendStateCreateInfo', attachmentCount=2, pAttachments=[vk.S('VkPipelineColorBlendAttachmentState', colorWriteMask=15) for _ in range(2)]), layout=b.layout([])), None, vk.out(p)[1])
        b.begin_rendering(W, H, [b.attachment(x, 1) for x in v]); vk.vkCmdBindPipeline(vk.cmd, 0, p); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); vk.vkCmdEndRendering(vk.cmd); b.barrier(); n = W * H * samples * 32; into = b.room(n); sampler = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')); kind = 'sampler2DMS' if samples == 4 else 'sampler2D'
        b.compute(HEAD + 'layout(local_size_x=%d,local_size_y=%d) in;layout(std430,binding=0) buffer O{vec4 o[];};layout(binding=1) uniform %s a;layout(binding=2) uniform %s c;void main(){ivec2 p=ivec2(gl_GlobalInvocationID.xy);for(int s=0;s<%d;s++){int k=((p.y*%d+p.x)*%d+s)*2;o[k]=texelFetch(a,p,s);o[k+1]=texelFetch(c,p,s);}}' % (W, 1, kind, kind, samples, W, samples), [(0, 7, (into, n)), (1, 1, (sampler, v[0])), (2, 1, (sampler, v[1]))], (1, H, 1))

        def look(raw, name=name, samples=samples):
            w = words(raw, 'f'); worst = None
            for y in range(H):
                for x in range(W):
                    for s in range(samples):
                        k = ((y * W + x) * samples + s) * 8; have = w[k:k + 8]; sx, sy = SPOTS[s]; cx, cy = x + .5, y + .5
                        want = {'for every sample': lambda: (at(x + sx, y + sy), s, sx, sy, at(cx + .25, cy - .375), at(x + SPOTS[(s + 1) % 4][0], y + SPOTS[(s + 1) % 4][1]), at(x + sx, y + sy, True), x + sx), 'because the pipeline says so': lambda: (x + sx, y + sy, 0, 1 << s, at(x + .125, y + .625), at(x + .625, y + .875, True), 0, 0),
                                'for every pixel of four samples': lambda: (cx, cy, at(cx, cy), 15, at(cx - .5, cy + .4375), at(x + .875, y + .375), at(cx, cy), at(cx + .25, cy + .25, True)), 'for every pixel of one': lambda: (at(cx, cy), 0, .5, .5, at(cx - .5, cy + .4375), at(cx, cy), at(cx, cy), at(cx + .25, cy + .25, True))}[name]()
                        for q, (p, r) in enumerate(zip(have, want)):
                            if not abs(p - r) <= 2e-3 + abs(r) * 1e-3 and worst is None: worst = '%d,%d sample %d, number %d: %.5f, not %.5f; %s' % (x, y, s, q, p, r, [round(z, 4) for z in have])
            return worst
        b.expect(name, into, n, look); b.run()


@test
def depths_of_their_own(b):
    """Shaders that say how deep a pixel is, among others: what the chip keeps of the depths must not leave out too much."""
    vk = b.vk; W, H = 64, 48; vk.begin()
    for name, compare, order in (('nearer', 1, ((0.2, 0.8), (0.5, None), (0.1, 0.6), (0.45, None))), ('farther', 4, ((0.8, 0.2), (0.5, None), (0.9, 0.4), (0.55, None))), ('any', 1, ((0.5, None), (0.9, 0.3), (0.4, None), (0.2, None)))):
        ds, _ = vk.image(126, W, H, 0x20); i, _ = vk.image(98, W, H, 0x13); b.barrier((ds, 2, 0, 1), (i, 1, 0, 1)); b.begin_rendering(W, H, [b.attachment(vk.view(i, 98), 1)], depth=b.attachment(vk.view(ds, 126, 2), 1, 1, (bits(1.0 if compare == 1 else 0.0), 0, 0, 0))); have, z = 0, 1.0 if compare == 1 else 0.0
        for n, (vertex, own) in enumerate(order):
            vs = HEAD + 'void main(){gl_Position=vec4(gl_VertexIndex==1?3.0:-1.0,gl_VertexIndex==2?3.0:-1.0,%r,1);}' % vertex; fs = HEAD + 'layout(location=0) out uint o;void main(){o=%du;%s}' % (n + 1, 'gl_FragDepth=%r;' % own if own else '')
            vk.vkCmdBindPipeline(vk.cmd, 0, b.pipeline(vs, fs, W, H, (98,), depth=126, deep=vk.S('VkPipelineDepthStencilStateCreateInfo', depthTestEnable=1, depthWriteEnable=1, depthCompareOp=compare))); vk.vkCmdDraw(vk.cmd, 3, 1, 0, 0); d = own or vertex
            if d < z if compare == 1 else d > z: have, z = n + 1, d
        vk.vkCmdEndRendering(vk.cmd); b.barrier(); b.out(i, W, H, 4, what=name, check=same([have] * (W * H)))
    b.run()


@test
def orders_of_components(b):
    """Views that put a component in the place of another, or zero or one there: also where nothing but zeros is left, and of a depth and a stencil."""
    vk = b.vk; W, H = 12, 8; vk.begin(); s = vk.make('vkCreateSampler', vk.S('VkSamplerCreateInfo')); Z, O, R, G, B, A = 1, 2, 3, 4, 5, 6
    ds, _ = vk.image(129, W, H, 7); vk.layout(ds, 6); vk.vkCmdClearDepthStencilImage(vk.cmd, ds, 1, struct.pack('<fI', 0.75, 41), 1, vk.S('VkImageSubresourceRange', aspectMask=6, levelCount=1, layerCount=1))
    four, _ = vk.image(107, W, H, 7); one, _ = vk.image(98, W, H, 7); vk.layout(four); vk.layout(one); b.fill(four, W, H, pack([x + k * 1000 for x in range(W * H) for k in range(1, 5)])); b.fill(one, W, H, pack([x + 5 for x in range(W * H)])); b.barrier()
    texel = {'four': lambda x: [x + k * 1000 for k in range(1, 5)], 'one': lambda x: [x + 5, 0, 0, 1], 'depth': lambda x: [768, 0, 0, 1024], 'stencil': lambda x: [41, 0, 0, 1]}
    for name, image, fmt, aspect in (('four', four, 107, 1), ('one', one, 98, 1), ('depth', ds, 129, 2), ('stencil', ds, 129, 4)):
        for order in ((0, 0, 0, 0), (R, G, B, A), (Z, Z, Z, Z), (O, O, O, O), (R, R, R, R), (G, G, G, G), (A, A, A, A), (A, B, G, R), (0, Z, 0, O), (Z, R, O, 0)):
            def comes(x, name=name, order=order):
                have = texel[name](x); full = 1024 if name == 'depth' else 1
                return [have[k] if o == 0 else 0 if o == Z else full if o == O else have[o - R] for k, o in enumerate(order)]
            at = b.room(16 * W * H); kind = 'sampler2D' if name == 'depth' else 'usampler2D'; value = 'uvec4(round(texelFetch(t,g,0)*1024.0))' if name == 'depth' else 'texelFetch(t,g,0)'
            b.compute(HEAD + 'layout(local_size_x=4,local_size_y=4) in;layout(std430,binding=0) buffer O{uvec4 v[];};layout(binding=1) uniform %s t;void main(){ivec2 g=ivec2(gl_GlobalInvocationID.xy);v[g.y*%d+g.x]=%s;}' % (kind, W, value), [(0, 7, (at, 16 * W * H)), (1, 1, (s, vk.view(image, fmt, aspect, swizzle=order)))], (W // 4, H // 4, 1))
            b.expect('%s as %s' % (name, ''.join('=01rgba'[o] for o in order)), at, 16 * W * H, same([v for x in range(W * H) for v in comes(x)]))
    b.run()


@test
def many_constants(b):
    """A shader that brings along more than 4096 words of constants: small as a module, since its functions call each other."""
    vk = b.vk; W = 32; vk.begin(); pairs = [(0x9E3779B1 * (2 * k + 1) & 0xFFFFFFFF, 0x85EBCA77 * (2 * k + 3) & 0xFFFFFFFF) for k in range(16)]; at = b.room(4 * W)
    b.compute(HEAD + 'layout(local_size_x=%d) in;layout(std430,binding=0) buffer O{uint v[];};uint a(uint x){%s return x;}uint c(uint x){%s return x;}void main(){uint x=gl_GlobalInvocationID.x;%s v[gl_GlobalInvocationID.x]=x;}' % (W, ''.join('x=(x^%du)+%du;' % p for p in pairs), 'x=a(x);' * 16, 'x=c(x);' * 12), [(0, 7, (at, 4 * W))]); want = []
    for x in range(W):
        for _ in range(16 * 12):
            for p, q in pairs: x = (x ^ p) + q & 0xFFFFFFFF
        want.append(x)
    b.expect('%d words of them' % (16 * 12 * 32), at, 4 * W, same(want)); b.run()


def record(vk):
    CHECKS.clear(); b = Bench(vk); vk.scenes()
    for n, f in enumerate(TESTS):
        if ONLY and f.__name__ not in ONLY.split(','): continue
        b.test = f.__name__; vk.scene(n); f(b); assert not b.wanted, f.__name__
        if b.used > 1 << 20: b.used = 0
    CODE.write_text(json.dumps(MODULES, indent=0) + '\n')


def judge(got):
    record(Replay()); bad = []
    for n, f in enumerate(TESTS):
        if 'scene %d' % n in got: bad.append('%s %s' % (f.__name__, got['scene %d' % n]))
    stopped = {line.split()[0] for line in bad}
    for tag, (name, check) in CHECKS.items():
        if tag not in got and name.split(':')[0] in stopped: continue
        if tag not in got: bad.append('%s: nothing came back' % name); continue
        said = check(got[tag])
        if said: bad.append('%s: %s' % (name, said))
    print('  %d tests, %d answers' % (len(TESTS), len(CHECKS))); return bad
