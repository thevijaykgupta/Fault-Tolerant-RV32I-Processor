// Directed hazard program. Self-checking, and also compared instruction by
// instruction with QEMU.
#include "riscv_test.h"
#define CHECK(n, reg, val) li TESTNUM, n; li t6, val; bne reg, t6, fail;
RVTEST_CODE_BEGIN
  la s0, buf
  // back-to-back RAW: EX/MEM then MEM/WB forwarding on both operands
  li x1, 5
  addi x2, x1, 1
  add x3, x2, x1
  add x4, x3, x2
  sub x5, x4, x3
  CHECK(1, x4, 17)
  CHECK(2, x5, 6)
  // load-use on rs1, rs2 and a branch operand
  sw x4, 0(s0)
  lw x6, 0(s0)
  addi x7, x6, 1
  CHECK(3, x7, 18)
  lw x6, 0(s0)
  add x7, x1, x6
  CHECK(4, x7, 22)
  li x7, 17
  lw x6, 0(s0)
  beq x6, x7, 1f
  j fail
1:
  // load feeding a load address, and a load feeding store data
  la x9, buf
  sw x9, 4(s0)
  lw x10, 4(s0)
  lw x11, 0(x10)
  CHECK(5, x11, 17)
  lw x12, 0(s0)
  sw x12, 8(s0)
  lw x13, 8(s0)
  CHECK(6, x13, 17)
  // consecutive sub-word stores, then loads of the same word
  sw x0, 12(s0)
  li x14, 0x11
  li x15, 0x2233
  sb x14, 12(s0)
  sb x14, 13(s0)
  sh x15, 14(s0)
  lw x16, 12(s0)
  CHECK(7, x16, 0x22331111)
  // store immediately followed by a load, with the producer chain in flight
  addi x17, x16, 1
  sw x17, 16(s0)
  lw x18, 16(s0)
  CHECK(8, x18, 0x22331112)
  // operand held in EX across the memory-conflict stall
  li x19, 100
  addi x20, x19, 1
  sw x20, 20(s0)
  add x21, x20, x19
  sb x21, 24(s0)
  lw x22, 20(s0)
  lbu x23, 24(s0)
  CHECK(9, x22, 101)
  CHECK(10, x23, 201)
  addi x24, x19, 3
  sw x24, 28(s0)
  sb x24, 28(s0)
  addi x25, x24, 1
  CHECK(11, x25, 104)
  // taken branches flush younger instructions (including stores)
  li x26, 1
  beq x0, x0, 2f
  li x26, 2
  sw x26, 0(s0)
2:
  CHECK(12, x26, 1)
  lw x27, 0(s0)
  CHECK(13, x27, 17)
  // jal/jalr link values forwarded to the very next instruction
  jal x28, 3f
3:
  addi x29, x28, 0
  bne x29, x28, fail
  la x30, 4f
  jalr x31, 0(x30)
  j fail
4:
  // writes to x0 are ignored, even when forwarded
  addi x0, x1, 100
  add x5, x0, x0
  CHECK(14, x5, 0)
  lw x0, 0(s0)
  add x5, x0, x0
  CHECK(15, x5, 0)
  // loop with a dependent chain
  li x5, 0
  li x6, 10
5:
  add x5, x5, x6
  addi x6, x6, -1
  bnez x6, 5b
  CHECK(16, x5, 55)
  fence
  RVTEST_PASS
fail:
  RVTEST_FAIL
RVTEST_CODE_END
  .data
RVTEST_DATA_BEGIN
buf: .space 64
RVTEST_DATA_END
