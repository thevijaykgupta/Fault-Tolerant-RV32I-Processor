// Minimal bare-metal environment for the official riscv-tests user-level ISA
// tests on this core (no CSRs). Pass/fail is reported through the TOHOST
// finisher word, which behaves the same way on QEMU "virt".
#ifndef _ENV_FT_RISCV_H
#define _ENV_FT_RISCV_H
#define RVTEST_RV32U
#define RVTEST_RV64U
#define TESTNUM gp
#define RVTEST_CODE_BEGIN .section .text.init; .globl _start; _start: li TESTNUM, 0;
#define RVTEST_PASS li t5, 0x00100000; li t6, 0x5555; sw t6, 0(t5); 1: j 1b;
#define RVTEST_FAIL li t5, 0x00100000; slli t6, TESTNUM, 16; li t4, 0x3333; or t6, t6, t4; sw t6, 0(t5); 1: j 1b;
#define RVTEST_CODE_END unimp
#define RVTEST_DATA_BEGIN .align 4;
#define RVTEST_DATA_END .align 4;
#endif
