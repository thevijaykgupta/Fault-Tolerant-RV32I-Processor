#!/usr/bin/env python3
"""Constrained-random RV32I programs. Few registers (many dependencies), a
small data window (many load/store collisions), all instruction classes, and
only control flow that is guaranteed to terminate."""
import random, sys

REGS = ["x1", "x2", "x3", "x4", "x9", "x10", "x11", "x12"]   # x5, x6, x8 are reserved
RR = "add sub sll slt sltu xor srl sra or and".split()
RI = "addi slti sltiu xori ori andi".split()
SH = "slli srli srai".split()
LD = {"lb": 1, "lbu": 1, "lh": 2, "lhu": 2, "lw": 4}
ST = {"sb": 1, "sh": 2, "sw": 4}
BR = "beq bne blt bge bltu bgeu".split()

def program(seed, length=250, window=64):
    rng = random.Random(seed)
    reg = lambda: rng.choice(REGS + ["x0"] if rng.random() < 0.05 else REGS)
    label = [0]
    def new():
        label[0] += 1
        return f"L{label[0]}"

    def simple():
        k = rng.choices(["rr", "ri", "sh", "lui", "auipc", "ld", "st"], [30, 22, 8, 4, 3, 18, 15])[0]
        if k == "rr": return f"{rng.choice(RR)} {reg()}, {reg()}, {reg()}"
        if k == "ri": return f"{rng.choice(RI)} {reg()}, {reg()}, {rng.randrange(-2048, 2048)}"
        if k == "sh": return f"{rng.choice(SH)} {reg()}, {reg()}, {rng.randrange(32)}"
        if k == "lui": return f"lui {reg()}, {rng.randrange(1 << 20)}"
        if k == "auipc": return f"auipc {reg()}, {rng.randrange(1 << 20)}"
        op, size = rng.choice(list((LD if k == "ld" else ST).items()))
        return f"{op} {reg()}, {rng.randrange(0, window, size)}(s0)"

    body = []
    n = 0
    while n < length:
        k = rng.choices(["s", "br", "jal", "jalr", "loop"], [80, 10, 3, 3, 4])[0]
        if k == "s":
            body.append(simple()); n += 1
        elif k in ("br", "jal"):
            l, skip = new(), rng.randrange(1, 5)
            body.append(f"{rng.choice(BR)} {reg()}, {reg()}, {l}" if k == "br" else f"jal {reg()}, {l}")
            body += [simple() for _ in range(skip)] + [f"{l}:"]; n += skip + 1
        elif k == "jalr":
            l, skip = new(), rng.randrange(0, 3)
            body += [f"la t0, {l}", f"jalr {reg()}, 0(t0)"] + [simple() for _ in range(skip)] + [f"{l}:"]; n += skip + 3
        else:
            l, inner = new(), rng.randrange(2, 8)
            body += [f"li t1, {rng.randrange(2, 6)}", f"{l}:"] + [simple() for _ in range(inner)] + \
                    ["addi t1, t1, -1", f"bnez t1, {l}"]; n += inner + 3

    init = [f"li {r}, {rng.getrandbits(32) - (1 << 31)}" for r in REGS]
    data = [f"  .word {rng.getrandbits(32)}" for _ in range(window // 4)]
    # Epilogue: fold every register into the data window so that final memory
    # reflects the whole computation.
    tail = [f"sw {r}, {window + 4 * i}(s0)" for i, r in enumerate(REGS)]
    return "\n".join([f"// random program, seed {seed}", '#include "riscv_test.h"', "RVTEST_CODE_BEGIN",
                      "  li t0, 0", "  li t1, 0", "  la s0, buf"] + ["  " + x for x in init + body + tail] +
                     ["  RVTEST_PASS", "RVTEST_CODE_END", "  .data", "RVTEST_DATA_BEGIN", "buf:"] + data +
                     ["  .space 64", "RVTEST_DATA_END", ""])

if __name__ == "__main__":
    print(program(int(sys.argv[1])))
