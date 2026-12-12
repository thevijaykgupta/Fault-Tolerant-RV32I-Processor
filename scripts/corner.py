#!/usr/bin/env python3
"""Permanent (stuck) datapath faults, which end in a datapath trap."""
import collections, json, random
from sim import *
import randgen

def main():
    exe, cov, out = build(1), collections.Counter(), collections.Counter()
    (BUILD / "corner").mkdir(parents=True, exist_ok=True)
    rng = random.Random(7)
    for i in range(200):
        f = BUILD / "corner" / f"c{i % 4}.S"
        f.write_text(randgen.program(9000 + i % 4))
        elf = assemble(f, f"corner{i % 4}")
        tgt = rng.choice([3, 4])
        r = run(exe, elf, 1, tag="k", injections=[(rng.randrange(10, 200), tgt, 0, 1 << rng.randrange(32), 1)])
        for k, v in r["cov"]:
            cov[k] += int(v)
        ok = r["halted"] and r["mcause"] == 4 and r["machine_check"] and r["perf"]["rec_fail"] == 1
        out["halted_with_datapath_trap" if ok else "other"] += 1
    (ROOT / "reports" / "corner.json").write_text(json.dumps(dict(outcomes=out, coverage=cov)))
    print("permanent ALU faults:", dict(out))
    return 0 if out["other"] == 0 else 1

if __name__ == "__main__":
    raise SystemExit(main())
