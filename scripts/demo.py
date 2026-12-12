#!/usr/bin/env python3
"""Run every demonstration scenario on fpga_top in simulation and check it."""
from sim import *

def main():
    elf = assemble(PROG / "demo.S", "demo")
    assert symbol(elf, "loop") == 0x80000100 and symbol(elf, "handler") == 0x80000200
    elf.with_suffix(".stamp").unlink(missing_ok=True)
    base = images(elf, 1024)
    out = BUILD / "demo"
    out.mkdir(parents=True, exist_ok=True)
    sh(["iverilog", "-g2012", f"-I{ROOT/'rtl'}", f'-DIMEM="{base}.imem33.hex"', f'-DDMEM="{base}.dmem39.hex"',
        "-s", "tb_fpga", "-o", out / "demo.vvp", *RTL, ROOT / "verification/testbench/tb_fpga.sv"])
    names = {0: "normal execution", 1: "register single-bit", 2: "memory single-bit", 3: "memory double-bit",
             4: "instruction parity", 5: "ALU transient", 6: "ALU permanent", 7: "register double-bit"}
    # (scenario, handler, expected status bits, expected mcause)
    expect = [(0, 0, "00000000", 0), (1, 0, "00001000", 0), (2, 0, "00001000", 0), (3, 0, "00010110", 3),
              (4, 0, "00100110", 1), (5, 0, "11000000", 0), (6, 0, "01000110", 4), (7, 0, "00010110", 2),
              (3, 1, "10010100", 3), (4, 1, "10100000", 1)]
    lines, bad = [], 0
    for s, h, status, cause in expect:
        line = next(l for l in sh(["vvp", "-n", out / "demo.vvp", f"+scenario={s}", f"+handler={h}"]).splitlines()
                    if l.startswith("DEMO"))
        kv = dict(f.split("=") for f in line.split()[1:])
        ok = kv["status"] == status and int(kv["mcause"]) == cause
        bad += not ok
        lines.append(f"{'PASS' if ok else 'FAIL'}  {names[s]:22} {line[5:]}")
    (ROOT / "reports" / "demo.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 1 if bad else 0

if __name__ == "__main__":
    raise SystemExit(main())
