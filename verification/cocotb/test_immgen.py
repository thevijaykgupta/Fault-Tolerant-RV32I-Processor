import random, cocotb
from common import *

def sx(v, bits):
    return (v - (1 << bits) if v >> (bits - 1) else v) & M32

@cocotb.test()
async def all_formats(dut):
    for _ in range(2000):
        i = random.getrandbits(32)
        exp = [
            sx(i >> 20, 12),
            sx(((i >> 25) << 5) | ((i >> 7) & 31), 12),
            sx(((i >> 31) << 12) | (((i >> 7) & 1) << 11) | (((i >> 25) & 63) << 5) | (((i >> 8) & 15) << 1), 13),
            i & 0xFFFFF000,
            sx(((i >> 31) << 20) | (((i >> 12) & 255) << 12) | (((i >> 20) & 1) << 11) | (((i >> 21) & 1023) << 1), 21),
        ]
        for t, e in enumerate(exp):
            dut.instr.value, dut.imm_type.value = i, t
            await settle()
            assert int(dut.imm.value) == e, (t, hex(i))
