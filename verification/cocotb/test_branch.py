import random, cocotb
from common import *

@cocotb.test()
async def conditions_and_targets(dut):
    for _ in range(3000):
        f3 = random.choice([0, 1, 4, 5, 6, 7])
        a = random.getrandbits(32)
        b = a if random.random() < 0.3 else random.getrandbits(32)
        pc, imm = random.getrandbits(32), random.getrandbits(32)
        kind = random.choice(["b", "jal", "jalr"])
        dut.funct3.value, dut.rs1_val.value, dut.rs2_val.value = f3, a, b
        dut.pc.value, dut.imm.value = pc, imm
        dut.is_branch.value, dut.is_jal.value, dut.is_jalr.value = kind == "b", kind == "jal", kind == "jalr"
        await settle()
        cond = {0: a == b, 1: a != b, 4: s32(a) < s32(b), 5: s32(a) >= s32(b), 6: a < b, 7: a >= b}[f3]
        assert int(dut.taken.value) == (cond if kind == "b" else 1)
        tgt = ((a + imm) & M32 & ~1) if kind == "jalr" else (pc + imm) & M32
        assert int(dut.target.value) == tgt
