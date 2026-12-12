#!/usr/bin/env python3
"""Randomised single-fault campaign on both builds (reproducible by --seed).

Each trial runs one program with one injected fault at a random cycle and
position, then classifies it against the fault-free run of the same build.
"Program output" = final data memory contents plus the exit code.

  no_effect  output correct, no protection activity (masked or never consumed)
  corrected  output correct, ECC correction or successful replay
  detected   stopped by a hardware-protection trap (parity/ECC/datapath)
  crashed    stopped by an ordinary trap (illegal, access, misaligned, ecall)
  hang       no exit within 4x the fault-free cycle count
  sdc        program finished with wrong output and nothing detected it
  detected_wrong  finished with wrong output although protection reported it
"""
import argparse, collections, json, multiprocessing as mp, random, sys
from sim import *
import randgen

TARGETS = ["rf", "dmem", "imem", "alu", "alu_chk", "br_dec", "br_tgt", "operand", "store"]
USED_REGS = [1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12]
CTX = {}

def width(target, ft):
    return {"rf": 39 if ft else 32, "dmem": 39 if ft else 32, "imem": 33 if ft else 32, "br_dec": 1}.get(target, 32)

def trial(job):
    ft, target, nbits, k, seed = job
    rng = random.Random(f"{seed}/{target}/{nbits}/{k}")   # same draw for both builds
    elf = CTX["elfs"][rng.randrange(len(CTX["elfs"]))]
    g = CTX["gold"][(ft, elf.name)]
    cyc = rng.randrange(5, g["cycles"] - 10)
    addr = 0
    if target == "rf":
        addr = rng.choice(USED_REGS)
    elif target == "dmem":
        addr = rng.randrange(0, 24)
    elif target == "imem":
        addr = rng.choice(g["code_words"])
    mask = sum(1 << b for b in rng.sample(range(width(target, ft)), nbits))
    try:
        r = run(CTX["exe"][ft], elf, ft, tag=f"c{mp.current_process().pid}", dump=True,
                injections=[(cyc, TARGETS.index(target), addr, mask, 0)], maxcycles=4 * g["cycles"],
                plus=["+allow_miscorrect"] if nbits > 2 and target in ("rf", "dmem") else [])
    except RuntimeError as e:     # assertion failure: keep what reproduces it
        return dict(ft=ft, target=target, nbits=nbits, outcome="ASSERT", prog=elf.name, cycle=cyc, addr=addr,
                    mask=mask, cov=[], message=[l for l in str(e).splitlines() if "%Error" in l][:2])
    p = r["perf"]
    mem, latent = [], 0
    for raw, graw, gdata in zip(r["mem"], g["raw"], g["data"]):
        if raw == graw:
            mem.append(gdata)
        elif ft:
            data, _, ded, _ = ecc_ref.decode(raw)
            latent += ded
            mem.append(gdata if ded else data)   # a DED word would trap when read
        else:
            mem.append(raw)
    detected = p["ded"] + p["iparity"] + p["dp_mismatch"] > 0
    output_ok = r["done"] and r["tohost"] == 0x5555 and mem == g["data"]
    if r["halted"]:
        outcome = "detected" if r["mcause"] in (1, 2, 3, 4) and ft else "crashed"
    elif r["timeout"]:
        outcome = "hang"
    elif output_ok:
        outcome = "corrected" if (p["sec"] + p["rec_ok"]) else "no_effect"
    else:
        outcome = "detected_wrong" if (detected or p["sec"]) else "sdc"
    return dict(ft=ft, target=target, nbits=nbits, outcome=outcome, sec=p["sec"], ded=p["ded"],
                iparity=p["iparity"], mismatch=p["dp_mismatch"], rec_ok=p["rec_ok"], rec_fail=p["rec_fail"],
                lat=p["lat_total"], latent=latent, k=k, prog=elf.name, cycle=cyc, addr=addr, mask=mask,
                cov=r["cov"] if ft else [])

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--trials", type=int, default=250, help="per (build, target, bit count)")
    ap.add_argument("--seed", type=int, default=2026)
    ap.add_argument("--programs", type=int, default=12)
    a = ap.parse_args()
    CTX["exe"] = {ft: build(ft) for ft in (0, 1)}
    (BUILD / "campaign").mkdir(parents=True, exist_ok=True)
    CTX["elfs"], CTX["gold"] = [], {}
    for s in range(1, a.programs + 1):
        f = BUILD / "campaign" / f"camp{s}.S"
        f.write_text(randgen.program(5000 + s, length=200, window=64))
        elf = assemble(f, f"camp{s}")
        CTX["elfs"].append(elf)
        for ft in (0, 1):
            r = run(CTX["exe"][ft], elf, ft, trace=True, dump=True)
            assert r["done"] and r["tohost"] == 0x5555
            CTX["gold"][(ft, elf.name)] = dict(
                cycles=r["perf"]["cycles"], raw=r["mem"],
                data=[ecc_ref.decode(w)[0] for w in r["mem"]] if ft else r["mem"],
                code_words=sorted({(t[0] - 0x80000000) // 4 for t in r["trace"]}))
    jobs = [(ft, t, n, k, a.seed) for ft in (0, 1) for t in TARGETS for n in (1, 2, 3)
            if not (t == "br_dec" and n > 1) for k in range(a.trials)]
    with mp.get_context("fork").Pool(2) as pool:
        res = pool.map(trial, jobs, chunksize=8)
    cov = collections.Counter()
    table = collections.defaultdict(collections.Counter)
    for r in res:
        for name, n in r.pop("cov"):
            cov[name] += int(n)
        table[f"{r['ft']}/{r['target']}/{r['nbits']}"][r["outcome"]] += 1
    (ROOT / "reports" / "fault_campaign.json").write_text(json.dumps(
        dict(seed=a.seed, trials=a.trials, runs=len(res), table=table, coverage=cov, results=res), default=str))
    cols = ["no_effect", "corrected", "detected", "crashed", "hang", "sdc", "detected_wrong"]
    broken = [r for r in res if r["outcome"] == "ASSERT"]
    lines = [f"seed={a.seed} trials_per_cell={a.trials} runs={len(res)}",
             f"{'build':9}{'target':9}{'bits':5}" + "".join(f"{c:>15}" for c in cols)]
    for key in sorted(table, key=lambda k: (k.split('/')[0], TARGETS.index(k.split('/')[1]), k)):
        ft, t, n = key.split("/")
        lines.append(f"{'FT' if ft == '1' else 'baseline':9}{t:9}{n:5}" + "".join(f"{table[key][c]:>15}" for c in cols))
    (ROOT / "reports" / "fault_campaign.txt").write_text("\n".join(lines) + "\n")
    print("\n".join(lines))
    print(f"assertion failures: {len(broken)}")
    for r in broken[:8]:
        print(r["target"], r["nbits"], r["prog"], "ft", r["ft"], "cycle", r["cycle"], "addr", r["addr"],
              "bits", [i for i in range(39) if r["mask"] >> i & 1], r["message"][:1])
    return 1 if broken else 0

if __name__ == "__main__":
    sys.exit(main())
