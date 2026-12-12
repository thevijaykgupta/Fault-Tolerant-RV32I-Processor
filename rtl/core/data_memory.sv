// Unprotected data RAM used by the baseline processor: four byte lanes with a
// synchronous read. Port list matches ecc_data_memory (status tied off).
module data_memory #(
  parameter DEPTH     = 1024,
  parameter INIT_FILE = ""     // prefix; lanes load <prefix>.b0 .. .b3
) (
  input  logic                     clk,
  input  logic                     rd_en,
  input  logic [$clog2(DEPTH)-1:0] rd_addr,
  output logic [31:0]              rd_data,
  input  logic                     wr_en,
  input  logic [$clog2(DEPTH)-1:0] wr_addr,
  input  logic [3:0]               wr_strb,
  input  logic [31:0]              wr_data
);
  genvar g;
  generate
    for (g = 0; g < 4; g = g + 1) begin : lane
      logic [7:0] mem [0:DEPTH-1];
      logic [7:0] q;
      initial begin
        if (INIT_FILE != "") begin
          if (g == 0) $readmemh({INIT_FILE, ".b0"}, mem);
          if (g == 1) $readmemh({INIT_FILE, ".b1"}, mem);
          if (g == 2) $readmemh({INIT_FILE, ".b2"}, mem);
          if (g == 3) $readmemh({INIT_FILE, ".b3"}, mem);
        end
      end
      always_ff @(posedge clk) begin
        if (wr_en && wr_strb[g]) mem[wr_addr] <= wr_data[8*g +: 8];
        if (rd_en) q <= mem[rd_addr];
      end
      assign rd_data[8*g +: 8] = q;
    end
  endgenerate
endmodule
