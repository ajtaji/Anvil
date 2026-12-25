#!/usr/bin/env python3
"""Anvil's file systems against real volumes: random operations on a board, judged by Linux.

    python3 fs_fuzz.py make  DIR [--seed N] [--only NAME...]     as root, on Linux: volumes, operations and what must come of them
    python3 fs_fuzz.py judge DIR [--cuts N]                      as root, on Linux: the board's record against all of that
    (between the two DIR/jobs.bin goes to $60000000 of a board that then runs RaspberryPi4/Tests/Storage/fs_fuzz.pi4,
    and what it left from $80000000 on comes back as DIR/out.bin)

mkfs.fat and mkfs.exfat make the volumes, Linux's own drivers put files on them and break them into pieces. The operations go
through Anvil's drivers on the board. Then the recorded writes are replayed here, one operation after the other: fsck.fat or
fsck.exfat has to find the volume clean, and Linux has to see the same names and the same bytes as the model. With --cuts the
replay also stops at single writes, as a power cut does: no file may be lost that the operation did not touch, and one that is
saved anew has to hold the old or the new content. Every third time the repair tool of Linux goes over it before the comparison.
"""
import argparse
from concurrent.futures import ProcessPoolExecutor
import os
from pathlib import Path
import pickle
import random
import struct
import subprocess
import sys
import time
import zlib

JOB_MAGIC, OUT_MAGIC = 0x31424F4A5A465341, 0x3154554F5A465341
A, B, M = 0x1E3779B97F4A7C15, 0x42B2AE3D27D4EB4F, (1 << 64) - 1
SEC = 512
NOISE = struct.pack('<Q', 0xA5C3E1F00F1E3C5A) * 64
NO_SPACE = {43, 31}


def pattern(seed, size, _cache={}):
    if (seed, size) not in _cache:
        n = (size + 7) // 8; w = seed * A & M; out = []
        for _ in range(n): out.append(w); w = (w + B) & M
        if len(_cache) > 64: _cache.clear()
        _cache[seed, size] = struct.pack('<%dQ' % n, *out)[:size]
    return _cache[seed, size]


def sh(*cmd, ok=(0,)):
    r = subprocess.run([str(c) for c in cmd], capture_output=True, text=True)
    if ok is not None and r.returncode not in ok: raise SystemExit('%s: exit %d\n%s%s' % (' '.join(map(str, cmd)), r.returncode, r.stdout, r.stderr))
    return r


# name: file system, sectors of the partition, arguments of mkfs, where it lies, what to do on it
VOLUMES = {
    'fat-512':     ('fat', 80_000, ['-F32', '-s1'], 'mbr', 'mixed'),
    'fat-4k':      ('fat', 700_000, ['-F32', '-s8'], 'mbr', 'mixed'),
    'fat-32k':     ('fat', 8_000_000, ['-F32', '-s64', '-f1'], 'mbr', 'mixed'),
    'fat-64k':     ('fat', 250_000_000, ['-F32', '-s128', '-R64'], 'mbr', 'mixed'),
    'fat-2t':      ('fat', 4_200_000_000, ['-F32', '-s128'], 'mbr', 'few'),
    'fat-full':    ('fat', 67_500, ['-F32', '-s1'], 'mbr', 'full'),
    'fat16-2k':    ('fat', 100_000, ['-F16', '-s4'], 'mbr', 'mixed'),
    'fat16-32k':   ('fat', 2_000_000, ['-F16', '-s64'], 'mbr', 'mixed'),
    'fat16-full':  ('fat', 40_000, ['-F16', '-s2'], 'mbr', 'full'),
    'fat16-root':  ('fat', 40_000, ['-F16', '-s2', '-r', '64'], 'mbr', 'root'),
    'fat12-4k':    ('fat', 32_000, ['-F12', '-s8'], 'mbr', 'small'),
    'fat12-floppy': ('fat', 2880, ['-F12', '-s1', '-r', '1024'], 'raw', 'tiny'),
    'fat-gpt':     ('fat', 700_000, ['-F32', '-s8'], 'gpt', 'few'),
    'fat-raw':     ('fat', 700_000, ['-F32', '-s8'], 'raw', 'few'),
    'exfat-512':   ('exfat', 40_000, ['-c', '512'], 'mbr', 'mixed'),
    'exfat-4k':    ('exfat', 100_000, ['-c', '4K'], 'mbr', 'mixed'),
    'exfat-32k':   ('exfat', 3_000_000, ['-c', '32K'], 'mbr', 'mixed'),
    'exfat-128k':  ('exfat', 250_000_000, ['-c', '128K'], 'mbr', 'mixed'),
    'exfat-1m':    ('exfat', 4_000_000, ['-c', '1M'], 'mbr', 'few'),
    'exfat-s4096': ('exfat', 1_000_000, ['-c', '32K', '-s', '4096'], 'mbr', 'mixed'),
    'exfat-full':  ('exfat', 24_000, ['-c', '4K'], 'mbr', 'full'),
    'exfat-gpt':   ('exfat', 8_000_000_000, ['-c', '256K'], 'gpt', 'few'),
    'exfat-raw':   ('exfat', 400_000, ['-c', '16K'], 'raw', 'few'),
    'fat-many':    ('fat', 700_000, ['-F32', '-s8'], 'mbr', 'many'),
    'exfat-many':  ('exfat', 700_000, ['-c', '32K'], 'mbr', 'many'),
    # Linux volumes are only read: what Linux wrote, and that nothing is ever written
    'ext4-4k':     ('ext', 1_000_000, ['ext4', '-b', '4096'], 'mbr', 'linux'),
    'ext4-1k':     ('ext', 400_000, ['ext4', '-b', '1024'], 'gpt', 'linux'),
    'ext4-1t':     ('ext', 2_000_000_000, ['ext4', '-E', 'lazy_itable_init=1,lazy_journal_init=1'], 'mbr', 'linux'),
    'ext4-metabg': ('ext', 3_000_000, ['ext4', '-b', '1024', '-O', 'meta_bg,^resize_inode'], 'mbr', 'linux'),
    'ext3-2k':     ('ext', 400_000, ['ext3', '-b', '2048'], 'mbr', 'linux'),
    'ext2-raw':    ('ext', 200_000, ['ext2', '-b', '1024', '-O', '^filetype'], 'raw', 'linux'),
    'ext4-pulled': ('ext', 1_000_000, ['ext4', '-b', '4096'], 'mbr', 'pulled'),
    'ext4-pulled32': ('ext', 600_000, ['ext4', '-b', '1024', '-O', '^64bit,^metadata_csum'], 'raw', 'pulled'),
    'ext3-pulled': ('ext', 400_000, ['ext3', '-b', '4096'], 'mbr', 'pulled'),
}
WORDS = ('a data Readme KERNEL8 file name notes long Übergröße Straße naïve Ελλάδα Привет 日本語 emoji😀 x-1 v2.0 tar.gz with space '
         'UPPER lower MiXeD ~tilde semi;colon plus+ equals= [box] {brace} hash# percent% at@ dollar$ comma,name end').split(' ')


