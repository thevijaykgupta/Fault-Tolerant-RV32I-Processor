# Verification

| Layer | Tool | What is checked | Result file |
|---|---|---|---|
| Unit (17 modules) | cocotb + Icarus | every module against a Python model | `unit_tests.txt` |
| ECC exhaustive | cocotb | all 39 single and all 741 double flips on 26 data words; triple-flip behaviour characterised | `ecc_unit_results.txt` |
| ISA | Verilator vs QEMU | official rv32ui tests, a directed hazard program, 300 seeded random programs, both builds, every retired instruction compared | `isa_regression.txt` |
| Directed faults | pytest + Verilator | each correction, detection, trap, handler and replay path; replay never duplicates stores | `fault_tests.txt` |
| Permanent faults | Verilator | stuck ALU ends in a datapath trap | `corner.json` |
| Random campaign | Verilator | 50,000 single-fault runs on both builds, seeded | `fault_campaign.txt` |
| Assertions | SVA in `riscv_sva.sv` + ECC shadow model | active in the ISA regression and campaign | (a failure aborts the run) |
| Functional coverage | counters in `riscv_coverage.sv` | instructions, hazards, forwarding, events, injections, codeword positions | `coverage.txt` |
| Gate level | Yosys iCE40 netlist + Icarus | retirement trace, status and counters equal to RTL | `gate_sim.txt` |
| Redundancy | Yosys | duplicate datapath survives synthesis | `redundancy_check.txt` |
| Demo | Icarus on `fpga_top` | all demonstration scenarios | `demo.txt` |

All reports are in `reports/`.

**Reference model.** QEMU 8.2 (`virt`, one instruction per block). Spike was not used.
The `ma_data` test (misaligned access support) and `fence_i` (not RV32I) are excluded.

**Order of work.** Protection modules were unit-tested before integration. The
baseline configuration passed the official tests and was committed before the
protected configuration was first simulated. Both share one top level.

**Coverage method.** Neither simulator supports covergroups, so bins are explicit
counters. Assertions are checked in simulation only; nothing is formally proven.

## Defects found during development
* Assertion `a_inv_mem`: an empty IF/ID slot could carry stale write controls
  into the pipeline. Masked by `valid` gating; fixed in `riscv_top.sv`.
* Demo test: `machine_check` was raised by any halt, including ECALL.
* ECC shadow checker: flagged 3-bit register faults being mis-corrected. This is
  the code's limit, not an RTL bug; the check is relaxed only for those trials.
* Synthesis: the performance counter's flush adder ended the critical path in
  both builds. Counter events are now registered.

Several early failures were mistakes in the tests themselves (register
aliasing in the hazard program and generator, a wrong expected sum, an injection
window that missed the code under test). They were corrected and rerun.
