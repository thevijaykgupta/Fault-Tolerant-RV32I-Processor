// Register file storing a 39-bit SECDED codeword per register. Encodes on
// write, decodes and corrects on both read ports. x0 reads as codeword 0.
// raw_* is the storage-level access used only by the fault injector.
module ecc_register_file (
  input  logic        clk,
  input  logic [4:0]  rs1,
  input  logic [4:0]  rs2,
  input  logic [4:0]  rd,
  input  logic        write_enable,
  input  logic [31:0] write_data,
  output logic [31:0] read_data1,
  output logic [31:0] read_data2,
  output logic        sec_error1,
  output logic        ded_error1,
  output logic [5:0]  error_syndrome1,
  output logic        sec_error2,
  output logic        ded_error2,
  output logic [5:0]  error_syndrome2,
  input  logic        raw_write_enable,
  input  logic [4:0]  raw_rd,
  input  logic [38:0] raw_write_data,
  output logic [38:0] raw_read_data1
);
  logic [38:0] enc, cw1, cw2;

  ecc_encoder u_enc (.data_in(write_data), .codeword(enc));

  register_file #(.WIDTH(39)) u_store (
    .clk(clk), .rs1(rs1), .rs2(rs2),
    .rd(raw_write_enable ? raw_rd : rd),
    .write_enable(raw_write_enable | write_enable),
    .write_data(raw_write_enable ? raw_write_data : enc),
    .read_data1(cw1), .read_data2(cw2));

  ecc_decoder u_dec1 (.codeword(cw1), .corrected_data(read_data1), .sec_error(sec_error1),
                      .ded_error(ded_error1), .error_syndrome(error_syndrome1));
  ecc_decoder u_dec2 (.codeword(cw2), .corrected_data(read_data2), .sec_error(sec_error2),
                      .ded_error(ded_error2), .error_syndrome(error_syndrome2));

  assign raw_read_data1 = cw1;
endmodule
