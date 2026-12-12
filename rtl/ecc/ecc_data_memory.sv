// Data RAM with one 39-bit SECDED codeword per 32-bit word.
// rd_en registers the codeword; the decoder outputs refer to that word.
// A write with a partial strobe is a read-modify-write: the parent must have
// read the same address on an earlier cycle. The parent must not assert wr_en
// for a partial write when ded_error is set.
module ecc_data_memory #(
  parameter DEPTH     = 1024,
  parameter INIT_FILE = ""     // 39-bit codewords in hex
) (
  input  logic                     clk,
  input  logic                     rd_en,
  input  logic [$clog2(DEPTH)-1:0] rd_addr,
  output logic [31:0]              rd_data,
  output logic                     sec_error,
  output logic                     ded_error,
  output logic [5:0]               error_syndrome,
  input  logic                     wr_en,
  input  logic [$clog2(DEPTH)-1:0] wr_addr,
  input  logic [3:0]               wr_strb,
  input  logic [31:0]              wr_data,
  input  logic                     raw_wr_en,
  input  logic [38:0]              raw_wr_data,
  output logic [38:0]              raw_rd_data
);
  logic [38:0] mem [0:DEPTH-1];
  logic [38:0] q, enc;
  logic [31:0] merged;
  integer i;

  initial begin
    if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
  end

  genvar g;
  generate
    for (g = 0; g < 4; g = g + 1) begin : lane
      assign merged[8*g +: 8] = wr_strb[g] ? wr_data[8*g +: 8] : rd_data[8*g +: 8];
    end
  endgenerate

  ecc_encoder u_enc (.data_in(merged), .codeword(enc));

  always_ff @(posedge clk) begin
    if (wr_en | raw_wr_en) mem[wr_addr] <= raw_wr_en ? raw_wr_data : enc;
    if (rd_en) q <= mem[rd_addr];
  end

  ecc_decoder u_dec (.codeword(q), .corrected_data(rd_data), .sec_error(sec_error),
                     .ded_error(ded_error), .error_syndrome(error_syndrome));
  assign raw_rd_data = q;
endmodule
