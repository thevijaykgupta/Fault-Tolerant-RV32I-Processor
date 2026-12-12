import random, cocotb
from common import *

@cocotb.test()
async def priority_and_x0(dut):
    rng = random.Random(17)
    for _ in range(5000):
        v = {n: rng.randrange(4) for n in ("ex_rs1", "ex_rs2", "mem_rd", "wb_rd")}
        v.update({n: rng.getrandbits(1) for n in ("mem_valid", "mem_reg_write", "mem_is_load", "wb_valid", "wb_reg_write")})
        for n, x in v.items():
            getattr(dut, n).value = x
        await settle()
        for src, out in (("ex_rs1", "fwd_a"), ("ex_rs2", "fwd_b")):
            r = v[src]
            if r and v["mem_valid"] and v["mem_reg_write"] and not v["mem_is_load"] and v["mem_rd"] == r:
                exp = 2
            elif r and v["wb_valid"] and v["wb_reg_write"] and v["wb_rd"] == r:
                exp = 1
            else:
                exp = 0
            assert int(getattr(dut, out).value) == exp, v
