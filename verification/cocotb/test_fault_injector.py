import cocotb
from common import *

IN = "cmd_valid cmd_target cmd_addr cmd_mask cmd_sticky cmd_clear ex_fire ex_is_ctrl ex_is_store".split()

@cocotb.test()
async def storage_sequence_and_datapath_arming(dut):
    await start_clock(dut)
    zero(dut, *IN)
    dut.rst_n.value = 0
    await tick(dut)
    dut.rst_n.value = 1
    v = lambda n: int(getattr(dut, n).value)
    dut.cmd_valid.value, dut.cmd_target.value, dut.cmd_addr.value, dut.cmd_mask.value = 1, 1, 7, 0b101
    await tick(dut)
    dut.cmd_valid.value = 0
    for phase in ("phase_read", "phase_write", "phase_restore"):
        assert v("freeze") and v(phase) and v("addr") == 7 and v("mask") == 5
        await tick(dut)
    assert not v("freeze") and not v("busy")
    # transient ALU fault: held until an instruction consumes it, then gone
    dut.cmd_valid.value, dut.cmd_target.value, dut.cmd_mask.value = 1, 3, 0x10
    await tick(dut)
    dut.cmd_valid.value = 0
    await tick(dut)
    assert v("alu_mask") == 0x10 and not v("freeze")
    dut.ex_fire.value = 1
    await tick(dut)
    assert v("alu_mask") == 0
    # store-data fault waits for a store; sticky stays until cleared
    dut.cmd_valid.value, dut.cmd_target.value, dut.cmd_mask.value = 1, 8, 1
    await tick(dut)
    dut.cmd_valid.value = 0
    await tick(dut)
    assert v("store_mask") == 1
    dut.ex_is_store.value = 1
    await tick(dut)
    assert v("store_mask") == 0
    dut.cmd_valid.value, dut.cmd_target.value, dut.cmd_sticky.value = 1, 3, 1
    await tick(dut)
    dut.cmd_valid.value = 0
    await tick(dut)
    await tick(dut)
    assert v("alu_mask") == 1
    dut.cmd_clear.value = 1
    await tick(dut)
    assert v("alu_mask") == 0
