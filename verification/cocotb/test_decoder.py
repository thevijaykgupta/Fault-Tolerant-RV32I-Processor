import random, cocotb
from common import *

@cocotb.test()
async def field_extraction(dut):
    for _ in range(1000):
        i = random.getrandbits(32)
        dut.instr.value = i
        await settle()
        got = [int(getattr(dut, n).value) for n in ("opcode", "rd", "funct3", "rs1", "rs2", "funct7")]
        assert got == [i & 127, (i >> 7) & 31, (i >> 12) & 7, (i >> 15) & 31, (i >> 20) & 31, i >> 25]
