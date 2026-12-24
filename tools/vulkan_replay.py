#!/usr/bin/env python3
"""Vulkan calls written in Python, carried out on the board by vulkanReplayProof.pi4.

  python vulkan_replay.py SUITE --data vulkanReplayProofCases.pbi     before compiling the program
  python vulkan_replay.py SUITE result.bin                            judges what the board returned

A suite is a module vulkan_replay_SUITE.py with record(vk), which makes the calls, and judge(saved), which gets the
bytes the calls left behind and returns what is wrong. Structures come from vk_core_1_0.pbi, so that the program and
the driver mean the same thing by them.

  vk.vkCreateBuffer(vk.device, vk.S('VkBufferCreateInfo', size=64, usage=vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT), None, vk.new())
"""
import argparse
import importlib
from pathlib import Path
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCES = [ROOT / 'Anvil/Graphics/Vulkan' / n for n in ('vk_core_1_0.pbi', 'vk_core_1_3.pbi', 'vk_foundation.pbi')]
MAGIC, MASK = 0x31504656, 0xFFFFFFFF


def snake(name):
    """VkPhysicalDeviceVulkan11Features: what the constant of its type is called."""
    s = re.sub(r'(?<=[a-z])(?=[A-Z0-9])|(?<=[A-Z0-9])(?=[A-Z][a-z])', '_', name[2:]); return re.sub(r'_KHR$|_EXT$', lambda m: m.group(0), s.upper())


class Types:
    SIZE = {'a': 1, 'b': 1, 'w': 2, 'u': 2, 'l': 4, 'f': 4, 'i': 8, 'q': 8, 'd': 8}

    def __init__(self):
        text = '\n'.join(p.read_text(encoding='utf-8', errors='replace') for p in SOURCES); self.constants = {}
        for name, value in re.findall(r'(?<![\w])#(\w+)\s*=\s*([^;:\n]+)', text):
            try: self.constants[name] = eval(re.sub(r'#(\w+)', lambda m: str(self.constants[m.group(1)]), value.strip()).replace('$', '0x'), {'__builtins__': {}})
            except (KeyError, SyntaxError, NameError, TypeError): pass
        self.raw = {m.group(1): m.group(2) for m in re.finditer(r'^Structure (Vk\w+)[^\n]*\n(.*?)^EndStructure', text, re.S | re.M)}; self.done = {}

    def fields(self, name):
        """name: list of (field, kind, count, offset), size, alignment. A kind is a letter, '*' or a structure's name."""
        if name in self.done: return self.done[name]
        out, at, widest = [], 0, 1
        for line in self.raw[name].splitlines():
            for part in line.split(';')[0].split(' : '):
                part = part.strip()
                if not part: continue
                m = re.fullmatch(r'\*(\w+)(?:\.\w+)?', part)
                if m: field, kind, count = m.group(1), '*', 1
                else:
                    m = re.fullmatch(r'(\w+)\.(\w+)(?:\[(#?\w+)\])?', part); assert m, (name, part)
                    field, kind, count = m.group(1), m.group(2), m.group(3); count = 1 if count is None else int(count) if count.isdigit() else self.constants[count[1:]]
                size, align = (8, 8) if kind == '*' else (self.SIZE[kind],) * 2 if kind in self.SIZE else self.fields(kind)[1:]
                at = (at + align - 1) & -align; out.append((field, kind, count, at)); at += size * count; widest = max(widest, align)
        self.done[name] = out, (at + widest - 1) & -widest, widest; return self.done[name]


TYPES = Types()


def signatures():
    """name: whether it gives something back, and the kind of every parameter."""
    out = {}
    for p in sorted((ROOT / 'Anvil/Graphics/Vulkan').glob('vk_*.pbi')):
        for back, name, params in re.findall(r'^Procedure(\.[iq])? (vk[A-Z]\w+)\(([^\n]*)\)', p.read_text(encoding='utf-8', errors='replace'), re.M):
            out[name] = bool(back), ['i' if q.strip().startswith('*') else q.strip().split('.')[1][0] for q in params.split(',')] if params.strip() else []
    return out


SIGNATURES = signatures()


class Struct:
    def __init__(self, name, **values):
        self.name, self.values = name, values; known = {f[0] for f in TYPES.fields(name)[0]}; assert set(values) <= known, (name, set(values) - known)


class Handle:
    """Eight bytes of the block that a call fills in."""
    def __init__(self, at): self.at = at


class At:
    """An address: a place in the block, or a mapped pointer (a Handle)."""
    def __init__(self, at): self.at = at


