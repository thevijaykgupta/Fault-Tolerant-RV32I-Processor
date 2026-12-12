// Target program for the directed fault tests. It sets up state, idles in a
// delay loop (faults are injected there), then consumes the state.
#include "riscv_test.h"
#define MMIO 0x00100000
RVTEST_CODE_BEGIN
  la   s0, buf
  li   x9,  0x1234ABCD          // register under test
  li   x10, 0x111               // sentinels: must survive a trapped instruction
  li   x11, 0x222
  li   x12, 0x333
  li   x5, 100
.globl delay
delay:
  addi x5, x5, -1
  bnez x5, delay
.globl use_reg
use_reg:
  add  x10, x9, x0              // consumes x9
.globl use_mem
use_mem:
  lw   x11, 0(s0)               // consumes buf[0]
.globl use_sub
use_sub:
  sb   x0, 4(s0)                // read-modify-write of buf[1]
.globl victim_insn
victim_insn:
  addi x12, x12, 1              // instruction under test
.globl use_alu
use_alu:
  add  x13, x10, x11
  li   x15, MMIO
  sw   x13, 4(x15)              // externally visible write (GPIO)
  sw   x13, 8(s0)
.globl use_br
use_br:
  beq  x12, x12, 1f
  j    fail
  .globl wrong_path
wrong_path:
  nop
1:
  li   t6, 0x1234ABCD
  bne  x10, t6, fail
  li   t6, 0xCAFEF00D
  bne  x11, t6, fail
  li   t6, 0x334
  bne  x12, t6, fail
  li   t6, 0xDD339BDA           // 0x1234ABCD + 0xCAFEF00D
  bne  x13, t6, fail
  lw   x14, 4(s0)
  li   t6, 0xA5A5A500
  bne  x14, t6, fail
  RVTEST_PASS
fail:
  RVTEST_FAIL

// Fault handler: publish mcause, acknowledge, and end with code 0x7000|cause.
.globl handler
handler:
  li   x28, MMIO
  lw   x29, 8(x28)              // mcause
  lw   x30, 12(x28)             // mepc
  sw   x29, 4(x28)
  sw   x0,  16(x28)             // recovery complete
  li   x31, 0x7000
  or   x31, x31, x29
  sw   x31, 0(x28)
2:
  j    2b
RVTEST_CODE_END
  .data
RVTEST_DATA_BEGIN
buf: .word 0xCAFEF00D, 0xA5A5A5A5, 0, 0
RVTEST_DATA_END
