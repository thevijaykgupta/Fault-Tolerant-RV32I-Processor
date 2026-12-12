// Synthesis experiment: datapath_checker with the injection inputs tied off, as
// in a production build. If synthesis merges the two copies, `mismatch` becomes
// a constant zero and the comparator proves nothing.
module redundancy_wrap (
  input  logic [3:0] alu_op, input logic [31:0] alu_a, alu_b, input logic [2:0] funct3,
  input  logic is_branch, is_jal, is_jalr, input logic [31:0] rs1_val, rs2_val, pc, imm,
  output logic [31:0] result, output logic taken, output logic [31:0] target, output logic mismatch
);
  datapath_checker u (.*, .inj_alu_primary(32'd0), .inj_alu_redundant(32'd0),
                      .inj_branch_taken(1'b0), .inj_branch_target(32'd0));
endmodule