class Volume:
    """A partition in a sparse file, at its place on a disk."""

    def __init__(self, work, name):
        self.name = name; self.kind, self.sectors, self.args, self.place, self.plan = VOLUMES[name]; self.file = work / (name + '.img')
        self.start = 0 if self.place == 'raw' else 2048

    def format(self):
        self.file.unlink(missing_ok=True)
        with open(self.file, 'wb') as f: f.truncate(self.sectors * SEC)
        if self.kind == 'ext': sh('mkfs.' + self.args[0], '-q', '-F', '-L', 'ANVILTEST', *self.args[1:], self.file)
        elif self.kind == 'fat': sh('mkfs.fat', *self.args, '-h', self.start, '-n', 'ANVILTEST', self.file)
        else: sh('mkfs.exfat', *self.args, '-L', 'ANVILTEST', self.file)

    def heap(self):
        if self.kind == 'ext': return self.sectors                              # its free blocks stay zeros
        b = self.file.open('rb').read(512)
        if self.kind == 'fat': return struct.unpack_from('<H', b, 14)[0] + b[16] * (struct.unpack_from('<H', b, 22)[0] or struct.unpack_from('<I', b, 36)[0]) + (struct.unpack_from('<H', b, 17)[0] + 15) // 16
        return struct.unpack_from('<I', b, 88)[0] << (b[108] - 9)

    def cluster(self):
        if self.kind == 'ext': f = self.file.open('rb'); f.seek(1048); return 1024 << f.read(1)[0]
        b = self.file.open('rb').read(512); return b[13] * 512 if self.kind == 'fat' else 1 << (b[108] + b[109])

    def table(self):
        """The sectors around the partition: a partition table, and its second copy for GPT."""
        if self.place == 'raw': return {}, self.sectors
        disk = self.start + self.sectors + 2048; mbr = bytearray(512); mbr[510:] = b'\x55\xAA'
        if self.place == 'mbr':
            mbr[446:462] = struct.pack('<B3sB3sII', 0, b'\xFE\xFF\xFF', {'-F32': 0x0C, '-F16': 6, '-F12': 1}[self.args[0]] if self.kind == 'fat' else 0x83 if self.kind == 'ext' else 7, b'\xFE\xFF\xFF', self.start, self.sectors)
            return {0: bytes(mbr)}, disk
        mbr[446:462] = struct.pack('<B3sB3sII', 0, b'\0\2\0', 0xEE, b'\xFF\xFF\xFF', 1, min(disk - 1, 0xFFFFFFFF)); out = {0: bytes(mbr)}
        basic = bytes.fromhex('A2A0D0EBE5B9334487C068B6B72699C7' if self.kind != 'ext' else 'AF3DC60F838472478E793D69D8477DE4'); entry = basic + b'\x11' * 16 + struct.pack('<QQQ', self.start, self.start + self.sectors - 1, 0) + 'test'.encode('utf-16le').ljust(72, b'\0')
        table = entry.ljust(128 * 128, b'\0')
        for mine, other, entries in ((1, disk - 1, 2), (disk - 1, 1, disk - 33)):
            h = struct.pack('<8sIIIIQQQQ16sQIII', b'EFI PART', 0x10000, 92, 0, 0, mine, other, 34, disk - 34, b'\x22' * 16, entries, 128, 128, zlib.crc32(table)); h = h[:16] + struct.pack('<I', zlib.crc32(h)) + h[20:]
            out[mine] = h.ljust(512, b'\0')
            for i in range(32): out[entries + i] = table[i * 512:i * 512 + 512]
        return out, disk

    def mounted(self, where, how):
        # A loop device of its own every time: `mount -o loop` takes one that is still attached from the last time, old blocks and all.
        where.mkdir(exist_ok=True); opt = how + {'fat': ',utf8=1,shortname=mixed', 'exfat': ',iocharset=utf8', 'ext': ''}[self.kind]
        self.loop = sh('losetup', '--find', '--show', *(['--read-only'] if how == 'ro' else []), self.file).stdout.strip()
        r = sh('mount', '-t', {'fat': 'vfat', 'exfat': 'exfat', 'ext': 'ext4'}[self.kind], '-o', opt, self.loop, where, ok=None)
        if r.returncode: self.detach()
        return r.returncode == 0, r.stderr.strip()

    def detach(self):
        sh('losetup', '-d', self.loop)
        while sh('losetup', '-j', self.file).stdout.strip(): time.sleep(0.01)

    def unmount(self, where): sh('umount', where); self.detach()

    def repaired(self, mnt):
        """What is there after the repair tool of Linux has been at a copy."""
        copy = Volume.__new__(Volume); copy.__dict__ = dict(self.__dict__); copy.file = Path(str(self.file) + '.repair'); sh('cp', '--sparse=always', self.file, copy.file)
        r = sh('fsck.fat', '-a', copy.file, ok=None) if self.kind == 'fat' else sh('fsck.exfat', '-y', copy.file, ok=None)
        good, why = copy.mounted(mnt, 'ro'); got = tree(mnt) if good else None
        if good: copy.unmount(mnt)
        copy.file.unlink(); return got, (r.stdout + r.stderr + why).strip()

    def check(self):
        r = sh('fsck.fat', '-n', '-V', self.file, ok=None) if self.kind == 'fat' else sh('fsck.exfat', '-n', self.file, ok=None)
        return r.returncode, (r.stdout + r.stderr).strip()

    def data(self):
        """(sector in the partition, bytes) wherever the sparse file holds something, in pieces of 4 KB."""
        fd = os.open(self.file, os.O_RDONLY); at = 0; end = self.sectors * SEC
        try:
            while at < end:
                try: at = os.lseek(fd, at, os.SEEK_DATA)
                except OSError: break
                stop = min(os.lseek(fd, at, os.SEEK_HOLE), end)
                while at < stop: b = os.pread(fd, min(4096, stop - at), at); yield at // SEC, b; at += len(b)
        finally: os.close(fd)


