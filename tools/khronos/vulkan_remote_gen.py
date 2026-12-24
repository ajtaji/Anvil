#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Writes the part of vulkan_remote.cpp that packs structures and calls, out of the Vulkan registry.

  python vulkan_remote_gen.py vk.xml vk_dispatch.pbi vulkan_remote_gen.inc

The functions are those the driver knows by name. A structure is copied whole, and every pointer in it is replaced by the
place its target gets in the message; what a call fills in comes back the same way.
"""
import re
import sys
import xml.etree.ElementTree as ET

# Pointers that mean nothing unless something else holds: the program may leave anything in them.
WHEN = {
    ('VkCommandBufferBeginInfo', 'pInheritanceInfo'): 'w.secondary',
    ('VkDescriptorSetLayoutBinding', 'pImmutableSamplers'): '(s->descriptorType==VK_DESCRIPTOR_TYPE_SAMPLER||s->descriptorType==VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)',
    ('VkBufferCreateInfo', 'pQueueFamilyIndices'): 's->sharingMode==VK_SHARING_MODE_CONCURRENT',
    ('VkImageCreateInfo', 'pQueueFamilyIndices'): 's->sharingMode==VK_SHARING_MODE_CONCURRENT',
    ('VkPhysicalDeviceImageDrmFormatModifierInfoEXT', 'pQueueFamilyIndices'): 's->sharingMode==VK_SHARING_MODE_CONCURRENT',
    ('VkFramebufferCreateInfo', 'pAttachments'): '!(s->flags&VK_FRAMEBUFFER_CREATE_IMAGELESS_BIT)',
    ('VkWriteDescriptorSet', 'pImageInfo'): 'isImage(s->descriptorType)',
    ('VkWriteDescriptorSet', 'pBufferInfo'): 'isBuffer(s->descriptorType)',
    ('VkWriteDescriptorSet', 'pTexelBufferView'): 'isTexel(s->descriptorType)',
    ('VkGraphicsPipelineCreateInfo', 'pTessellationState'): 'hasTessellation(s)',
    ('VkGraphicsPipelineCreateInfo', 'pViewportState'): 'rasterizes(s)',
    ('VkGraphicsPipelineCreateInfo', 'pMultisampleState'): 'rasterizes(s)',
    ('VkGraphicsPipelineCreateInfo', 'pDepthStencilState'): 'rasterizes(s)',
    ('VkGraphicsPipelineCreateInfo', 'pColorBlendState'): 'rasterizes(s)',
}
# Before these, what the program wrote into mapped memory goes over; after those, what the device wrote comes back.
PUSH = {'vkQueueSubmit', 'vkQueueSubmit2', 'vkQueueBindSparse', 'vkSetEvent', 'vkSignalSemaphore', 'vkFlushMappedMemoryRanges'}
PULL = {'vkWaitForFences', 'vkGetFenceStatus', 'vkQueueWaitIdle', 'vkDeviceWaitIdle', 'vkWaitSemaphores', 'vkGetSemaphoreCounterValue', 'vkInvalidateMappedMemoryRanges'}
PULL_ALWAYS = {'vkGetEventStatus', 'vkGetQueryPoolResults'}
# Taken for granted: sent with the next call that needs an answer. One that fails after all ends the program, and the runner
# repeats the case with AVKR_STRICT=1, where every call waits for its answer.
GRANTED = {'vkCreateBuffer', 'vkCreateBufferView', 'vkCreateImage', 'vkCreateImageView', 'vkCreateSampler', 'vkCreateDescriptorSetLayout', 'vkCreatePipelineLayout', 'vkCreateDescriptorPool', 'vkAllocateDescriptorSets', 'vkCreateShaderModule', 'vkCreateFence',
           'vkCreateSemaphore', 'vkCreateEvent', 'vkCreateQueryPool', 'vkCreateCommandPool', 'vkAllocateCommandBuffers', 'vkCreateRenderPass', 'vkCreateRenderPass2', 'vkCreateFramebuffer', 'vkCreatePipelineCache', 'vkCreateGraphicsPipelines', 'vkCreateComputePipelines',
           'vkAllocateMemory', 'vkBindBufferMemory', 'vkBindImageMemory', 'vkBindBufferMemory2', 'vkBindImageMemory2', 'vkBeginCommandBuffer', 'vkEndCommandBuffer', 'vkResetCommandBuffer', 'vkResetCommandPool', 'vkResetFences', 'vkResetDescriptorPool', 'vkFreeDescriptorSets',
           'vkQueueSubmit', 'vkQueueSubmit2', 'vkSetEvent', 'vkResetEvent', 'vkCreateDescriptorUpdateTemplate', 'vkCreateSamplerYcbcrConversion', 'vkCreatePrivateDataSlot', 'vkSetPrivateData'}
# The same question always has the same answer.
SAME = {'vkGetPhysicalDeviceFeatures', 'vkGetPhysicalDeviceProperties', 'vkGetPhysicalDeviceMemoryProperties', 'vkGetPhysicalDeviceQueueFamilyProperties', 'vkGetPhysicalDeviceFormatProperties', 'vkGetPhysicalDeviceImageFormatProperties', 'vkGetPhysicalDeviceFeatures2',
        'vkGetPhysicalDeviceProperties2', 'vkGetPhysicalDeviceMemoryProperties2', 'vkGetPhysicalDeviceQueueFamilyProperties2', 'vkGetPhysicalDeviceFormatProperties2', 'vkGetPhysicalDeviceImageFormatProperties2', 'vkEnumerateDeviceExtensionProperties', 'vkEnumerateInstanceExtensionProperties',
        'vkEnumerateInstanceVersion', 'vkGetPhysicalDeviceSparseImageFormatProperties', 'vkGetPhysicalDeviceSparseImageFormatProperties2'}
# Written by hand in vulkan_remote.cpp; they may use the generated one, make_NAME.
BY_HAND = {'vkGetInstanceProcAddr', 'vkGetDeviceProcAddr', 'vkMapMemory', 'vkUnmapMemory', 'vkAllocateMemory', 'vkFreeMemory', 'vkCreateDescriptorUpdateTemplate', 'vkUpdateDescriptorSetWithTemplate',
           'vkCreateInstance', 'vkAllocateCommandBuffers', 'vkBeginCommandBuffer', 'vkCreateBuffer', 'vkCreateImage', 'vkBindBufferMemory', 'vkBindImageMemory', 'vkBindBufferMemory2', 'vkBindImageMemory2',
           'vkGetBufferMemoryRequirements', 'vkGetImageMemoryRequirements', 'vkQueueSubmit', 'vkQueueSubmit2', 'vkGetDeviceQueue', 'vkGetDeviceQueue2', 'vkCreateSemaphore', 'vkWaitForFences', 'vkWaitSemaphores', 'vkGetFenceStatus', 'vkQueueWaitIdle', 'vkDeviceWaitIdle',
           'vkEnumerateDeviceExtensionProperties', 'vkEnumerateInstanceExtensionProperties', 'vkEnumerateInstanceVersion', 'vkGetPhysicalDeviceProperties', 'vkGetPhysicalDeviceProperties2', 'vkCreatePrivateDataSlot', 'vkDestroyPrivateDataSlot', 'vkGetPrivateData'}


def own(e): return 'vulkan' in e.get('api', 'vulkan').split(',')


class Part:
    """A member or a parameter."""
    def __init__(self, e):
        self.name = e.findtext('name'); self.type = e.findtext('type'); text = ''.join(x for x in self.pieces(e)); self.text = text
        before = text.split(self.name)[0]; self.stars = before.count('*'); self.const = before.strip().startswith('const') or before.strip().startswith('struct const')
        self.array = '[' in text.split(self.name, 1)[1]; self.len = (e.get('altlen') or e.get('len') or ''); self.len = self.len if e.get('altlen') else self.len.split(',')[0]; self.text0 = 'null-terminated' in e.get('len', '')

    @staticmethod
    def pieces(e):
        yield e.text or ''
        for c in e:
            if c.tag != 'comment': yield c.text or ''
            yield c.tail or ''


def main():
    root = ET.parse(sys.argv[1]).getroot(); known = set(re.findall(r'"(vk[A-Z]\w+)"', open(sys.argv[2], encoding='utf-8').read())); out = []
    structs, handles, commands = {}, {}, {}
    for t in root.findall('./types/type'):
        if not own(t): continue
        c = t.get('category'); name = t.get('name') or t.findtext('name')
        if c in ('struct', 'union') and not t.get('alias'): structs[name] = t, [Part(m) for m in t.findall('member') if own(m)]
        if c == 'handle': handles[name] = 1
    for c in root.findall('./commands/command'):
        if not own(c): continue
        if c.get('alias'): commands[c.get('name')] = commands.get(c.get('alias')) or c.get('alias'); continue
        p = c.find('proto'); commands[p.findtext('name')] = p.findtext('type'), [Part(q) for q in c.findall('param') if own(q)]
    for k, v in list(commands.items()):
        if isinstance(v, str): commands[k] = commands[v]
    missing = sorted(known - set(commands)); assert not missing, missing
    # The structures of Vulkan 1.0 to 1.3, of the extensions the driver may be asked about, and all they contain.
    wanted, extends = set(), {}
    for f in root.findall('./feature'):
        if own(f) and f.get('number') in ('1.0', '1.1', '1.2', '1.3'): wanted |= {t.get('name') for t in f.iter('type')}
    alias = {t.get('name'): t.get('alias') for t in root.findall('./types/type') if t.get('alias')}
    wanted = {alias.get(x, x) for x in wanted}
    for n in known:
        for q in commands[n][1]: wanted.add(alias.get(q.type, q.type))
    todo = [x for x in wanted if x in structs]; use = {}
    while todo:
        n = todo.pop()
        if n in use: continue
        use[n] = structs[n]; todo += [alias.get(m.type, m.type) for m in structs[n][1] if alias.get(m.type, m.type) in structs]
    for n in ('VkAllocationCallbacks', 'VkBaseInStructure', 'VkBaseOutStructure'): use.pop(n, None)

    def busy(n, seen=()):
        """Has a pointer or a handle somewhere."""
        return n in use and n not in seen and any(m.stars or (m.type in handles and not m.array) or busy(alias.get(m.type, m.type), seen + (n,)) for m in use[n][1])

    def pointer(m, of, count, back):
        """What packs the target of pointer m; of: how to reach it; back: this structure is filled in by the call."""
        t = alias.get(m.type, m.type); filled = back if m.const else '1'
        if t == 'VkAllocationCallbacks' or t.startswith('PFN_'): return '0'
        if t == 'char': return 'texts(w,%s,%s)' % (of, count) if m.stars == 2 else 'text(w,%s)' % of if m.text0 else 'bytes(w,%s,%s,%s)' % (of, count, filled)
        if m.stars > 1: return '0'
        if t == 'void': return 'bytes(w,%s,%s,%s)' % (of, count, filled) if m.len else '0'
        if t in structs and t not in use: return '0'
        return 'items(w,%s,%s,%s)' % (of, count, filled)

    out.append('// Written by vulkan_remote_gen.py.')
    for h in sorted({alias.get(q.type, q.type) for n in known for q in commands[n][1]} | {alias.get(m.type, m.type) for n in use for m in use[n][1]}):
        if h in handles: out.append('template<> struct Info<%s> { static const std::vector<unsigned> keep; static void fix(Writer& w,uint64_t at,const %s* s,int back) { if (!back) w.handle(at,(uint64_t)*s); } }; const std::vector<unsigned> Info<%s>::keep;' % (h, h, h))
    order = sorted(n for n in use if busy(n))
    for n in order: out.append('template<> struct Info<%s> { static const std::vector<unsigned> keep; static void fix(Writer& w,uint64_t at,const %s* s,int back); };' % (n, n))
    chained = sorted(n for n in use if use[n][1] and use[n][1][0].name == 'sType'); out.append('static uint64_t chain(Writer& w,const void* p,int back) {\n  for (; p; p=((const VkBaseInStructure*)p)->pNext) switch ((unsigned)((const VkBaseInStructure*)p)->sType) {')
    for n in chained:
        kind = use[n][0].find("member[name='sType']").get('values')
        if kind: out.append('    case %s: return items(w,(const %s*)p,1,back);' % (kind, n))
    out.append('    default: strange((unsigned)((const VkBaseInStructure*)p)->sType);\n  }\n  return 0;\n}')
    for n in order:
        keep, fix = [], []
        for m in use[n][1]:
            t = alias.get(m.type, m.type); here = 'offsetof(%s,%s)' % (n, m.name)
            if m.stars:
                keep.append(here)
                if m.name == 'pNext': fix.append('w.set(at+%s,chain(w,s->pNext,back));' % here); continue
                names = {q.name for q in use[n][1]}; count = re.sub(r'\b[a-zA-Z_]\w*\b', lambda x: 's->' + x.group(0) if x.group(0) in names else x.group(0), m.len) if m.len and not (m.text0 and m.stars == 1) else '1'
                do = pointer(m, 's->' + m.name, count, 'back'); when = WHEN.get((n, m.name)); fix.append('w.set(at+%s,%s);' % (here, '%s ? %s : 0' % (when, do) if when else do))
            elif t in handles:
                if not m.array: fix.append('if (!back) w.handle(at+%s,(uint64_t)s->%s);' % (here, m.name))
            elif busy(t):
                assert not m.array, (n, m.name); keep.append('+' + here + '|' + t); fix.append('Info<%s>::fix(w,at+%s,&s->%s,back);' % (t, here, m.name))
        def flat(n0, base=''):
            for m in use[n0][1]:
                t = alias.get(m.type, m.type); here = base + 'offsetof(%s,%s)' % (n0, m.name)
                if m.stars: yield here
                elif busy(t): yield from flat(t, here + '+')
        out.append('const std::vector<unsigned> Info<%s>::keep={%s};\nvoid Info<%s>::fix(Writer& w,uint64_t at,const %s* s,int back) { (void)back; %s }' % (n, ','.join('(unsigned)(%s)' % x for x in flat(n)), n, n, ' '.join(fix)))
    names = sorted(known); out.append('enum { %s, F_COUNT };' % ', '.join('F_' + n for n in names)); out.append('static const char* const NAMES[]={%s};' % ','.join('"%s"' % n for n in names))
    for n in names:
        back, params = commands[n]; decl = ','.join(q.text.strip() for q in params); used = ','.join(q.name for q in params); do = []; answers = False
        if n in ('vkGetInstanceProcAddr', 'vkGetDeviceProcAddr'): continue
        for q in params:
            t = alias.get(q.type, q.type)
            if q.stars or q.array:
                if not q.const and q.type != 'VkAllocationCallbacks': answers = True
                if q.array and not q.stars: do.append('c.arg(items(w,%s,%s,0));' % (q.name, re.search(r'\[(.*?)\]', q.text).group(1))); continue
                count = q.len or '1'; made = n in GRANTED and t in handles and not q.const; star = next((p for p in params if p.name == count and p.stars), None)
                if star: count = '(%s ? *%s : 0)' % (count, count)
                if q.text0 and q.stars == 1: count = '1'
                do.append('c.made(%s,%s);' % (q.name, count) if made else 'c.arg(%s);' % pointer(q, q.name, count, '0'))
            elif q.type == 'float' or t == 'float': do.append('c.real(%s);' % q.name)
            elif t in handles or q.name == 'objectHandle': do.append('c.handle((uint64_t)%s);' % q.name)      # private data: a handle of any kind, as a number
            else: do.append('c.plain(%s);' % q.name)
        if n in PUSH: do.insert(0, 'push();')
        head = 'static %s make_%s(%s)' % (back, n, decl); flags = '2' if n in PULL_ALWAYS else '1' if n in PULL else '0'
        if back == 'void' and not answers: tail = 'c.later();'
        elif back == 'void': tail = 'c.now(%s);' % flags
        elif n in GRANTED: tail = 'return (%s)c.granted();' % back
        else: tail = 'return (%s)c.now(%s);' % (back, flags)
        out.append('%s { Lock lock; Writer& w=writer; Call c(F_%s,%d); %s %s }' % (head, n, n in SAME, ' '.join(do), tail)); commands[n] = back, params, decl, used
    old = [(c.get('name'), c.get('alias')) for c in root.findall('./commands/command') if c.get('alias') in names and c.get('name') not in names]
    out.append('static const struct { const char* old; int now; } OLD[]={%s};' % ','.join('{"%s",F_%s}' % x for x in old))
    out.append('static const struct { const char* name; PFN_vkVoidFunction here; } HERE[]={')
    for n in names: out.append('  {"%s",(PFN_vkVoidFunction)%s},' % (n, ('hand_' if n in BY_HAND else 'make_') + n))
    out.append('};'); text = '\n'.join(out) + '\n'
    hand = ['%s hand_%s(%s);' % (commands[n][0], n, commands[n][2]) for n in names if n in BY_HAND and len(commands[n]) == 4]; text = text.replace('static const struct { const char* name; PFN', 'static ' + '\nstatic '.join(hand) + '\nstatic const struct { const char* name; PFN', 1)
    open(sys.argv[3], 'w', newline='\n').write(text); print(len(names), 'functions,', len(use), 'structures,', len(order), 'with pointers')


if __name__ == '__main__': main()
