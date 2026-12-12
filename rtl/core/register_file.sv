// 32-entry register array: two asynchronous read ports, one write port, x0
// hard-wired to zero. WIDTH is 32 (baseline) or 39 (ECC codewords). Same-cycle
// write-to-read bypass is done by the parent so ECC status can follow the data.
module register_file #(
  parameter WIDTH = 32
) (
  input  logic             clk,
  input  logic [4:0]       rs1,
  input  logic [4:0]       rs2,
  input  logic [4:0]       rd,
  input  logic             write_enable,
  input  logic [WIDTH-1:0] write_data,
  output logic [WIDTH-1:0] read_data1,
  output logic [WIDTH-1:0] read_data2
);
  logic [WIDTH-1:0] regs [0:31];
  integer i;
  initial for (i = 0; i < 32; i = i + 1) regs[i] = {WIDTH{1'b0}};

  always_ff @(posedge clk) begin
    if (write_enable && rd != 5'd0) regs[rd] <= write_data;
  end

  assign read_data1 = (rs1 == 5'd0) ? {WIDTH{1'b0}} : regs[rs1];
  assign read_data2 = (rs2 == 5'd0) ? {WIDTH{1'b0}} : regs[rs2];
endmodule
