`ifdef NO_KEEP   // synthesis experiment only: show what happens without protection
`define KEEP
`else
`define KEEP (* keep *)
`endif
// Dual-modular execution: two ALUs and two branch units compute the same
// operation and are compared. The inj_* inputs flip bits in the outputs for
// verification and are tied to zero in a production build.
// Not covered: faults on the shared operands, the comparator, and logic
// outside these units (see docs).
module datapath_checker (
  input  logic [3:0]  alu_op,
  input  logic [31:0] alu_a,
  input  logic [31:0] alu_b,
  input  logic [2:0]  funct3,
  input  logic        is_branch,
  input  logic        is_jal,
  input  logic        is_jalr,
  input  logic [31:0] rs1_val,
  input  logic [31:0] rs2_val,
  input  logic [31:0] pc,
  input  logic [31:0] imm,
  input  logic [31:0] inj_alu_primary,
  input  logic [31:0] inj_alu_redundant,
  input  logic        inj_branch_taken,
  input  logic [31:0] inj_branch_target,
  output logic [31:0] result,
  output logic        taken,
  output logic [31:0] target,
  output logic        mismatch
);
  logic [31:0] y0, y1, t0, t1;
  logic        k0, k1;

  `KEEP alu u_alu_primary   (.op(alu_op), .a(alu_a), .b(alu_b), .y(y0));
  `KEEP alu u_alu_redundant (.op(alu_op), .a(alu_a), .b(alu_b), .y(y1));

  `KEEP branch_unit u_br_primary (
    .funct3(funct3), .is_branch(is_branch), .is_jal(is_jal), .is_jalr(is_jalr),
    .rs1_val(rs1_val), .rs2_val(rs2_val), .pc(pc), .imm(imm), .taken(k0), .target(t0));
  `KEEP branch_unit u_br_redundant (
    .funct3(funct3), .is_branch(is_branch), .is_jal(is_jal), .is_jalr(is_jalr),
    .rs1_val(rs1_val), .rs2_val(rs2_val), .pc(pc), .imm(imm), .taken(k1), .target(t1));

  assign result = y0 ^ inj_alu_primary;
  assign taken  = k0 ^ inj_branch_taken;
  assign target = t0 ^ inj_branch_target;

  assign mismatch = (result != (y1 ^ inj_alu_redundant)) |
                    (taken != k1) |
                    (target != t1);
endmodule
