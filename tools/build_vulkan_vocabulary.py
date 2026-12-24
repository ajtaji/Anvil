#!/usr/bin/env python3
"""Write Anvil/Graphics/Vulkan/vk_core_1_3.pbi: every constant and structure core Vulkan 1.0 to 1.3 has that
vk_core_1_0.pbi does not, from the registry the Vulkan SDK carries.

  python tools/build_vulkan_vocabulary.py [--registry vk.xml] [--check]
"""
import argparse
import hashlib
import os
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]; OLD = ROOT / 'Anvil/Graphics/Vulkan/vk_core_1_0.pbi'; OUT = ROOT / 'Anvil/Graphics/Vulkan/vk_core_1_3.pbi'
VERSIONS = ('1.0', '1.1', '1.2', '1.3'); SIZES = {'char': 'a', 'uint8_t': 'a', 'uint16_t': 'w', 'uint32_t': 'l', 'int32_t': 'l', 'float': 'f', 'uint64_t': 'q', 'int64_t': 'q', 'size_t': 'i', 'double': 'd', 'int': 'l'}
RESERVED = {'type'}                                          # none of these is one so far; a field that is gets a trailing underline


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--registry', default=str(Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'share/vulkan/registry/vk.xml')); ap.add_argument('--check', action='store_true'); a = ap.parse_args()
    raw = Path(a.registry).read_bytes(); root = ET.fromstring(raw); types, enums, values = {}, {}, {}
    ours = lambda e: 'vulkan' in e.get('api', 'vulkan').split(',')
    for t in root.find('types'):
        name = t.get('name') or t.findtext('name')
        if name and ours(t): types[name] = t
    for group in root.findall('enums'):
        for e in group.findall('enum'):
            if ours(e): enums[e.get('name')] = (e, group); values.setdefault(group.get('name'), []).append(e.get('name'))
    wanted = []; extra = {}; number = 0
    for f in root.findall('feature'):
        # A version may be spread over several features; the ones with INTERNAL in their names are parts of it.
        if not {'vulkan', 'vulkanbase'} & set(f.get('api').split(',')) or f.get('number') not in VERSIONS: continue
        for r in f.findall('require'):
            if not ours(r): continue
            for x in r:
                if x.tag in ('type', 'enum') and ours(x):
                    wanted.append(x.get('name'))
                    if x.get('extends'): extra[x.get('name')] = (x, f.get('number'))

    def value(name):
        e = extra[name][0] if name in extra else enums[name][0]
        if e.get('alias'): return value(e.get('alias'))
        if e.get('bitpos'): return 1 << int(e.get('bitpos'))
        if e.get('offset'): n = 1000000000 + (int(e.get('extnumber') or extra[name][0].get('extnumber') or 0) - 1) * 1000 + int(e.get('offset')); return -n if e.get('dir') == '-' else n
        v = e.get('value'); m = re.fullmatch(r'\(?(~?)(\d+|0x[0-9A-Fa-f]+)U?L*(-\d)?\)?', v)
        if not m: return None                                  # texts and floats are written where they are used
        n = int(m.group(2), 0)
        if m.group(1): n = 0xFFFFFFFF - n if 'ULL' not in v else -1 - n
        return n + int(m.group(3) or 0)
    old = OLD.read_text(encoding='utf-8'); have = set(re.findall(r'^#(VK_\w+)\s*=', old, re.M)); known = set(re.findall(r'^Structure (Vk\w+)', old, re.M)); names = []
    for w in wanted:
        if w in values: names += values[w]                     # a whole enumeration
        elif w.startswith('VK_'): names.append(w)
        t = types.get(w)
        if t is not None and t.get('category') == 'bitmask' and t.get('requires'): names += values.get(t.get('requires'), [])
        if t is not None and t.get('category') == 'bitmask' and t.get('bitvalues'): names += values.get(t.get('bitvalues'), [])
    names += [n for n in extra]; lines = []; done = set(have); lines += ['#VK_API_VERSION_1_%d = %d' % (k, 1 << 22 | k << 12) for k in (1, 2, 3)]
    for n in names:
        if n in done or n not in enums and n not in extra: continue
        v = value(n); done.add(n)
        if v is not None: lines.append('#%s = %d' % (n, v))
    structs, order = {}, []

    def scalar(kind):
        """The letter of a plain type, or None for a structure."""
        t = types.get(kind)
        if kind in SIZES: return SIZES[kind]
        assert t is not None, kind; c = t.get('category')
        if c == 'enum' or c == 'basetype' and kind in ('VkBool32', 'VkFlags', 'VkSampleMask'): return 'l'
        if c == 'bitmask': return 'q' if 'VkFlags64' in ''.join(t.itertext()) or t.get('alias') and scalar(t.get('alias')) == 'q' else 'l'
        if c == 'basetype': return 'q'
        if c == 'handle': return 'i'
        if c in ('struct', 'union'): return None
        if c == 'funcpointer': return '*'
        raise AssertionError((kind, c))

    def size(kind):
        s = scalar(kind)
        if s: n = {'a': 1, 'w': 2, 'l': 4, 'f': 4}.get(s, 8); return n, n
        t = types[kind]; t = types[t.get('alias')] if t.get('alias') else t; at, widest = 0, 1
        for m in t.findall('member'):
            if not ours(m): continue
            text = ''.join(m.itertext()); n, al = (8, 8) if '*' in text else size(m.findtext('type'))
            for x in re.findall(r'\[(\w+)\]', text): n *= int(x) if x.isdigit() else value(x)
            if t.get('category') == 'union': at = max(at, n)
            else: at = (at + al - 1) & -al; at += n
            widest = max(widest, al)
        return (at + widest - 1) & -widest, widest

    def add(kind):
        t = types[kind]
        if t.get('alias'): return add(t.get('alias'))
        if kind in known or kind in structs: return kind
        structs[kind] = None; out = []
        if t.get('category') == 'union':                        # as many words as its largest member has
            n, al = size(kind); out = ['  word.l[%d]' % (n // 4) if al < 8 else '  word.q[%d]' % (n // 8)]
        else:
            for m in t.findall('member'):
                if not ours(m): continue
                text = ''.join(m.itertext()); name, what = m.findtext('name'), m.findtext('type'); bits = re.search(r':(\d+)', re.sub(r'<.*?>', '', text))
                assert not bits, (kind, name)
                if '*' in text or scalar(what) == '*': out.append('  *%s' % name); continue
                many = 1
                for x in re.findall(r'\[(\w+)\]', text): many *= int(x) if x.isdigit() else value(x)
                letter = scalar(what) or add(what); out.append('  %s.%s%s' % (name, letter, '[%d]' % many if '[' in text else ''))
        structs[kind] = out; order.append(kind); return kind
    for w in wanted:
        t = types.get(w)
        if t is not None and t.get('category') in ('struct', 'union') and not w.startswith('VkBase'): add(w)
    head = ['; Constants and structures of core Vulkan 1.0 to 1.3 that vk_core_1_0.pbi does not have.', '; Written by tools/build_vulkan_vocabulary.py from the registry of the Vulkan SDK, header version %s,' % re.search(r'VK_HEADER_VERSION</name> (\d+)', raw.decode('utf-8', 'replace')).group(1),
            '; registry/vk.xml SHA-256 %s.' % hashlib.sha256(raw).hexdigest().upper(), '; SPDX-License-Identifier: Apache-2.0 OR MIT', '; A union is the words of its largest member.', '']
    text = '\n'.join(head + lines + [''] + [x for k in order for x in ['Structure %s Align #PB_Structure_AlignC' % k, *structs[k], 'EndStructure']]) + '\n'
    if a.check:
        same = OUT.read_text(encoding='utf-8').replace('\r\n', '\n') == text; print('PASS the vocabulary is the registry\'s' if same else 'FAIL the vocabulary differs from the registry'); raise SystemExit(0 if same else 1)
    OUT.write_text(text, encoding='utf-8', newline='\n'); print('%s: %d constants, %d structures' % (OUT.name, len(lines), len(order)))


if __name__ == '__main__':
    main()
