import cocotb
from common import *

INPUTS = "handler_en ex_mismatch ex_pass ex_pc trap trap_cause trap_pc fault_ack".split()

async def reset(dut, handler=0):
    zero(dut, *INPUTS)
    dut.en.value, dut.rst_n.value = 1, 0
    await tick(dut)
    dut.rst_n.value, dut.handler_en.value = 1, handler

def v(dut, n):
    return int(getattr(dut, n).value)

async def cycle(dut, **kw):
    for n in ("ex_mismatch", "ex_pass", "trap", "fault_ack"):
        getattr(dut, n).value = kw.get(n, 0)
    for n in ("ex_pc", "trap_cause", "trap_pc"):
        if n in kw:
            getattr(dut, n).value = kw[n]
    await settle()
    out = {n: v(dut, n) for n in ("replay", "exhausted", "take_handler", "recovery_start", "recovery_complete",
                                  "recovery_failed", "latency", "fault_type", "pipeline_flush")}
    await tick(dut)
    return out

@cocotb.test()
async def transient_mismatch_replays_and_completes(dut):
    await start_clock(dut)
    await reset(dut)
    o = await cycle(dut, ex_mismatch=1, ex_pc=0x100)
    assert o["replay"] and o["recovery_start"] and o["pipeline_flush"] and o["fault_type"] == 4
    await cycle(dut)
    await cycle(dut)
    o = await cycle(dut, ex_pass=1, ex_pc=0x100)
    assert o["recovery_complete"] and o["latency"] == 3
    assert v(dut, "halted") == 0 and v(dut, "machine_check") == 0

@cocotb.test()
async def permanent_mismatch_exhausts_then_halts(dut):
    await start_clock(dut)
    await reset(dut)
    for i in range(3):
        o = await cycle(dut, ex_mismatch=1, ex_pc=0x200)
        assert o["replay"] and not o["exhausted"]
    o = await cycle(dut, ex_mismatch=1, ex_pc=0x200)
    assert o["exhausted"] and not o["replay"]
    o = await cycle(dut, trap=1, trap_cause=4, trap_pc=0x200)
    assert o["recovery_failed"]
    assert v(dut, "halted") == 1 and v(dut, "machine_check") == 1 and v(dut, "mcause") == 4 and v(dut, "mepc") == 0x200

@cocotb.test()
async def trap_goes_to_handler_then_ack(dut):
    await start_clock(dut)
    await reset(dut, handler=1)
    o = await cycle(dut, trap=1, trap_cause=3, trap_pc=0x300)
    assert o["take_handler"] and o["recovery_start"] and not o["recovery_failed"]
    assert v(dut, "machine_check") == 1 and v(dut, "halted") == 0
    await cycle(dut)
    o = await cycle(dut, fault_ack=1)
    assert o["recovery_complete"] and o["latency"] == 2

@cocotb.test()
async def second_fault_inside_handler_halts(dut):
    await start_clock(dut)
    await reset(dut, handler=1)
    await cycle(dut, trap=1, trap_cause=1, trap_pc=0x10)
    o = await cycle(dut, trap=1, trap_cause=2, trap_pc=0x20)
    assert o["recovery_failed"] and not o["take_handler"]
    assert v(dut, "halted") == 1

@cocotb.test()
async def non_hardware_trap_is_not_a_recovery_event(dut):
    await start_clock(dut)
    await reset(dut)
    o = await cycle(dut, trap=1, trap_cause=6, trap_pc=0x40)
    assert not o["recovery_start"] and not o["recovery_failed"] and v(dut, "halted") == 1
    assert v(dut, "machine_check") == 0
