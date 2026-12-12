import random, cocotb
from common import *

@cocotb.test()
async def random_rw_and_x0(dut):
    await start_clock(dut)
    model = [0] * 32
    for _ in range(2000):
        rs1, rs2, rd = (random.randrange(32) for _ in range(3))
        we, wd = random.random() < 0.7, random.getrandbits(32)
        dut.rs1.value, dut.rs2.value, dut.rd.value = rs1, rs2, rd
        dut.write_enable.value, dut.write_data.value = we, wd
        await settle()
        assert int(dut.read_data1.value) == model[rs1]
        assert int(dut.read_data2.value) == model[rs2]
        await tick(dut)
        if we and rd:
            model[rd] = wd
