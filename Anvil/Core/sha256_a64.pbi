; SPDX-License-Identifier: MIT
; The compression function of SHA-256 for 64-bit Arm: count blocks of 64 bytes at
; data into the eight words at state, each a clean 32-bit number in eight bytes.
; k is the address of the sixty-four constants. data, k and state are multiples of
; four, four and eight, so that it also runs while the MMU is off; count is not 0.
; Written by tools/gen_sha256_a64.py - change that, not this. x18 and x29 stay as
; they are, and so do x19 to x28.
CompilerIf #SHA256_A64 = 1
ProcedureNaked Sha256A64Blocks(state.i, data.i, count.i, k.i)
  ASM
    stp x19, x20, [sp, #-128]!
    stp x21, x22, [sp, #16]
    stp x23, x24, [sp, #32]
    stp x25, x26, [sp, #48]
    stp x27, x28, [sp, #64]
    str x30, [sp, #80]
    stp x0, x2, [sp, #96]
    str x3, [sp, #112]
    mov x30, x0
    ldp x4, x5, [x30, #0]
    ldp x6, x7, [x30, #16]
    ldp x8, x9, [x30, #32]
    ldp x10, x11, [x30, #48]
  Sha256A64Block:
    ldr x0, [sp, #112]
    ; round 0
    ldr w12, [x1], #4
    rev w12, w12
    ldr w30, [x0], #4
    ror w2, w8, #6
    add w11, w11, w12
    eor w3, w9, w10
    eor w2, w2, w8, ror #11
    add w11, w11, w30
    and w3, w3, w8
    eor w2, w2, w8, ror #25
    eor w3, w3, w10
    add w11, w11, w2
    orr w30, w4, w5
    add w11, w11, w3
    ror w2, w4, #2
    and w30, w30, w6
    add w7, w7, w11
    eor w2, w2, w4, ror #13
    and w3, w4, w5
    eor w2, w2, w4, ror #22
    orr w3, w3, w30
    add w11, w11, w2
    add w11, w11, w3
    ; round 1
    ldr w13, [x1], #4
    rev w13, w13
    ldr w30, [x0], #4
    ror w2, w7, #6
    add w10, w10, w13
    eor w3, w8, w9
    eor w2, w2, w7, ror #11
    add w10, w10, w30
    and w3, w3, w7
    eor w2, w2, w7, ror #25
    eor w3, w3, w9
    add w10, w10, w2
    orr w30, w11, w4
    add w10, w10, w3
    ror w2, w11, #2
    and w30, w30, w5
    add w6, w6, w10
    eor w2, w2, w11, ror #13
    and w3, w11, w4
    eor w2, w2, w11, ror #22
    orr w3, w3, w30
    add w10, w10, w2
    add w10, w10, w3
    ; round 2
    ldr w14, [x1], #4
    rev w14, w14
    ldr w30, [x0], #4
    ror w2, w6, #6
    add w9, w9, w14
    eor w3, w7, w8
    eor w2, w2, w6, ror #11
    add w9, w9, w30
    and w3, w3, w6
    eor w2, w2, w6, ror #25
    eor w3, w3, w8
    add w9, w9, w2
    orr w30, w10, w11
    add w9, w9, w3
    ror w2, w10, #2
    and w30, w30, w4
    add w5, w5, w9
    eor w2, w2, w10, ror #13
    and w3, w10, w11
    eor w2, w2, w10, ror #22
    orr w3, w3, w30
    add w9, w9, w2
    add w9, w9, w3
    ; round 3
    ldr w15, [x1], #4
    rev w15, w15
    ldr w30, [x0], #4
    ror w2, w5, #6
    add w8, w8, w15
    eor w3, w6, w7
    eor w2, w2, w5, ror #11
    add w8, w8, w30
    and w3, w3, w5
    eor w2, w2, w5, ror #25
    eor w3, w3, w7
    add w8, w8, w2
    orr w30, w9, w10
    add w8, w8, w3
    ror w2, w9, #2
    and w30, w30, w11
    add w4, w4, w8
    eor w2, w2, w9, ror #13
    and w3, w9, w10
    eor w2, w2, w9, ror #22
    orr w3, w3, w30
    add w8, w8, w2
    add w8, w8, w3
    ; round 4
    ldr w16, [x1], #4
    rev w16, w16
    ldr w30, [x0], #4
    ror w2, w4, #6
    add w7, w7, w16
    eor w3, w5, w6
    eor w2, w2, w4, ror #11
    add w7, w7, w30
    and w3, w3, w4
    eor w2, w2, w4, ror #25
    eor w3, w3, w6
    add w7, w7, w2
    orr w30, w8, w9
    add w7, w7, w3
    ror w2, w8, #2
    and w30, w30, w10
    add w11, w11, w7
    eor w2, w2, w8, ror #13
    and w3, w8, w9
    eor w2, w2, w8, ror #22
    orr w3, w3, w30
    add w7, w7, w2
    add w7, w7, w3
    ; round 5
    ldr w17, [x1], #4
    rev w17, w17
    ldr w30, [x0], #4
    ror w2, w11, #6
    add w6, w6, w17
    eor w3, w4, w5
    eor w2, w2, w11, ror #11
    add w6, w6, w30
    and w3, w3, w11
    eor w2, w2, w11, ror #25
    eor w3, w3, w5
    add w6, w6, w2
    orr w30, w7, w8
    add w6, w6, w3
    ror w2, w7, #2
    and w30, w30, w9
    add w10, w10, w6
    eor w2, w2, w7, ror #13
    and w3, w7, w8
    eor w2, w2, w7, ror #22
    orr w3, w3, w30
    add w6, w6, w2
    add w6, w6, w3
    ; round 6
    ldr w19, [x1], #4
    rev w19, w19
    ldr w30, [x0], #4
    ror w2, w10, #6
    add w5, w5, w19
    eor w3, w11, w4
    eor w2, w2, w10, ror #11
    add w5, w5, w30
    and w3, w3, w10
    eor w2, w2, w10, ror #25
    eor w3, w3, w4
    add w5, w5, w2
    orr w30, w6, w7
    add w5, w5, w3
    ror w2, w6, #2
    and w30, w30, w8
    add w9, w9, w5
    eor w2, w2, w6, ror #13
    and w3, w6, w7
    eor w2, w2, w6, ror #22
    orr w3, w3, w30
    add w5, w5, w2
    add w5, w5, w3
    ; round 7
    ldr w20, [x1], #4
    rev w20, w20
    ldr w30, [x0], #4
    ror w2, w9, #6
    add w4, w4, w20
    eor w3, w10, w11
    eor w2, w2, w9, ror #11
    add w4, w4, w30
    and w3, w3, w9
    eor w2, w2, w9, ror #25
    eor w3, w3, w11
    add w4, w4, w2
    orr w30, w5, w6
    add w4, w4, w3
    ror w2, w5, #2
    and w30, w30, w7
    add w8, w8, w4
    eor w2, w2, w5, ror #13
    and w3, w5, w6
    eor w2, w2, w5, ror #22
    orr w3, w3, w30
    add w4, w4, w2
    add w4, w4, w3
    ; round 8
    ldr w21, [x1], #4
    rev w21, w21
    ldr w30, [x0], #4
    ror w2, w8, #6
    add w11, w11, w21
    eor w3, w9, w10
    eor w2, w2, w8, ror #11
    add w11, w11, w30
    and w3, w3, w8
    eor w2, w2, w8, ror #25
    eor w3, w3, w10
    add w11, w11, w2
    orr w30, w4, w5
    add w11, w11, w3
    ror w2, w4, #2
    and w30, w30, w6
    add w7, w7, w11
    eor w2, w2, w4, ror #13
    and w3, w4, w5
    eor w2, w2, w4, ror #22
    orr w3, w3, w30
    add w11, w11, w2
    add w11, w11, w3
    ; round 9
    ldr w22, [x1], #4
    rev w22, w22
    ldr w30, [x0], #4
    ror w2, w7, #6
    add w10, w10, w22
    eor w3, w8, w9
    eor w2, w2, w7, ror #11
    add w10, w10, w30
    and w3, w3, w7
    eor w2, w2, w7, ror #25
    eor w3, w3, w9
    add w10, w10, w2
    orr w30, w11, w4
    add w10, w10, w3
    ror w2, w11, #2
    and w30, w30, w5
    add w6, w6, w10
    eor w2, w2, w11, ror #13
    and w3, w11, w4
    eor w2, w2, w11, ror #22
    orr w3, w3, w30
    add w10, w10, w2
    add w10, w10, w3
    ; round 10
    ldr w23, [x1], #4
    rev w23, w23
    ldr w30, [x0], #4
    ror w2, w6, #6
    add w9, w9, w23
    eor w3, w7, w8
    eor w2, w2, w6, ror #11
    add w9, w9, w30
    and w3, w3, w6
    eor w2, w2, w6, ror #25
    eor w3, w3, w8
    add w9, w9, w2
    orr w30, w10, w11
    add w9, w9, w3
    ror w2, w10, #2
    and w30, w30, w4
    add w5, w5, w9
    eor w2, w2, w10, ror #13
    and w3, w10, w11
    eor w2, w2, w10, ror #22
    orr w3, w3, w30
    add w9, w9, w2
    add w9, w9, w3
    ; round 11
    ldr w24, [x1], #4
    rev w24, w24
    ldr w30, [x0], #4
    ror w2, w5, #6
    add w8, w8, w24
    eor w3, w6, w7
    eor w2, w2, w5, ror #11
    add w8, w8, w30
    and w3, w3, w5
    eor w2, w2, w5, ror #25
    eor w3, w3, w7
    add w8, w8, w2
    orr w30, w9, w10
    add w8, w8, w3
    ror w2, w9, #2
    and w30, w30, w11
    add w4, w4, w8
    eor w2, w2, w9, ror #13
    and w3, w9, w10
    eor w2, w2, w9, ror #22
    orr w3, w3, w30
    add w8, w8, w2
    add w8, w8, w3
    ; round 12
    ldr w25, [x1], #4
    rev w25, w25
    ldr w30, [x0], #4
    ror w2, w4, #6
    add w7, w7, w25
    eor w3, w5, w6
    eor w2, w2, w4, ror #11
    add w7, w7, w30
    and w3, w3, w4
    eor w2, w2, w4, ror #25
    eor w3, w3, w6
    add w7, w7, w2
    orr w30, w8, w9
    add w7, w7, w3
    ror w2, w8, #2
    and w30, w30, w10
    add w11, w11, w7
    eor w2, w2, w8, ror #13
    and w3, w8, w9
    eor w2, w2, w8, ror #22
    orr w3, w3, w30
    add w7, w7, w2
    add w7, w7, w3
    ; round 13
    ldr w26, [x1], #4
    rev w26, w26
    ldr w30, [x0], #4
    ror w2, w11, #6
    add w6, w6, w26
    eor w3, w4, w5
    eor w2, w2, w11, ror #11
    add w6, w6, w30
    and w3, w3, w11
    eor w2, w2, w11, ror #25
    eor w3, w3, w5
    add w6, w6, w2
    orr w30, w7, w8
    add w6, w6, w3
    ror w2, w7, #2
    and w30, w30, w9
    add w10, w10, w6
    eor w2, w2, w7, ror #13
    and w3, w7, w8
    eor w2, w2, w7, ror #22
    orr w3, w3, w30
    add w6, w6, w2
    add w6, w6, w3
    ; round 14
    ldr w27, [x1], #4
    rev w27, w27
    ldr w30, [x0], #4
    ror w2, w10, #6
    add w5, w5, w27
    eor w3, w11, w4
    eor w2, w2, w10, ror #11
    add w5, w5, w30
    and w3, w3, w10
    eor w2, w2, w10, ror #25
    eor w3, w3, w4
    add w5, w5, w2
    orr w30, w6, w7
    add w5, w5, w3
    ror w2, w6, #2
    and w30, w30, w8
    add w9, w9, w5
    eor w2, w2, w6, ror #13
    and w3, w6, w7
    eor w2, w2, w6, ror #22
    orr w3, w3, w30
    add w5, w5, w2
    add w5, w5, w3
    ; round 15
    ldr w28, [x1], #4
    rev w28, w28
    ldr w30, [x0], #4
    ror w2, w9, #6
    add w4, w4, w28
    eor w3, w10, w11
    eor w2, w2, w9, ror #11
    add w4, w4, w30
    and w3, w3, w9
    eor w2, w2, w9, ror #25
    eor w3, w3, w11
    add w4, w4, w2
    orr w30, w5, w6
    add w4, w4, w3
    ror w2, w5, #2
    and w30, w30, w7
    add w8, w8, w4
    eor w2, w2, w5, ror #13
    and w3, w5, w6
    eor w2, w2, w5, ror #22
    orr w3, w3, w30
    add w4, w4, w2
    add w4, w4, w3
  Sha256A64More:
    ; rounds 16, 32, 48
    ror w2, w13, #7
    ror w3, w27, #17
    eor w2, w2, w13, ror #18
    eor w3, w3, w27, ror #19
    eor w2, w2, w13, lsr #3
    eor w3, w3, w27, lsr #10
    add w12, w12, w22
    add w12, w12, w2
    add w12, w12, w3
    ldr w30, [x0], #4
    ror w2, w8, #6
    add w11, w11, w12
    eor w3, w9, w10
    eor w2, w2, w8, ror #11
    add w11, w11, w30
    and w3, w3, w8
    eor w2, w2, w8, ror #25
    eor w3, w3, w10
    add w11, w11, w2
    orr w30, w4, w5
    add w11, w11, w3
    ror w2, w4, #2
    and w30, w30, w6
    add w7, w7, w11
    eor w2, w2, w4, ror #13
    and w3, w4, w5
    eor w2, w2, w4, ror #22
    orr w3, w3, w30
    add w11, w11, w2
    add w11, w11, w3
    ; rounds 17, 33, 49
    ror w2, w14, #7
    ror w3, w28, #17
    eor w2, w2, w14, ror #18
    eor w3, w3, w28, ror #19
    eor w2, w2, w14, lsr #3
    eor w3, w3, w28, lsr #10
    add w13, w13, w23
    add w13, w13, w2
    add w13, w13, w3
    ldr w30, [x0], #4
    ror w2, w7, #6
    add w10, w10, w13
    eor w3, w8, w9
    eor w2, w2, w7, ror #11
    add w10, w10, w30
    and w3, w3, w7
    eor w2, w2, w7, ror #25
    eor w3, w3, w9
    add w10, w10, w2
    orr w30, w11, w4
    add w10, w10, w3
    ror w2, w11, #2
    and w30, w30, w5
    add w6, w6, w10
    eor w2, w2, w11, ror #13
    and w3, w11, w4
    eor w2, w2, w11, ror #22
    orr w3, w3, w30
    add w10, w10, w2
    add w10, w10, w3
    ; rounds 18, 34, 50
    ror w2, w15, #7
    ror w3, w12, #17
    eor w2, w2, w15, ror #18
    eor w3, w3, w12, ror #19
    eor w2, w2, w15, lsr #3
    eor w3, w3, w12, lsr #10
    add w14, w14, w24
    add w14, w14, w2
    add w14, w14, w3
    ldr w30, [x0], #4
    ror w2, w6, #6
    add w9, w9, w14
    eor w3, w7, w8
    eor w2, w2, w6, ror #11
    add w9, w9, w30
    and w3, w3, w6
    eor w2, w2, w6, ror #25
    eor w3, w3, w8
    add w9, w9, w2
    orr w30, w10, w11
    add w9, w9, w3
    ror w2, w10, #2
    and w30, w30, w4
    add w5, w5, w9
    eor w2, w2, w10, ror #13
    and w3, w10, w11
    eor w2, w2, w10, ror #22
    orr w3, w3, w30
    add w9, w9, w2
    add w9, w9, w3
    ; rounds 19, 35, 51
    ror w2, w16, #7
    ror w3, w13, #17
    eor w2, w2, w16, ror #18
    eor w3, w3, w13, ror #19
    eor w2, w2, w16, lsr #3
    eor w3, w3, w13, lsr #10
    add w15, w15, w25
    add w15, w15, w2
    add w15, w15, w3
    ldr w30, [x0], #4
    ror w2, w5, #6
    add w8, w8, w15
    eor w3, w6, w7
    eor w2, w2, w5, ror #11
    add w8, w8, w30
    and w3, w3, w5
    eor w2, w2, w5, ror #25
    eor w3, w3, w7
    add w8, w8, w2
    orr w30, w9, w10
    add w8, w8, w3
    ror w2, w9, #2
    and w30, w30, w11
    add w4, w4, w8
    eor w2, w2, w9, ror #13
    and w3, w9, w10
    eor w2, w2, w9, ror #22
    orr w3, w3, w30
    add w8, w8, w2
    add w8, w8, w3
    ; rounds 20, 36, 52
    ror w2, w17, #7
    ror w3, w14, #17
    eor w2, w2, w17, ror #18
    eor w3, w3, w14, ror #19
    eor w2, w2, w17, lsr #3
    eor w3, w3, w14, lsr #10
    add w16, w16, w26
    add w16, w16, w2
    add w16, w16, w3
    ldr w30, [x0], #4
    ror w2, w4, #6
    add w7, w7, w16
    eor w3, w5, w6
    eor w2, w2, w4, ror #11
    add w7, w7, w30
    and w3, w3, w4
    eor w2, w2, w4, ror #25
    eor w3, w3, w6
    add w7, w7, w2
    orr w30, w8, w9
    add w7, w7, w3
    ror w2, w8, #2
    and w30, w30, w10
    add w11, w11, w7
    eor w2, w2, w8, ror #13
    and w3, w8, w9
    eor w2, w2, w8, ror #22
    orr w3, w3, w30
    add w7, w7, w2
    add w7, w7, w3
    ; rounds 21, 37, 53
    ror w2, w19, #7
    ror w3, w15, #17
    eor w2, w2, w19, ror #18
    eor w3, w3, w15, ror #19
    eor w2, w2, w19, lsr #3
    eor w3, w3, w15, lsr #10
    add w17, w17, w27
    add w17, w17, w2
    add w17, w17, w3
    ldr w30, [x0], #4
    ror w2, w11, #6
    add w6, w6, w17
    eor w3, w4, w5
    eor w2, w2, w11, ror #11
    add w6, w6, w30
    and w3, w3, w11
    eor w2, w2, w11, ror #25
    eor w3, w3, w5
    add w6, w6, w2
    orr w30, w7, w8
    add w6, w6, w3
    ror w2, w7, #2
    and w30, w30, w9
    add w10, w10, w6
    eor w2, w2, w7, ror #13
    and w3, w7, w8
    eor w2, w2, w7, ror #22
    orr w3, w3, w30
    add w6, w6, w2
    add w6, w6, w3
    ; rounds 22, 38, 54
    ror w2, w20, #7
    ror w3, w16, #17
    eor w2, w2, w20, ror #18
    eor w3, w3, w16, ror #19
    eor w2, w2, w20, lsr #3
    eor w3, w3, w16, lsr #10
    add w19, w19, w28
    add w19, w19, w2
    add w19, w19, w3
    ldr w30, [x0], #4
    ror w2, w10, #6
    add w5, w5, w19
    eor w3, w11, w4
    eor w2, w2, w10, ror #11
    add w5, w5, w30
    and w3, w3, w10
    eor w2, w2, w10, ror #25
    eor w3, w3, w4
    add w5, w5, w2
    orr w30, w6, w7
    add w5, w5, w3
    ror w2, w6, #2
    and w30, w30, w8
    add w9, w9, w5
    eor w2, w2, w6, ror #13
    and w3, w6, w7
    eor w2, w2, w6, ror #22
    orr w3, w3, w30
    add w5, w5, w2
    add w5, w5, w3
    ; rounds 23, 39, 55
    ror w2, w21, #7
    ror w3, w17, #17
    eor w2, w2, w21, ror #18
    eor w3, w3, w17, ror #19
    eor w2, w2, w21, lsr #3
    eor w3, w3, w17, lsr #10
    add w20, w20, w12
    add w20, w20, w2
    add w20, w20, w3
    ldr w30, [x0], #4
    ror w2, w9, #6
    add w4, w4, w20
    eor w3, w10, w11
    eor w2, w2, w9, ror #11
    add w4, w4, w30
    and w3, w3, w9
    eor w2, w2, w9, ror #25
    eor w3, w3, w11
    add w4, w4, w2
    orr w30, w5, w6
    add w4, w4, w3
    ror w2, w5, #2
    and w30, w30, w7
    add w8, w8, w4
    eor w2, w2, w5, ror #13
    and w3, w5, w6
    eor w2, w2, w5, ror #22
    orr w3, w3, w30
    add w4, w4, w2
    add w4, w4, w3
    ; rounds 24, 40, 56
    ror w2, w22, #7
    ror w3, w19, #17
    eor w2, w2, w22, ror #18
    eor w3, w3, w19, ror #19
    eor w2, w2, w22, lsr #3
    eor w3, w3, w19, lsr #10
    add w21, w21, w13
    add w21, w21, w2
    add w21, w21, w3
    ldr w30, [x0], #4
    ror w2, w8, #6
    add w11, w11, w21
    eor w3, w9, w10
    eor w2, w2, w8, ror #11
    add w11, w11, w30
    and w3, w3, w8
    eor w2, w2, w8, ror #25
    eor w3, w3, w10
    add w11, w11, w2
    orr w30, w4, w5
    add w11, w11, w3
    ror w2, w4, #2
    and w30, w30, w6
    add w7, w7, w11
    eor w2, w2, w4, ror #13
    and w3, w4, w5
    eor w2, w2, w4, ror #22
    orr w3, w3, w30
    add w11, w11, w2
    add w11, w11, w3
    ; rounds 25, 41, 57
    ror w2, w23, #7
    ror w3, w20, #17
    eor w2, w2, w23, ror #18
    eor w3, w3, w20, ror #19
    eor w2, w2, w23, lsr #3
    eor w3, w3, w20, lsr #10
    add w22, w22, w14
    add w22, w22, w2
    add w22, w22, w3
    ldr w30, [x0], #4
    ror w2, w7, #6
    add w10, w10, w22
    eor w3, w8, w9
    eor w2, w2, w7, ror #11
    add w10, w10, w30
    and w3, w3, w7
    eor w2, w2, w7, ror #25
    eor w3, w3, w9
    add w10, w10, w2
    orr w30, w11, w4
    add w10, w10, w3
    ror w2, w11, #2
    and w30, w30, w5
    add w6, w6, w10
    eor w2, w2, w11, ror #13
    and w3, w11, w4
    eor w2, w2, w11, ror #22
    orr w3, w3, w30
    add w10, w10, w2
    add w10, w10, w3
    ; rounds 26, 42, 58
    ror w2, w24, #7
    ror w3, w21, #17
    eor w2, w2, w24, ror #18
    eor w3, w3, w21, ror #19
    eor w2, w2, w24, lsr #3
    eor w3, w3, w21, lsr #10
    add w23, w23, w15
    add w23, w23, w2
    add w23, w23, w3
    ldr w30, [x0], #4
    ror w2, w6, #6
    add w9, w9, w23
    eor w3, w7, w8
    eor w2, w2, w6, ror #11
    add w9, w9, w30
    and w3, w3, w6
    eor w2, w2, w6, ror #25
    eor w3, w3, w8
    add w9, w9, w2
    orr w30, w10, w11
    add w9, w9, w3
    ror w2, w10, #2
    and w30, w30, w4
    add w5, w5, w9
    eor w2, w2, w10, ror #13
    and w3, w10, w11
    eor w2, w2, w10, ror #22
    orr w3, w3, w30
    add w9, w9, w2
    add w9, w9, w3
    ; rounds 27, 43, 59
    ror w2, w25, #7
    ror w3, w22, #17
    eor w2, w2, w25, ror #18
    eor w3, w3, w22, ror #19
    eor w2, w2, w25, lsr #3
    eor w3, w3, w22, lsr #10
    add w24, w24, w16
    add w24, w24, w2
    add w24, w24, w3
    ldr w30, [x0], #4
    ror w2, w5, #6
    add w8, w8, w24
    eor w3, w6, w7
    eor w2, w2, w5, ror #11
    add w8, w8, w30
    and w3, w3, w5
    eor w2, w2, w5, ror #25
    eor w3, w3, w7
    add w8, w8, w2
    orr w30, w9, w10
    add w8, w8, w3
    ror w2, w9, #2
    and w30, w30, w11
    add w4, w4, w8
    eor w2, w2, w9, ror #13
    and w3, w9, w10
    eor w2, w2, w9, ror #22
    orr w3, w3, w30
    add w8, w8, w2
    add w8, w8, w3
    ; rounds 28, 44, 60
    ror w2, w26, #7
    ror w3, w23, #17
    eor w2, w2, w26, ror #18
    eor w3, w3, w23, ror #19
    eor w2, w2, w26, lsr #3
    eor w3, w3, w23, lsr #10
    add w25, w25, w17
    add w25, w25, w2
    add w25, w25, w3
    ldr w30, [x0], #4
    ror w2, w4, #6
    add w7, w7, w25
    eor w3, w5, w6
    eor w2, w2, w4, ror #11
    add w7, w7, w30
    and w3, w3, w4
    eor w2, w2, w4, ror #25
    eor w3, w3, w6
    add w7, w7, w2
    orr w30, w8, w9
    add w7, w7, w3
    ror w2, w8, #2
    and w30, w30, w10
    add w11, w11, w7
    eor w2, w2, w8, ror #13
    and w3, w8, w9
    eor w2, w2, w8, ror #22
    orr w3, w3, w30
    add w7, w7, w2
    add w7, w7, w3
    ; rounds 29, 45, 61
    ror w2, w27, #7
    ror w3, w24, #17
    eor w2, w2, w27, ror #18
    eor w3, w3, w24, ror #19
    eor w2, w2, w27, lsr #3
    eor w3, w3, w24, lsr #10
    add w26, w26, w19
    add w26, w26, w2
    add w26, w26, w3
    ldr w30, [x0], #4
    ror w2, w11, #6
    add w6, w6, w26
    eor w3, w4, w5
    eor w2, w2, w11, ror #11
    add w6, w6, w30
    and w3, w3, w11
    eor w2, w2, w11, ror #25
    eor w3, w3, w5
    add w6, w6, w2
    orr w30, w7, w8
    add w6, w6, w3
    ror w2, w7, #2
    and w30, w30, w9
    add w10, w10, w6
    eor w2, w2, w7, ror #13
    and w3, w7, w8
    eor w2, w2, w7, ror #22
    orr w3, w3, w30
    add w6, w6, w2
    add w6, w6, w3
    ; rounds 30, 46, 62
    ror w2, w28, #7
    ror w3, w25, #17
    eor w2, w2, w28, ror #18
    eor w3, w3, w25, ror #19
    eor w2, w2, w28, lsr #3
    eor w3, w3, w25, lsr #10
    add w27, w27, w20
    add w27, w27, w2
    add w27, w27, w3
    ldr w30, [x0], #4
    ror w2, w10, #6
    add w5, w5, w27
    eor w3, w11, w4
    eor w2, w2, w10, ror #11
    add w5, w5, w30
    and w3, w3, w10
    eor w2, w2, w10, ror #25
    eor w3, w3, w4
    add w5, w5, w2
    orr w30, w6, w7
    add w5, w5, w3
    ror w2, w6, #2
    and w30, w30, w8
    add w9, w9, w5
    eor w2, w2, w6, ror #13
    and w3, w6, w7
    eor w2, w2, w6, ror #22
    orr w3, w3, w30
    add w5, w5, w2
    add w5, w5, w3
    ; rounds 31, 47, 63
    ror w2, w12, #7
    ror w3, w26, #17
    eor w2, w2, w12, ror #18
    eor w3, w3, w26, ror #19
    eor w2, w2, w12, lsr #3
    eor w3, w3, w26, lsr #10
    add w28, w28, w21
    add w28, w28, w2
    add w28, w28, w3
    ldr w30, [x0], #4
    ror w2, w9, #6
    add w4, w4, w28
    eor w3, w10, w11
    eor w2, w2, w9, ror #11
    add w4, w4, w30
    and w3, w3, w9
    eor w2, w2, w9, ror #25
    eor w3, w3, w11
    add w4, w4, w2
    orr w30, w5, w6
    add w4, w4, w3
    ror w2, w5, #2
    and w30, w30, w7
    add w8, w8, w4
    eor w2, w2, w5, ror #13
    and w3, w5, w6
    eor w2, w2, w5, ror #22
    orr w3, w3, w30
    add w4, w4, w2
    add w4, w4, w3
    ldr x2, [sp, #112]
    add x2, x2, #256
    cmp x0, x2
    b.ne Sha256A64More
    ldr x30, [sp, #96]
    ldp x2, x3, [x30, #0]
    add w4, w4, w2
    add w5, w5, w3
    stp x4, x5, [x30, #0]
    ldp x2, x3, [x30, #16]
    add w6, w6, w2
    add w7, w7, w3
    stp x6, x7, [x30, #16]
    ldp x2, x3, [x30, #32]
    add w8, w8, w2
    add w9, w9, w3
    stp x8, x9, [x30, #32]
    ldp x2, x3, [x30, #48]
    add w10, w10, w2
    add w11, w11, w3
    stp x10, x11, [x30, #48]
    ldr x2, [sp, #104]
    subs x2, x2, #1
    str x2, [sp, #104]
    b.ne Sha256A64Block
    ldr x30, [sp, #80]
    ldp x21, x22, [sp, #16]
    ldp x23, x24, [sp, #32]
    ldp x25, x26, [sp, #48]
    ldp x27, x28, [sp, #64]
    ldp x19, x20, [sp], #128
    ret
  ENDASM
EndProcedure
CompilerEndIf
