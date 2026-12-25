#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Runs Khronos Vulkan tests against a board that runs vulkanRemote.pi4 and writes down what each said.

  python3 run_khronos.py --deqp DIR --library libvulkan_remote.so --host ADDRESS --out DIR [--server COMMAND] LIST...

A LIST is a file of case names, or a name with a * in it that picks from --all. Results go to OUT/results.txt, a line a case:
name, verdict, seconds, what it said. Cases already there are not run again. When the test program dies or stops answering,
the case it was at gets the verdict Crash or Timeout, the server is started again by COMMAND, and the rest goes on. A case
in which a call failed that was taken for granted is repeated with AVKR_STRICT=1, as whole groups run that are about calls.
"""
import argparse
import collections
import fnmatch
import os
from pathlib import Path
import re
import selectors
import subprocess
import sys
import time

BEGIN = re.compile(r"^Test case '([^']+)'"); SAID = re.compile(r'^  (Pass|Fail|NotSupported|QualityWarning|CompatibilityWarning|InternalError|ResourceError|Pending|Waiver|DeviceLost|Crash|Timeout) ?(?:\((.*)\))?')
# Groups about the calls themselves, which may well fail: every call waits for its answer.
STRICT = re.compile(r'dEQP-VK\.(api\.(?!copy_and_blit|image_clearing|ds_color_copy|info\.|object_management\.(max_concurrent|private_data))|memory\.allocation|wsi\.)')
# A case of these makes 470,000 calls: more than its time, even with the reads fetched ahead.
SLOW = re.compile(r'dEQP-VK\.api\.object_management\.private_data\.|dEQP-VK\.api\.info\.image_format_properties')
GOOD = {'Pass', 'NotSupported', 'QualityWarning', 'CompatibilityWarning', 'Waiver'}


class Server:
    def __init__(self, a): self.a = a; self.process = None
    def there(self, tries=6): return subprocess.run([sys.executable, str(Path(__file__).with_name('vulkan_remote_ctl.py')), self.a.host, 'hello', str(tries)], stdout=subprocess.DEVNULL).returncode == 0
    def bye(self): subprocess.run([sys.executable, str(Path(__file__).with_name('vulkan_remote_ctl.py')), self.a.host, 'bye'], stdout=subprocess.DEVNULL)

    def again(self):
        """Out with what is left of the last program, and a fresh one."""
        if not self.a.server: sys.exit('the server is gone, and no --server says how to start it')
        if self.there(3): self.bye()
        for _ in range(3):
            if self.process:
                try: self.process.wait(60)
                except subprocess.TimeoutExpired: self.process.kill()
            time.sleep(1); self.process = subprocess.Popen(self.a.server, shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); end = time.time() + 240
            while time.time() < end and self.process.poll() is None:
                if self.there(6): return
        sys.exit('the server does not start')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); ap.add_argument('--deqp', required=True, type=Path); ap.add_argument('--library', required=True); ap.add_argument('--host', required=True); ap.add_argument('--out', required=True, type=Path)
    ap.add_argument('--server'); ap.add_argument('--all', type=Path, help='directory of lists that names with a * pick from'); ap.add_argument('--batch', type=int, default=1500); ap.add_argument('--patience', type=float, default=90); ap.add_argument('--minutes', type=float, default=0); ap.add_argument('--every', type=int, default=1); ap.add_argument('--again', action='store_true', help='run cases again that did not pass')
    ap.add_argument('lists', nargs='+'); a = ap.parse_args(); a.out.mkdir(parents=True, exist_ok=True); cases, seen = [], set(); everything = None
    for one in a.lists:
        if '*' in one or one.startswith('dEQP-VK'):
            if everything is None: everything = [c for f in sorted(a.all.glob('**/*.txt')) for c in f.read_text().split()]
            found = fnmatch.filter(everything, one)
        else: found = Path(one).read_text().split()
        for c in found:
            if c not in seen: seen.add(c); cases.append(c)
    cases = cases[::a.every]; results = a.out / 'results.txt'; done = {}
    if results.exists():
        for line in results.read_text().splitlines(): f = line.split('\t'); done[f[0]] = f[1]
    todo = [c for c in cases if c not in done or (a.again and done[c] not in GOOD)]; [done.pop(c, None) for c in todo]; careful = {c for c in todo if STRICT.match(c)}; todo.sort(key=lambda c: c in careful); print('%d cases, %d to run' % (len(cases), len(todo)), flush=True); server = Server(a); log = results.open('a'); start = time.time(); ran = 0; tally = collections.Counter()
    if todo and not server.there(): server.again()

    def note(case, verdict, seconds, said):
        nonlocal ran
        log.write('%s\t%s\t%.2f\t%s\n' % (case, verdict, seconds, said)); log.flush(); done[case] = verdict; tally[verdict] += 1; ran += 1

    while todo:
        if a.minutes and time.time() - start > a.minutes * 60: print('time is up, %d left' % len(todo)); break
        strict = todo[0] in careful; batch = [c for c in todo[:a.batch] if (c in careful) == strict]; lst = a.out / 'batch.txt'; lst.write_text('\n'.join(batch) + '\n')
        p = subprocess.Popen(['./deqp-vk', '--deqp-vk-library-path=' + a.library, '--deqp-caselist-file=' + str(lst), '--deqp-log-filename=' + str(a.out / 'last.qpa'), '--deqp-log-images=disable', '--deqp-log-shader-sources=disable', '--deqp-shadercache-filename=' + str(a.out / 'shaders.bin'), '--deqp-shadercache-truncate=disable'],
                             cwd=a.deqp, env=dict(os.environ, AVKR_HOST=a.host, AVKR_LOUD='1', **({'AVKR_STRICT': '1'} if strict else {})), stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        now, at, said, sick = None, time.time(), [], ''; sel = selectors.DefaultSelector(); sel.register(p.stdout, selectors.EVENT_READ); rest = b''
        while True:
            if not sel.select(5):
                if time.time() - at > a.patience * (10 if now and SLOW.match(now) else 1): sick = 'Timeout'; p.kill(); break
                continue
            piece = os.read(p.stdout.fileno(), 65536)
            if not piece: break
            rest += piece; *lines, rest = rest.split(b'\n')
            for line in (x.decode('utf-8', 'replace') for x in lines):
                m = BEGIN.match(line)
                if m: now, at, said = m[1], time.time(), []; continue
                m = SAID.match(line)
                if m and now: note(now, m[1], time.time() - at, ' | '.join([m[2] or ''] + said[-3:])[:600]); now = None; at = time.time(); continue
                if line.startswith('vulkan_remote') or 'rror' in line: said.append(line.replace('vulkan_remote: ', '')[:300])
        p.wait()
        if now and p.returncode == 87 and not strict: careful.add(now); todo.remove(now); todo.append(now); print('again, strictly: %s: %s' % (now, ' | '.join(said[-1:])), flush=True)
        elif now: note(now, sick or 'Crash', time.time() - at, ('exit %s ' % p.returncode) + ' | '.join(said[-3:]))
        elif not any(c in done for c in batch) and p.returncode != 87: sys.exit('the test program ended with %s before its first case; its last lines: %s' % (p.returncode, ' | '.join(said[-5:])))
        before = len(todo); todo = [c for c in todo if c not in done]
        if now or p.returncode not in (0, 1): server.again()          # 1: it ran to its end, and cases failed
        if len(todo) == before and not (p.returncode == 87 and not strict): sys.exit('no case of the batch was run')
        print('%s %d run, %d left, %.0f s: %s' % (time.strftime('%H:%M:%S'), ran, len(todo), time.time() - start, ' '.join('%s %d' % x for x in tally.most_common())), flush=True)
    print('finished: ' + ' '.join('%s %d' % x for x in collections.Counter(done[c] for c in cases if c in done).most_common()))


if __name__ == '__main__': main()
