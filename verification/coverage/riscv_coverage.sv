`include "rv_defs.svh"
// Functional coverage as explicit bin counters (neither simulator used here
// supports covergroups). report() prints "COV <bin> <hits>"; scripts merge the
// runs and list unhit bins.
module riscv_coverage (
  input logic clk, rst_n, run, commit_valid,
  input logic id_adv, input logic [31:0] id_instr,
  input logic ex_fire, input logic ex_branch, taken, uses_rs1, uses_rs2,
  input logic [1:0] fwd_a, fwd_b, input logic load_use, mem_stall, ex_mem_read,
  input logic [1:0] reg_sec, input logic mem_sec, trap, input logic [3:0] trap_cause,
  input logic dp_mismatch, replay, rec_ok, rec_fail,
  input logic inj_valid, input logic [3:0] inj_target, input logic [38:0] inj_mask
);
  localparam NI = 40, NH = 14, NE = 11, NT = 9;
  integer c_instr [0:NI-1], c_haz [0:NH-1], c_ev [0:NE-1], c_inj [0:NT*3-1], c_bit_rf [0:38], c_bit_dm [0:38];
  logic [31:0] ex_instr;
  integer i;
  initial begin
    for (i = 0; i < NI; i++) c_instr[i] = 0;
    for (i = 0; i < NH; i++) c_haz[i] = 0;
    for (i = 0; i < NE; i++) c_ev[i] = 0;
    for (i = 0; i < NT*3; i++) c_inj[i] = 0;
    for (i = 0; i < 39; i++) begin c_bit_rf[i] = 0; c_bit_dm[i] = 0; end
  end

  function automatic integer kind(input logic [31:0] x);
    logic [2:0] f3; logic alt;
    f3 = x[14:12]; alt = x[30];
    kind = -1;
    case (x[6:0])
      7'h37: kind = 0;                                   // lui
      7'h17: kind = 1;                                   // auipc
      7'h6F: kind = 2;                                   // jal
      7'h67: kind = 3;                                   // jalr
      7'h63: kind = 4 + (f3 < 2 ? f3 : f3 - 2);          // 4..9 branches
      7'h03: kind = 10 + (f3 < 3 ? f3 : f3 - 1);         // 10..14 loads
      7'h23: kind = 15 + f3;                             // 15..17 stores
      7'h13: kind = (f3 == 5 && alt) ? 26 : 18 + f3;     // 18..26 op-imm
      7'h33: kind = (f3 == 0 && alt) ? 35 : (f3 == 5 && alt) ? 36 : 27 + f3;  // 27..36
      7'h0F: kind = 37;                                  // fence
      7'h73: kind = x[20] ? 39 : 38;                     // ebreak / ecall
      default: kind = -1;
    endcase
  endfunction

  function automatic integer ones(input logic [38:0] m);
    ones = 0;
    for (int k = 0; k < 39; k++) ones += m[k];
  endfunction

  always_ff @(posedge clk) begin
    if (id_adv) ex_instr <= id_instr;
    if (rst_n) begin
      if (ex_fire) begin
        if (kind(ex_instr) >= 0) c_instr[kind(ex_instr)]++;
        if (uses_rs1 && fwd_a == 2'b10) c_haz[0]++;
        if (uses_rs1 && fwd_a == 2'b01) c_haz[1]++;
        if (uses_rs2 && fwd_b == 2'b10) c_haz[2]++;
        if (uses_rs2 && fwd_b == 2'b01) c_haz[3]++;
        if (uses_rs1 && uses_rs2 && fwd_a != 0 && fwd_b != 0) c_haz[4]++;
        if (ex_branch && taken) c_haz[5]++;
        if (ex_branch && !taken) c_haz[6]++;
      end
      if (run && load_use && !mem_stall) c_haz[7]++;
      if (run && mem_stall && ex_mem_read) c_haz[8]++;
      if (run && mem_stall && !ex_mem_read) c_haz[9]++;   // sub-word store (RMW)
      if (run && mem_stall && load_use) c_haz[10]++;
      if (commit_valid && reg_sec == 1) c_haz[11]++;
      if (commit_valid && reg_sec == 2) c_haz[12]++;      // both operands corrected
      if (run && load_use && ex_branch) c_haz[13]++;      // unreachable by construction
      if (commit_valid && reg_sec != 0) c_ev[0]++;
      if (mem_sec) c_ev[1]++;
      if (trap && trap_cause == `CAUSE_REG_DED) c_ev[2]++;
      if (trap && trap_cause == `CAUSE_MEM_DED) c_ev[3]++;
      if (trap && trap_cause == `CAUSE_IPARITY) c_ev[4]++;
      if (ex_fire && dp_mismatch) c_ev[5]++;
      if (replay) c_ev[6]++;
      if (trap && trap_cause == `CAUSE_DATAPATH) c_ev[7]++;
      if (rec_ok) c_ev[8]++;
      if (rec_fail) c_ev[9]++;
      if (trap && trap_cause >= 5) c_ev[10]++;
      if (inj_valid && inj_target < NT) begin
        c_inj[inj_target*3 + (ones(inj_mask) == 1 ? 0 : ones(inj_mask) == 2 ? 1 : 2)]++;
        if (ones(inj_mask) == 1)
          for (int k = 0; k < 39; k++) if (inj_mask[k]) begin
            if (inj_target == `INJ_RF) c_bit_rf[k]++;
            if (inj_target == `INJ_DMEM) c_bit_dm[k]++;
          end
      end
    end
  end

  task report;
    string in_n [0:NI-1] = '{"lui","auipc","jal","jalr","beq","bne","blt","bge","bltu","bgeu","lb","lh","lw","lbu","lhu",
      "sb","sh","sw","addi","slli","slti","sltiu","xori","srli","ori","andi","srai","add","sll","slt","sltu","xor",
      "srl","or","and","sub","sra","fence","ecall","ebreak"};
    string hz_n [0:NH-1] = '{"fwd_rs1_exmem","fwd_rs1_memwb","fwd_rs2_exmem","fwd_rs2_memwb","fwd_both","branch_taken",
      "branch_not_taken","load_use_stall","memconflict_load","memconflict_subword_store","memconflict_with_load_use",
      "reg_sec_one_operand","reg_sec_two_operands","load_use_with_branch_in_ex"};
    string ev_n [0:NE-1] = '{"reg_single_corrected","mem_single_corrected","reg_double_trap","mem_double_trap",
      "iparity_trap","datapath_mismatch","replay","datapath_trap","recovery_ok","recovery_failed","software_trap"};
    string t_n [0:NT-1] = '{"rf","dmem","imem","alu","alu_chk","br_dec","br_tgt","operand","store"};
    for (int k = 0; k < NI; k++) $display("COV instr.%s %0d", in_n[k], c_instr[k]);
    for (int k = 0; k < NH; k++) $display("COV hazard.%s %0d", hz_n[k], c_haz[k]);
    for (int k = 0; k < NE; k++) $display("COV event.%s %0d", ev_n[k], c_ev[k]);
    for (int k = 0; k < NT; k++) begin
      $display("COV inject.%s.1bit %0d", t_n[k], c_inj[3*k]);
      if (k != 5) $display("COV inject.%s.2bit %0d", t_n[k], c_inj[3*k+1]);
      if (k != 5) $display("COV inject.%s.3plus %0d", t_n[k], c_inj[3*k+2]);
    end
    for (int k = 0; k < 39; k++) $display("COV rfbit.%0d %0d", k, c_bit_rf[k]);
    for (int k = 0; k < 39; k++) $display("COV dmbit.%0d %0d", k, c_bit_dm[k]);
  endtask
endmodule
