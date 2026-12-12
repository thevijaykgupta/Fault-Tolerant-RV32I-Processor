import random, cocotb
from common import *

@cocotb.test()
async def mismatch_on_any_injected_difference(dut):
    rng = random.Random(11)
    zero(dut, "inj_alu_primary", "inj_alu_redundant", "inj_branch_taken", "inj_branch_target",
         "is_branch", "is_jal", "is_jalr", "funct3")
    for _ in range(2000):
        a, b = rng.getrandbits(32), rng.getrandbits(32)
        dut.alu_op.value, dut.alu_a.value, dut.alu_b.value = 0, a, b
        dut.rs1_val.value, dut.rs2_val.value, dut.pc.value, dut.imm.value = a, b, rng.getrandbits(32), 8
        for n in ("inj_alu_primary", "inj_alu_redundant", "inj_branch_taken", "inj_branch_target"):
            getattr(dut, n).value = 0
        await settle()
        assert int(dut.mismatch.value) == 0 and int(dut.result.value) == (a + b) & M32
        which = rng.choice(["inj_alu_primary", "inj_alu_redundant", "inj_branch_taken", "inj_branch_target"])
        mask = 1 if which == "inj_branch_taken" else sum(1 << k for k in rng.sample(range(32), rng.randint(1, 5)))
        getattr(dut, which).value = mask
        await settle()
        assert int(dut.mismatch.value) == 1, which
