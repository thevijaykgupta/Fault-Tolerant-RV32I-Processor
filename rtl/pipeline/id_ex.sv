// ID/EX register. While EX is held, `capture` latches the forwarded operands so
// they survive after their producers leave the pipeline.
module id_ex (
  input  logic clk,
  input  logic rst_n,
  input  logic en,     // load new contents
  input  logic flush,  // invalidate (wins over en)
  input  logic capture,
  input  logic cap_rs1_fwd,
  input  logic cap_rs2_fwd,
  input  logic [31:0] cap_rs1_val,
  input  logic [31:0] cap_rs2_val,
  input  logic d_valid,
  input  logic [31:0] d_pc,
  input  logic [31:0] d_imm,
  input  logic [4:0] d_rs1,
  input  logic [4:0] d_rs2,
  input  logic [4:0] d_rd,
  input  logic [2:0] d_funct3,
  input  logic [3:0] d_alu_op,
  input  logic [1:0] d_src_a,
  input  logic d_src_b_imm,
  input  logic d_reg_write,
  input  logic d_mem_read,
  input  logic d_mem_write,
  input  logic d_branch,
  input  logic d_jal,
  input  logic d_jalr,
  input  logic d_uses_rs1,
  input  logic d_uses_rs2,
  input  logic [3:0] d_exc,
  input  logic [31:0] d_rs1_val,
  input  logic [31:0] d_rs2_val,
  input  logic d_rs1_sec,
  input  logic d_rs2_sec,
  input  logic d_rs1_ded,
  input  logic d_rs2_ded,
  output logic q_valid,
  output logic [31:0] q_pc,
  output logic [31:0] q_imm,
  output logic [4:0] q_rs1,
  output logic [4:0] q_rs2,
  output logic [4:0] q_rd,
  output logic [2:0] q_funct3,
  output logic [3:0] q_alu_op,
  output logic [1:0] q_src_a,
  output logic q_src_b_imm,
  output logic q_reg_write,
  output logic q_mem_read,
  output logic q_mem_write,
  output logic q_branch,
  output logic q_jal,
  output logic q_jalr,
  output logic q_uses_rs1,
  output logic q_uses_rs2,
  output logic [3:0] q_exc,
  output logic [31:0] q_rs1_val,
  output logic [31:0] q_rs2_val,
  output logic q_rs1_sec,
  output logic q_rs2_sec,
  output logic q_rs1_ded,
  output logic q_rs2_ded
);
  // valid and all side-effect controls are cleared on reset and flush, so an
  // invalid slot can never write a register or memory.
  always_ff @(posedge clk) begin
    if (!rst_n || flush) begin
      q_valid <= '0;
      q_reg_write <= '0;
      q_mem_read <= '0;
      q_mem_write <= '0;
      q_branch <= '0;
      q_jal <= '0;
      q_jalr <= '0;
      q_exc <= '0;
    end else if (en) begin
      q_valid <= d_valid;
      q_reg_write <= d_reg_write;
      q_mem_read <= d_mem_read;
      q_mem_write <= d_mem_write;
      q_branch <= d_branch;
      q_jal <= d_jal;
      q_jalr <= d_jalr;
      q_exc <= d_exc;
    end
  end

  always_ff @(posedge clk) begin
    if (en) begin
      q_pc <= d_pc;
      q_imm <= d_imm;
      q_rs1 <= d_rs1;
      q_rs2 <= d_rs2;
      q_rd <= d_rd;
      q_funct3 <= d_funct3;
      q_alu_op <= d_alu_op;
      q_src_a <= d_src_a;
      q_src_b_imm <= d_src_b_imm;
      q_uses_rs1 <= d_uses_rs1;
      q_uses_rs2 <= d_uses_rs2;
    end
  end

  always_ff @(posedge clk) begin
    if (en) begin
      q_rs1_val <= d_rs1_val; q_rs1_sec <= d_rs1_sec; q_rs1_ded <= d_rs1_ded;
    end else if (capture && cap_rs1_fwd) begin
      q_rs1_val <= cap_rs1_val; q_rs1_sec <= 1'b0; q_rs1_ded <= 1'b0;
    end
    if (en) begin
      q_rs2_val <= d_rs2_val; q_rs2_sec <= d_rs2_sec; q_rs2_ded <= d_rs2_ded;
    end else if (capture && cap_rs2_fwd) begin
      q_rs2_val <= cap_rs2_val; q_rs2_sec <= 1'b0; q_rs2_ded <= 1'b0;
    end
  end
endmodule
