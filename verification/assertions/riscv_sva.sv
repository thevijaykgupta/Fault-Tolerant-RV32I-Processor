`include "rv_defs.svh"
// System assertions (Verilator --assert). Bound by hierarchical reference in
// tb_top. A failing assertion stops the simulation.
module riscv_sva #(parameter FT = 1) (
  input logic clk, rst_n, run,
  input logic id_valid, input logic [3:0] id_exc, input logic [4:0] rf_ra1, id_rs1, id_rs2,
  input logic [31:0] rf_rdata1, rf_rdata2,
  input logic ex_valid, input logic [3:0] ex_exc, input logic flush_front, redirect, if_id_valid,
  input logic m_valid, input logic [3:0] m_exc, mem_exc, input logic m_mem_write, m_reg_write, m_mem_read,
  input logic [31:0] m_pc, input logic trap, store_commit, mem_ded,
  input logic w_valid, w_reg_write, rf_we, input logic [4:0] w_rd,
  input logic replay, take_handler, halted, fault_detected, dp_mismatch, ex_eval, commit_valid, no_faults
);
  // x0 always reads as zero
  a_x0_p1: assert property (@(posedge clk) disable iff (!rst_n) (rf_ra1 == 0) |-> (rf_rdata1 == 0));
  a_x0_p2: assert property (@(posedge clk) disable iff (!rst_n) (id_rs2 == 0) |-> (rf_rdata2 == 0));
  // invalid or faulted slots carry no side effects
  a_inv_mem: assert property (@(posedge clk) disable iff (!rst_n) !m_valid |-> (!m_mem_write && !m_reg_write && !m_mem_read));
  a_inv_wb:  assert property (@(posedge clk) disable iff (!rst_n) !w_valid |-> !w_reg_write);
  a_inv_rf:  assert property (@(posedge clk) disable iff (!rst_n) rf_we |-> (w_valid && w_reg_write && w_rd != 0));
  a_exc_ex:  assert property (@(posedge clk) disable iff (!rst_n) (m_valid && m_exc != 0) |-> (!m_mem_write && !m_reg_write));
  // an instruction that traps (incl. uncorrectable ECC) never commits
  a_trap_nostore: assert property (@(posedge clk) disable iff (!rst_n) trap |-> !store_commit);
  a_trap_nowb:    assert property (@(posedge clk) disable iff (!rst_n) trap |=> !w_valid);
  a_ded_traps:    assert property (@(posedge clk) disable iff (!rst_n) (run && m_valid && mem_ded) |-> trap);
  // flush invalidates the younger slots
  a_flush:  assert property (@(posedge clk) disable iff (!rst_n) flush_front |=> (!if_id_valid && !ex_valid));
  a_replay: assert property (@(posedge clk) disable iff (!rst_n) replay |=> (!m_valid && !ex_valid && !if_id_valid));
  // a store leaves MEM in the cycle it writes, so it cannot write twice
  a_store_once: assert property (@(posedge clk) disable iff (!rst_n)
      store_commit |=> !(m_valid && m_mem_write && m_pc == $past(m_pc)));
  // every detected fault leads to a defined state
  a_trap_state: assert property (@(posedge clk) disable iff (!rst_n) (trap && !take_handler && FT == 1) |=> halted);
  a_mismatch:   assert property (@(posedge clk) disable iff (!rst_n)
      (FT == 1 && ex_eval && dp_mismatch) |-> (replay || ex_exc == `CAUSE_DATAPATH));
  // fault-free runs never raise a hardware fault
  a_quiet: assert property (@(posedge clk) disable iff (!rst_n)
      no_faults |-> (!fault_detected && !replay && !(trap && mem_exc >= 1 && mem_exc <= 4)));
endmodule

// "Corrected data equals what was written": shadow copies of the register file
// and of every data word written since reset, compared with what the pipeline
// consumes whenever the decoder does not flag the word as uncorrectable.
// Valid only for the protected build.
module ecc_shadow_checker #(parameter DDEPTH = 4096) (
  input logic clk, rst_n,
  input logic rf_we, input logic [4:0] w_rd, input logic [31:0] w_result,
  input logic [4:0] rs1, rs2, input logic [31:0] rd1, rd2, input logic ded1, ded2, input logic port_normal,
  input logic dm_wr, input logic [31:0] dm_off, input logic [3:0] st_strb, input logic [31:0] st_data,
  input logic dm_use, input logic [31:0] dm_rdata, input logic dm_ded
);
  logic [31:0] sr [0:31];
  logic [31:0] sm [0:DDEPTH-1];
  logic        sr_v [0:31];
  logic [3:0]  sm_v [0:DDEPTH-1];
  integer i;
  // Three or more flips in one codeword exceed SECDED: tests that inject them
  // pass +allow_miscorrect, everything else treats a mismatch as fatal.
  logic allow;
  initial allow = $test$plusargs("allow_miscorrect");
  initial begin
    for (i = 0; i < 32; i++) begin sr_v[i] = 0; sr[i] = 0; end
    for (i = 0; i < DDEPTH; i++) begin sm_v[i] = 0; sm[i] = 0; end
  end
  logic [$clog2(DDEPTH)-1:0] w;
  assign w = dm_off[$clog2(DDEPTH)+1:2];

  always_ff @(posedge clk) if (rst_n) begin
    if (port_normal) begin
      if (rs1 != 0 && sr_v[rs1] && !ded1) a_rf1: assert (allow || rd1 == sr[rs1]) else $error("RF port1 x%0d", rs1);
      if (rs2 != 0 && sr_v[rs2] && !ded2) a_rf2: assert (allow || rd2 == sr[rs2]) else $error("RF port2 x%0d", rs2);
    end
    if (dm_use && !dm_ded)
      for (int b = 0; b < 4; b++)
        if (sm_v[w][b]) a_dm: assert (allow || dm_rdata[8*b +: 8] == sm[w][8*b +: 8]) else $error("DMEM word %0d", w);
    if (rf_we) begin sr[w_rd] <= w_result; sr_v[w_rd] <= 1; end
    if (dm_wr)
      for (int b = 0; b < 4; b++)
        if (st_strb[b]) begin sm[w][8*b +: 8] <= st_data[8*b +: 8]; sm_v[w][b] <= 1; end
  end
endmodule
