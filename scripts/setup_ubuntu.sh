#!/bin/sh
# Tools used by this project (Ubuntu 24.04), and the official ISA tests.
set -e
sudo apt-get install -y iverilog verilator yosys nextpnr-ecp5 nextpnr-ice40 fpga-trellis fpga-icestorm \
  qemu-system-misc clang lld llvm
pip install cocotb pytest
git clone --depth 1 https://github.com/riscv-software-src/riscv-tests.git ../third_party/riscv-tests
