import itertools, random, cocotb
from common import *
import ecc_ref

DATA = [0, M32, 0xAAAAAAAA, 0x55555555, 0xDEADBEEF] + [random.Random(7).getrandbits(32) for _ in range(1)] + \
       [random.Random(i).getrandbits(32) for i in range(100, 120)]

async def run(dut, word):
    dut.codeword.value = word
    await settle()
    return tuple(int(getattr(dut, n).value) for n in ("corrected_data", "sec_error", "ded_error", "error_syndrome"))

@cocotb.test()
async def no_error(dut):
    for d in DATA:
        assert await run(dut, ecc_ref.encode(d)) == (d, 0, 0, 0)

@cocotb.test()
async def every_single_bit_error(dut):
    n = 0
    for d in DATA:
        cw = ecc_ref.encode(d)
        for bit in range(39):
            got = await run(dut, cw ^ (1 << bit))
            assert got == (d, 1, 0, bit), (hex(d), bit, got)
            n += 1
    dut._log.info(f"RESULT single-bit: {n}/{n} corrected ({len(DATA)} data words x 39 positions)")

@cocotb.test()
async def every_double_bit_error(dut):
    n = 0
    for d in DATA:
        cw = ecc_ref.encode(d)
        for i, j in itertools.combinations(range(39), 2):
            _, sec, ded, _ = await run(dut, cw ^ (1 << i) ^ (1 << j))
            assert (sec, ded) == (0, 1), (hex(d), i, j)
            n += 1
    dut._log.info(f"RESULT double-bit: {n}/{n} detected ({len(DATA)} data words x 741 pairs)")

@cocotb.test()
async def random_words_match_model_and_triple_error_rate(dut):
    rng = random.Random(1)
    for _ in range(3000):
        w = rng.getrandbits(39)
        d, sec, ded, syn = ecc_ref.decode(w)
        got = await run(dut, w)
        assert got[1:] == (sec, ded, syn)
        if not ded:
            assert got[0] == d
    # Characterise the limit of SECDED: three flips can be mis-corrected.
    d = 0xDEADBEEF
    cw = ecc_ref.encode(d)
    det = bad = 0
    for i, j, k in itertools.combinations(range(39), 3):
        _, sec, ded, _ = ecc_ref.decode(cw ^ (1 << i) ^ (1 << j) ^ (1 << k))
        det += ded
        bad += sec
    dut._log.info(f"RESULT triple-bit (model): {det} flagged uncorrectable, {bad} MIS-CORRECTED, of {det + bad}")
