import random, cocotb
from common import *
import ecc_ref

@cocotb.test()
async def word_and_partial_writes_with_faults(dut):
    await start_clock(dut)
    zero(dut, "rd_en", "rd_addr", "wr_en", "wr_addr", "wr_strb", "wr_data", "raw_wr_en", "raw_wr_data")
    rng, depth, model = random.Random(5), 32, {}

    async def read(a):
        dut.rd_addr.value, dut.rd_en.value = a, 1
        await tick(dut)
        dut.rd_en.value = 0
        await settle()

    async def write(a, data, strb):
        dut.wr_addr.value, dut.wr_data.value, dut.wr_strb.value, dut.wr_en.value = a, data, strb, 1
        await tick(dut)
        dut.wr_en.value = 0

    for a in range(depth):
        model[a] = rng.getrandbits(32)
        await write(a, model[a], 0xF)
    for _ in range(1500):
        a, op = rng.randrange(depth), rng.choice(["rd", "wr", "partial", "single", "double"])
        if op == "wr":
            model[a] = rng.getrandbits(32)
            await write(a, model[a], 0xF)
        elif op == "partial":
            strb, data = rng.choice([1, 2, 4, 8, 3, 12]), rng.getrandbits(32)
            await read(a)
            await write(a, data, strb)
            keep = sum(0xFF << (8 * i) for i in range(4) if not strb >> i & 1)
            model[a] = (model[a] & keep) | (data & ~keep & M32)
        elif op in ("single", "double"):
            await read(a)
            bits = rng.sample(range(39), 1 if op == "single" else 2)
            mask = sum(1 << b for b in bits)
            dut.wr_addr.value, dut.raw_wr_data.value, dut.raw_wr_en.value = a, int(dut.raw_rd_data.value) ^ mask, 1
            await tick(dut)
            dut.raw_wr_en.value = 0
            await read(a)
            assert int(dut.sec_error.value) == (op == "single")
            assert int(dut.ded_error.value) == (op == "double")
            if op == "single":
                assert int(dut.rd_data.value) == model[a]
            await write(a, model[a], 0xF)   # repair
        await read(a)
        assert int(dut.rd_data.value) == model[a] and int(dut.sec_error.value) == 0
        assert int(dut.raw_rd_data.value) == ecc_ref.encode(model[a])
