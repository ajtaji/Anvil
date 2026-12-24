"""What the device says about itself, against what the Vulkan 1.0 specification requires of every device: its tables of
required limits and of mandatory formats, memory types, queues, and the answers about images."""
import struct
from vulkan_replay import TYPES, At, Handle

S, ST, AT, UT, SB, SA, V, C, B, DS, BS, BD, FL = (1 << k for k in range(13))
IMAGE, BUFFER = {}, {}
def need(formats, image, buffer=0):
    for f in formats: IMAGE[f] = image; BUFFER[f] = buffer


W, X = S | BS | FL, S | BS | C | BD                         # sampled and filtered; whole numbers in and out
need((3,), W); need((4, 8), W | C | BD | B)
need((9, 16), W | C | BD | B, V | UT); need((10, 17), W, V | UT); need((13, 14, 20, 21), X, V | UT)
need((37,), W | ST | C | BD | B, V | UT | SB); need((38,), W | ST, V | UT | SB); need((41, 42), X | ST, V | UT | SB); need((43, 50, 57), W | C | BD | B); need((44,), W | C | BD | B, V | UT)
need((51,), W | C | BD | B, V | UT | SB); need((52,), W, V | UT | SB); need((55, 56), X, V | UT | SB); need((64,), W | C | BD | B, V | UT); need((68,), X, UT)
need((70, 71, 77, 78, 91, 92), 0, V); need((74, 75, 81, 82), X, V | UT); need((76, 83), W | C | BD | B, V | UT); need((95, 96), X | ST, V | UT | SB); need((97,), W | ST | C | BD | B, V | UT | SB)
need((98, 99), X | ST | AT, V | UT | SB | SA); need((100,), X | ST, V | UT | SB); need((101, 102, 103, 107, 108, 109), X | ST, V | UT | SB); need((104, 105, 106), 0, V); need((122,), W, UT); need((123,), W)
need((124,), S | BS | DS); need((126,), S | BS)
ETC2 = range(147, 157)
# limit: least value, or (most, 'most')
LEAST = dict(maxImageDimension1D=4096, maxImageDimension2D=4096, maxImageDimension3D=256, maxImageDimensionCube=4096, maxImageArrayLayers=256, maxTexelBufferElements=65536, maxUniformBufferRange=16384, maxStorageBufferRange=1 << 27, maxPushConstantsSize=128,
             maxMemoryAllocationCount=4096, maxSamplerAllocationCount=4000, maxBoundDescriptorSets=4, maxPerStageDescriptorSamplers=16, maxPerStageDescriptorUniformBuffers=12, maxPerStageDescriptorStorageBuffers=4, maxPerStageDescriptorSampledImages=16, maxPerStageDescriptorStorageImages=4,
             maxPerStageDescriptorInputAttachments=4, maxPerStageResources=128, maxDescriptorSetSamplers=96, maxDescriptorSetUniformBuffers=72, maxDescriptorSetUniformBuffersDynamic=8, maxDescriptorSetStorageBuffers=24, maxDescriptorSetStorageBuffersDynamic=4, maxDescriptorSetSampledImages=96,
             maxDescriptorSetStorageImages=24, maxDescriptorSetInputAttachments=4, maxVertexInputAttributes=16, maxVertexInputBindings=16, maxVertexInputAttributeOffset=2047, maxVertexInputBindingStride=2048, maxVertexOutputComponents=64, maxFragmentInputComponents=64, maxFragmentOutputAttachments=4,
             maxFragmentCombinedOutputResources=4, maxComputeSharedMemorySize=16384, maxComputeWorkGroupInvocations=128, subPixelPrecisionBits=4, subTexelPrecisionBits=4, mipmapPrecisionBits=4, maxDrawIndexedIndexValue=(1 << 24) - 1, maxDrawIndirectCount=1, maxSamplerLodBias=2.0, maxSamplerAnisotropy=1.0, maxViewports=1,
             minMemoryMapAlignment=64, maxTexelOffset=7, maxFramebufferWidth=4096, maxFramebufferHeight=4096, maxFramebufferLayers=256, maxColorAttachments=4, maxSampleMaskWords=1, discreteQueuePriorities=2, optimalBufferCopyOffsetAlignment=1, optimalBufferCopyRowPitchAlignment=1, nonCoherentAtomSize=1, timestampPeriod=0.0)
