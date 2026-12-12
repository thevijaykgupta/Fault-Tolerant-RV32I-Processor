"""Directed fault, recovery and side-effect tests on the full processor."""
import pathlib, sys, pytest
ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from sim import *
import randgen

RF, DMEM, IMEM, ALU, ALU_CHK, BR_DEC, BR_TGT, OPERAND, STORE = range(9)
T = 100                      # injection cycle: inside victim.S's delay loop
BUF = 0                      # data-word index of buf[0]
CAUSE = dict(iparity=1, reg_ded=2, mem_ded=3, datapath=4)

@pytest.fixture(scope="module")
def env():
    elf = assemble(PROG / "victim.S", "victim")
    sym = {n: symbol(elf, n) for n in ("use_reg", "use_mem", "use_sub", "victim_insn", "use_alu", "use_br",
                                       "wrong_path", "handler", "delay")}
    return dict(exe={0: build(0), 1: build(1)}, elf=elf, sym=sym)

def go(env, inj=(), ft=1, handler=False, tag="d", **kw):
    return run(env["exe"][ft], env["elf"], ft, tag=tag, dump=True, injections=list(inj),
               handler=env["sym"]["handler"] if handler else None, maxcycles=3000, **kw)

def idx(env, name):
    return (env["sym"][name] - 0x80000000) // 4

def reg(r, n):
    return ecc_ref.decode(r["regs"][n])[0]

def passed(r):
    return r["done"] == 1 and r["tohost"] == 0x5555

def test_fault_free(env):
    r = go(env)
    assert passed(r) and r["mmio_stores"] == 2 and r["gpio"] == 0xDD339BDA
    assert all(r["perf"][k] == 0 for k in ("sec", "ded", "iparity", "dp_mismatch", "rec_ok", "rec_fail"))

@pytest.mark.parametrize("bit", range(39))
def test_register_single_bit_corrected(env, bit):
    r = go(env, [(T, RF, 9, 1 << bit, 0)])
    assert passed(r) and r["perf"]["sec"] == 1 and r["perf"]["ded"] == 0 and r["machine_check"] == 0

@pytest.mark.parametrize("bit", range(39))
def test_memory_single_bit_corrected(env, bit):
    r = go(env, [(T, DMEM, BUF, 1 << bit, 0)])
    assert passed(r) and r["perf"]["sec"] == 1 and r["perf"]["ded"] == 0

def test_single_bit_in_subword_store_target_corrected_and_rewritten(env):
    r = go(env, [(T, DMEM, BUF + 1, 1 << 20, 0)])
    assert passed(r) and r["perf"]["sec"] >= 1
    assert r["mem"][1] == ecc_ref.encode(0xA5A5A500)      # stored word is clean again

@pytest.mark.parametrize("handler", [False, True])
def test_register_double_bit(env, handler):
    r = go(env, [(T, RF, 9, (1 << 3) | (1 << 17), 0)], handler=handler)
    assert r["perf"]["ded"] == 1 and r["mcause"] == CAUSE["reg_ded"] and r["machine_check"]
    assert r["mepc"] == env["sym"]["use_reg"] and reg(r, 10) == 0x111      # nothing committed
    if handler:
        assert r["done"] and r["tohost"] == 0x7002 and r["perf"]["rec_ok"] == 1
    else:
        assert r["halted"] and r["perf"]["rec_fail"] == 1 and r["mmio_stores"] == 0

@pytest.mark.parametrize("handler", [False, True])
def test_memory_double_bit_load(env, handler):
    r = go(env, [(T, DMEM, BUF, (1 << 5) | (1 << 30), 0)], handler=handler)
    assert r["mcause"] == CAUSE["mem_ded"] and r["mepc"] == env["sym"]["use_mem"] and r["machine_check"]
    assert reg(r, 11) == 0x222 and reg(r, 10) == 0x1234ABCD               # older instruction did commit
    assert (r["done"] and r["tohost"] == 0x7003) if handler else r["halted"]

def test_memory_double_bit_subword_store_does_not_write(env):
    mask = (1 << 9) | (1 << 21)
    r = go(env, [(T, DMEM, BUF + 1, mask, 0)])
    assert r["halted"] and r["mcause"] == CAUSE["mem_ded"] and r["mepc"] == env["sym"]["use_sub"]
    assert r["mem"][1] == ecc_ref.encode(0xA5A5A5A5) ^ mask and r["stores"] == 0

@pytest.mark.parametrize("bit", range(33))
def test_instruction_parity(env, bit):
    r = go(env, [(T, IMEM, idx(env, "victim_insn"), 1 << bit, 0)])
    assert r["halted"] and r["mcause"] == CAUSE["iparity"] and r["perf"]["iparity"] == 1
    assert r["mepc"] == env["sym"]["victim_insn"] and reg(r, 12) == 0x333 and r["mmio_stores"] == 0

def test_instruction_parity_with_handler(env):
    r = go(env, [(T, IMEM, idx(env, "victim_insn"), 1 << 7, 0)], handler=True)
    assert r["done"] and r["tohost"] == 0x7001 and r["perf"]["rec_ok"] == 1

