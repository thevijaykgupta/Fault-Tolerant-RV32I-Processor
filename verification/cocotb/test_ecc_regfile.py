import random, cocotb
from common import *

@cocotb.test()
async def storage_faults(dut):
    await start_clock(dut)
    zero(dut, "rs1", "rs2", "rd", "write_enable", "write_data", "raw_write_enable", "raw_rd", "raw_write_data")
    rng = random.Random(3)
    for trial in range(600):
        r, d = rng.randrange(1, 32), rng.getrandbits(32)
        dut.rd.value, dut.write_data.value, dut.write_enable.value = r, d, 1
        await tick(dut)
        dut.write_enable.value = 0
        dut.rs1.value, dut.rs2.value = r, r
        await settle()
        assert int(dut.read_data1.value) == d and int(dut.sec_error1.value) == 0
        nbits = trial % 3
        mask = 0
        for b in rng.sample(range(39), nbits):
            mask |= 1 << b
        dut.raw_rd.value, dut.raw_write_data.value, dut.raw_write_enable.value = r, int(dut.raw_read_data1.value) ^ mask, 1
        await tick(dut)
        dut.raw_write_enable.value = 0
        await settle()
        for p in ("1", "2"):
            sec, ded = int(getattr(dut, "sec_error" + p).value), int(getattr(dut, "ded_error" + p).value)
            assert (sec, ded) == (int(nbits == 1), int(nbits == 2))
            if nbits < 2:
                assert int(getattr(dut, "read_data" + p).value) == d
    dut.rd.value, dut.write_data.value, dut.write_enable.value = 0, M32, 1
    await tick(dut)
    dut.rs1.value = 0
    await settle()
    assert int(dut.read_data1.value) == 0 and int(dut.sec_error1.value) == 0 and int(dut.ded_error1.value) == 0