MOST = dict(bufferImageGranularity=131072, minTexelBufferOffsetAlignment=256, minUniformBufferOffsetAlignment=256, minStorageBufferOffsetAlignment=256, nonCoherentAtomSize=256)
ARRAYS = dict(maxComputeWorkGroupCount=(65535,) * 3, maxComputeWorkGroupSize=(128, 128, 64), maxViewportDimensions=(4096, 4096))
SAMPLES = {k: 5 for k in ('framebufferColorSampleCounts', 'framebufferDepthSampleCounts', 'framebufferStencilSampleCounts', 'framebufferNoAttachmentsSampleCounts', 'sampledImageColorSampleCounts', 'sampledImageDepthSampleCounts', 'sampledImageStencilSampleCounts')} | {'sampledImageIntegerSampleCounts': 1, 'storageImageSampleCounts': 1}
FORMATS = sorted(set(IMAGE) | {125, 129} | set(ETC2)); IMAGES = [(f, 1, 0, u, 0) for f in (37, 9, 97, 98, 109, 41, 107) for u in (4, 0x10, 3)] + [(37, 1, 0, 4, 0x10), (37, 2, 0, 4, 0), (37, 0, 0, 4, 0), (124, 1, 0, 0x20, 0), (124, 1, 0, 4, 0), (126, 1, 0, 0x24, 0), (129, 1, 0, 0x20, 0), (37, 1, 1, 3, 0)]

# a feature of a format and the use of an image that needs it: for every tiling both have to be there or neither
PROMISES = [(f, tiling, usage, bit) for f in FORMATS for tiling in (0, 1) for usage, bit in ((1, 0x4000), (2, 0x8000), (4, S), (8, ST), (0x10, C), (0x20, DS))]

def record(vk):
    size = lambda n: TYPES.fields(n)[1]; phys = vk.physical; tag = 0
    p = vk.room(size('VkPhysicalDeviceProperties')); vk.vkGetPhysicalDeviceProperties(phys, At(p)); vk.keep(p, size('VkPhysicalDeviceProperties'), 0)
    p = vk.room(size('VkPhysicalDeviceFeatures')); vk.vkGetPhysicalDeviceFeatures(phys, At(p)); vk.keep(p, size('VkPhysicalDeviceFeatures'), 1)
    p = vk.room(size('VkPhysicalDeviceMemoryProperties')); vk.vkGetPhysicalDeviceMemoryProperties(phys, At(p)); vk.keep(p, size('VkPhysicalDeviceMemoryProperties'), 2)
    n = vk.put(struct.pack('<I', 4)); p = vk.room(4 * size('VkQueueFamilyProperties')); vk.vkGetPhysicalDeviceQueueFamilyProperties(phys, At(n), At(p)); vk.keep(n, 4, 3); vk.keep(p, 4 * size('VkQueueFamilyProperties'), 4)
    p = vk.room(16 * len(FORMATS))
    for k, f in enumerate(FORMATS): vk.vkGetPhysicalDeviceFormatProperties(phys, f, At(p + 16 * k))
    vk.keep(p, 16 * len(FORMATS), 5); each = size('VkImageFormatProperties') + 8; p = vk.room(each * len(IMAGES))
    for k, (f, kind, tiling, usage, flags) in enumerate(IMAGES):
        vk.vkGetPhysicalDeviceImageFormatProperties(phys, f, kind, tiling, usage, flags, At(p + each * k), answer=Handle(p + each * k + each - 8))
    vk.keep(p, each * len(IMAGES), 6)
    p = vk.room(each); rcs = vk.room(4 * len(PROMISES))
    for k, (f, tiling, usage, bit) in enumerate(PROMISES): vk.vkGetPhysicalDeviceImageFormatProperties(phys, f, 1, tiling, usage, 0, At(p), answer=Handle(rcs + 4 * k))
    vk.keep(rcs, 4 * len(PROMISES), 7)


def values(name, raw):
    out = {}
    for field, kind, count, at in TYPES.fields(name)[0]:
        if kind in TYPES.SIZE: v = struct.unpack_from('<%d%s' % (count, {'l': 'I', 'i': 'Q', 'q': 'Q', 'f': 'f', 'a': 'B', 'b': 'B'}[kind]), raw, at); out[field] = v if count > 1 else v[0]
        elif kind != '*': out[field] = values(kind, raw[at:]) if count == 1 else [values(kind, raw[at + k * TYPES.fields(kind)[1]:]) for k in range(count)]
    return out


