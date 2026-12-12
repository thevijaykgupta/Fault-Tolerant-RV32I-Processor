// Shared encodings. Included as a header (not a package) so that one set of
// sources works with the synthesis tool and both simulators.
`ifndef RV_DEFS_SVH
`define RV_DEFS_SVH

`define ALU_ADD   4'd0
`define ALU_SUB   4'd1
`define ALU_SLL   4'd2
`define ALU_SLT   4'd3
`define ALU_SLTU  4'd4
`define ALU_XOR   4'd5
`define ALU_SRL   4'd6
`define ALU_SRA   4'd7
`define ALU_OR    4'd8
`define ALU_AND   4'd9

`define IMM_I 3'd0
`define IMM_S 3'd1
`define IMM_B 3'd2
`define IMM_U 3'd3
`define IMM_J 3'd4

`define SRCA_RS1  2'd0
`define SRCA_PC   2'd1
`define SRCA_ZERO 2'd2

// Trap / fault causes (value readable by software at MMIO MCAUSE)
`define CAUSE_NONE      4'd0
`define CAUSE_IPARITY   4'd1   // instruction parity error
`define CAUSE_REG_DED   4'd2   // uncorrectable register-file error
`define CAUSE_MEM_DED   4'd3   // uncorrectable data-memory error
`define CAUSE_DATAPATH  4'd4   // datapath mismatch that replay could not clear
`define CAUSE_ILLEGAL   4'd5
`define CAUSE_ECALL     4'd6   // ECALL or EBREAK
`define CAUSE_MISALIGN  4'd7
`define CAUSE_ACCESS    4'd8   // address outside implemented memory

// Fault-injection targets
`define INJ_RF       4'd0
`define INJ_DMEM     4'd1
`define INJ_IMEM     4'd2
`define INJ_ALU      4'd3   // primary ALU result
`define INJ_ALU_CHK  4'd4   // redundant ALU result
`define INJ_BR_DEC   4'd5   // primary branch decision
`define INJ_BR_TGT   4'd6   // primary branch target
`define INJ_OPERAND  4'd7   // operand A after forwarding (common to both ALUs)
`define INJ_STORE    4'd8   // store data after forwarding

// MMIO (the TOHOST address matches the QEMU "virt" test finisher)
`define MMIO_PAGE      20'h00100
`define MMIO_TOHOST    12'h000
`define MMIO_GPIO      12'h004
`define MMIO_MCAUSE    12'h008
`define MMIO_MEPC      12'h00C
`define MMIO_FAULTACK  12'h010

`endif
