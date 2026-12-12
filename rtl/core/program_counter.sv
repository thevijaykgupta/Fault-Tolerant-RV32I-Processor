// Program counter. Synchronous active-low reset. A redirect overrides a hold.
module program_counter #(
  parameter [31:0] RESET_PC = 32'h8000_0000
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        advance,
  input  logic        redirect,
  input  logic [31:0] redirect_pc,
  output logic [31:0] pc
);
  always_ff @(posedge clk) begin
    if (!rst_n)        pc <= RESET_PC;
    else if (redirect) pc <= redirect_pc;
    else if (advance)  pc <= pc + 32'd4;
  end
endmodule
