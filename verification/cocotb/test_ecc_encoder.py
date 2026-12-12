import random, cocotb
from common import *
import ecc_ref

@cocotb.test()
async def encoder_matches_model(dut):
    words = [0, M32] + [1 << i for i in range(32)] + [random.getrandbits(32) for _ in range(2000)]
    for d in words:
        dut.data_in.value = d
        await settle()
        cw = int(dut.codeword.value)
        assert cw == ecc_ref.encode(d), hex(d)
        assert bin(cw).count("1") % 2 == 0
