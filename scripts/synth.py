#!/usr/bin/env python3
"""Yosys synthesis + nextpnr-ecp5 place and route + static timing for each
configuration, several placement seeds. Results go to reports/synth/."""
import json, re, statistics, subprocess, sys
from multiprocessing.pool import ThreadPool
from sim import *

OUT = BUILD / "synth"
REP = ROOT / "reports" / "synth"
SYN_RTL = RTL
SEEDS = range(1, 6)
TARGET_MHZ = 25.0
CONFIGS = {                    # name: (FT, INJECT, extra yosys read flags)
    "baseline":        (0, 0, ""),
    "protected":       (1, 0, ""),
    "baseline_inject": (0, 1, ""),
    "protected_demo":  (1, 1, ""),
    "protected_nokeep": (1, 0, "-DNO_KEEP"),   # redundancy-preservation experiment
    "baseline_nokeep": (0, 0, "-DNO_KEEP"),    # fully optimised baseline
}

def yosys(name, ft, inj, flags, base):
    imem = f"{base}.imem33.hex" if ft else f"{base}.imem32.hex"
    dmem = f"{base}.dmem39.hex" if ft else f"{base}.dmem32.hex"
    json_f = OUT / f"{name}.json"
    script = "\n".join([
        f"read_verilog -sv {flags} -I{ROOT/'rtl'} " + " ".join(SYN_RTL),
        f'chparam -set FT_ENABLE {ft} -set INJECT_ENABLE {inj} -set IMEM_INIT "{imem}" -set DMEM_INIT "{dmem}" fpga_top',
        f"synth_ecp5 -top fpga_top -json {json_f}",
        "stat",
        f"write_verilog -noattr {OUT / (name + '_netlist.v')}"])
    (OUT / f"{name}.ys").write_text(script)
    sh(["yosys", "-q", "-l", OUT / f"{name}.yosys.log", "-s", OUT / f"{name}.ys"], timeout=900)
    log = (OUT / f"{name}.yosys.log").read_text()
    stat = log[log.rindex("Printing statistics."):]
    (REP / f"{name}_utilization.txt").write_text(stat[:stat.find("\n\n\n", 100) if "design hierarchy" not in stat else len(stat)])
    warnings = sorted({l.strip() for l in log.splitlines() if l.startswith("Warning:")})
    (REP / f"{name}_warnings.txt").write_text("\n".join(warnings) + "\n" if warnings else "(none)\n")
    # inference messages from the process pass, or latch cells in the result
    latches = [l for l in log.splitlines() if l.startswith("Latch inferred for signal")]
    latches += re.findall(r"^\s+(?:TRELLIS_LATCH|\$_DLATCH\S*|\$dlatch)\s+\d+", stat, re.M)
    return json_f, warnings, latches

def pnr(name, json_f, seed):
    log = OUT / f"{name}.s{seed}.pnr.log"
    rep = OUT / f"{name}.s{seed}.report.json"
    sh(["nextpnr-ecp5", "--85k", "--package", "CABGA381", "--speed", "6", "--json", json_f,
        "--lpf", ROOT / "constraints/fpga_top.lpf", "--lpf-allow-unconstrained", "--freq", TARGET_MHZ,
        "--timing-allow-fail", "--seed", seed, "--report", rep, "--log", log], timeout=900)
    return json.loads(rep.read_text()), log.read_text()

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    REP.mkdir(parents=True, exist_ok=True)
    elf = assemble(PROG / "demo.S", "synthdemo")
    elf.with_suffix(".stamp").unlink(missing_ok=True)
    base = images(elf, 1024)
    prior = REP / "summary.json"
    only = sys.argv[1:]
    summary = json.loads(prior.read_text()) if only and prior.exists() else {}
    for name, (ft, inj, flags) in CONFIGS.items():
        if only and name not in only:
            continue
        json_f, warnings, latches = yosys(name, ft, inj, flags, base)
        fmax, runs = [], []
        seeds = [1] if name == "protected_nokeep" else list(SEEDS)
        with ThreadPool(2) as pool:
            done = pool.map(lambda sd: pnr(name, json_f, sd), seeds)
        for seed, (rep, log) in zip(seeds, done):
            clk = next(iter(rep["fmax"].values()))
            fmax.append(clk["achieved"])
            runs.append((clk["achieved"], seed, rep, log))
        runs.sort(key=lambda r: r[0])
        mid = runs[len(runs) // 2]
        log = mid[3]
        start = log.rfind("Critical path report for clock")
        end = log.find("Max frequency for clock", start)
        (REP / f"{name}_critical_path.txt").write_text(f"placement seed {mid[1]} (median)\n" + log[start:end])
        util = {k: v["used"] for k, v in mid[2]["utilization"].items() if v["used"]}
        cells = {}
        stat = (REP / f"{name}_utilization.txt").read_text()
        tail = stat[stat.rfind("=== design hierarchy ==="):] if "=== design hierarchy" in stat else stat
        for m in re.finditer(r"^\s+([A-Z][A-Z0-9_]+)\s+(\d+)$", tail, re.M):
            cells[m[1]] = int(m[2])
        med = statistics.median(fmax)
        summary[name] = dict(fmax_all=sorted(fmax), fmax_median=med, fmax_min=min(fmax), fmax_max=max(fmax),
                             wns_ns_at_target=round(1000 / TARGET_MHZ - 1000 / med, 3), target_mhz=TARGET_MHZ,
                             cells=cells, pnr_util=util, latches=len(latches), warnings=len(warnings))
        print(f"{name:18} LUT4={cells.get('LUT4')} FF={cells.get('TRELLIS_FF')} DPRAM={cells.get('TRELLIS_DPR16X4', 0)} "
              f"BRAM={cells.get('DP16KD')} CCU2C={cells.get('CCU2C')} Fmax median={med:.2f} "
              f"[{min(fmax):.2f}..{max(fmax):.2f}] MHz latches={len(latches)} warnings={len(warnings)}", flush=True)
    (REP / "summary.json").write_text(json.dumps(summary, indent=1))

if __name__ == "__main__":
    main()
