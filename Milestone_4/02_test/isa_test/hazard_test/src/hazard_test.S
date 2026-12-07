# Pipeline hazard / wrong-path self-check (Milestone 4 extra test).
# Prints "PASS hazard_test" or "FAIL hazard_test <n>" on the testbench console, then halts.
    .section .text.start
    .globl _start
_start:
    li      sp, 0x84004000
    li      s0, 0x84000100          # scratch data base
    li      s1, 0                   # test number

.macro CHECK reg, val
    addi    s1, s1, 1
    li      t6, \val
    bne     \reg, t6, fail
.endm

# ---- 1. back-to-back ALU RAW (EX->EX, MEM->EX, WB->ID) ----
    li      a0, 5
    addi    a1, a0, 3               # EX->EX
    add     a2, a1, a0              # a1 from EX/MEM, a0 older
    sub     a3, a2, a1
    xor     a4, a3, a2
    CHECK   a1, 8
    CHECK   a2, 13
    CHECK   a3, 5
    CHECK   a4, 8
    li      a0, 1
    nop
    nop
    add     a5, a0, a0              # producer in WB while consumer in ID
    nop
    nop
    add     a5, a5, a5
    CHECK   a5, 4
    li      a0, 7
    nop
    add     a6, a0, a0              # 1 instruction between
    CHECK   a6, 14

# ---- 2. load-use ----
    li      t0, 0x12345678
    sw      t0, 0(s0)
    lw      a0, 0(s0)
    add     a1, a0, a0              # load-use, distance 0
    CHECK   a1, 0x2468ACF0
    lw      a0, 0(s0)
    nop
    add     a1, a0, a0              # distance 1
    CHECK   a1, 0x2468ACF0
    lw      a0, 0(s0)
    nop
    nop
    add     a1, a0, a0              # distance 2
    CHECK   a1, 0x2468ACF0
    lw      a0, 0(s0)
    sw      a0, 4(s0)               # load -> store data
    lw      a2, 4(s0)
    CHECK   a2, 0x12345678
    lw      a0, 0(s0)
    lw      a1, 0(s0)
    add     a2, a0, a1              # two loads feeding one op
    CHECK   a2, 0x2468ACF0
    sw      s0, 8(s0)               # store base from reg, then load via loaded pointer
    lw      a0, 8(s0)
    lw      a1, 0(a0)               # load address depends on load
    CHECK   a1, 0x12345678

# ---- 3. sub-word loads and stores ----
    li      t0, 0x80FF7F01
    sw      t0, 12(s0)
    lb      a0, 12(s0)
    lb      a1, 13(s0)
    lb      a2, 14(s0)
    lb      a3, 15(s0)
    CHECK   a0, 1
    CHECK   a1, 0x7F
    CHECK   a2, -1
    CHECK   a3, -128
    lbu     a0, 15(s0)
    lhu     a1, 14(s0)
    lh      a2, 14(s0)
    CHECK   a0, 0x80
    CHECK   a1, 0x80FF
    CHECK   a2, -32513
    li      t0, 0x55
    sb      t0, 13(s0)
    lw      a0, 12(s0)              # store then load same word
    CHECK   a0, 0x80FF5501
    sh      t0, 14(s0)
    lw      a0, 12(s0)
    CHECK   a0, 0x00555501

# ---- 4. x0 never creates a hazard or a value ----
    addi    x0, x0, 5
    add     a0, x0, x0
    CHECK   a0, 0
    li      a1, 9
    lw      x0, 0(s0)
    add     a0, x0, a1
    CHECK   a0, 9

# ---- 5. branches depending on fresh values ----
    li      a0, 3
    li      a1, 3
    beq     a0, a1, 1f              # operands just produced
    j       fail
1:  addi    s1, s1, 1
    lw      a2, 0(s0)
    li      a3, 0x12345678
    bne     a2, a3, fail            # branch on load result (load-use stall)
    addi    s1, s1, 1
    li      a0, -1
    li      a1, 1
    blt     a0, a1, 2f
    j       fail
2:  bltu    a1, a0, 3f
    j       fail
3:  addi    s1, s1, 1

# ---- 6. wrong path must not change state ----
    li      a0, 100
    li      a1, 0
    beq     x0, x0, 4f              # first time: BTB miss, always taken
    li      a0, 111                 # wrong path (flushed)
    sw      a0, 16(s0)              # wrong-path store
    li      a1, 222
    addi    a0, a0, 1
