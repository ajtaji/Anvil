#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Writes Anvil/Core/sha256_a64.pbi: the compression function of SHA-256 for 64-bit Arm without the optional SHA
instructions, which the BCM2711 does not have. The sixteen words of the schedule and the eight of the state stay in
registers; sixteen rounds are written out, and the last forty-eight run them three times with the schedule in between.

  python tools/gen_sha256_a64.py           write the file
  python tools/gen_sha256_a64.py --check   say whether the file is what this writes
"""
from pathlib import Path
import sys

OUT = Path(__file__).resolve().parents[1] / 'Anvil/Core/sha256_a64.pbi'
S = ['w4', 'w5', 'w6', 'w7', 'w8', 'w9', 'w10', 'w11']                                     # a to h of the first round
W = ['w12', 'w13', 'w14', 'w15', 'w16', 'w17', 'w19', 'w20', 'w21', 'w22', 'w23', 'w24', 'w25', 'w26', 'w27', 'w28']
K, DATA, T1, T2, T3 = 'x0', 'x1', 'w2', 'w3', 'w30'


def round_(r, schedule):
    a, b, c, d, e, f, g, h = (S[(k - r) % 8] for k in range(8)); w = W[r % 16]; out = []
    if schedule:                                        # w += s0(w+1) + (w+9) + s1(w+14)
        x, y = W[(r + 1) % 16], W[(r + 14) % 16]
        out += [f'ror {T1}, {x}, #7', f'ror {T2}, {y}, #17', f'eor {T1}, {T1}, {x}, ror #18', f'eor {T2}, {T2}, {y}, ror #19', f'eor {T1}, {T1}, {x}, lsr #3', f'eor {T2}, {T2}, {y}, lsr #10',
                f'add {w}, {w}, {W[(r + 9) % 16]}', f'add {w}, {w}, {T1}', f'add {w}, {w}, {T2}']
    else: out += [f'ldr {w}, [{DATA}], #4', f'rev {w}, {w}']
    out += [f'ldr {T3}, [{K}], #4', f'ror {T1}, {e}, #6', f'add {h}, {h}, {w}', f'eor {T2}, {f}, {g}', f'eor {T1}, {T1}, {e}, ror #11', f'add {h}, {h}, {T3}', f'and {T2}, {T2}, {e}', f'eor {T1}, {T1}, {e}, ror #25',
            f'eor {T2}, {T2}, {g}', f'add {h}, {h}, {T1}', f'orr {T3}, {a}, {b}', f'add {h}, {h}, {T2}', f'ror {T1}, {a}, #2', f'and {T3}, {T3}, {c}', f'add {d}, {d}, {h}', f'eor {T1}, {T1}, {a}, ror #13', f'and {T2}, {a}, {b}',
            f'eor {T1}, {T1}, {a}, ror #22', f'orr {T2}, {T2}, {T3}', f'add {h}, {h}, {T1}', f'add {h}, {h}, {T2}']
    return out


def text():
    save = [('x19', 'x20'), ('x21', 'x22'), ('x23', 'x24'), ('x25', 'x26'), ('x27', 'x28')]; L = ['stp x19, x20, [sp, #-128]!'] + ['stp %s, %s, [sp, #%d]' % (*p, 16 * k) for k, p in enumerate(save) if k] + ['str x30, [sp, #80]', 'stp x0, x2, [sp, #96]', 'str x3, [sp, #112]']
    state = lambda op: [f'{op} x{4 + k}, x{5 + k}, [x30, #{8 * k}]' for k in (0, 2, 4, 6)]
    L += ['mov x30, x0'] + state('ldp') + ['Sha256A64Block:', f'ldr {K}, [sp, #112]']
    for r in range(16): L += [f'; round {r}'] + round_(r, 0)
    L += ['Sha256A64More:']
    for r in range(16): L += [f'; rounds {16 + r}, {32 + r}, {48 + r}'] + round_(r, 1)
    # The last constant is $C67178F2; the pointer says how far the rounds are.
    L += [f'ldr x2, [sp, #112]', 'add x2, x2, #256', f'cmp {K}, x2', 'b.ne Sha256A64More', 'ldr x30, [sp, #96]']
    for k in (0, 2, 4, 6): L += [f'ldp x2, x3, [x30, #{8 * k}]', f'add w{4 + k}, w{4 + k}, w2', f'add w{5 + k}, w{5 + k}, w3', f'stp x{4 + k}, x{5 + k}, [x30, #{8 * k}]']
    L += ['ldr x2, [sp, #104]', 'subs x2, x2, #1', 'str x2, [sp, #104]', 'b.ne Sha256A64Block', 'ldr x30, [sp, #80]'] + ['ldp %s, %s, [sp, #%d]' % (*p, 16 * k) for k, p in enumerate(save) if k] + ['ldp x19, x20, [sp], #128', 'ret']
    head = """; SPDX-License-Identifier: MIT
; The compression function of SHA-256 for 64-bit Arm: count blocks of 64 bytes at
; data into the eight words at state, each a clean 32-bit number in eight bytes.
; k is the address of the sixty-four constants. data, k and state are multiples of
; four, four and eight, so that it also runs while the MMU is off; count is not 0.
; Written by tools/gen_sha256_a64.py - change that, not this. x18 and x29 stay as
; they are, and so do x19 to x28.
CompilerIf #SHA256_A64 = 1
ProcedureNaked Sha256A64Blocks(state.i, data.i, count.i, k.i)
  ASM
"""
    return head + ''.join('  %s%s\n' % ('' if x.endswith(':') else '  ', x) for x in L) + '  ENDASM\nEndProcedure\nCompilerEndIf\n'


if __name__ == '__main__':
    if '--check' in sys.argv:
        good = OUT.read_text() == text(); print('PASS' if good else 'FAIL: run tools/gen_sha256_a64.py'); sys.exit(not good)
    OUT.write_text(text(), newline='\n'); print('%s: %d lines' % (OUT.name, text().count('\n')))
