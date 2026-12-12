#!/usr/bin/env python3
"""Merge functional-coverage bins from the ISA regression, the fault campaign
and the directed software-trap run; list every unhit bin."""
import collections, json
from sim import ROOT

cov = collections.Counter()
for name in ("isa_regression.json", "fault_campaign.json", "corner.json"):
    p = ROOT / "reports" / name
    if p.exists():
        for k, v in json.loads(p.read_text())["coverage"].items():
            cov[k] += v
groups = collections.defaultdict(list)
for k, v in cov.items():
    groups[k.split(".")[0]].append((k, v))
out, th, tn = [], 0, 0
for g, items in groups.items():
    hit = sum(v > 0 for _, v in items)
    th, tn = th + hit, tn + len(items)
    out.append(f"{g:8} {hit:4}/{len(items):<4} bins hit")
out.append(f"{'total':8} {th:4}/{tn:<4} bins hit ({100 * th / tn:.1f}%)")
out.append("unhit: " + (", ".join(k for k, v in cov.items() if v == 0) or "none"))
out.append("")
out += [f"{k:40} {v}" for k, v in cov.items()]
(ROOT / "reports" / "coverage.txt").write_text("\n".join(out) + "\n")
print("\n".join(out[:out.index("")]))