class Model:
    """What must be there: folders and files by path, names compared without regard to case."""

    def __init__(self): self.items = {}

    def find(self, path):
        low = path.lower(); return next((p for p in self.items if p.lower() == low), None)

    def under(self, path): return [p for p in self.items if p.startswith(path + '/')]
    def dirs(self): return [''] + [p for p, v in self.items.items() if v is None]
    def files(self): return [p for p, v in self.items.items() if v is not None]


def tree(root):
    out = {}
    for d, ds, fs in os.walk(root):
        base = os.path.relpath(d, root); base = '' if base == '.' else base + '/'
        for n in ds: out[base + n] = None
        for n in fs: out[base + n] = Path(d, n).read_bytes()
    return out


class Maker:
    def __init__(self, volume, seed, work): self.v = volume; self.r = random.Random('%s %d' % (volume.name, seed)); self.m = Model(); self.ops = []; self.seed = 1; self.work = work; self.seeds = {}

    def fresh(self): self.seed += 1; return self.seed

    def content(self, size): s = self.fresh(); b = pattern(s, size); self.seeds[s] = size; return s, b

    def name(self, folder):
        for _ in range(200):
            k = self.r.random()
            if k < .35: n = self.r.choice(WORDS)
            elif k < .6: n = self.r.choice(WORDS) + ' ' + str(self.r.randrange(100)) + self.r.choice(['', '.txt', '.TXT', '.jpeg', '.b'])
            elif k < .8: n = 'longfilename number %d' % self.r.randrange(60) + '.txt'
            elif k < .9: n = 'F%d.BIN' % self.r.randrange(50)
            elif k < .95: n = '.hidden%d' % self.r.randrange(9)
            else: n = 'n' * self.r.randrange(1, 200) + str(self.r.randrange(9)) + 'ß' * self.r.randrange(0, 30)
            p = (folder + '/' if folder else '') + n
            if self.m.find(p) is None and not n.endswith((' ', '.')): return p
        return (folder + '/' if folder else '') + 'spare %d' % self.fresh()

    def size(self):
        c = self.v.cluster(); k = self.r.random(); top = {'full': 60_000, 'small': 60_000, 'tiny': 8000, 'root': 8000}.get(self.v.plan, 300_000)
        if k < .15: return 0
        if k < .4: return self.r.randrange(1, 2000)
        if k < .7: return max(0, self.r.randrange(1, 6) * min(c, 131072) + self.r.choice([-1, 0, 0, 1]))
        return self.r.randrange(1, top)

    def prefill(self):
        """Linux writes the first files and leaves holes between them."""
        at = self.work / ('mnt-' + self.v.name); good, why = self.v.mounted(at, 'rw')
        if not good: raise SystemExit('%s does not mount: %s' % (self.v.name, why))
        try:
            few = self.v.plan == 'few'
            if self.v.plan == 'root': self.start = {}; return
            if self.v.plan == 'many':
                self.m.items['big folder'] = None; (at / 'big folder').mkdir()
                for i in range(1500):
                    p = 'big folder/file number %04d with a long name.txt' % i; s, b = self.content(i % 7 * 100); self.m.items[p] = b; (at / p).write_bytes(b)
            for _ in range(3 if few else 8):
                p = self.name(self.r.choice(self.m.dirs())); self.m.items[p] = None; (at / p).mkdir()
            small = []
            for _ in range(20 if few else 40 if self.v.plan == 'tiny' else 90):
                p = self.name(self.r.choice(self.m.dirs())); s, b = self.content(self.size()); self.m.items[p] = b; (at / p).write_bytes(b); small.append(p)
            os.sync()
            for p in small[::2]: del self.m.items[p]; (at / p).unlink()
            os.sync()
            for _ in range(2 if few else 6):                       # these lie in the holes
                p = self.name(self.r.choice(self.m.dirs())); s, b = self.content({'full': 90_000, 'small': 90_000, 'tiny': 30_000}.get(self.v.plan) or self.r.randrange(100_000, 700_000)); self.m.items[p] = b; (at / p).write_bytes(b)
            if self.v.plan == 'full':
                left = os.statvfs(at); left = left.f_bavail * left.f_frsize; p = 'filler.bin'; s, b = self.content(max(0, left - 700_000)); self.m.items[p] = b; (at / p).write_bytes(b)
        finally: self.v.unmount(at)
        code, said = self.v.check()
        if code: raise SystemExit('%s is not clean before the start: %s' % (self.v.name, said))
        self.start = dict(self.m.items)

    def op(self, code, a=0, b=0, seed=0, one='', two='', **say): self.ops.append(dict(code=code, a=a, b=b, seed=seed, one=one, two=two, **say))

    def other_case(self, p): return p if self.r.random() < .7 else (p.upper() if self.r.random() < .5 and 'ß' not in p and 'ẞ' not in p else p.lower())

    def step(self):
        m, r = self.m, self.r; k = r.random(); files, dirs = m.files(), m.dirs(); full = self.v.plan == 'full'
        if k < .14 or not files:
            p = self.name(r.choice(dirs)); self.op(1, one=p, want=1); m.items[p] = b''
        elif k < .34:                                                          # write into, over or behind a file
            p = r.choice(files); old = m.items[p]; at = r.choice([0, len(old), r.randrange(len(old) + 1)]); n = max(1, self.size()); s, b = self.content(n)
            self.op(2, at, n, s, self.other_case(p), want=n); m.items[p] = old[:at] + b + old[at + n:]; self.ops[-1].update(path=p, old=old)
        elif k < .42:
            p = r.choice(files); old = m.items[p]; at = r.choice([0, len(old), r.randrange(len(old) + 1)]); self.op(3, at, one=self.other_case(p), want=1); m.items[p] = old[:at]
        elif k < .56:
            p = r.choice(files); old = m.items[p]; at = r.randrange(len(old) + 1); n = r.randrange(1, 400_000); got = old[at:at + n]; self.op(4, at, n, one=self.other_case(p), want=len(got), crc=zlib.crc32(got), size=len(old))
        elif k < .63:
            p = r.choice(files); self.op(5, one=self.other_case(p), want=1); del m.items[p]
        elif k < .69:
            p = self.name(r.choice(dirs)); self.op(7, one=p, want=1); m.items[p] = None
        elif k < .73 and len(dirs) > 1:
            p = r.choice(dirs[1:]); full_dir = bool(m.under(p)); self.op(6, one=p, want=0 if full_dir else 1)
            if not full_dir: del m.items[p]
        elif k < .84:
            p = r.choice(list(m.items)); to = r.choice(dirs); inside = m.items[p] is None and (to == p or to.startswith(p + '/')); q = self.name(to)
            if r.random() < .15: q = p[:p.rfind('/') + 1] + p[p.rfind('/') + 1:].swapcase(); inside = False
            if q == p or (q.lower() == p.lower() and any(c in p for c in 'ßẞ')): return self.step()
            self.op(8, one=p, two=q, want=0 if inside else 1)
            if not inside:
                moved = {p: q}; moved.update((u, q + u[len(p):]) for u in m.under(p)); m.items = {moved.get(u, u): v for u, v in m.items.items()}
        elif k < .90:
            p = r.choice(dirs); self.op(9, one=p, want=None, names={u[len(p) + 1 if p else 0:]: (None if v is None else len(v)) for u, v in m.items.items() if u.rpartition('/')[0] == p})
        elif k < .93: self.op(10, want=1)
        elif k < .95: self.op(11, 1, want=1)
        elif k < .97:                                                          # what must be refused
            p = r.choice(files); what = r.randrange(4)
            if what == 0: self.op(1, one=self.other_case(p), want=0)
            elif what == 1: self.op(7, one=self.other_case(p), want=0)
            elif what == 2: self.op(5, one=self.name(r.choice(dirs)), want=0)
            else:
                q = r.choice(list(m.items))
                if q.lower() == p.lower(): return self.step()
                self.op(8, one=p, two=q, want=0)
        elif k < .985:                                                         # the whole file anew, as `save` does
            p = r.choice(files) if r.random() < .7 else self.name(r.choice(dirs)); n = self.size(); s, b = self.content(n); self.op(12, 0, n, s, p, want=1, path=p, old=m.items.get(p)); m.items[p] = b
        else:                                                                  # behind the file, in small pieces
            p = r.choice(files); n = r.randrange(1, 60_000 if self.v.plan != 'tiny' else 6000); s, b = self.content(n); self.op(15, r.choice([1, 7, 512, 1000, 4096]) if n < 5000 else r.choice([512, 1000, 4096]), n, s, p, want=n); m.items[p] += b

    def full_root(self):
        """The root folder of FAT16 has as many places as its boot sector says, 64 here, and the label is one of them."""
        def new(p, want=1):
            self.op(1, one=p, want=want)
            if want: self.m.items[p] = b''
        self.op(7, one='FOLDER', want=1); self.m.items['FOLDER'] = None
        for i in range(62): new('R%d.BIN' % i)
        new('ONEMORE.BIN', 0); self.op(7, one='MORE', want=0); self.op(8, one='R5.BIN', two='a long name for it.bin', want=0); new('FOLDER/a file with a long name.txt')
        for i in range(40): new('FOLDER/number %d.txt' % i)
        self.op(5, one='R7.BIN', want=1); del self.m.items['R7.BIN']; new('AGAIN.BIN'); new('STILL.BIN', 0)
        for p in ('R20.BIN', 'R21.BIN', 'R22.BIN'): self.op(5, one=p, want=1); del self.m.items[p]
        new('long name.txt'); s, b = self.content(9000); self.op(12, 0, 9000, s, 'long name.txt', want=1, path='long name.txt', old=b''); self.m.items['long name.txt'] = b
        self.op(9, one='', want=None, names={u: (None if v is None else len(v)) for u, v in self.m.items.items() if '/' not in u})

    def linux(self, count):
        """A tree as Linux keeps it, and what reading it has to give. The model holds bytes, None for a folder, a string for a link."""
        at = self.work / ('mnt-' + self.v.name); r = self.r; good, why = self.v.mounted(at, 'rw'); m = {'lost+found': None}
        if not good: raise SystemExit('%s does not mount: %s' % (self.v.name, why))
        def folder(p): (at / p).mkdir(); m[p] = None
        def file(p, size): s, b = self.content(size); (at / p).write_bytes(b); m[p] = b
        def link(p, to): os.symlink(to, at / p); m[p] = to
        try:
            for p in ('home', 'home/pi', 'home/pi/Größe', 'home/pi/deep'): folder(p)
            deep = 'home/pi/deep'
            for i in range(12): deep += '/level %d' % i; folder(deep)
            file(deep + '/bottom.txt', 5000); file('Same.txt', 700); file('SAME.TXT', 900); file('same.txt', 0); file('home/pi/Größe/日本語.txt', 33_333)
            folder('many')
            for i in range(3000): file('many/file number %04d.txt' % i, i % 5 * 40)
            for i in range(0, 3000, 3): del m['many/file number %04d.txt' % i]; (at / ('many/file number %04d.txt' % i)).unlink()
            for i in range(60): file('piece %d' % i, 50_000)
            os.sync()
            for i in range(0, 60, 2): (at / ('piece %d' % i)).unlink(); del m['piece %d' % i]
            file('home/pi/large.bin', 9_000_000)
            with open(at / 'holes.bin', 'wb') as f:                            # every other block, so that the list of blocks gets a tree
                step = self.v.cluster(); whole = bytearray(step * 1600)
                for i in range(0, 1600, 2): b = pattern(self.fresh(), 700); f.seek(i * step + 100); f.write(b); whole[i * step + 100:i * step + 800] = b
                f.truncate(len(whole)); m['holes.bin'] = bytes(whole)
            if self.v.args[0] == 'ext4':
                sh('fallocate', '-l', 2_000_000, at / 'never written.bin'); s, b = self.content(3000)
                with open(at / 'never written.bin', 'r+b') as f: f.seek(1_000_000); f.write(b)
                m['never written.bin'] = bytes(1_000_000) + b + bytes(2_000_000 - 1_003_000)
            link('short link', 'home/pi/large.bin'); link('to a folder', '/home/pi'); link('home/pi/up', '../../Same.txt'); link('long link', 'home/pi/deep/' + '/'.join('level %d' % i for i in range(12)) + '/bottom.txt')
            link('chain', 'to a folder/up'); link('round', 'round and round'); link('round and round', 'round'); link('nowhere', 'not/there'); os.mknod(at / 'pipe', 0o010644); m['pipe'] = 0
            os.sync()
            if self.v.plan == 'pulled':                                         # changes that stand in the journal, blocks given back and taken again among them
                sh('mount', '-o', 'remount', at); time.sleep(0.1)
                for i in range(200): file('after %d.txt' % i, 300 * i)
                for i in range(1, 60, 2): (at / ('piece %d' % i)).unlink(); del m['piece %d' % i]
                folder('new'); [file('new/%d' % i, 10 * i) for i in range(300)]; os.sync()
                for p in [p for p in m if p.startswith('new/')][::2]: (at / p).unlink(); del m[p]
                sh('rm', '-r', at / 'home/pi/deep'); [m.pop(p) for p in [p for p in m if p.startswith('home/pi/deep')]]; folder('again'); file('again/last.txt', 12_345); os.sync()
                sh('cp', '--sparse=always', self.v.file, str(self.v.file) + '.pulled')
        finally: self.v.unmount(at)
        if self.v.plan == 'pulled': os.replace(str(self.v.file) + '.pulled', self.v.file)
        self.start = dict(m)
        def follow(p, depth=0):
            if depth > 9: return None, 'loop'
            done = ''
            for i, part in enumerate(p.split('/')):
                if part == '..': done = done.rpartition('/')[0]; continue
                here = (done + '/' if done else '') + part
                if here not in m: return None, 'missing'
                if isinstance(m[here], str): rest = '/'.join(p.split('/')[i + 1:]); to = m[here]; to = to[1:] if to.startswith('/') else (done + '/' if done else '') + to; return follow(to + ('/' + rest if rest else ''), depth + 1)
                done = here
            return done, m[done] if done else None
        def read(p):
            real, b = follow(p)
            if isinstance(b, bytes): a = r.choice([0, 0, r.randrange(len(b) + 1), max(0, len(b) - 5000)]); n = r.choice([len(b), r.randrange(1, 400_000), 512, 4096, 1]) or 1; got = b[a:a + n]; self.op(4, a, n, one=p, want=len(got), crc=zlib.crc32(got), size=len(b))
            else: self.op(4, 0, 100, one=p, want=0)
        def names(p): real, _ = follow(p) if p else ('', None); return {u[len(real) + 1 if real else 0:]: None if v is None else len(v.encode()) if isinstance(v, str) else 0 if v == 0 else len(v) for u, v in m.items() if u.rpartition('/')[0] == real}
        for p in ('', 'many', 'home', 'to a folder', 'home/pi/Größe'): self.op(9, one=p, want=None, names=names(p))
        for p in ('large', 'round', 'nowhere', 'pipe', 'home', 'SAME.txt', 'chain', 'short link', 'long link' if self.v.plan == 'linux' else 'chain', 'holes.bin', 'home/pi/up', 'to a folder/large.bin'): read(p)
        for i in range(count): p = r.choice(list(m) if r.random() < .5 else [p for p in m if not p.startswith('many/')]); read(p)
        self.op(1, one='new.txt', want=0); self.op(5, one='Same.txt', want=0); self.op(7, one='folder', want=0); self.op(8, one='Same.txt', two='other', want=0); self.op(12, 0, 100, 1, 'Same.txt', want=0, path='Same.txt', old=None); self.op(3, 0, one='Same.txt', want=0); self.op(11, 1, want=1); read('Same.txt')

    def job(self, count):
        self.v.format()
        if self.v.kind == 'ext': self.linux(count)
        else: self.prefill()
        known = {}
        for s, size in self.seeds.items():
            b = pattern(s, size)
            for i in range(size // SEC): known.setdefault(b[i * SEC:i * SEC + SEC], (s, i))
        outside, disk = self.v.table(); noise = self.v.start + self.v.heap(); pieces = []

        def piece(lba, kind, s, raw):
            last = pieces[-1] if pieces else None
            if last and last[0] + last[1] == lba and (last[2], last[3]) in ((kind, s), (kind - last[1], s) if kind > 0 else (kind, s)) and (kind <= 0 or last[2] + last[1] == kind): last[1] += 1; last[4].append(raw)
            else: pieces.append([lba, 1, kind, s, [raw]])

        for lba in sorted(l for l in outside if l < self.v.start): piece(lba, 0, 0, outside[lba])
        for at, block in self.v.data():
            for i in range(0, len(block), SEC):
                raw = block[i:i + SEC]; lba = self.v.start + at + i // SEC
                if raw in known: s, k = known[raw]; piece(lba, k + 1, s, b'')
                elif not any(raw):
                    if lba >= noise: piece(lba, -1, 0, b'')
                else: piece(lba, 0, 0, raw)
        for lba in sorted(l for l in outside if l >= self.v.start): piece(lba, 0, 0, outside[lba])
        if self.v.plan == 'root': self.full_root()
        elif self.v.kind != 'ext':
            for i in range(count): self.step()
        out = [struct.pack('<5q', disk, noise, 1, len(pieces), len(self.ops))]
        for lba, n, kind, s, raw in pieces: out.append(struct.pack('<4q', lba, n, kind, s) + b''.join(raw))
        for o in self.ops:
            one, two = o['one'].encode(), o['two'].encode(); out.append(struct.pack('<8q', o['code'], o['a'], o['b'], o['seed'], len(one), len(two), 0, 0))
            for p in (one, two): out.append(p.ljust((len(p) + 8) // 8 * 8, b'\0'))
        b = b''.join(out); return struct.pack('<q', len(b) + 8) + b


def make_one(a, name):
    v = Volume(a.dir, name); k = Maker(v, a.seed, a.dir); blob = k.job(a.ops if v.plan != 'few' else a.ops // 3); sh('cp', '--sparse=always', v.file, str(v.file) + '.start')
    return blob, dict(name=name, ops=k.ops, start=k.start, end=k.m.items), '%-12s %6d operations, %9d bytes for the board, clusters of %d' % (name, len(k.ops), len(blob), v.cluster())


def make(a):
    a.dir.mkdir(parents=True, exist_ok=True); names = a.only or list(VOLUMES); blobs, state = [], []
    with ProcessPoolExecutor(min(8, os.cpu_count() or 1)) as pool:
        for blob, st, line in pool.map(make_one, [a] * len(names), names): blobs.append(blob); state.append(st); print(line, flush=True)
    (a.dir / 'jobs.bin').write_bytes(struct.pack('<2q', JOB_MAGIC, len(blobs)) + b''.join(blobs)); pickle.dump(state, open(a.dir / 'state.pickle', 'wb'))


def records(b):
    """The board's record: (kind, a, b, c, more)."""
    magic, jobs, end, broken, hz = struct.unpack_from('<5q', b, 0)
    if magic != OUT_MAGIC: raise SystemExit('the board left no record')
    if broken: print('!! the board ran out of room (%d) in job %d' % (broken, jobs))
    at = 64
    while at < end:
        k, x, y, z = struct.unpack_from('<4q', b, at); at += 32; more = None
        if k == 2:                                                             # changed words, sector by sector
            more = []
            for _ in range(z): mask, = struct.unpack_from('<Q', b, at); n = bin(mask).count('1'); more.append((mask, b[at + 8:at + 8 + n * 8])); at += 8 + n * 8
        elif k == 6: more = struct.unpack_from('<2q', b, at); at += 32
        elif k == 1: more = struct.unpack_from('<8q', b, at); at += 64; extra = b[at:at + more[2]]; at += more[2]; more = more + (extra, hz)
        yield k, x, y, z, more


def names_of(extra):
    out, at = {}, 0
    while at < len(extra): d, size, n = struct.unpack_from('<3q', extra, at); at += 24; n = max(n, 0); out[extra[at:at + n].decode('utf-8', 'replace')] = None if d else size; at += (n + 8) // 8 * 8
    return out


def compare(want, got):
    bad = ['missing: ' + p for p in want if p not in got] + ['not expected: ' + p for p in got if p not in want]
    for p in want:
        if p in got and want[p] != got[p]: w, g = want[p], got[p]; bad.append('%s: %s' % (p, 'one is a folder' if w is None or g is None else '%d bytes, wanted %d; first difference at %s' % (len(g), len(w), next((i for i in range(min(len(g), len(w))) if g[i] != w[i]), 'the end'))))
    return bad


def judge(a):
    state = pickle.load(open(a.dir / 'state.pickle', 'rb')); jobs = {}; mine = None
    for r in records((a.dir / 'out.bin').read_bytes()):
        if r[0] == 8: mine = jobs.setdefault(r[1], [])
        elif mine is not None: mine.append(r)
    with ProcessPoolExecutor(min(8, os.cpu_count() or 1)) as pool:
        bad = 0
        for wrong, text in pool.map(judge_one, [a] * len(state), state, [jobs.get(n) for n in range(len(state))]): bad += wrong; print(text, flush=True)
    print('fs_fuzz: %s' % ('PASS, %d volumes' % len(state) if not bad else 'FAIL, %d of %d volumes' % (bad, len(state)))); return 1 if bad else 0


def judge_one(a, st, record):
    v = Volume(a.dir, st['name']); mnt = a.dir / ('mnt-' + v.name); problems, writes, out, cost, lost = [], [], [], {}, None
    if not record: return 1, '%-12s the board did not get there' % v.name
    sh('cp', '--sparse=always', str(v.file) + '.start', v.file); _, _, mounted, error, first = record[0]
    if not mounted: return 1, '%-12s NOT MOUNTED: error %d' % (v.name, error)
    before = open(v.file, 'rb'); now = {}
    for k, x, y, z, more in record[1:]:
        if k in (6, 10): data = pattern(more[0], st['ops'][x]['b'])[more[1]:more[1] + z * SEC] if k == 6 else bytes(z * SEC); writes.append((x, y, z, data)); now.update((y + i, data[i * SEC:i * SEC + SEC]) for i in range(z))
        elif k == 2:
            data = []
            for i, (mask, words) in enumerate(more):
                if y + i in now: old = now[y + i]
                else: before.seek((y + i - v.start) * SEC if y + i >= v.start else 1 << 60); old = before.read(SEC).ljust(SEC, b'\0')
                if mask != M: old = bytearray(old); at = 0; todo = [w for w in range(64) if mask >> w & 1]
                if mask == M: old = words
                else:
                    for w in todo: old[w * 8:w * 8 + 8] = words[at:at + 8]; at += 8
                now[y + i] = bytes(old); data.append(bytes(old))
            writes.append((x, y, z, b''.join(data)))
        elif k == 7: problems.append('operation %d changed the bytes it was given to write' % x)
        elif k == 4: problems.append('operation %d reached outside the disk: sector %d, %d sectors' % (x, y, z))
        elif k == 1 and x < len(st['ops']):
            o = st['ops'][x]; say = 'operation %d, %d %r %r a=%d b=%d' % (x, o['code'], o['one'], o['two'], o['a'], o['b']); err = z if z % 1000 else more[1]
            c = cost.setdefault(o['code'], [0, 0, 0, 0, 0, 0]); c[0] += 1; c[1] += more[4]; c[2] += more[5]; c[3] += more[6]; c[4] += more[7]; c[5] += more[3]
            if lost is None:
                if o['code'] == 9:
                    got = names_of(more[8])
                    if y < 0 or got != o['names']: problems.append('%s: listed %s' % (say, 'error %d' % err if y < 0 else sorted(set(got.items()) ^ set(o['names'].items()))[:6]))
                elif o['code'] in (1, 3, 5, 6, 7, 8, 10, 11, 12): good = bool(y) and y > 0; good == bool(o['want']) or problems.append('%s: returned %d, error %d' % (say, y, err))
                elif y != o['want']: problems.append('%s: returned %d, wanted %d, error %d' % (say, y, o['want'], err))
                elif o['code'] == 4 and 'crc' not in o: err % 1000 or problems.append('%s: opened, and should have been refused' % say)
                elif o['code'] == 4 and (more[1] != o['crc'] or more[0] != o['size']): problems.append('%s: other bytes, or size %d' % (say, more[0]))
                if problems and o['want'] and not (y > 0): lost = x                  # from here on the model and the volume differ
        elif k == 1 and not y: problems.append('the last unmount failed, error %d' % z)
    if not record[-1][0] == 9 and not any(r[0] == 1 and r[1] >= len(st['ops']) for r in record[1:]): problems.append('the board stopped after operation %d' % max([r[1] for r in record[1:] if r[0] == 1], default=-1)); lost = 0 if lost is None else lost
    with open(v.file, 'r+b') as disk:
        for op, lba, n, data in writes:
            if v.start <= lba and lba + n <= v.start + v.sectors: disk.seek((lba - v.start) * SEC); disk.write(data)
            else: problems.append('operation %d wrote outside the partition: sector %d, %d sectors' % (op, lba, n))
    if v.kind == 'ext':                                                       # nothing may have been written, and the rest is in the answers
        if writes: problems.append('%d writes on a volume that is only read' % len(writes))
        good = why = None
    else:
        code, said = v.check()
        if code: problems.append('fsck: ' + said[-700:])
        good, why = v.mounted(mnt, 'ro')
    if good is None: pass
    elif not good: problems.append('Linux does not mount it: ' + why)
    else:
        got = tree(mnt); v.unmount(mnt)
        if lost is None: problems += compare(st['end'], got)
    ms = first[3] * 1000 / first[9]
    out.append('%-12s %s, %d operations, %d writes; mounted in %.2f ms with %d reads of %d sectors%s' % (v.name, 'FAIL' if problems else 'PASS', len(st['ops']), len(writes), ms, first[4], first[5], '; compared up to operation %d' % lost if lost is not None else ''))
    out += ['    ' + p for p in problems[:a.show]]
    if a.cost:
        for c in sorted(cost): n, rd, rs, wr, ws, t = cost[c]; out.append('    %-10s %5d times: %7.1f reads of %8.1f sectors, %6.1f writes of %7.1f, %8.3f ms' % ({1: 'create', 2: 'write', 3: 'truncate', 4: 'read', 5: 'remove', 6: 'rmdir', 7: 'mkdir', 8: 'rename', 9: 'list', 10: 'flush', 11: 'remount', 12: 'save', 15: 'append'}.get(c, c), n, rd / n, rs / max(rd, 1), wr / n, ws / max(wr, 1), t * 1000 / first[9] / n))
    worse = cuts(a, v, st, writes, mnt, out) if a.cuts and lost is None and writes else 0
    return int(bool(problems or worse)), '\n'.join(out)


def cuts(a, v, st, writes, mnt, out):
    """The power goes after a write: what Linux finds then."""
    r = random.Random(v.name); points = sorted(r.sample(range(1, len(writes)), min(a.cuts, max(0, len(writes) - 1)))); sh('cp', '--sparse=always', str(v.file) + '.start', v.file)
    # the model before every operation
    before = []; items = dict(st['start']); kept = 0; bad = []
    disk = open(v.file, 'r+b'); done = 0; model = replay_model(st)
    for p in points:
        while done < p: op, lba, n, data = writes[done]; disk.seek((lba - v.start) * SEC); disk.write(data); done += 1
        disk.flush(); op = writes[p - 1][0]; o = st['ops'][op] if op < len(st['ops']) else None; was = model[min(op, len(model) - 1)]; good, why = v.mounted(mnt, 'ro')
        if not good: bad.append('write %d, operation %d: Linux does not mount it: %s' % (p, op, why)); continue
        got = tree(mnt); v.unmount(mnt); mine = {o['one'].lower(), o['two'].lower()} if o else set(); seen = [('', got)]; kept += 1
        if kept % 3 == 0:
            after, said = v.repaired(mnt)
            if after is None: bad.append('write %d, operation %d: Linux does not mount it after its own repair: %s' % (p, op, said[-300:]))
            else: seen.append((' after a repair', after))
        for when, got in seen:
            for path, content in was.items():
                low = path.lower()
                if low in mine or any(low.startswith(x + '/') for x in mine if x): continue
                if path not in got: bad.append('write %d, operation %d (%d %r): %s is gone%s' % (p, op, o['code'] if o else 0, o['one'] if o else '', path, when))
                elif got[path] != content: bad.append('write %d, operation %d: %s has other bytes%s' % (p, op, path, when))
            if o and o['code'] == 12 and o['old'] is not None:                      # a save: the old file or the new one
                now = next((c for q, c in got.items() if q.lower() == o['one'].lower()), 'gone')
                if now != o['old'] and now != pattern(o['seed'], o['b']): bad.append('write %d, operation %d, save of %r: neither the old nor the new content%s, %s' % (p, op, o['one'], when, now if isinstance(now, str) else '%d bytes' % len(now)))
    disk.close(); out.append('    power cut after %d single writes: %s' % (len(points), 'nothing lost' if not bad else '%d losses' % len(bad)))
    out += ['      ' + x for x in bad[:a.show]]
    return 1 if bad else 0


def replay_model(st):
    """The tree before every operation. Only what the operations say is used, so it is the model once more, step by step."""
    items = dict(st['start']); out = []
    for o in st['ops']:
        out.append(dict(items)); c = o['code']; key = {p.lower(): p for p in items}; p = key.get(o['one'].lower(), o['one'])
        if o['want'] == 0 or c in (4, 9, 10, 11): continue
        if c == 1: items[p] = b''
        elif c == 2: old = items[p]; b = pattern(o['seed'], o['b']); items[p] = old[:o['a']] + b + old[o['a'] + o['b']:]
        elif c == 3: items[p] = items[p][:o['a']]
        elif c in (5, 6): del items[p]
        elif c == 7: items[p] = None
        elif c == 8: items = {(o['two'] + u[len(p):] if u == p or u.startswith(p + '/') else u): x for u, x in items.items()}
        elif c == 12: items[p] = pattern(o['seed'], o['b'])
        elif c == 15: items[p] += pattern(o['seed'], o['b'])
    out.append(dict(items)); return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter); ap.add_argument('what', choices=['make', 'judge']); ap.add_argument('dir', type=Path)
    ap.add_argument('--seed', type=int, default=1); ap.add_argument('--ops', type=int, default=600); ap.add_argument('--only', nargs='*'); ap.add_argument('--cuts', type=int, default=0); ap.add_argument('--show', type=int, default=6); ap.add_argument('--cost', action='store_true')
    a = ap.parse_args(); return make(a) if a.what == 'make' else judge(a)


if __name__ == '__main__': sys.exit(main())