class Replay:
    def __init__(self):
        self.block = bytearray(64); self.fixes, self.calls, self.names, self.saves, self.used, self.count = [], [], {}, [], [], 0
        self.instance, self.physical, self.device, self.queue, self.pool, self.cmd, self.fence = (Handle(k * 8) for k in range(7))

    def __getattr__(self, name):
        if name.startswith('VK_'): return TYPES.constants[name]
        if name.startswith('vk'): return lambda *a, answer=0: self.call(name, a, answer)
        raise AttributeError(name)

    def S(self, name, **values): return Struct(name, **values)

    def room(self, size, align=8):
        at = (len(self.block) + align - 1) & -align; self.block += bytes(at + size - len(self.block)); return at

    def new(self): return Handle(self.room(8))

    def put(self, data, align=8):
        at = self.room(len(data), align); self.block[at:at + len(data)] = data; return at

    def text(self, s):
        if s not in self.names: self.names[s] = self.put(s.encode() + b'\0', 1)
        return self.names[s]

    def address(self, at, target): self.fixes.append(at); struct.pack_into('<q', self.block, at, target)

    def pointer(self, v):
        """Something a pointer points to, laid out; its place in the block, or None for a null pointer."""
        if v is None: return None
        if isinstance(v, At): return v.at
        if isinstance(v, str): return self.text(v)
        if isinstance(v, (bytes, bytearray)): return self.put(v, 16)
        if isinstance(v, Struct):
            size, align = TYPES.fields(v.name)[1:]; at = self.room(size, align); self.fill(at, v); return at
        assert isinstance(v, (list, tuple)), v
        if not v: return None
        if isinstance(v[0], Struct):
            size, align = TYPES.fields(v[0].name)[1:]; at = self.room(size * len(v), align)
            for k, x in enumerate(v): self.fill(at + k * size, x)
            return at
        if isinstance(v[0], Handle) or v[0] is None:
            at = self.room(8 * len(v))
            for k, x in enumerate(v): self.value(at + k * 8, 'i', x)
            return at
        if isinstance(v[0], str):
            at = self.room(8 * len(v))
            for k, x in enumerate(v): self.address(at + k * 8, self.text(x))
            return at
        return self.put(b''.join(struct.pack('<f', x) if isinstance(x, float) else struct.pack('<I', x & MASK) for x in v))

    def value(self, at, kind, v):
        if isinstance(v, Handle): self.calls += [2, at, v.at]
        elif isinstance(v, float): struct.pack_into('<f', self.block, at, v)
        elif v is not None: size = TYPES.SIZE.get(kind, 8); self.block[at:at + size] = (int(v) & ((1 << 8 * size) - 1)).to_bytes(size, 'little')

    def fill(self, at, s):
        if TYPES.fields(s.name)[0][0][0] == 'sType' and 'sType' not in s.values: s.values['sType'] = TYPES.constants['VK_STRUCTURE_TYPE_' + snake(s.name)]
        for field, kind, count, off in TYPES.fields(s.name)[0]:
            if field not in s.values: continue
            v = s.values[field]
            if isinstance(v, bytes) and kind != '*': self.block[at + off:at + off + len(v)] = v
            elif kind == '*':
                if isinstance(v, Handle): self.value(at + off, 'i', v); continue
                p = self.pointer(v)
                if p is not None: self.address(at + off, p)
            elif kind in TYPES.SIZE:
                size = TYPES.SIZE[kind]
                for k, x in enumerate(v if count > 1 or isinstance(v, (list, tuple)) else [v]): self.value(at + off + k * size, kind, float(x) if kind == 'f' else x)

            else:
                size = TYPES.fields(kind)[1]
                for k, x in enumerate(v if isinstance(v, (list, tuple)) else [v]): self.fill(at + off + k * size, x)

    def call(self, name, args, answer=0):
        words = []
        for a in args:
            if isinstance(a, Handle): words += [2, a.at]
            elif isinstance(a, Out): words += [1, a.at]
            elif isinstance(a, float): words += [0, struct.unpack('<i', struct.pack('<f', a))[0]]
            elif a is None: words += [0, 0]
            elif isinstance(a, int): assert -1 << 31 <= a < 1 << 32; words += [0, a]
            else:
                p = self.pointer(a); words += [0, 0] if p is None else [1, p]
        assert name in SIGNATURES, 'the driver has no %s' % name; back, params = SIGNATURES[name]; assert len(params) == len(args), (name, len(params), len(args))
        if name not in self.used: self.used.append(name)
        self.count += 1; self.calls += [1, self.used.index(name), answer.at if isinstance(answer, Handle) else int(answer or not back or name.startswith('vkGet')), len(args)] + words

    # --- memory the driver mapped, and the report -------------------------------------------------------------------------------
    def noise(self, pointer, offset, seed, size): self.calls += [3, pointer.at, offset, seed, size]
    def write(self, pointer, offset, data): self.calls += [4, pointer.at, offset, self.put(bytes(data), 4), len(data)]
    def repeat(self, pointer, offset, data, size): self.calls += [9, pointer.at, offset, self.put(bytes(data), 4), len(data), size]
    def wipe(self, pointer, offset, byte, size): self.calls += [7, pointer.at, offset, byte, size]
    def save(self, pointer, offset, size, tag): assert size % 4 == 0; self.saves.append(size); self.calls += [5, pointer.at, offset, size, tag + 1000]
    def keep(self, at, size, tag): self.saves.append(size); self.calls += [6, at, size, tag + 1000]
    def inside(self, which, size, tag): self.saves.append(size); self.calls += [10, which, size, tag + 1000]
    def scene(self, k): self.calls += [8, k]
    def scenes(self): self.calls += [11, 1]                     # one that fails is reported, and the next one still runs

    def out(self, handle=None): h = handle or self.new(); return h, Out(h.at)

    # --- short ways to what every suite needs ----------------------------------------------------------------------------------------
    def make(self, what, info, device=None):
        h = self.new(); getattr(self, what)(device or self.device, info, None, Out(h.at)); return h

    def buffer(self, size, usage, memory_type=0):
        """A buffer with memory of its own; the buffer, its memory, and the mapped address."""
        b = self.make('vkCreateBuffer', Struct('VkBufferCreateInfo', size=size, usage=usage)); m = self.make('vkAllocateMemory', Struct('VkMemoryAllocateInfo', allocationSize=(size + 4095) & -4096, memoryTypeIndex=memory_type))
        self.vkBindBufferMemory(self.device, b, m, 0); p = self.new(); self.vkMapMemory(self.device, m, 0, (size + 4095) & -4096, 0, Out(p.at)); return b, m, p

    def image(self, fmt, w, h, usage, d=1, layers=1, levels=1, samples=1, tiling=0, kind=1, flags=0):
        i = self.make('vkCreateImage', Struct('VkImageCreateInfo', imageType=kind, format=fmt, extent=Struct('VkExtent3D', width=w, height=h, depth=d), mipLevels=levels, arrayLayers=layers, samples=samples, tiling=tiling, usage=usage, flags=flags))
        q = self.room(24); self.vkGetImageMemoryRequirements(self.device, i, At(q)); info = Struct('VkMemoryAllocateInfo'); at = self.pointer(info); size = next(f[3] for f in TYPES.fields('VkMemoryAllocateInfo')[0] if f[0] == 'allocationSize')
        self.calls += [2, at + size, q]; m = self.new(); self.vkAllocateMemory(self.device, At(at), None, Out(m.at)); self.vkBindImageMemory(self.device, i, m, 0); return i, m

    def view(self, image, fmt, aspect=1, kind=1, level=0, levels=1, layer=0, layers=1, swizzle=(0, 0, 0, 0)):
        return self.make('vkCreateImageView', Struct('VkImageViewCreateInfo', image=image, viewType=kind, format=fmt, components=Struct('VkComponentMapping', **dict(zip('rgba', swizzle))),
                         subresourceRange=Struct('VkImageSubresourceRange', aspectMask=aspect, baseMipLevel=level, levelCount=levels, baseArrayLayer=layer, layerCount=layers)))

    def layout(self, image, aspect=1, before=0, after=1):
        """Into GENERAL by default, with everything before it done and seen."""
        self.vkCmdPipelineBarrier(self.cmd, self.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, self.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, None, 0, None, 1, Struct('VkImageMemoryBarrier', srcAccessMask=self.VK_ACCESS_MEMORY_WRITE_BIT, dstAccessMask=self.VK_ACCESS_MEMORY_READ_BIT | self.VK_ACCESS_MEMORY_WRITE_BIT,
                                  oldLayout=before, newLayout=after, srcQueueFamilyIndex=-1, dstQueueFamilyIndex=-1, image=image, subresourceRange=Struct('VkImageSubresourceRange', aspectMask=aspect, levelCount=-1, layerCount=-1)))

    def barrier(self):
        self.vkCmdPipelineBarrier(self.cmd, self.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, self.VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, Struct('VkMemoryBarrier', srcAccessMask=self.VK_ACCESS_MEMORY_WRITE_BIT, dstAccessMask=self.VK_ACCESS_MEMORY_READ_BIT | self.VK_ACCESS_MEMORY_WRITE_BIT), 0, None, 0, None)

    def begin(self): self.vkBeginCommandBuffer(self.cmd, Struct('VkCommandBufferBeginInfo'))

    def submit(self):
        self.vkEndCommandBuffer(self.cmd); self.vkQueueSubmit(self.queue, 1, Struct('VkSubmitInfo', commandBufferCount=1, pCommandBuffers=[self.cmd]), self.fence); fences = [self.fence]
        self.vkWaitForFences(self.device, 1, fences, 1, -1); self.vkResetFences(self.device, 1, fences); self.vkResetCommandBuffer(self.cmd, 0)

    def shader(self, blob): return self.make('vkCreateShaderModule', Struct('VkShaderModuleCreateInfo', codeSize=len(blob), pCode=blob))

    def write_data(self, path):
        blob = bytes(self.block) + bytes(-len(self.block) & 3); words = [len(blob) // 4, len(self.calls), len(self.fixes)] + list(struct.unpack('<%dI' % (len(blob) // 4), blob)) + self.fixes + self.calls
        assert len(blob) <= 2097152 and len(self.saves) <= 500 and sum(self.saves) <= 0x1FC000, 'too much for one run'
        lines = '\n'.join('  Data.l ' + ','.join('$%X' % (x & MASK) for x in words[k:k + 24]) for k in range(0, len(words), 24))
        do = []
        for n, name in enumerate(self.used):
            back, params = SIGNATURES[name]; said = []
            for k, kind in enumerate(params):
                at = '*a+%d' % (8 * k)
                if kind == 'f': do_float = 'x%d' % k; said.append(do_float)
                else: said.append(('PeekL(%s)' if kind == 'l' else 'PeekI(%s)') % at)
            floats = ''.join('PokeL(@x%d,PeekL(*a+%d)) : ' % (k, 8 * k) for k, kind in enumerate(params) if kind == 'f')
            do.append('    Case %d : %s%s%s(%s)' % (n, floats, 'ProcedureReturn ' if back else '', name, ','.join(said)))
        Path(path).write_text('; Written by tools/vulkan_replay.py.\nProcedure.i replayDo(n.i,*a)\n  Protected x1.f,x2.f,x3.f\n  Select n\n%s\n  EndSelect\n  ProcedureReturn 0\nEndProcedure\nDataSection\nreplayList:\n%s\nEndDataSection\n' % ('\n'.join(do), lines)); print('%d calls, %d bytes of structures and data' % (self.count, len(blob)))


class Out:
    """The address of a place in the block."""
    def __init__(self, at): self.at = at


def noise(seed, n):
    out = bytearray(); x = seed
    while len(out) < n:
        x = (x * 1103515245 + 12345) & MASK; out += struct.pack('<I', x ^ x >> 15)
    return bytes(out[:n])


def saved(path):
    """What the calls saved, by tag, or a sentence about where they stopped."""
    raw = Path(path).read_bytes(); head = struct.unpack_from('<16I', raw); out, said = {}, []
    assert head[0] == MAGIC and head[2] == 13, 'no report: %s' % (head,)
    for k in range(head[6]):
        e = struct.unpack_from('<8I', raw, 64 + 32 * k); data = raw[e[5]:e[5] + e[6]]
        if e[0] == 255: said.append(data.decode('latin1'))
        elif e[0] >= 3000: f = struct.unpack('<16i', data); out['scene %d' % (e[0] - 3000)] = 'stopped at call %d: place %d, result %d. %s' % (f[8], f[1], f[3], ' '.join(said)); said = []
        else: out[e[0] - 1000] = data
    if head[1]:
        n = struct.unpack('<i', struct.pack('<I', head[3]))[0]; return out, 'stopped in scene %d at call %d: place %d, result %d. %s' % (head[9], head[8], head[1], n, ' '.join(said))
    return out, None if head[15] == MAGIC else 'never came back from call %d in scene %d' % (head[8], head[9])


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('suite'); ap.add_argument('report', nargs='?'); ap.add_argument('--data'); ap.add_argument('--show', type=int, default=6); a = ap.parse_args()
    suite = importlib.import_module('vulkan_replay_' + a.suite)
    if a.data: vk = Replay(); suite.record(vk); vk.write_data(a.data); return
    got, stopped = saved(a.report); bad = suite.judge(got) if got or not stopped else []
    for line in bad[:a.show]: print('  ' + line)
    if stopped: print(stopped)
    assert not bad and not stopped, 'FAIL %s: %d things are wrong' % (a.suite, len(bad) + bool(stopped))
    print('PASS %s' % a.suite)


if __name__ == '__main__':
    importlib.import_module('vulkan_replay').main()          # one module, or its classes would exist twice
