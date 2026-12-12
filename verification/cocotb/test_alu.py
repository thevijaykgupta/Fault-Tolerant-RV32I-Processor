import random, cocotb
from common import *

def ref(op, a, b):
    sh = b & 31
    return [a + b, a - b, a << sh, int(s32(a) < s32(b)), int(a < b), a ^ b,
            a >> sh, s32(a) >> sh, a | b, a & b][op] & M32

@cocotb.test()
async def alu_random_and_corners(dut):
    corners = [0, 1, 31, 32, 0x7FFFFFFF, 0x80000000, M32]
    vecs = [(a, b) for a in corners for b in corners]
    vecs += [(random.getrandbits(32), random.getrandbits(32)) for _ in range(500)]
    for op in range(10):
        for a, b in vecs:
            dut.op.value, dut.a.value, dut.b.value = op, a, b
            await settle()
            assert int(dut.y.value) == ref(op, a, b), (op, hex(a), hex(b))
