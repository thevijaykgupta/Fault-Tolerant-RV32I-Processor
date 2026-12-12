// EX/MEM register.
module ex_mem (
  input  logic clk,
  input  logic rst_n,
  input  logic en,     // load new contents
  input  logic flush,  // invalidate (wins over en)
  input  logic d_valid,
  input  logic [31:0] d_pc,
  input  logic [31:0] d_result,
  input  logic [31:0] d_addr,
  input  logic [31:0] d_store_data,
  input  logic [4:0] d_rd,
  input  logic [2:0] d_funct3,
  input  logic d_reg_write,
  input  logic d_mem_read,
  input  logic d_mem_write,
  input  logic [3:0] d_exc,
  input  logic [1:0] d_reg_sec,
  input  logic d_is_branch,
  input  logic d_taken,
  output logic q_valid,
  output logic [31:0] q_pc,
  output logic [31:0] q_result,
  output logic [31:0] q_addr,
  output logic [31:0] q_store_data,
  output logic [4:0] q_rd,
  output logic [2:0] q_funct3,
  output logic q_reg_write,
  output logic q_mem_read,
  output logic q_mem_write,
  output logic [3:0] q_exc,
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
      q_mem_read <= '0;
      q_mem_write <= '0;
      q_exc <= '0;
      q_is_branch <= '0;
      q_taken <= '0;
      q_reg_sec <= '0;
    end else if (en) begin
      q_valid <= d_valid;
      q_reg_write <= d_reg_write;
      q_mem_read <= d_mem_read;
      q_mem_write <= d_mem_write;
      q_exc <= d_exc;
      q_is_branch <= d_is_branch;
      q_taken <= d_taken;
      q_reg_sec <= d_reg_sec;
    end
  end

  always_ff @(posedge clk) begin
    if (en) begin
      q_pc <= d_pc;
      q_result <= d_result;
      q_addr <= d_addr;
      q_store_data <= d_store_data;
      q_rd <= d_rd;
      q_funct3 <= d_funct3;
    end
  end
endmodule
