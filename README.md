# Fault-Tolerant RV32I Processor

## Hardware Redundancy, Error Detection, and Recovery

[![RV32I](https://img.shields.io/badge/ISA-RV32I-1f4e79.svg)](https://riscv.org/technical/specifications/)
[![SystemVerilog](https://img.shields.io/badge/RTL-SystemVerilog-4a4a4a.svg)](https://ieee.org/)
[![FPGA](https://img.shields.io/badge/Target-Lattice_ECP5-8b6d31.svg)](https://www.latticesemi.com/ECP5)
[![Verification](https://img.shields.io/badge/Verification-Simulation-green.svg)](docs/verification.md)

**Project status:** A five-stage, synthesizable RV32I core with a baseline
configuration and a fault-protected configuration. The repository includes
RTL, simulation, directed and random fault injection, gate-level simulation,
Yosys synthesis, nextpnr-ecp5 placement and routing, and static timing reports.
The implementation has been verified in simulation and placed and routed for
Lattice ECP5. **It has not been validated on physical FPGA hardware.**

**Project Authors**

- Vijay Kumar Gupta
- Kamana Titiksha Siva Priya
- Ashutosh Sharma Kotra
- Aditya Nagoor

---

## Contents

- [Project Overview](#project-overview)
- [Key Features](#key-features)
- [System Architecture](#system-architecture)
- [Fault-Tolerance Architecture](#fault-tolerance-architecture)
- [Technology Stack](#technology-stack)
- [Implementation Methodology](#implementation-methodology)
- [Verification and Experimental Results](#verification-and-experimental-results)
- [Baseline vs Protected Implementation](#baseline-vs-protected-implementation)
- [Technical Figures and Reports](#technical-figures-and-reports)
- [Repository Structure](#repository-structure)
- [Reproducibility and Getting Started](#reproducibility-and-getting-started)
- [Physical Implementation and Tapeout Status](#physical-implementation-and-tapeout-status)
- [Limitations and Future Work](#limitations-and-future-work)
- [Authors](#authors)
- [Acknowledgements and Credits](#acknowledgements-and-credits)
- [License](#license)
- [References](#references)

---

## Project Overview

This project implements a small, in-order, five-stage RV32I processor in
synthesizable SystemVerilog. It provides two build configurations selected by
the `FT_ENABLE` parameter:

- `FT_ENABLE=0`: baseline RV32I core.
- `FT_ENABLE=1`: protected core with SECDED storage protection, parity-protected
  instructions, redundant execution, fault detection, and recovery control.

A separate `INJECT_ENABLE` parameter adds the fault-injection infrastructure
for simulation and demonstration builds. The baseline and protected
configurations share the same top-level architecture, enabling direct
comparison of protection cost, correctness, and runtime behavior.

Fault tolerance is relevant because storage and logic upsets can cause silent
data corruption, incorrect control decisions, or hangs. This design uses
error-correcting codes to protect data that persists, parity to detect
instruction-word corruption, and duplicated datapath operations to detect
execution mismatches. Detected faults are corrected where safe or converted
into traps and replay behavior before instructions commit.

The core engineering contribution is a measured fault-tolerant processor
implementation rather than a fault model in isolation. The repository combines
RTL, pipeline verification, ECC exhaustiveness checks, directed recovery tests,
random fault campaigns, synthesis, placement and routing, and gate-level
retirement comparison.

## Key Features

- Five-stage in-order RV32I pipeline: IF, ID, EX, MEM, WB.
- 40 implemented instructions, with no compressed, M-extension, CSR, or
  privileged-mode implementation.
- Baseline/protected build selection through `FT_ENABLE`.
- SECDED `(39,32)` extended-Hamming protection for register-file and data-memory
  words.
- One-bit parity protection for instruction-memory words.
- Redundant ALU and branch-execution units with mismatch comparison.
- Commit-boundary recovery: replay faulty instructions or trap before side
  effects commit.
- Fault-injection targets for register-file, data-memory, instruction-memory,
  ALU, branch, operand, and store-data faults.
- Sticky and transient fault modes for permanent and replay scenarios.
- Performance counters for cycles, retirement, stalls, flushes, ECC events,
  datapath mismatches, replay, and recovery latency.
- Board-independent FPGA wrapper with switches, LEDs, serial program loading,
  and demonstration fault scenarios.
- Cocotb, pytest, Verilator, Icarus, Yosys, and nextpnr-based verification.

## System Architecture

The top-level `riscv_top` module instantiates a five-stage core, protection
logic, ECC-backed storage in the protected build, and optional fault injection.
The FPGA wrapper `fpga_top` provides reset synchronization, serial instruction
loading, demonstration controls, status LEDs, and performance-counter output.

```mermaid
flowchart LR
  subgraph FP["FPGA Wrapper"]
    F["fpga_top"]
  end

  subgraph CP["RV32I Core"]
    IF["IF: PC / Instruction Memory"]
    ID["ID: Decode / Immediate / Register File"]
    EX["EX: Hazard / Forwarding / ALU / Branch"]
    MEM["MEM: ECC Memory / Trap Point"]
    WB["WB: Register Writeback"]
  end

  subgraph FT["Protection and Monitoring"]
    ECC["ECC Encoder / Decoder"]
    IP["Instruction Parity"]
    DP["Datapath Checker"]
    RC["Recovery Controller"]
    FI["Fault Injector"]
    PCNT["Performance Counters"]
  end

  F --> IF
  IF --> ID --> EX --> MEM --> WB
  WB --> ID

  ECC --> ID
  ECC --> MEM
  IP --> ID
  DP --> EX
  DP --> RC
  ECC --> RC
  FI --> IF
  FI --> ID
  FI --> EX
  FI --> MEM
  RC --> IF
  PCNT --> F
```

### RTL Module Groups

| Group | Verified modules |
|---|---|
| Top level | `riscv_top`, `fpga_top` |
| Core | `alu`, `branch_unit`, `control_unit`, `instruction_decoder`, `instruction_memory`, `data_memory`, `immediate_generator`, `register_file`, `program_counter` |
| Pipeline | `if_id`, `id_ex`, `ex_mem`, `mem_wb` |
| Hazards | `forwarding_unit`, `hazard_detection` |
| ECC | `ecc_encoder`, `ecc_decoder`, `ecc_register_file`, `ecc_data_memory` |
| Protection | `instruction_protection`, `datapath_checker`, `fault_injector`, `recovery_controller` |
| Monitoring | `performance_counters` |

The pipeline uses EX/MEM and MEM/WB forwarding, a one-cycle load-use stall,
and predict-not-taken control flow. Taken branches and jumps resolve in EX and
flush two pipeline slots. Loads wait after stores that conflict with the load
address. Every trap is selected in MEM before the instruction commits.

## Fault-Tolerance Architecture

### Protection Boundaries

The stated fault model protects specific storage and execution outputs:

- Register-file and data-memory `(39,32)` codewords.
- Instruction-memory parity.
- Primary and redundant ALU results.
- Branch decision and branch target.

The design does not claim protection for shared operands, forwarding muxes,
store data, the PC or PC+4 logic, decode/control, pipeline registers, memory
addresses, the datapath comparator, the recovery controller, or MMIO registers.

### Error Detection and Correction

The SECDED implementation uses extended Hamming codewords:

| Syndrome / parity | Interpretation |
|---|---|
| Zero syndrome, even overall parity | Clean word |
| Syndrome 1–38, odd overall parity | Single-bit error; correct in line |
| Zero syndrome, odd overall parity | Overall parity bit error; data remains intact |
| Non-zero syndrome, even overall parity | Double-bit error; do not commit |
| Syndrome greater than 38, odd overall parity | Uncorrectable behavior outside the one/two-bit model |

Register reads decode both ports. Data-memory loads decode and correct words;
sub-word stores perform read-modify-write decoding and re-encoding. An
uncorrectable old data word prevents the store from being written.

Instruction-memory parity neutralizes a corrupted instruction slot in ID, with
the trap taken in MEM. Double-bit instruction corruption is not covered by
parity and remains outside the protection model.

### Execution and Recovery

The duplicate ALU and branch units receive the same operands. The
`datapath_checker` compares results, branch decisions, and branch targets.
Synthesis preservation attributes are used for `keep_hierarchy`/`keep`; without
them, Yosys can merge the redundant implementations and turn the comparison
into a constant, as verified by `reports/redundancy_check.txt`.

When a mismatch occurs, the core flushes and refetches the faulting PC. The
recovery controller permits up to three replay attempts. A successful replay
commits normally; three failed replay attempts produce datapath trap cause 4.

The recovery boundary is instruction commit. A replay does not repeat a store
or I/O write, because an instruction that becomes faulting has not committed
side effects and younger instructions are flushed.

<details>
<summary>Trap and recovery behavior</summary>

| Event | Result |
|---|---|
| Register or data single-bit ECC | Correct in line, continue, count the correction |
| Register or data double-bit ECC | Trap in MEM; cause 2 for register, cause 3 for memory |
| Instruction parity error | Neutralize slot in ID, trap in MEM; cause 1 |
| ALU or branch mismatch | Flush and replay; cause 4 after three failed attempts |
| Illegal, ECALL, EBREAK, misaligned, or access fault | Trap cause 5–8 |

If a handler is enabled, the core can transfer control to `handler_pc`. The
handler reads MCAUSE/MEPC through MMIO and may write FAULT_ACK. A fault inside
the handler halts the core. With no active handler, traps halt the core.
`machine_check` is sticky for uncorrectable data/datapath faults and unrecovered
hardware faults.

</details>

### Fault Injection

The `fault_injector` is present only when `INJECT_ENABLE=1`. It supports:

| Target | Index | Injection behavior |
|---|---|---|
| Register file | 0 | 32/39-bit codeword mask |
| Data memory | 1 | 32/39-bit codeword mask |
| Instruction memory | 2 | 32/33-bit codeword mask |
| ALU primary | 3 | Next-instruction or sticky mask |
| Redundant ALU | 4 | Next-instruction or sticky mask |
| Branch decision | 5 | Next-instruction or sticky flip |
| Branch target | 6 | Next-instruction or sticky mask |
| Operand A | 7 | Next-instruction or sticky mask |
| Store data | 8 | Next-instruction or sticky mask |

Storage faults freeze the pending pipeline operation for three cycles and
restore the original data after re-reading. The campaign script applies one
fault per run and does not interpret every injected fault as a test failure;
many faults are masked or never consumed.

## Technology Stack

| Technology | Verified role | Repository evidence |
|---|---|---|
| SystemVerilog | RTL and pipeline implementation | `rtl/` |
| Icarus Verilog 12.0 | Cocotb and directed simulation | `reports/environment.txt` |
| Verilator 5.020 | ISA, fault, and gate-adjacent simulation | `reports/environment.txt` |
| Cocotb 2.1.0 | Unit testing | `verification/cocotb/` |
| pytest 9.1.1 | Directed fault and corner-test control | `verification/testbench/` |
| Yosys 0.33 | Lint-adjacent checks, redundancy, synthesis, iCE40 gate netlist | `scripts/synth.py`, `scripts/gatesim.py` |
| nextpnr-ecp5 0.6-3build5 | ECP5 placement, routing, and static timing | `scripts/synth.py` |
| Lattice ECP5 | Implementation target: LFE5U-85F-6, CABGA381 | `scripts/synth.py`, `constraints/fpga_top.lpf` |
| QEMU 8.2.2 | RV32I ISA reference trace | `scripts/run_isa.py` |
| Python 3.13.18 | Test orchestration, campaign, coverage, reports, synthesis | `scripts/` |
| Clang 18.1.3 / LLD 18.1.3 | RISCV test build tools | `reports/environment.txt` |

## Implementation Methodology

The repository workflow is:

1. **RTL design:** Implement the baseline core and protected modules.
2. **RTL linting:** Run Verilator lint for synthesizable RTL.
3. **Unit testing:** Run Cocotb tests for each module and ECC reference model.
4. **ISA regression:** Compare both builds against QEMU for official tests,
   hazard programs, and seeded random programs.
5. **Fault injection:** Run directed tests, permanent-fault corners, and random
   campaigns.
6. **Gate-level simulation:** Compare Icarus iCE40-netlist behavior with RTL.
7. **Synthesis:** Run Yosys synthesis for baseline and protected configurations.
8. **Placement and routing:** Run nextpnr-ecp5 on the ECP5 target.
9. **Timing analysis:** Extract median Fmax and setup WNS across placement seeds.
10. **Resource analysis:** Aggregate LUT, FF, carry, distributed-RAM, and block-RAM
   utilization.

These stages are completed in the repository. **Physical board validation,
hold timing measurement, bitstream generation, and ASIC implementation were
not performed.**

## Verification and Experimental Results

All figures below come from generated repository reports. The fault campaign
uses a fixed seed and is a software fault-injection experiment, not a field
reliability estimate.

| Metric | Result |
|---|---|
| Cocotb unit tests | 17/17 |
| ISA programs | 341 |
| Instructions retired per build | 116,903 |
| Directed fault tests | 146/146 |
| Permanent ALU fault tests | 200/200 |
| Gate-level simulation cases | 20/20 |
| Coverage bins | 167/168 |
| Simulated FPGA demo scenarios | 10/10 |
| Fault campaign | 50,000 runs |
| Safe handling inside protection model | 12,475/12,475 |
| Protected median Fmax | 33.87 MHz |
| Baseline median Fmax | 47.71 MHz |
| Protected setup WNS | +10.48 ns |

Additional ECC and recovery results:

- 1,014/1,014 exhaustive single-bit ECC positions corrected.
- 19,266/19,266 exhaustive double-bit ECC pairs detected.
- 832/832 consumed single-bit register/data faults corrected.
- 813/813 effective double-bit register/data faults detected.
- 9,863/9,863 transient ALU/branch replay recoveries completed.
- Three-codeword-flip characterization: 6,332/9,139 single data-word trials
  mis-corrected; this is outside the SECDED protection guarantee.
- Handler recovery latency: 8 cycles for the minimal test handler.
- No assertion failures were reported in the 50,000-run campaign.

The protected implementation trades logic area and lower clock frequency for
detected and corrected storage faults and replay of datapath mismatches. It
adds 0.6% cycles in the 341-program ISA regression while the Fmax falls 29.0%
relative to the protected-build baseline comparison.

## Baseline vs Protected Implementation

The synthesis configuration uses 1024-word memories, `INJECT_ENABLE=0`, and
five placement seeds for baseline and protected builds. The target constraint
is 25 MHz.

| Metric | Baseline | Protected | Change |
|---|---|---:|---:|
| LUT4 | 3609 | 6980 | +93.4% |
| TRELLIS_COMB | 4531 | 8488 | +87.3% |
| TRELLIS_FF | 928 | 1284 | +38.4% |
| DP16KD | 6 | 5 | -16.7% |
| Fmax, median (MHz) | 47.71 | 33.87 | -29.0% |
| Setup WNS at 25 MHz (ns) | +19.04 | +10.48 | |
| Carry cells (CCU2C) | 318 | 551 | +73.3% |
| Distributed RAM (DPR16X4) | 32 | 40 | +25.0% |
| CPI | 1.2128 | 1.2205 | +0.6% |

The protected build doubles much of the ALU/branch and ECC-aware storage
overhead. It also adds recovery, checking, ECC decoder/encoder, and parity
logic. The protected critical path is driven through forwarding, a primary
ALU result, its comparison, and the recovery-controller timer. The baseline
has a different critical path around forwarding and branch/PC control.

An experiment synthesized with `keep_hierarchy`/`keep` removed shows that
redundant ALUs can disappear. The protected-no-keep build had a
constant-zero comparator, demonstrating why preservation attributes are required
for the datapath protection model.

## Technical Figures and Reports

The repository does not contain PNG/SVG renderings of synthesis or layout
tool output. It contains textual implementation evidence instead:

| Report | Purpose |
|---|---|
| [`reports/metrics.md`](reports/metrics.md) | Consolidated measured results |
| [`reports/synth/summary.json`](reports/synth/summary.json) | Machine-readable synthesis and P&R metrics |
| [`reports/synth/baseline_critical_path.txt`](reports/synth/baseline_critical_path.txt) | Baseline timing path |
| [`reports/synth/protected_critical_path.txt`](reports/synth/protected_critical_path.txt) | Protected timing path |
| [`reports/fault_campaign.txt`](reports/fault_campaign.txt) | 50,000-run fault campaign |
| [`reports/coverage.txt`](reports/coverage.txt) | Explicit functional coverage counters |
| [`reports/demo.txt`](reports/demo.txt) | Simulated FPGA-wrapper scenarios |

No GDSII, layout screenshot, or physical-board photograph is claimed because
none is present.

## Repository Structure

```text
.
├── Makefile
├── README.md
├── constraints/
│   └── fpga_top.lpf
├── docs/
│   ├── architecture.md
│   ├── demo.md
│   ├── engineering_report.md
│   ├── limitations.md
│   └── verification.md
├── reports/
│   ├── synth/
│   ├── metrics.md
│   └── generated verification and campaign reports
├── rtl/
│   ├── riscv_top.sv
│   ├── rv_defs.svh
│   ├── core/
│   ├── ecc/
│   ├── fpga/
│   ├── hazard/
│   ├── monitoring/
│   ├── pipeline/
│   └── protection/
├── scripts/
│   ├── setup_ubuntu.sh
│   ├── run_isa.py
│   ├── fault_campaign.py
│   ├── gatesim.py
│   └── synth.py
└── verification/
    ├── assertions/
    ├── cocotb/
    ├── coverage/
    ├── testbench/
    └── test_programs/
```

- `rtl/riscv_top.sv`: processor integration and single trap point.
- `rtl/fpga/fpga_top.sv`: board-independent demonstration wrapper.
- `rtl/ecc/`: generated and validated SECDED modules.
- `rtl/protection/`: parity, duplicated-datapath, fault injection, and recovery.
- `scripts/`: setup, regression, fault campaign, synthesis, demo, and reporting.
- `verification/`: unit tests, directed faults, assertion monitor, coverage, and
  test programs.
- `reports/synth/`: Yosys utilization, warnings, placement timing, and P&R JSON.

## Reproducibility and Getting Started

### Prerequisites

The setup script targets Ubuntu 24.04 and installs:

- Icarus Verilog
- Verilator
- Yosys
- nextpnr-ecp5
- nextpnr-ice40
- FPGA Trellis and IceStorm support
- QEMU RISC-V
- Clang and LLD
- Cocotb and pytest
- Official `riscv-tests`

From the repository root:

```sh
scripts/setup_ubuntu.sh
```

The script clones `riscv-tests` as `../third_party/riscv-tests`. To use another
checkout, set `RISCV_TESTS` to its directory before running `make isa`.

### Makefile Commands

```sh
make env          # inspect tool availability and versions
make lint         # Verilator lint
make unit         # Cocotb unit tests
make isa          # 341 ISA/hazard/random programs on baseline and protected builds
make faults       # directed and permanent-fault tests
make demo         # fpga_top demonstration scenarios
make corner       # permanent-ALU corner campaign
make campaign     # 50,000-run random fault campaign
make coverage     # explicit coverage-bin report
make redundancy   # Yosys duplicate-datapath preservation check
make synth        # Yosys + nextpnr-ecp5 synthesis and placement
make gate         # iCE40 gate-level retirement comparison
make report       # consolidated metrics
make all          # all stages above
```

The campaign defaults to 1,000 trials per injection cell, for 50,000 total
runs. `make clean` removes the generated `build/` directory.

### Direct Script Examples

```sh
python3 scripts/run_isa.py --seeds 300
python3 scripts/fault_campaign.py --trials 1000
python3 scripts/corner.py
python3 scripts/gatesim.py
python3 scripts/synth.py
python3 scripts/make_metrics.py
```

## Physical Implementation and Tapeout Status

The current implementation target is:

**Lattice ECP5 LFE5U-85F-6, CABGA381**

Completed:

- RTL verification
- Yosys synthesis
- nextpnr-ecp5 placement and routing
- 25 MHz setup-timing constraint
- Fmax and setup-WNS extraction
- LUT, FF, carry, and memory resource reporting
- Simulated FPGA-wrapper scenarios

Not completed:

- Physical FPGA board validation
- Pin assignment completion
- Bitstream generation
- Board bring-up
- Hold-timing analysis
- Power measurement
- Timing-annotated gate simulation for the ECP5 netlist

This repository is **not an ASIC or tapeout implementation**. It does not
include ASIC RTL-to-GDSII work or signoff artifacts. The following stages are
absent:

- ASIC PDK integration
- Clock-tree synthesis
- Place-and-route for an ASIC backend
- SPEF extraction
- STA signoff
- DRC
- LVS
- GDSII generation
- Final tapeout signoff

The constraint file is intentionally a pin template; no LOCATE assignments
are present because no board was provided.

## Limitations and Future Work

The following limitations are implemented or documented in the repository:

- No physical FPGA hardware testing or board-level timing validation.
- Pin assignments and bitstream generation remain incomplete.
- No hold analysis or power measurement.
- No formal verification.
- SECDED protects neither triple-and-higher storage faults nor latent
  accumulation/scrubbing defects.
- Double-bit instruction errors evade parity.
- Operand, forwarding, store-data, PC, decode/control, pipeline, address,
  comparator, recovery-controller, and MMIO-register faults are outside the
  protection model.
- Reset does not clear registers or RAM.
- The architecture has no CSRs, privileged mode, `mret`, or register shadow for
  transparent resume.
- Gate-level simulation uses a zero-delay iCE40 netlist, not the ECP5 netlist
  used for implementation analysis.

Realistic next steps are:

1. Protect operands, forwarding selects, and store data.
2. Add scrubbing or write-back of corrected ECC values.
3. Pipeline the mismatch-to-flush path to improve clock frequency.
4. Improve instruction-memory protection beyond one parity bit.
5. Add Zicsr and `mret` support for a more complete handler model.
6. Complete FPGA pin assignment, timing validation, and board bring-up.
7. Add hold analysis and power measurement.
8. Extend the fault model and verify more pipeline and control coverage.
9. For a tapeout path, integrate an ASIC PDK and execute the physical-design
   and signoff flow.

## Authors

**Project Authors**

- Vijay Kumar Gupta
- Kamana Titiksha Siva Priya
- Ashutosh Sharma Kotra
- Aditya Nagoor

## Acknowledgements and Credits

This repository credits the open-source tools used to implement and verify the
project:

- [RISC-V](https://riscv.org/) ISA and official RISC-V test programs
- [Yosys](https://yosyshq.net/yosys/) synthesis framework
- [nextpnr](https://github.com/YosysHQ/nextpnr) FPGA place-and-route
- [Project Trellis](https://github.com/YosysHQ/prjtrellis) for ECP5 database support
- [Cocotb](https://www.cocotb.org/) Python-based HDL verification
- [Icarus Verilog](https://steveicarus.github.io/iverilog/)
- [Verilator](https://www.verilator.org/)
- [QEMU](https://www.qemu.org/) RV32I reference execution
- [Lattice Semiconductor](https://www.latticesemi.com/) ECP5 implementation target

No external collaboration or institutional endorsement is claimed.

## License

No `LICENSE` or `COPYING` file is present in this repository, so no software,
documentation, or hardware license has been specified.

## References

1. [RISC-V Unprivileged ISA Specification](https://riscv.org/technical/specifications/)
2. [Yosys Documentation](https://yosyshq.readthedocs.io/projects/yosys/)
3. [nextpnr Documentation](https://github.com/YosysHQ/nextpnr)
4. [Project Trellis](https://github.com/YosysHQ/prjtrellis)
5. [Cocotb Documentation](https://docs.cocotb.org/)
6. [Verilator Documentation](https://verilator.org/guide/latest/)
7. [QEMU RISC-V System Emulator](https://www.qemu.org/docs/master/system/riscv/virt.html)
8. [Lattice ECP5 Product Information](https://www.latticesemi.com/ECP5)
9. [Official RISC-V Tests](https://github.com/riscv-software-src/riscv-tests)
