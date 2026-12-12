#!/bin/sh
# Tool availability and versions -> reports/environment.txt
mkdir -p reports
{
  for t in iverilog verilator yosys nextpnr-ecp5 qemu-system-riscv32 clang ld.lld python3 vsim vivado quartus_sh gtkwave; do
    if command -v $t >/dev/null 2>&1; then
      case $t in
        iverilog) v=$(iverilog -V 2>/dev/null | head -1);;
        yosys) v=$(yosys -V);;
        *) v=$($t --version 2>&1 | head -1);;
      esac
      echo "$t: $v"
    else echo "$t: NOT AVAILABLE"; fi
  done
  python3 -c "import cocotb, pytest; print('cocotb', cocotb.__version__); print('pytest', pytest.__version__)"
  echo "FPGA board: none provided"
} | tee reports/environment.txt
