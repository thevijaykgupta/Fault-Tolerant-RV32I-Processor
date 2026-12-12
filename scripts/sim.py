#!/usr/bin/env python3
"""Build and run helpers: assemble (LLVM), make memory images, run the
Verilator model, run QEMU as the reference, and compare retirement traces."""
import os, pathlib, re, subprocess, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
import ecc_ref

BUILD = ROOT / "build"
PROG = ROOT / "verification" / "test_programs"
TESTS = pathlib.Path(os.environ.get("RISCV_TESTS", ROOT.parent / "third_party" / "riscv-tests"))
DEPTH = 4096
RTL = sorted(str(p) for p in (ROOT / "rtl").rglob("*.sv"))

def sh(cmd, **kw):
    p = subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kw)
    if p.returncode:
        raise RuntimeError(f"{' '.join(map(str, cmd))}\n{p.stdout[-4000:]}\n{p.stderr[-4000:]}")
    return p.stdout

def build(ft, checks=True, tag=""):
    out = BUILD / f"vl_ft{ft}{'_chk' if checks else ''}{tag}"
    exe = out / "Vtb_top"
    src = RTL + [str(ROOT / "verification/testbench/tb_top.sv")]
    extra = []
    if checks:
        extra = ["+define+WITH_CHECKS", "--assert"]
        src += [str(ROOT / "verification/assertions/riscv_sva.sv"),
                str(ROOT / "verification/coverage/riscv_coverage.sv")]
    deps = src + [str(ROOT / "rtl/rv_defs.svh")]
    if exe.exists() and exe.stat().st_mtime > max(os.path.getmtime(f) for f in deps):
        return exe
    sh(["verilator", "--binary", "--timing", "-j", "2", *(["+define+TB_FT"] if ft else []), f"-I{ROOT/'rtl'}", "--top-module", "tb_top",
        "-Wno-fatal", "-Wno-WIDTH", "-Wno-DECLFILENAME", "-Wno-TIMESCALEMOD", "--Mdir", out, *extra, *src])
    return exe

def assemble(src, name, includes=()):
    out = BUILD / "prog"
    out.mkdir(parents=True, exist_ok=True)
    obj, elf = out / f"{name}.o", out / f"{name}.elf"
    inc = [f"-I{i}" for i in (PROG, TESTS / "isa/macros/scalar", *includes)]
    sh(["clang", "--target=riscv32", "-march=rv32i", "-mabi=ilp32", "-mno-relax", "-c", *inc, src, "-o", obj])
    sh(["ld.lld", "-T", PROG / "link.ld", obj, "-o", elf])
    return elf

def words_of(elf, section):
    tmp = elf.with_suffix(section + ".bin")
    sh(["llvm-objcopy", "-O", "binary", f"--only-section={section}", elf, tmp])
    b = tmp.read_bytes() if tmp.exists() else b""
    b += b"\0" * (-len(b) % 4)
    w = [int.from_bytes(b[i:i + 4], "little") for i in range(0, len(b), 4)]
    assert len(w) <= DEPTH, f"{elf}: {section} too large"
    return w

def images(elf, depth=DEPTH):
    """Memory images for both builds. Unused code words are NOPs."""
    base = str(elf.with_suffix(""))
    stamp = pathlib.Path(base + ".stamp")
    if stamp.exists() and stamp.stat().st_mtime_ns > elf.stat().st_mtime_ns:
        return base
    text, data = words_of(elf, ".text"), words_of(elf, ".data")
    text += [0x13] * (depth - len(text))
    data += [0] * (depth - len(data))
    parity = lambda w: bin(w).count("1") & 1
    def wr(path, vals, digits):
        pathlib.Path(path).write_text("".join(f"{v:0{digits}x}\n" for v in vals))
    wr(base + ".imem32.hex", text, 8)
    wr(base + ".imem33.hex", [w | (parity(w) << 32) for w in text], 9)
    wr(base + ".dmem39.hex", [ecc_ref.encode(w) for w in data], 10)
    for lane in range(4):
        wr(base + f".dmem32.hex.b{lane}", [(w >> (8 * lane)) & 255 for w in data], 2)
    stamp.touch()
    return base

def symbol(elf, name):
    for line in sh(["llvm-nm", elf]).splitlines():
        f = line.split()
        if f[-1] == name:
            return int(f[0], 16)
    raise KeyError(name)

