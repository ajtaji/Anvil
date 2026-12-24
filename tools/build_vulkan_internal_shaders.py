#!/usr/bin/env python3
"""Compile Anvil/Graphics/Vulkan/Shader/internal/*.comp with the Vulkan SDK into vk_internal_shaders.pbi.

The driver compiles these modules itself, on the device, like an application's. --check only compares.
"""
import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / 'Anvil/Graphics/Vulkan/Shader/internal'
OUT = ROOT / 'Anvil/Graphics/Vulkan/vk_internal_shaders.pbi'


def main():
    ap = argparse.ArgumentParser(description=__doc__); ap.add_argument('--check', action='store_true'); a = ap.parse_args()
    sdk = Path(os.environ.get('VULKAN_SDK', 'C:/VulkanSDK/1.4.328.1')) / 'Bin'
    text = ['; The driver\'s own compute shaders, written by tools/build_vulkan_internal_shaders.py', '; from the sources in Shader/internal. Do not edit.', 'DataSection']
    with tempfile.TemporaryDirectory(prefix='anvil-internal-') as tmp:
        for src in sorted(FOLDER.glob('*.comp')):
            spv = Path(tmp) / 'a.spv'
            for tool, args in (('glslangValidator', ['-V', '--target-env', 'vulkan1.0', '-g0', '-o', str(spv), str(src)]), ('spirv-val', ['--target-env', 'vulkan1.0', str(spv)])):
                r = subprocess.run([str(sdk / tool), *args], capture_output=True, text=True); assert r.returncode == 0, r.stdout + r.stderr
            w = struct.unpack('<%dI' % (spv.stat().st_size // 4), spv.read_bytes()); name = 'avkShader_' + src.stem
            text.insert(2, '#ANVIL_VK_%s_BYTES = %d' % (src.stem.upper(), 4 * len(w)))         # a label may stand after padding
            text += [name + ':'] + ['Data.l ' + ','.join('$%08X' % x for x in w[k:k + 12]) for k in range(0, len(w), 12)]
    text = '\n'.join(text + ['Data.l 0', 'EndDataSection', ''])
    if a.check:
        same = OUT.read_text(encoding='utf-8').replace('\r\n', '\n') == text; print('PASS the stored modules are those of the sources' if same else 'FAIL the stored modules are not those of the sources'); sys.exit(not same)
    OUT.write_text(text, encoding='utf-8', newline='\n'); print('%s: %d bytes of text' % (OUT.name, len(text)))


if __name__ == '__main__':
    main()
