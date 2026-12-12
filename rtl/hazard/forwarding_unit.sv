// Selects the source of each EX operand.
//   2'b10 : EX/MEM result ("EX-to-EX")
//   2'b01 : MEM/WB result ("MEM-to-EX")
//   2'b00 : value read in ID
// The younger producer (EX/MEM) wins. x0 is never forwarded.
module forwarding_unit (
  input  logic [4:0] ex_rs1,
  input  logic [4:0] ex_rs2,
  input  logic       mem_valid,
  input  logic       mem_reg_write,
  input  logic       mem_is_load,
  input  logic [4:0] mem_rd,
  input  logic       wb_valid,
  input  logic       wb_reg_write,
  input  logic [4:0] wb_rd,
  output logic [1:0] fwd_a,
  output logic [1:0] fwd_b
);
  logic mem_ok, wb_ok;
  assign mem_ok = mem_valid && mem_reg_write && !mem_is_load && (mem_rd != 5'd0);
  assign wb_ok  = wb_valid && wb_reg_write && (wb_rd != 5'd0);

  assign fwd_a = (mem_ok && mem_rd == ex_rs1) ? 2'b10 :
                 (wb_ok  && wb_rd  == ex_rs1) ? 2'b01 : 2'b00;
  assign fwd_b = (mem_ok && mem_rd == ex_rs2) ? 2'b10 :
                 (wb_ok  && wb_rd  == ex_rs2) ? 2'b01 : 2'b00;
endmodule
