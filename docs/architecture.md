# Architecture

## Problem
Radiation, voltage droop and ageing flip bits in storage and logic. The goal is
a small in-order RV32I core that corrects what it can, refuses to commit what it
cannot trust, and says so, with the cost measured against an unprotected twin.

## Pipeline
| Stage | Work | Protection |
|---|---|---|
| IF | PC, instruction RAM read | stored with one parity bit |
| ID | decode, immediate, register read | parity check; SECDED decode on both read ports |
| EX | forwarding, ALU, branch resolve, data-RAM read address | duplicate ALU and branch unit, compared |
| MEM | load/store, ECC decode, MMIO, **single trap point** | SECDED check/correct, DED trap |
| WB | register write | SECDED encode |

**Hazards.** EX/MEM and MEM/WB forwarding; one-cycle load-use stall; taken
branches and jumps resolve in EX and flush two slots (predict not-taken, no
predictor). The data RAM is read from EX and written from MEM, so a load (or, in
the protected build, a sub-word store) waits one cycle behind a store. While EX
waits, forwarded operands are captured in ID/EX so they are not lost.

**Instructions (40).** LUI AUIPC JAL JALR BEQ BNE BLT BGE BLTU BGEU LB LH LW
LBU LHU SB SH SW ADDI SLTI SLTIU XORI ORI ANDI SLLI SRLI SRAI ADD SUB SLL SLT
SLTU XOR SRL SRA OR AND FENCE (no-op) ECALL EBREAK (trap). No CSRs, no
compressed, no M extension. Misaligned accesses trap.

**Memory map.** Instructions `0x8000_0000`, data `0x8001_0000` (separate RAMs),
MMIO page `0x0010_0000`: +0 TOHOST (ends the program), +4 GPIO, +8 MCAUSE,
+C MEPC, +0x10 FAULT_ACK. Depth is a parameter (4096 words in simulation, 1024
on the FPGA build).

## SECDED codeword (39,32)
Extended Hamming. `codeword[i]` is Hamming position *i* for i = 1..38; parity
bits at 1, 2, 4, 8, 16, 32; data bits d0..d31 fill the remaining positions in
ascending order; `codeword[0]` is overall even parity. Both modules are
generated from this rule by `scripts/gen_ecc.py` and checked against a separate
loop-based model (`scripts/ecc_ref.py`).

| Syndrome | Overall parity | Result |
|---|---|---|
| 0 | even | clean |
| 1..38 | odd | `sec_error`, bit corrected |
| 0 | odd | `sec_error`, overall bit was wrong, data intact |
| non-zero | even | `ded_error` |
| > 38 | odd | `ded_error` (only possible with 3 or more flips) |

* **Register file:** 32 x 39 bits, encode on write, decode on both reads, x0 is
  hard zero. A double-bit flag matters only if the operand really comes from the
  register file; if forwarding replaces it, it is ignored.
* **Data memory:** 39 bits per word. SB/SH are read-modify-write: old word
  decoded and corrected, bytes merged, re-encoded. If the old word is
  uncorrectable the store traps and does not write.
* **Storage cost:** 7 extra bits per 32 (21.9%); instruction parity 1 per 32 (3.1%).

## Datapath checking
Two `alu` and two `branch_unit` instances get the same operands; result, branch
decision and target are compared. `keep_hierarchy`/`keep` stop synthesis from
merging them. This is essential: without the attributes the comparator becomes
a constant zero (`reports/redundancy_check.txt`). The check covers the ALU result
(including load/store addresses), branch decision and target. It does **not**
cover the shared operands and forwarding muxes, store data, the PC+4 link adder,
decode/control, or the comparator itself.

## Recovery
**Recovery boundary = instruction commit.** The committed registers and memory
are the checkpoint; the only extra state is the PC of the oldest uncommitted
instruction. Nothing younger than the faulting instruction has had a side
effect, so replay cannot repeat a store or I/O write.

| Event | Response |
|---|---|
| Single-bit ECC | corrected in line, counted, execution continues |
| ALU/branch mismatch | flush, refetch the same PC; 3 cycles per replay; after 3 failed replays, trap cause 4 |
| Instruction parity | slot is neutralised in ID (no side effects), traps in MEM, cause 1 |
| Register / memory double-bit | instruction does not commit; trap cause 2 / 3 |
| Illegal, ECALL/EBREAK, misaligned, access | trap cause 5..8 |

A trap goes to `handler_pc` if `handler_en` is set and no handler is already
running, otherwise the core halts. A fault inside the handler halts. The handler
reads MCAUSE/MEPC and writes FAULT_ACK. `machine_check` is a sticky flag for
uncorrectable data or datapath faults and for any unrecovered hardware fault.

Controller outputs: `fault_detected`, `fault_type`, `pipeline_flush`,
`pipeline_stall` (halted), `recovery_start`, `recovery_complete`, `machine_check`.

## Fault injection
`fault_injector` exists only when `INJECT_ENABLE=1`. Targets: 0 register file,
1 data RAM, 2 instruction RAM, 3 ALU, 4 redundant ALU, 5 branch decision,
6 branch target, 7 operand A, 8 store data. Storage faults freeze the pipeline
for three cycles, XOR the stored codeword with a mask of any weight, and re-read
what was pending. Datapath faults are armed for the next instruction that uses
the signal, or held (`sticky`) to model a permanent fault.

## Performance counters
Cycles, retired instructions, stalls, flushes, branches, taken, ECC corrections,
ECC double detections, parity errors, mismatches, recoveries ok/failed, recovery
latency total/last/max. Read through `perf_sel`/`perf_data` (not by software).
CPI, IPC and mean latency are computed off-chip. Events are registered, so a
count lags by one cycle. Corrections are counted per consuming read: there is
no scrubbing, so one stored error read 40 times counts 40.
