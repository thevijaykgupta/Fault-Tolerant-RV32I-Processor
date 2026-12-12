import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, FallingEdge, Timer

M32 = 0xFFFFFFFF

def s32(x):
    return x - (1 << 32) if x & 0x80000000 else x

async def settle():
    await Timer(1, unit="ns")

async def start_clock(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await FallingEdge(dut.clk)

async def tick(dut):
    """Drive inputs after a falling edge; this advances over one rising edge."""
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)

def zero(dut, *names):
    for n in names:
        getattr(dut, n).value = 0
