import random, cocotb
from common import *

def legal(i):
    """Independent statement of which words are RV32I instructions."""
    op, f3, f7 = i & 127, (i >> 12) & 7, i >> 25
    if op in (0x37, 0x17, 0x6F): return True
    if op == 0x67: return f3 == 0
    if op == 0x63: return f3 not in (2, 3)
    if op == 0x03: return f3 in (0, 1, 2, 4, 5)
    if op == 0x23: return f3 in (0, 1, 2)
    if op == 0x13:
        if f3 == 1: return f7 == 0
        if f3 == 5: return f7 in (0, 0x20)
        return True
    if op == 0x33: return f7 == 0 or (f7 == 0x20 and f3 in (0, 5))
    if op == 0x0F: return f3 == 0
    if op == 0x73: return i in (0x73, 0x100073)
    return False

@cocotb.test()
async def legality_and_side_effects(dut):
    ops = [0x37, 0x17, 0x6F, 0x67, 0x63, 0x03, 0x23, 0x13, 0x33, 0x0F, 0x73]
    words = [0x73, 0x100073]
    for op in ops:
        for f3 in range(8):
            for f7 in (0, 1, 0x20, 0x21, 0x7F):
                words.append(op | (f3 << 12) | (f7 << 25) | (5 << 7) | (3 << 15) | (4 << 20))
    words += [random.getrandbits(32) for _ in range(3000)]
    for i in words:
        dut.instr.value = i
        await settle()
        op, ok = i & 127, legal(i)
        v = lambda n: int(getattr(dut, n).value)
        assert v("illegal") == (not ok), hex(i)
        assert v("reg_write") == (ok and op in (0x37, 0x17, 0x6F, 0x67, 0x03, 0x13, 0x33)), hex(i)
        assert v("mem_read") == (ok and op == 0x03)
        assert v("mem_write") == (ok and op == 0x23)
        assert v("branch") == (ok and op == 0x63)
        assert v("jal") == (ok and op == 0x6F)
        assert v("jalr") == (ok and op == 0x67)
        assert v("uses_rs1") == (ok and op in (0x67, 0x63, 0x03, 0x23, 0x13, 0x33))
        assert v("uses_rs2") == (ok and op in (0x63, 0x23, 0x33))
        assert v("system") == (ok and op == 0x73)
