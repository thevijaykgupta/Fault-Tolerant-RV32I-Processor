import random, cocotb
from common import *

@cocotb.test()
async def stall_conditions(dut):
    rng = random.Random(13)
    names = "id_valid id_uses_rs1 id_uses_rs2 ex_valid ex_mem_read ex_needs_read mem_valid mem_mem_write ex_redirect".split()
    for _ in range(5000):
        v = {n: rng.getrandbits(1) for n in names}
        v.update({n: rng.randrange(4) for n in ("id_rs1", "id_rs2", "ex_rd")})
        for n, x in v.items():
            getattr(dut, n).value = x
        await settle()
        lu = v["id_valid"] and v["ex_valid"] and v["ex_mem_read"] and v["ex_rd"] and \
            ((v["id_uses_rs1"] and v["id_rs1"] == v["ex_rd"]) or (v["id_uses_rs2"] and v["id_rs2"] == v["ex_rd"]))
        assert int(dut.load_use_stall.value) == bool(lu)
        assert int(dut.mem_conflict_stall.value) == (v["ex_valid"] & v["ex_needs_read"] & v["mem_valid"] & v["mem_mem_write"])
        assert int(dut.control_flush.value) == v["ex_redirect"]
