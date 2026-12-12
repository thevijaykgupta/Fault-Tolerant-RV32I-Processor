// Branch condition and control-transfer target.
`ifdef NO_KEEP
module branch_unit (
`else
(* keep_hierarchy *)
module branch_unit (
`endif
  input  logic [2:0]  funct3,
  input  logic        is_branch,
  input  logic        is_jal,
  input  logic        is_jalr,
  input  logic [31:0] rs1_val,
  input  logic [31:0] rs2_val,
  input  logic [31:0] pc,
  input  logic [31:0] imm,
  output logic        taken,
  output logic [31:0] target
);
  logic cond;
  always_comb begin
    case (funct3)
      3'b000:  cond = (rs1_val == rs2_val);
      3'b001:  cond = (rs1_val != rs2_val);
      3'b100:  cond = ($signed(rs1_val) <  $signed(rs2_val));
      3'b101:  cond = ($signed(rs1_val) >= $signed(rs2_val));
      3'b110:  cond = (rs1_val <  rs2_val);
      3'b111:  cond = (rs1_val >= rs2_val);
      default: cond = 1'b0;
    endcase
  end

  logic [31:0] sum;
  assign sum    = (is_jalr ? rs1_val : pc) + imm;
  assign target = is_jalr ? {sum[31:1], 1'b0} : sum;
  assign taken  = is_jal | is_jalr | (is_branch & cond);
endmodule