def test_corrupt_wrong_path_instruction_is_harmless(env):
    r = go(env, [(T, IMEM, idx(env, "wrong_path"), 1 << 8, 0)])
    assert passed(r) and r["perf"]["iparity"] == 0

def test_even_parity_misses_double_bit_instruction_fault(env):
    """Documented limitation: two flips keep parity even."""
    r = go(env, [(T, IMEM, idx(env, "victim_insn"), (1 << 20) | (1 << 21), 0)])
    assert r["perf"]["iparity"] == 0 and not passed(r)

@pytest.mark.parametrize("target,mask", [(ALU, 1), (ALU, 0x80000000), (ALU, 0xF0F0), (ALU_CHK, 4),
                                          (BR_DEC, 1), (BR_TGT, 8), (BR_TGT, 0x300)])
def test_transient_datapath_fault_replays_at_every_cycle(env, target, mask):
    """Sweep the injection cycle over the whole consume window: the result and
    the externally visible writes must be identical to the fault-free run."""
    gold = go(env)
    seen = 0
    end = gold["perf"]["cycles"]
    for c in range(end - 70, end):          # the whole state-consuming code
        r = go(env, [(c, target, 0, mask, 0)], tag="sw")
        assert passed(r), (c, r["tohost"], r["mcause"])
        assert (r["stores"], r["mmio_stores"], r["gpio"], r["mem"]) == \
               (gold["stores"], gold["mmio_stores"], gold["gpio"], gold["mem"]), c
        assert r["perf"]["instret"] == gold["perf"]["instret"]
        if r["perf"]["dp_mismatch"]:
            seen += 1
            assert r["perf"]["dp_mismatch"] == 1 and r["perf"]["rec_ok"] == 1 and r["perf"]["rec_fail"] == 0
            assert r["perf"]["lat_last"] == 3, r["perf"]
    assert seen > 30, seen

@pytest.mark.parametrize("handler", [False, True])
def test_permanent_datapath_fault_exhausts_replay_and_halts(env, handler):
    r = go(env, [(T, ALU, 0, 2, 1)], handler=handler)
    assert r["halted"] and r["machine_check"] and r["perf"]["dp_mismatch"] >= 4 and r["perf"]["rec_fail"] == 1
    assert r["mcause"] == CAUSE["datapath"] and r["mmio_stores"] == 0

def test_baseline_alu_fault_causes_silent_corruption(env):
    """Many single-cycle ALU faults: some are masked, some corrupt the result."""
    end = go(env, ft=0, tag="b")["perf"]["cycles"]
    bad = [c for c in range(end - 60, end)
           if not passed(go(env, [(c, ALU, 0, 1 << 4, 0)], ft=0, tag="b"))]
    assert bad

def test_baseline_silently_corrupts(env):
    """The same faults on the unprotected core: wrong results, no detection."""
    for inj in ([(T, RF, 9, 1 << 3, 0)], [(T, DMEM, BUF, 1 << 5, 0)], [(T, IMEM, idx(env, "victim_insn"), 1 << 20, 0)]):
        r = go(env, inj, ft=0)
        assert not passed(r), inj
        assert r["machine_check"] == 0 and r["perf"]["iparity"] == 0

def test_common_mode_faults_are_not_covered(env):
    """Documented limitation: operand and store-data faults reach both ALUs."""
    for tgt in (OPERAND, STORE):
        r = go(env, [(T, tgt, 0, 1, 0)])
        assert r["perf"]["dp_mismatch"] == 0

def test_loader_generates_parity(env):
    r = go(env, loader=True, tag="ld")
    assert passed(r) and r["perf"]["iparity"] == 0

@pytest.mark.parametrize("seed", range(1, 13))
def test_replay_never_duplicates_stores_random(env, seed):
    """Many transient datapath faults at random times into random programs."""
    import random
    f = BUILD / "rand" / f"replay{seed}.S"
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(randgen.program(1000 + seed))
    elf = assemble(f, f"replay{seed}")
    gold = run(env["exe"][1], elf, 1, tag="g", dump=True, trace=True)
    rng = random.Random(seed)
    cycles = sorted(rng.sample(range(5, gold["perf"]["cycles"] - 20, 12), 15))
    inj = [(c, rng.choice([ALU, ALU_CHK, BR_DEC, BR_TGT]), 0, 1 << rng.randrange(2, 12), 0) for c in cycles]
    r = run(env["exe"][1], elf, 1, tag="f", dump=True, trace=True, injections=inj)
    assert passed(r) and r["trace"] == gold["trace"]
    assert r["mem"] == gold["mem"] and r["stores"] == gold["stores"]
    # a second fault can hit the instruction being replayed: that is one recovery
    # episode with two mismatches, so count 3 cycles per mismatch
    q = r["perf"]
    assert 0 < q["rec_ok"] <= q["dp_mismatch"] and q["rec_fail"] == 0
    assert q["lat_total"] == 3 * q["dp_mismatch"]
