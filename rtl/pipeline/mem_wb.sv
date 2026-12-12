// MEM/WB register.
module mem_wb (
  input  logic clk,
  input  logic rst_n,
  input  logic en,     // load new contents
  input  logic flush,  // invalidate (wins over en)
  input  logic d_valid,
  input  logic [31:0] d_pc,
  input  logic [31:0] d_result,
  input  logic [4:0] d_rd,
  input  logic d_reg_write,
  input  logic [1:0] d_reg_sec,
  input  logic d_is_branch,
  input  logic d_taken,
  output logic q_valid,
  output logic [31:0] q_pc,
  output logic [31:0] q_result,
  output logic [4:0] q_rd,
  output logic q_reg_write,
  output logic [1:0] q_reg_sec,
  output logic q_is_branch,
  output logic q_taken
);
  // valid and all side-effect controls are cleared on reset and flush, so an
  // invalid slot can never write a register or memory.
  always_ff @(posedge clk) begin
    if (!rst_n || flush) begin
      q_valid <= '0;
      q_reg_write <= '0;
      q_reg_sec <= '0;
      q_is_branch <= '0;
      q_taken <= '0;
    end else if (en) begin
      q_valid <= d_valid;
      q_reg_write <= d_reg_write;
      q_reg_sec <= d_reg_sec;
      q_is_branch <= d_is_branch;
      q_taken <= d_taken;
    end
  end

  always_ff @(posedge clk) begin
    if (en) begin
      q_pc <= d_pc;
      q_result <= d_result;
      q_rd <= d_rd;
    end
  end
endmodule
