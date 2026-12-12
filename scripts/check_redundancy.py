#!/usr/bin/env python3
"""Show that the duplicated datapath survives synthesis with the keep
attributes and is optimised away without them."""
import re
from sim import *

def main():
    out = BUILD / "redund"
    out.mkdir(parents=True, exist_ok=True)
    lines, ok = [], True
    src = " ".join(str(ROOT / p) for p in ("rtl/core/alu.sv", "rtl/core/branch_unit.sv",
                   "rtl/protection/datapath_checker.sv", "verification/testbench/redundancy_wrap.sv"))
    for label, flag in (("with keep attributes", ""), ("without (-DNO_KEEP)", "-DNO_KEEP")):
        v = out / ("nokeep.v" if flag else "keep.v")
        sh(["yosys", "-q", "-l", v.with_suffix(".log"), "-p",
            f"read_verilog -sv {flag} -I{ROOT/'rtl'} {src}; synth_ecp5 -top redundancy_wrap; "
            f"write_verilog -noattr {v}; tee -a {v.with_suffix('.log')} stat"])
        net, log = v.read_text(), v.with_suffix(".log").read_text()
        dead = bool(re.search(r"assign mismatch = 1'h0;", net))
        total = log[log.rindex("Printing statistics."):]
        lut = int(re.findall(r"^\s+LUT4\s+(\d+)", total, re.M)[-1])
        insts = re.findall(r"^\s+(alu|branch_unit)\s+(\d+)", total, re.M)
        lines.append(f"{label:24} LUT4={lut:5}  comparator_constant_zero={dead}  kept_instances={dict(insts)}")
        ok &= dead == bool(flag)
    lines.append("RESULT: " + ("redundancy preserved only with the attributes, as intended" if ok else "UNEXPECTED"))
    (ROOT / "reports" / "redundancy_check.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 0 if ok else 1

if __name__ == "__main__":
    raise SystemExit(main())
