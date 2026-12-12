// Synchronous-read instruction RAM (maps to block RAM). The read register acts
// as the instruction field of the IF/ID boundary. WIDTH is 32 (baseline) or 33
// (with parity).
module instruction_memory #(
  parameter WIDTH     = 32,
  parameter DEPTH     = 1024,
  parameter INIT_FILE = ""
) (
  input  logic                     clk,
  input  logic                     rd_en,
  input  logic [$clog2(DEPTH)-1:0] rd_addr,
  output logic [WIDTH-1:0]         rd_data,
  input  logic                     wr_en,
  input  logic [$clog2(DEPTH)-1:0] wr_addr,
  input  logic [WIDTH-1:0]         wr_data
);
  logic [WIDTH-1:0] mem [0:DEPTH-1];

  initial begin
    if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
  end

  always_ff @(posedge clk) begin
    if (wr_en) mem[wr_addr] <= wr_data;
    if (rd_en) rd_data <= mem[rd_addr];
  end
endmodule