4:  CHECK   a0, 100
    CHECK   a1, 0
    sw      x0, 16(s0)
    lw      a2, 16(s0)
    CHECK   a2, 0
    bne     x0, x0, 5f              # not taken, predicted taken after training below
    j       6f
5:  li      a0, 77                  # wrong path only
6:  CHECK   a0, 100
    # wrong-path store after a taken jal
    jal     x0, 7f
    sw      a0, 20(s0)
    sw      a0, 24(s0)
7:  lw      a2, 20(s0)
    lw      a3, 24(s0)
    or      a2, a2, a3
    CHECK   a2, 0

# ---- 7. jal / jalr link value, forwarded right after the jump ----
    jal     a0, L7a
L7a:
    addi    a1, a0, 0               # link forwarded from the jump just before
    la      t0, L7a
    addi    s1, s1, 1
    bne     a1, t0, fail
    jal     ra, func
L7b:
    la      t0, L7b
    addi    s1, s1, 1
    bne     ra, t0, fail            # ra == address after the call
    j       after_jal
func:
    jalr    x0, 0(ra)
after_jal:
    la      t0, func
    jalr    ra, 0(t0)               # indirect call; target just computed by la
    li      a0, 21
    addi    a0, a0, 21
    CHECK   a0, 42

# ---- 8. loops: train predictors, alternating pattern, nested ----
    li      a0, 0                   # sum
    li      a1, 50
loop1:
    addi    a0, a0, 2
    addi    a1, a1, -1
    bnez    a1, loop1
    CHECK   a0, 100

    li      a0, 0
    li      a1, 40
    li      a2, 0
loop2:                              # alternating taken / not taken
    andi    t0, a1, 1
    beqz    t0, skip
    addi    a0, a0, 1
skip:
    addi    a2, a2, 1
    addi    a1, a1, -1
    bnez    a1, loop2
    CHECK   a0, 20
    CHECK   a2, 40

    li      a0, 0
    li      a1, 8
outer:
    li      a2, 6
inner:
    add     a0, a0, a2
    addi    a2, a2, -1
    bnez    a2, inner
    addi    a1, a1, -1
    bnez    a1, outer
    CHECK   a0, 168

# ---- 9. memory-mapped I/O read back (synchronous devices) ----
    li      t1, 0x40000000
    li      t0, 0x1234
    sw      t0, 0(t1)               # LEDR
    lw      a0, 0(t1)
    CHECK   a0, 0x1234
    li      t0, 0x2A
    sw      t0, 4(t1)               # LEDG
    lw      a0, 4(t1)
    lw      a1, 0(t1)               # back-to-back reads of different devices
    CHECK   a0, 0x2A
    CHECK   a1, 0x1234
    li      t2, 0x40006000          # reserved region reads 0
    lw      a0, 0(t2)
    CHECK   a0, 0
    li      t2, 0x70000000          # unmapped reads 0
    lw      a0, 0(t2)
    CHECK   a0, 0
    sw      x0, 0(t1)
    sw      x0, 4(t1)

# ---- 10. long dependent chain ----
    li      a0, 1
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    add     a0, a0, a0
    CHECK   a0, 256

.macro PUTC ch
    li      t0, \ch
    sw      t0, 0(t5)
.endm

pass:
    li      t5, 0x4000f004
    PUTC    'P'
    PUTC    'A'
    PUTC    'S'
    PUTC    'S'
    PUTC    ' '
    PUTC    'h'
    PUTC    'a'
    PUTC    'z'
    PUTC    10
    li      t0, 0x4000f008
    sw      x0, 0(t0)
3:  j       3b

fail:
    li      t5, 0x4000f004
    PUTC    'F'
    PUTC    'A'
    PUTC    'I'
    PUTC    'L'
    PUTC    ' '
    li      t1, 10
    li      t2, 0
d10:
    blt     s1, t1, ddone
    addi    s1, s1, -10
    addi    t2, t2, 1
    j       d10
ddone:
    addi    t2, t2, 48
    sw      t2, 0(t5)
    addi    t0, s1, 48
    sw      t0, 0(t5)
    PUTC    10
    li      t0, 0x4000f008
    sw      x0, 0(t0)
4:  j       4b
