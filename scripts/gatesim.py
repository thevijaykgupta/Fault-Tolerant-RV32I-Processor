#!/usr/bin/env python3
"""Synthesize riscv_top to an iCE40 netlist (Yosys has simulation models for
iCE40 block RAM; it has none for ECP5 block RAM), simulate it with Icarus and
require the same retirement trace and status as the RTL, with and without
injected faults. Zero-delay: this checks synthesis function, not timing."""
import json, sys
from sim import *

OUT = BUILD / "gate"
CELLS = "/usr/share/yosys/ice40/cells_sim.v"
RF, DMEM, IMEM, ALU, ALU_CHK, BR_DEC = range(6)

def synth_and_compile(ft, elf, name):
    base = f"{elf.with_suffix('')}"
    elf.with_suffix(".stamp").unlink(missing_ok=True)
    images(elf, 1024)
    imem = f"{base}.imem33.hex" if ft else f"{base}.imem32.hex"
    dmem = f"{base}.dmem39.hex" if ft else f"{base}.dmem32.hex"
    v = OUT / f"{name}_ft{ft}.v"
    script = "\n".join([
        f"read_verilog -sv -I{ROOT/'rtl'} " + " ".join(p for p in RTL if "fpga_top" not in p),
        f'chparam -set FT_ENABLE {ft} -set INJECT_ENABLE 1 -set IMEM_DEPTH 1024 -set DMEM_DEPTH 1024 '
        f'-set IMEM_INIT "{imem}" -set DMEM_INIT "{dmem}" riscv_top',
        "synth_ice40 -top riscv_top", f"write_verilog {v}", "stat"])
    (OUT / f"{name}_ft{ft}.ys").write_text(script)
    sh(["yosys", "-q", "-l", OUT / f"{name}_ft{ft}.log", "-s", OUT / f"{name}_ft{ft}.ys"], timeout=900)
    vvp = OUT / f"{name}_ft{ft}.vvp"
    sh(["iverilog", "-g2012", "-DNO_ICE40_DEFAULT_ASSIGNMENTS", "-s", "tb_gate", "-o", vvp, CELLS, v,
        ROOT / "verification/testbench/tb_gate.sv"])
    return vvp

def gate_run(vvp, tag, inj=None, handler=None):
    trace = OUT / f"{tag}.trace"
    args = ["vvp", "-n", vvp, f"+trace={trace}"]
    if inj:
        c, t, a, m, s = inj
        args += [f"+icyc={c}", f"+itgt={t}", f"+iaddr={a:x}", f"+imask={m:x}", f"+sticky={s}"]
    if handler is not None:
        args += ["+handler_en", f"+handler_pc={handler:08x}"]
    line = next(l for l in sh(args, timeout=900).splitlines() if l.startswith("GATE"))
    kv = dict(f.split("=", 1) for f in line.split()[1:])
    t = [(int(a, 16), int(b), int(c), int(d, 16)) for a, b, c, d in (l.split() for l in open(trace))]
    return kv, t

def same(kv, trace, r):
    keys = ("done", "halted", "tohost", "mcause", "machine_check")
    problems = [f"{k}: gate {kv[k]} rtl {r[k]}" for k in keys if int(kv[k]) != r[k]]
    if int(kv["mepc"], 16) != r["mepc"] or int(kv["gpio"], 16) != r["gpio"]:
        problems.append("mepc/gpio differ")
    perf = list(map(int, kv["perf"].rstrip(",").split(",")))
    if perf != list(r["perf"].values()):
        problems.append(f"counters differ: gate {perf} rtl {list(r['perf'].values())}")
    rtl = [(pc, we, rd if we else 0, v if we else 0) for pc, we, rd, v in r["trace"]]
    if trace != rtl:
        problems.append(f"trace differs ({len(trace)} vs {len(rtl)} retirements)")
    return problems

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    exe = {ft: build(ft) for ft in (0, 1)}
    progs = [("hazards", PROG / "hazards.S", []), ("victim", PROG / "victim.S", [])]
    progs += [(t, TESTS / f"isa/rv32ui/{t}.S", [TESTS / "isa/rv32ui"]) for t in ("add", "sra", "sb", "sh", "lb", "bge", "jalr")]
    rows, bad = [], 0
    for name, src, inc in progs:
        elf = assemble(src, f"gate_{name}", inc)
        vvp = synth_and_compile(1, elf, name)
        elf.with_suffix(".stamp").unlink()
        cases = [("fault-free", None, False)]
        if name == "victim":
            vi = (symbol(elf, "victim_insn") - 0x80000000) // 4
            cases += [("RF single", (100, RF, 9, 8, 0), False), ("RF double", (100, RF, 9, 0x18, 0), False),
                      ("DMEM single", (100, DMEM, 0, 0x20, 0), False), ("DMEM double", (100, DMEM, 0, 0x60, 0), False),
                      ("DMEM double, handler", (100, DMEM, 0, 0x60, 0), True),
                      ("IMEM single", (100, IMEM, vi, 0x80, 0), False), ("ALU transient", (415, ALU, 0, 16, 0), False),
                      ("redundant ALU transient", (415, ALU_CHK, 0, 16, 0), False),
                      ("ALU permanent", (100, ALU, 0, 16, 1), False), ("branch decision", (100, BR_DEC, 0, 1, 0), False)]
        for label, inj, handler in cases:
            r = run(exe[1], elf, 1, tag="gl", trace=True, injections=[inj] if inj else None,
                    handler=symbol(elf, "handler") if handler else None, maxcycles=3000)
            kv, t = gate_run(vvp, "t", inj, symbol(elf, "handler") if handler else None)
            p = same(kv, t, r)
            bad += bool(p)
            rows.append(f"{'PASS' if not p else 'FAIL'}  protected  {name:8} {label:26} retired={len(t)} "
                        f"mcause={kv['mcause']} sec={r['perf']['sec']} ded={r['perf']['ded']} "
                        f"ipar={r['perf']['iparity']} mismatch={r['perf']['dp_mismatch']} {'; '.join(p)}")
            print(rows[-1], flush=True)
    elf = assemble(PROG / "hazards.S", "gate_hz0")
    vvp = synth_and_compile(0, elf, "hazards")
    elf.with_suffix(".stamp").unlink()
    r = run(exe[0], elf, 0, tag="gl", trace=True)
    kv, t = gate_run(vvp, "t0")
    p = same(kv, t, r)
    bad += bool(p)
    rows.append(f"{'PASS' if not p else 'FAIL'}  baseline   hazards  fault-free                 retired={len(t)} {'; '.join(p)}")
    print(rows[-1])
    (ROOT / "reports" / "gate_sim.txt").write_text("\n".join(rows) + f"\n{len(rows) - bad}/{len(rows)} gate-level cases match RTL\n")
    print(f"{len(rows) - bad}/{len(rows)} gate-level cases match RTL")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
