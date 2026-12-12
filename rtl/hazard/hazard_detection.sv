// Stall and flush generation.
//  * load-use: a load in EX whose rd is needed by the instruction in ID
//    (one bubble; the value is then forwarded from MEM/WB).
//  * memory conflict: data memory is read from EX and written from MEM, so an
//    EX instruction that must read (load, or a sub-word store that needs
//    read-modify-write under ECC) waits while a store occupies MEM.
//  * control: a taken branch/jump resolved in EX flushes the two younger slots.
module hazard_detection (
  input  logic       id_valid,
  input  logic       id_uses_rs1,
  input  logic       id_uses_rs2,
  input  logic [4:0] id_rs1,
  input  logic [4:0] id_rs2,
  input  logic       ex_valid,
  input  logic       ex_mem_read,
  input  logic [4:0] ex_rd,
  input  logic       ex_needs_read,
  input  logic       mem_valid,
  input  logic       mem_mem_write,
  input  logic       ex_redirect,
  output logic       load_use_stall,
  output logic       mem_conflict_stall,
  output logic       control_flush
);
  assign load_use_stall = id_valid && ex_valid && ex_mem_read && (ex_rd != 5'd0) &&
                          ((id_uses_rs1 && id_rs1 == ex_rd) ||
                           (id_uses_rs2 && id_rs2 == ex_rd));
  assign mem_conflict_stall = ex_valid && ex_needs_read && mem_valid && mem_mem_write;
  assign control_flush = ex_redirect;
endmodule
