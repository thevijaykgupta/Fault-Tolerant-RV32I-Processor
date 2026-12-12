#!/usr/bin/env python3
"""Instruction-level and pipeline regression: official riscv-tests, the
directed hazard program and random programs, on both builds, each compared
with QEMU. Assertions and the ECC shadow checker are active."""
import argparse, json, sys, collections
from sim import *
import randgen

ISA = ("simple add addi and andi auipc beq bge bgeu blt bltu bne jal jalr lb lbu ld_st lh lhu lui lw or ori "
       "sb sh sll slli slt slti sltiu sltu sra srai srl srli st_ld sub sw xor xori").split()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=300)
    a = ap.parse_args()
    exes = {ft: build(ft) for ft in (0, 1)}
    progs = [(t, TESTS / f"isa/rv32ui/{t}.S", [TESTS / "isa/rv32ui"]) for t in ISA]
    progs.append(("hazards", PROG / "hazards.S", []))
    (BUILD / "rand").mkdir(parents=True, exist_ok=True)
    for s in range(1, a.seeds + 1):
        f = BUILD / "rand" / f"rand{s}.S"
        f.write_text(randgen.program(s))
        progs.append((f"rand{s}", f, []))
    cov = collections.Counter()
    fails, rows, total_insn = [], [], {0: 0, 1: 0}
    for name, src, inc in progs:
        elf = assemble(src, name, inc)
        ref = qemu_trace(elf)
        res = {}
        for ft in (0, 1):
            r = run(exes[ft], elf, ft, trace=True, dump=True)
            why = compare(r["trace"], ref)
            quiet = all(r["perf"][k] == 0 for k in ("sec", "ded", "iparity", "dp_mismatch", "rec_ok", "rec_fail"))
            if not (r["done"] and r["tohost"] == 0x5555 and why is None and quiet):
                fails.append((name, ft, r["tohost"], why, quiet))
            if r["perf"]["instret"] != len(r["trace"]):
                fails.append((name, ft, "instret counter disagrees with trace"))
            res[ft] = r
            total_insn[ft] += len(r["trace"])
            if ft == 1:
                for k, v in r["cov"]:
                    cov[k] += int(v)
        decoded = [ecc_ref.decode(w)[0] for w in res[1]["mem"]]
        if decoded != res[0]["mem"]:
            fails.append((name, "final data memory differs between builds"))
        rows.append(dict(name=name, **{f"{k}_{ft}": res[ft]["perf"][k]
                                       for ft in (0, 1) for k in ("cycles", "instret", "stalls", "flushes")}))
    out = dict(programs=len(progs), random_seeds=a.seeds, instructions=total_insn, failures=fails, rows=rows, coverage=cov)
    (ROOT / "reports" / "isa_regression.json").write_text(json.dumps(out, indent=1, default=str))
    for f in fails[:20]:
        print("FAIL", f)
    print(f"{len(progs)} programs x 2 builds, {total_insn} instructions retired and checked, {len(fails)} failures")
    return 1 if fails else 0

if __name__ == "__main__":
    sys.exit(main())
