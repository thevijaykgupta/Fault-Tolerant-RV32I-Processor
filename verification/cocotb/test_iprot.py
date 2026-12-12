import itertools, random, cocotb
from common import *

@cocotb.test()
async def parity_single_detected_double_missed(dut):
    rng = random.Random(9)
    for _ in range(100):
        i = rng.getrandbits(32)
        dut.load_instr.value = i
        await settle()
        w = int(dut.load_word.value)
        assert w & M32 == i and bin(w).count("1") % 2 == 0
        for flips in [()] + [(b,) for b in range(33)] + rng.sample(list(itertools.combinations(range(33), 2)), 20):
            dut.fetch_word.value = w ^ sum(1 << b for b in flips)
            await settle()
            assert int(dut.parity_error.value) == len(flips) % 2   # even flip counts escape parity