def run(exe, elf, ft, tag="", trace=False, dump=False, injections=None, handler=None,
        maxcycles=200000, loader=False, plus=()):
    base = images(elf)
    run_base = f"{base}.ft{ft}{tag}"
    args = [exe, f"+imem={base}.imem32.hex" if (loader or not ft) else f"+imem={base}.imem33.hex",
            f"+dmem={base}.dmem39.hex" if ft else f"+dmem={base}.dmem32.hex", f"+maxcycles={maxcycles}"]
    if loader:
        args.append("+loader")
    if trace:
        args.append(f"+trace={run_base}.trace")
    if dump:
        args.append(f"+dump={run_base}.dump")
    if handler is not None:
        args += ["+handler_en", f"+handler_pc={handler:08x}"]
    if injections:
        p = pathlib.Path(run_base + ".inj")
        p.write_text("".join(f"{c} {t} {a:x} {m:x} {s}\n" for c, t, a, m, s in sorted(injections)))
        args.append(f"+inj={p}")
    out = sh(args + list(plus), timeout=300)
    if "%Error" in out or "Assertion failed" in out:
        raise RuntimeError(out[-3000:])
    line = next(l for l in out.splitlines() if l.startswith("RESULT"))
    kv = dict(f.split("=", 1) for f in line.split()[1:])
    r = {k: int(v, 16) if k in ("mepc", "gpio") else int(v) for k, v in kv.items() if k != "perf"}
    names = ("cycles instret stalls flushes branches taken mispredicts sec ded iparity dp_mismatch "
             "rec_ok rec_fail lat_total lat_last lat_max").split()
    r["perf"] = dict(zip(names, map(int, kv["perf"].rstrip(",").split(","))))
    r["cov"] = [l.split()[1:] for l in out.splitlines() if l.startswith("COV ")]
    if trace:
        r["trace"] = [(int(a, 16), int(b), int(c), int(d, 16))
                      for a, b, c, d in (l.split() for l in open(run_base + ".trace"))]
    if dump:
        regs, mem = [0] * 32, []
        for l in open(run_base + ".dump"):
            k, i, v = l.split()
            if k == "r":
                regs[int(i)] = int(v, 16)
            else:
                mem.append(int(v, 16))
        r["regs"], r["mem"] = regs, mem
    return r

def qemu_trace(elf, limit_s=60):
    """Retired instructions from QEMU: list of (pc, {reg: new_value})."""
    log = elf.with_suffix(".qemu.log")
    sh(["qemu-system-riscv32", "-M", "virt", "-bios", "none", "-display", "none", "-serial", "none",
        "-monitor", "none", "-kernel", elf, "-accel", "tcg,one-insn-per-tb=on", "-d", "cpu,nochain", "-D", log],
       timeout=limit_s)
    states, pc, regs = [], None, []
    for line in open(log):
        s = line.split()
        if not s:
            continue
        if s[0] == "pc":
            if pc is not None:
                states.append((pc, regs))
            pc, regs = int(s[1], 16), []
        elif s[0].startswith("x") and "/" in s[0]:
            regs += [int(v, 16) for v in s[1::2]]
    states.append((pc, regs))
    log.unlink()
    states = [s for s in states if s[0] >= 0x80000000]
    return [(a[0], {i: b[1][i] for i in range(32) if a[1][i] != b[1][i]}, b[1]) for a, b in zip(states, states[1:])]

def compare(dut, ref):
    """Lock-step check of every instruction the DUT retired. The last one is the
    TOHOST store; QEMU's shutdown is asynchronous, so after that point it may
    only be spinning in a self-loop with no register changes."""
    if len(ref) < len(dut) - 1:
        return f"retired {len(dut)} instructions, reference only {len(ref)}"
    for n, ((pc, we, rd, val), (rpc, changed, after)) in enumerate(zip(dut, ref)):
        if pc != rpc:
            return f"insn {n}: pc {pc:08x} != {rpc:08x}"
        if set(changed) - ({rd} if we else set()):
            return f"insn {n} pc {pc:08x}: reference changed x{sorted(changed)}, DUT wrote {rd if we else None}"
        if we and after[rd] != val:
            return f"insn {n} pc {pc:08x}: x{rd}={val:08x}, reference {after[rd]:08x}"
    tail = ref[len(dut):]
    if any(pc != dut[-1][0] + 4 or changed for pc, changed, _ in tail):
        return f"reference continued past the DUT's end: {[hex(t[0]) for t in tail[:4]]}"
    return None
