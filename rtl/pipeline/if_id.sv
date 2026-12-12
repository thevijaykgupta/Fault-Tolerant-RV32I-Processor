// IF/ID boundary. The instruction itself is held in the instruction memory's
// read register, enabled by the same `en`.
module if_id (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        en,
  input  logic        flush,
  input  logic [31:0] pc_in,
  output logic        valid,
  output logic [31:0] pc
);
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      valid <= 1'b0; pc <= 32'b0;
    end else if (flush) begin
      valid <= 1'b0;
    end else if (en) begin
      valid <= 1'b1; pc <= pc_in;
    end
  end
endmodule
