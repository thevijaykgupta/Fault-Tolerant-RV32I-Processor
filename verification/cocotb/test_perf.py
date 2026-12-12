import random, cocotb
from common import *

BITS = "cycle_en retire stall flush branch taken ded iparity dp_mismatch rec_ok rec_fail".split()
SEL = {"cycle_en": 0, "retire": 1, "stall": 2, "flush": 3, "branch": 4, "taken": 5, "sec_count": 7, "ded": 8,
       "iparity": 9, "dp_mismatch": 10, "rec_ok": 11, "rec_fail": 12}

@cocotb.test()
async def counts_and_latency(dut):
    await start_clock(dut)
    zero(dut, *BITS, "sec_count", "rec_latency", "sel")
    dut.rst_n.value = 0
    await tick(dut)
    dut.rst_n.value = 1
    rng, exp = random.Random(19), {n: 0 for n in SEL}
    tot = last = mx = 0
    for _ in range(800):
        for n in BITS:
            x = rng.getrandbits(1)
            getattr(dut, n).value = x
            exp[n] += x
        s, lat = rng.randrange(4), rng.randrange(1, 100)
        dut.sec_count.value, dut.rec_latency.value = s, lat
        exp["sec_count"] += s
        await settle()
        if int(dut.rec_ok.value):
            tot, last, mx = tot + lat, lat, max(mx, lat)
        await tick(dut)
    zero(dut, *BITS, "sec_count")
    await tick(dut)      # events are registered before they are counted
    async def rd(i):
        dut.sel.value = i
        await settle()
        return int(dut.data.value)
    for n, i in SEL.items():
        assert await rd(i) == exp[n], n
    assert [await rd(13), await rd(14), await rd(15), await rd(6)] == [tot, last, mx, 0]
