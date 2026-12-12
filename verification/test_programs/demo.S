// Endless self-checking loop for demonstration. Each pass consumes a register
// (x9), a data word, one fixed instruction and the ALU. Any silent corruption
// ends the program with a FAIL code; GPIO counts completed passes.
#include "riscv_test.h"
#define MMIO 0x00100000
RVTEST_CODE_BEGIN
  la   s0, buf
  li   x9, 0x1234ABCD
  li   x11, 0
  li   x14, MMIO
  li   x15, 0xCAFEF00D
  li   x16, 0x1234ABCD
  j    loop
.org 0x100                      // word index 64 = parity victim
loop:
  addi x12, x0, 5
  add  x10, x9, x0
  bne  x10, x16, fail
  lw   x13, 0(s0)
  bne  x13, x15, fail
  li   x17, 5
  bne  x12, x17, fail
  addi x11, x11, 1
  sw   x11, 4(x14)
  j    loop
fail:
  li   x6, 0x3333
  sw   x6, 0(x14)
1:
  j    1b
.org 0x200                      // fault handler: report cause, then park
handler:
  li   x28, MMIO
  lw   x29, 8(x28)
  sw   x29, 4(x28)
  sw   x0, 16(x28)
2:
  j    2b
RVTEST_CODE_END
  .data
RVTEST_DATA_BEGIN
buf: .word 0xCAFEF00D
RVTEST_DATA_END
