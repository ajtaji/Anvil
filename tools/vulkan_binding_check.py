#!/usr/bin/env python3
"""Descriptor sets, layouts, push constants and dispatches of the shared Vulkan code, run on the Zentaji emulator.

Runs Anvil/Graphics/Vulkan/Tests/vulkan_binding_state.pbi on the backend that only keeps state. The number a failure
names is the first argument of an ok() in that file. --break applies one-line faults, each of which must be caught.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from pmf_compiler import resolve_compiler

ROOT = Path(__file__).resolve().parents[1]
STATE = 'Anvil/Graphics/Vulkan/Tests/vulkan_binding_state.pbi'
FAULTS = [
    ('vk_descriptor.pbi', 'If avkIsDynamicDescriptor(*b\\type) And *b\\first < before', 'If *b\\first < before'),
    ('vk_pipeline.pbi', 'k=n : If k>=firstSet+count : k=firstSet+count-1 : EndIf', 'k=0'),
    ('vk_pipeline.pbi', 'If need<>dynamicCount Or (need And *dynamic=0)', 'If need And *dynamic=0'),
    ('vk_pipeline.pbi', '      If avkPushRangeOf(key0,key1,1<<k)\n', '      If k>5\n'),
    ('vk_compute.pbi', 'Case #VSC_U_BUFEND : v = avkRunBytes & ~3', 'Case #VSC_U_BUFEND : v = avkRunBytes'),
    ('vk_compute.pbi', 'If groups[0] = 0 Or groups[1] = 0 Or groups[2] = 0 : ProcedureReturn', 'If groups[0] = 0 : ProcedureReturn'),
    ('vk_compute.pbi', 'If *u\\q & $80000000 : v = lost : EndIf', ''),
]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--compiler'); ap.add_argument('--zen-tools', type=Path, required=True); ap.add_argument('--break', dest='broken', action='store_true')
    a = ap.parse_args(); cc = resolve_compiler(a.compiler); sys.path.insert(0, str(a.zen_tools.resolve()))
    import zen_native_fixture as F

    def run(root, td):
        src, out = td / 'state.zentaji', td / 'state.zex'
        src.write_bytes((root / STATE).read_text(encoding='utf-8').replace('\r\n', '\n').replace('\n', '\r\n').encode())
        p = subprocess.run([str(x) for x in (cc, '--compile', src, '--stack-addr', '0x3F00000', '-o', out)], cwd=root, env=dict(os.environ, PMF_ROOT=str(root)),
                           capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=240)
        assert p.returncode == 0 and out.is_file(), '\n'.join(x for x in (p.stdout + p.stderr).splitlines() if 'ERROR' in x or 'FAILED' in x)[:3000]
        m = F.Fixture(ram_size=64 << 20, cores=2); m.load_image(out.read_bytes()); assert not F.capture(m, str(td))
        p = subprocess.run([str(F.EXE), str(td / 'machine.txt'), '--max', '60000000', '--ram', str(td / 'final.bin'), '--dump'], capture_output=True, text=True, timeout=240)
        assert p.returncode == 0, p.stdout[-2000:] + p.stderr
        r = F.parse_result(p.stdout, (td / 'final.bin').read_bytes()); assert r.states == [3, 0], r.states
        return r.exit_code
    with tempfile.TemporaryDirectory(prefix='vulkan-binding-') as tmp:
        code = run(ROOT, Path(tmp))
        assert code == 0, 'the state check stopped at %d' % code
        print('PASS descriptor sets, layouts, push constants and dispatches: every state as Vulkan 1.0 asks')
        if a.broken:
            copy = Path(tmp) / 'tree'
            for d in ('Anvil', 'Zentaji'):
                shutil.copytree(ROOT / d, copy / d, ignore=shutil.ignore_patterns('*.img', '*.png', '*.ttf'))
            for name, old, new in FAULTS:
                f = copy / 'Anvil/Graphics/Vulkan' / name; text = f.read_text(encoding='utf-8'); assert text.count(old) == 1, (name, old, text.count(old))
                f.write_text(text.replace(old, new), encoding='utf-8')
                try:
                    code = run(copy, Path(tmp))
                finally:
                    f.write_text(text, encoding='utf-8')
                assert code, 'not caught: %s' % old
                print('PASS caught at %d: %s' % (code, old.strip()))


if __name__ == '__main__':
    main()
