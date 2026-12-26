#!/usr/bin/env python3
"""The cases of Anvil/Math/Tests/sin_large_gate.pbi: arguments, and the bits Sin, Cos and Tan are to give.

The bits come from a model of Anvil/Math/float32.pbi's MathSinCos that does the same binary32 operations in
the same order; every one of them for an argument above 12867 is also held against the true value, worked
out here with whole numbers (pi to 600 bits), and may be 1.5 units in the last place off at most.

  build_sin_large_cases.py            writes Anvil/Math/Tests/sin_large_cases.pbi
  build_sin_large_cases.py --check    says whether the file is what this tool writes
  build_sin_large_cases.py --case N   says what case N is (the gate returns 1000000 + N for a sine,
                                      2000000 + N for a cosine, 3000000 + N for a tangent)
"""
from fractions import Fraction
from pathlib import Path
import argparse, math, random, struct, sys
import numpy as np

F = np.float32
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Anvil' / 'Math' / 'Tests' / 'sin_large_cases.pbi'
PREC = 600

def _arctan_inverse(n, one):
    """arctan(1/n) * one, in whole numbers."""
    total = term = one // n; n2 = n * n; k = 1; sign = -1
    while term:
        term //= n2; k += 2
        total += sign * (term // k); sign = -sign
    return total

_ONE = 1 << (PREC + 40)
PI = Fraction(16 * _arctan_inverse(5, _ONE) - 4 * _arctan_inverse(239, _ONE), _ONE)      # Machin; good to PREC bits
TWO_OVER_PI_BITS = int((2 / PI) * (1 << 224))                                             # the first 224 bits after the point
WORDS = [0] + [(TWO_OVER_PI_BITS >> (32 * (6 - i))) & 0xFFFFFFFF for i in range(7)]
PIO2_Q30 = round(PI / 2 * (1 << 30))

def bits(x): return struct.unpack('<I', struct.pack('<f', float(x)))[0]
def frombits(b): return F(struct.unpack('<f', struct.pack('<I', b & 0xFFFFFFFF))[0])

def fround(s, e, m, sticky):
    """MathFRound: the binary32 nearest to (-1)^s * m * 2^(e-23), ties to even."""
    g = 0; st = sticky
    if m == 0: return (s << 31) | (1 if st else 0)
    while m >= 1 << 24: st |= g; g = m & 1; m >>= 1; e += 1
    while m < 1 << 23: m = (m << 1) | g; g = 0; e -= 1
    while e < -126: st |= g; g = m & 1; m >>= 1; e += 1
    if g == 1 and (st == 1 or (m & 1) == 1): m += 1
    if m >= 1 << 24: m >>= 1; e += 1
    if e > 127: return (s << 31) | 0x7F800000
    if m >= 1 << 23: return (s << 31) | ((e + 127) << 23) | (m - (1 << 23))
    return (s << 31) | m

def nearest_int(t):
    u = F(t + F(0.5)) if t >= 0 else F(t - F(0.5))
    return int(u)

def reduce_small(x):
    t = F(x * F(0.6366197723675814))
    n = nearest_int(t); nf = F(n)
    r = F(x - F(nf * F(1.5703125)))
    r = F(r - F(nf * F(0.0004837512969970703125)))
    r = F(r - F(nf * F(0.0000000754979012640433)))
    return n & 3, r

def reduce_large(b):
    neg = (b >> 31) & 1
    m = (b & 0x7FFFFF) | 0x800000
    skip = ((b >> 23) & 255) - 120
    wi = skip >> 5; sh = skip & 31
    w2 = ((WORDS[wi] << sh) | (WORDS[wi + 1] >> (32 - sh))) & 0xFFFFFFFF
    w1 = ((WORDS[wi + 1] << sh) | (WORDS[wi + 2] >> (32 - sh))) & 0xFFFFFFFF
    w0 = ((WORDS[wi + 2] << sh) | (WORDS[wi + 3] >> (32 - sh))) & 0xFFFFFFFF
    t = m * w0; p0 = t & 0xFFFFFFFF
    t = m * w1 + (t >> 32); p1 = t & 0xFFFFFFFF
    t = m * w2 + (t >> 32); p2 = t & 0xFFFFFFFF
    q = (p2 >> 30) & 3
    hi = ((p2 & 0x3FFFFFFF) << 32) | p1; lo = p0; down = 0
    if hi >= 1 << 61:
        q = (q + 1) & 3; down = 1
        hi = (1 << 62) - hi
        if lo != 0: hi -= 1; lo = (1 << 32) - lo
    rb = 0
    if hi != 0:
        length = hi.bit_length()
        top = hi >> (length - 32) if length >= 32 else ((hi << (32 - length)) | (lo >> length))
        rb = fround(down, length + 32 - 133, top * PIO2_Q30, 1)
    elif lo != 0:
        length = lo.bit_length()
        rb = fround(down, length - 133, (lo << (32 - length)) * PIO2_Q30, 1)
    if neg: q = (4 - q) & 3; rb ^= 0x80000000
    return q, frombits(rb)

def sincos(x, want_cos):
    """MathSinCos, operation for operation."""
    x = F(x); b = bits(x)
    if ((b >> 23) & 255) == 255 and (b & 0x7FFFFF): return x
    if abs(x) > F(12867.0):
        if ((b >> 23) & 255) == 255: return frombits(0x7FC00000)
        q, r = reduce_large(b)
    else:
        q, r = reduce_small(x)
    if want_cos: q = (q + 1) & 3
    z = F(r * r)
    if q in (1, 3):
        p = F(-0.0000002755731922398589)
        p = F(F(p * z) + F(0.0000248015873015873))
        p = F(F(p * z) + F(-0.001388888888888889))
        p = F(F(p * z) + F(0.041666666666666664))
        p = F(F(p * z) + F(-0.5))
        v = F(F(1.0) + F(p * z))
    else:
        p = F(0.0000027557319223985893)
        p = F(F(p * z) + F(-0.0001984126984126984))
        p = F(F(p * z) + F(0.008333333333333333))
        p = F(F(p * z) + F(-0.16666666666666666))
        v = F(r + F(r * F(p * z)))
    return F(-v) if q >= 2 else v

def true_sincos(x, want_cos):
    """The sine or cosine of the binary32 x itself, as a double good to its last place or so."""
    y = Fraction(float(x)) * 2 / PI
    n = math.floor(y + Fraction(1, 2))
    r = float((y - n) * PI / 2)
    q = (n + (1 if want_cos else 0)) & 3
    v = math.cos(r) if q in (1, 3) else math.sin(r)
    return -v if q >= 2 else v

def ulp_error(got, x, want_cos):
    true = true_sincos(x, want_cos)
    nearest = F(true)
    if nearest == 0: return 0.0
    e = max(((bits(nearest) >> 23) & 255) - 127, -126)
    return abs(float(got) - true) / 2.0 ** (e - 23)

def cases():
    """(what it is, pattern of the argument), always the same."""
    rnd = random.Random(20261226); out = []
    def add(what, b): out.append((what, b & 0xFFFFFFFF))
    limit = bits(F(12867.0))
    for s in (0, 0x80000000):
        add('12867, the last argument of the three pieces', s | limit)
        add('the first argument above 12867', s | (limit + 1))
        add('the last below 12867', s | (limit - 1))
        add('the largest binary32', s | 0x7F7FFFFF)
        add('infinity: no sine', s | 0x7F800000)
        add('the argument that lies nearest a multiple of pi/2 of all 965 million above 12867', s | ((95 + 127) << 23) | (16367173 & 0x7FFFFF))
        add('4950 seconds at 2.6 a second: where the UI kit stopped', s | bits(F(F(4950.0) * F(2.6))))
    add('not a number', 0x7FC00000)
    for e in range(14, 128):
        add('2 to the %d' % e, (e + 127) << 23)
    for i in range(600):
        add('at random above 12867', (rnd.getrandbits(1) << 31) | (rnd.randint(13 + 127, 254) << 23) | rnd.getrandbits(23))
    out[:] = [(w, b) for (w, b) in out if w != 'at random above 12867' or abs(frombits(b)) > F(12867.0)]
    for k in list(range(8200, 200000, 1009)) + [(1 << j) + d for j in range(14, 120, 2) for d in (1, 5)]:
        x = F(float(k * PI / 2))
        if abs(x) > F(12867.0) and np.isfinite(x): add('nearest to %d quarter turns' % k, bits(x) | (rnd.getrandbits(1) << 31))
    for i in range(300):
        add('at random up to 12867, the three pieces as they were', bits(F(rnd.uniform(-12867.0, 12867.0))))
    return out

def table():
    np.seterr(all='ignore')
    rows = []; worst = [0.0, 0.0]; large = 0
    for what, b in cases():
        x = frombits(b)
        s = sincos(x, 0); c = sincos(x, 1); t = F(s / c)
        if np.isfinite(x) and abs(x) > F(12867.0):
            large += 1
            for k, got in ((0, s), (1, c)):
                err = ulp_error(got, x, k); worst[k] = max(worst[k], err)
                if err > 1.5: raise SystemExit('%s of %r (%s) is %.2f units in the last place off' % (('sine', 'cosine')[k], x, what, err))
        rows.append((what, b, bits(s), bits(c), bits(t)))
    return rows, worst, large

def text(rows, worst, large):
    lines = ['; SPDX-License-Identifier: MIT',
             '; GENERATED by tools/build_sin_large_cases.py - change that, not this.',
             '; %d cases, four words each: the argument, and the bits Sin, Cos and Tan give for it.' % len(rows),
             '; %d of them are finite and above 12867; held against the true value, the worst of those is' % large,
             '; %.2f units in the last place in the sine and %.2f in the cosine.' % (worst[0], worst[1]),
             'DataSection', 'slgCases:', '  Data.l %d' % len(rows)]
    for i in range(0, len(rows), 2):
        lines.append('  Data.l ' + ','.join('$%08X,$%08X,$%08X,$%08X' % r[1:] for r in rows[i:i + 2]))
    lines.append('EndDataSection')
    return '\n'.join(lines) + '\n'

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--check', action='store_true'); ap.add_argument('--case', type=int)
    a = ap.parse_args()
    rows, worst, large = table()
    if a.case is not None:
        what, b, s, c, t = rows[a.case]
        print('case %d: %s: argument $%08X = %r; sine $%08X = %r, cosine $%08X = %r, tangent $%08X' % (a.case, what, b, float(frombits(b)), s, float(frombits(s)), c, float(frombits(c)), t))
        return 0
    new = text(rows, worst, large)
    if a.check:
        ok = OUT.exists() and OUT.read_text(encoding='utf8') == new
        print('PASS: %s is current' % OUT.name if ok else 'FAIL: %s is not what this tool writes' % OUT.name)
        return 0 if ok else 1
    OUT.write_text(new, encoding='utf8', newline='\n')
    print('%s: %d cases, %d above 12867; worst there %.2f (sine) and %.2f (cosine) units in the last place' % (OUT.name, len(rows), large, worst[0], worst[1]))
    return 0

if __name__ == '__main__':
    sys.exit(main())