def judge(got):
    bad = []; p = values('VkPhysicalDeviceProperties', got[0]); l = p['limits']; signed = lambda v: v - (1 << 32) if v >> 31 else v
    print('  %s, Vulkan %d.%d' % (bytes(p['deviceName']).split(b'\0')[0].decode()[:60], p['apiVersion'] >> 22, p['apiVersion'] >> 12 & 1023))
    bad += ['%s is %s, less than %s' % (k, l[k], v) for k, v in LEAST.items() if l[k] < v] + ['%s is %s, more than %s' % (k, l[k], v) for k, v in MOST.items() if not 0 < l[k] <= v]
    bad += ['%s is %s, less than %s' % (k, l[k], v) for k, v in ARRAYS.items() if any(x < y for x, y in zip(l[k], v))] + ['%s is %d, without %d' % (k, l[k], v) for k, v in SAMPLES.items() if l[k] & v != v]
    if signed(l['minTexelOffset']) > -8: bad.append('minTexelOffset is %d' % signed(l['minTexelOffset']))
    if not (l['viewportBoundsRange'][0] <= -2 * l['maxViewportDimensions'][0] and l['viewportBoundsRange'][1] >= 2 * l['maxViewportDimensions'][0] - 1): bad.append('viewportBoundsRange is %s' % (l['viewportBoundsRange'],))
    if l['pointSizeRange'][0] > 1 or l['pointSizeRange'][1] < 1 or l['lineWidthRange'][0] > 1 or l['lineWidthRange'][1] < 1: bad.append('no points or lines of size 1')
    f = values('VkPhysicalDeviceFeatures', got[1]); print('  features: ' + ', '.join(k for k, v in f.items() if v))
    if not f['robustBufferAccess']: bad.append('no robustBufferAccess')
    if not (f['textureCompressionETC2'] or f['textureCompressionBC'] or f['textureCompressionASTC_LDR']): bad.append('no family of compressed formats')
    m = values('VkPhysicalDeviceMemoryProperties', got[2]); types = [t['propertyFlags'] for t in m['memoryTypes'][:m['memoryTypeCount']]]
    if not any(t & 6 == 6 for t in types) or not any(t & 1 for t in types): bad.append('memory types %s lack one the processor sees at once, or one of the device' % types)
    n = struct.unpack('<I', got[3])[0]; q = [values('VkQueueFamilyProperties', got[4][k * TYPES.fields('VkQueueFamilyProperties')[1]:]) for k in range(n)]
    if not any(x['queueFlags'] & 3 == 3 and x['queueCount'] for x in q): bad.append('no queue for graphics and compute: %s' % q)
    formats = {f: struct.unpack_from('<3I', got[5], 16 * k) for k, f in enumerate(FORMATS)}
    for k, (linear, optimal, buffer) in formats.items():
        if IMAGE.get(k, 0) & ~optimal: bad.append('format %d lacks image features %#x' % (k, IMAGE[k] & ~optimal))
        if BUFFER.get(k, 0) & ~buffer: bad.append('format %d lacks buffer features %#x' % (k, BUFFER[k] & ~buffer))
        if k in ETC2 and f['textureCompressionETC2'] and optimal & W != W: bad.append('format %d lacks %#x' % (k, W & ~optimal))
    if not (formats[125][1] | formats[126][1]) & DS or not formats[129][1] & DS: bad.append('no 24- or 32-bit depth, or no stencil attachment')
    each = TYPES.fields('VkImageFormatProperties')[1] + 8
    for k, want in enumerate(IMAGES):
        r = values('VkImageFormatProperties', got[6][each * k:]); rc = struct.unpack_from('<i', got[6], each * k + each - 8)[0]; e = r['maxExtent']; fmt, kind, tiling, usage, flags = want
        if rc: bad.append('image %s is refused: %d' % (want, rc)); continue
        if tiling: continue
        least = {0: (4096, 1, 1), 1: (4096, 4096, 1), 2: (256, 256, 256)}[kind]
        if e['width'] < least[0] or e['height'] < least[1] or e['depth'] < least[2] or r['maxMipLevels'] < (9 if kind == 2 else 13) or r['maxArrayLayers'] < (1 if kind == 2 else 256) or r['maxResourceSize'] < 1 << 31: bad.append('image %s: %s' % (want, r))
        if kind == 1 and not flags and usage & 0x34 and fmt not in (41, 98, 107) and r['sampleCounts'] & 5 != 5: bad.append('image %s has sample counts %d' % (want, r['sampleCounts']))
    for k, (f, tiling, usage, bit) in enumerate(PROMISES):
        rc = struct.unpack_from('<i', got[7], 4 * k)[0]; promised = bool(formats[f][1 - tiling] & bit)
        if promised != (rc == 0): bad.append('format %d, %s: the feature %#x is %s, but an image of usage %#x is %s' % (f, ('optimal', 'linear')[tiling], bit, 'there' if promised else 'not there', usage, 'refused (%d)' % rc if rc else 'accepted'))
    return bad
