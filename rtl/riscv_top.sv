`include "rv_defs.svh"
// Five-stage RV32I core.
//   FT_ENABLE=0 : baseline (no protection)
//   FT_ENABLE=1 : ECC register file and data RAM, instruction parity,
//                 duplicated ALU/branch units, recovery controller
//   INJECT_ENABLE=1 adds the verification/demo fault injector to either build.
//
// Stages: IF (PC, instruction RAM) | ID (decode, parity check, register read
// and ECC decode) | EX (forwarding, execute, branch resolve, data-RAM read
// address) | MEM (data check/ECC decode, store, trap point) | WB.
// Every trap is taken in MEM, before the instruction commits.
module riscv_top #(
  parameter        FT_ENABLE     = 1,
  parameter        INJECT_ENABLE = 1,
  parameter        IMEM_DEPTH    = 4096,
  parameter        DMEM_DEPTH    = 4096,
  parameter        IMEM_INIT     = "",
  parameter        DMEM_INIT     = "",
  parameter [31:0] RESET_PC      = 32'h8000_0000,
  parameter [31:0] DMEM_BASE     = 32'h8001_0000,
  parameter        MAX_RETRY     = 3
) (
  input  logic        clk,
  input  logic        rst_n,

  // Fault handling configuration
  input  logic        handler_en,
  input  logic [31:0] handler_pc,

  // Instruction loader (use while rst_n is low)
  input  logic        ld_we,
  input  logic [31:0] ld_addr,
  input  logic [31:0] ld_data,

  // Fault-injection command port (ignored when INJECT_ENABLE=0)
  input  logic        inj_valid,
  input  logic [3:0]  inj_target,
  input  logic [31:0] inj_addr,
  input  logic [38:0] inj_mask,
  input  logic        inj_sticky,
  input  logic        inj_clear,
  output logic        inj_busy,

  // Status
  output logic        done,           // program wrote TOHOST
  output logic [31:0] tohost,
  output logic [31:0] gpio,
  output logic        halted,
  output logic        machine_check,
  output logic        instr_fault,    // pulse: instruction parity trap
  output logic        fault_detected,
  output logic [3:0]  fault_type,
  output logic        pipeline_flush,
  output logic        pipeline_stall,
  output logic        recovery_start,
  output logic        recovery_complete,
  output logic        sec_event,
  output logic [3:0]  mcause,
  output logic [31:0] mepc,

  // Performance counters
  input  logic [3:0]  perf_sel,
  output logic [31:0] perf_data,

  // Retirement trace
  output logic        commit_valid,
  output logic [31:0] commit_pc,
  output logic        commit_we,
  output logic [4:0]  commit_rd,
  output logic [31:0] commit_data
);
  localparam IAW = $clog2(IMEM_DEPTH);
  localparam DAW = $clog2(DMEM_DEPTH);

  // ------------------------------------------------------------------ signals
  // global control
  logic freeze, core_halted, done_q, done_stop, run;
  logic fetch_kill, tohost_wr;
  // injector
  logic        phase_write, phase_restore, phase_read;
  logic [3:0]  ij_target;
  logic [31:0] ij_addr;
  logic [38:0] ij_mask;
  logic [31:0] alu_mask, alu_chk_mask, br_tgt_mask, operand_mask, store_mask;
  logic        br_flip;
  logic        ij_rf, ij_dm, ij_im;
  // front end
  logic [31:0] pc;
  logic        if_id_valid;
  logic [31:0] if_id_pc;
  logic        adv_front, redirect, flush_front;
  logic [31:0] redirect_pc;
  logic [31:0] instr;
  logic        parity_err;
  // ID
  logic [6:0]  d_opcode, d_funct7;
  logic [4:0]  d_rd, d_rs1, d_rs2;
  logic [2:0]  d_funct3, c_imm_type;
  logic [3:0]  c_alu_op;
  logic [1:0]  c_src_a;
  logic        c_src_b_imm, c_reg_write, c_mem_read, c_mem_write, c_branch, c_jal, c_jalr,
               c_uses_rs1, c_uses_rs2, c_system, c_illegal;
  logic [31:0] d_imm;
  logic [3:0]  id_exc;
  logic        id_ok;
  logic [31:0] rf_rdata1, rf_rdata2, id_rs1_val, id_rs2_val;
  logic        rf_sec1, rf_sec2, rf_ded1, rf_ded2, id_byp1, id_byp2;
  // EX
  logic        ex_valid, ex_reg_write, ex_mem_read, ex_mem_write, ex_branch, ex_jal, ex_jalr,
               ex_uses_rs1, ex_uses_rs2, ex_src_b_imm, ex_rs1_sec, ex_rs2_sec, ex_rs1_ded, ex_rs2_ded;
  logic [31:0] ex_pc, ex_imm, ex_rs1_val, ex_rs2_val;
  logic [4:0]  ex_rs1, ex_rs2, ex_rd;
  logic [2:0]  ex_funct3;
  logic [3:0]  ex_alu_op, ex_exc_in, ex_exc;
  logic [1:0]  ex_src_a;
  logic [1:0]  fwd_a, fwd_b;
  logic [31:0] op_a, op_b, alu_a, alu_b, alu_y, br_target, ex_result;
  logic        br_taken, dp_mismatch, ex_reg_ded, ex_needs_read, ex_fire, ex_eval, ex_ctrl,
               br_redirect, target_misaligned, ex_kill_effects;
  logic [1:0]  ex_reg_sec;
  logic        load_use_stall, mem_stall, control_flush;
  // MEM
  logic        m_valid, m_reg_write, m_mem_read, m_mem_write, m_is_branch, m_taken;
  logic [31:0] m_pc, m_result, m_addr, m_store_data;
  logic [4:0]  m_rd;
  logic [2:0]  m_funct3;
  logic [3:0]  m_exc, mem_exc;
  logic [1:0]  m_reg_sec;
  logic        m_acc, m_is_mmio, m_in_dmem, m_misaligned, m_needs_old, mem_ded_ev, trap,
               store_commit, mem_sec_ev;
  logic [31:0] dm_rdata, load_raw, load_val, wb_in, st_data;
  logic [3:0]  st_strb;
  logic        dm_sec, dm_ded;
  logic [31:0] dm_off;
  // WB
  logic        w_valid, w_reg_write, w_is_branch, w_taken;
  logic [31:0] w_pc, w_result;
  logic [4:0]  w_rd;
  logic [1:0]  w_reg_sec;
  logic        rf_we;
  // recovery
  logic        replay, exhausted, take_handler, rec_failed;
  logic [31:0] rec_latency;

  assign run  = !freeze && !core_halted && !done_stop;
  assign ij_rf = (ij_target == `INJ_RF);
  assign ij_dm = (ij_target == `INJ_DMEM);
  assign ij_im = (ij_target == `INJ_IMEM);

  // ----------------------------------------------------------------------- IF
  assign adv_front   = run && !load_use_stall && !mem_stall && !fetch_kill;
  assign redirect    = run && (take_handler || replay || br_redirect);
  assign redirect_pc = take_handler ? handler_pc : replay ? ex_pc : br_target;
  assign flush_front = redirect || (run && (trap || fetch_kill));

  program_counter #(.RESET_PC(RESET_PC)) u_pc (
    .clk(clk), .rst_n(rst_n), .advance(adv_front), .redirect(redirect),
    .redirect_pc(redirect_pc), .pc(pc));

  if_id u_if_id (.clk(clk), .rst_n(rst_n), .en(adv_front), .flush(flush_front),
                 .pc_in(pc), .valid(if_id_valid), .pc(if_id_pc));

  // Instruction RAM port: fetch, loader, or injector (read-modify-write).
  logic           im_rd_en, im_wr_en;
  logic [IAW-1:0] im_rd_addr, im_wr_addr;
  assign im_rd_en   = (adv_front && !redirect) ||
                      (freeze && ij_im && (phase_read || phase_restore));
  assign im_rd_addr = (freeze && ij_im && phase_read)    ? ij_addr[IAW-1:0] :
                      (freeze && ij_im && phase_restore) ? if_id_pc[IAW+1:2] : pc[IAW+1:2];
  assign im_wr_en   = ld_we || (freeze && ij_im && phase_write);
  assign im_wr_addr = ld_we ? ld_addr[IAW-1:0] : ij_addr[IAW-1:0];

  generate
    if (FT_ENABLE != 0) begin : g_imem_on
      logic [32:0] word, load_word, wdata;
      instruction_protection u_prot (
        .load_instr(ld_data), .load_word(load_word), .fetch_word(word),
        .fetch_instr(instr), .parity_error(parity_err));
      assign wdata = ld_we ? load_word : (word ^ ij_mask[32:0]);
      instruction_memory #(.WIDTH(33), .DEPTH(IMEM_DEPTH), .INIT_FILE(IMEM_INIT)) u_ram (
        .clk(clk), .rd_en(im_rd_en), .rd_addr(im_rd_addr), .rd_data(word),
        .wr_en(im_wr_en), .wr_addr(im_wr_addr), .wr_data(wdata));
    end else begin : g_imem_off
      logic [31:0] word, wdata;
      assign instr      = word;
      assign parity_err = 1'b0;
      assign wdata      = ld_we ? ld_data : (word ^ ij_mask[31:0]);
      instruction_memory #(.WIDTH(32), .DEPTH(IMEM_DEPTH), .INIT_FILE(IMEM_INIT)) u_ram (
        .clk(clk), .rd_en(im_rd_en), .rd_addr(im_rd_addr), .rd_data(word),
        .wr_en(im_wr_en), .wr_addr(im_wr_addr), .wr_data(wdata));
    end
  endgenerate

  // ----------------------------------------------------------------------- ID
  instruction_decoder u_dec (.instr(instr), .opcode(d_opcode), .rd(d_rd), .funct3(d_funct3),
                             .rs1(d_rs1), .rs2(d_rs2), .funct7(d_funct7));
  control_unit u_ctrl (
    .instr(instr), .alu_op(c_alu_op), .src_a(c_src_a), .src_b_imm(c_src_b_imm),
    .imm_type(c_imm_type), .reg_write(c_reg_write), .mem_read(c_mem_read),
    .mem_write(c_mem_write), .branch(c_branch), .jal(c_jal), .jalr(c_jalr),
    .uses_rs1(c_uses_rs1), .uses_rs2(c_uses_rs2), .system(c_system), .illegal(c_illegal));
  immediate_generator u_imm (.instr(instr), .imm_type(c_imm_type), .imm(d_imm));

  logic fetch_oob;
  assign fetch_oob = (if_id_pc - RESET_PC) >= 32'(IMEM_DEPTH * 4);

  // A corrupted or illegal instruction keeps flowing as an inert slot that
  // carries only its trap cause.
  assign id_exc = !if_id_valid ? `CAUSE_NONE :
                  fetch_oob    ? `CAUSE_ACCESS :
                  parity_err   ? `CAUSE_IPARITY :
                  c_illegal    ? `CAUSE_ILLEGAL :
                  c_system     ? `CAUSE_ECALL : `CAUSE_NONE;
  assign id_ok  = if_id_valid && (id_exc == `CAUSE_NONE);

  assign rf_we = run && w_valid && w_reg_write && (w_rd != 5'd0);
  logic [4:0] rf_ra1;
  assign rf_ra1 = (freeze && ij_rf) ? ij_addr[4:0] : d_rs1;

  generate
    if (FT_ENABLE != 0) begin : g_rf_on
      logic [38:0] raw1;
      logic [5:0]  syn1, syn2;
      ecc_register_file u_rf (
        .clk(clk), .rs1(rf_ra1), .rs2(d_rs2), .rd(w_rd), .write_enable(rf_we),
        .write_data(w_result), .read_data1(rf_rdata1), .read_data2(rf_rdata2),
        .sec_error1(rf_sec1), .ded_error1(rf_ded1), .error_syndrome1(syn1),
        .sec_error2(rf_sec2), .ded_error2(rf_ded2), .error_syndrome2(syn2),
        .raw_write_enable(freeze && ij_rf && phase_write), .raw_rd(ij_addr[4:0]),
        .raw_write_data(raw1 ^ ij_mask), .raw_read_data1(raw1));
    end else begin : g_rf_off
      logic inj_wr;
      assign inj_wr  = freeze && ij_rf && phase_write;
      assign rf_sec1 = 1'b0;
      assign rf_sec2 = 1'b0;
      assign rf_ded1 = 1'b0;
      assign rf_ded2 = 1'b0;
      register_file #(.WIDTH(32)) u_rf (
        .clk(clk), .rs1(rf_ra1), .rs2(d_rs2),
        .rd(inj_wr ? ij_addr[4:0] : w_rd), .write_enable(inj_wr || rf_we),
        .write_data(inj_wr ? (rf_rdata1 ^ ij_mask[31:0]) : w_result),
        .read_data1(rf_rdata1), .read_data2(rf_rdata2));
    end
  endgenerate

  // Same-cycle writeback bypass: the new value supersedes the stored one, so
  // any ECC flag on the stale copy is dropped.
  assign id_byp1    = rf_we && (w_rd == d_rs1);
  assign id_byp2    = rf_we && (w_rd == d_rs2);
  assign id_rs1_val = id_byp1 ? w_result : rf_rdata1;
  assign id_rs2_val = id_byp2 ? w_result : rf_rdata2;

  id_ex u_id_ex (
    .clk(clk), .rst_n(rst_n),
    .en(run && !mem_stall),
    .flush(flush_front || (run && load_use_stall && !mem_stall)),
    .capture(run && mem_stall),
    .cap_rs1_fwd(fwd_a != 2'b00), .cap_rs2_fwd(fwd_b != 2'b00),
    .cap_rs1_val(op_a), .cap_rs2_val(op_b),
    .d_valid(if_id_valid), .d_pc(if_id_pc), .d_imm(d_imm), .d_rs1(d_rs1), .d_rs2(d_rs2),
    .d_rd(d_rd), .d_funct3(d_funct3), .d_alu_op(c_alu_op), .d_src_a(c_src_a),
    .d_src_b_imm(c_src_b_imm),
    .d_reg_write(c_reg_write && id_ok), .d_mem_read(c_mem_read && id_ok),
    .d_mem_write(c_mem_write && id_ok), .d_branch(c_branch && id_ok),
    .d_jal(c_jal && id_ok), .d_jalr(c_jalr && id_ok),
    .d_uses_rs1(c_uses_rs1 && id_ok), .d_uses_rs2(c_uses_rs2 && id_ok), .d_exc(id_exc),
    .d_rs1_val(id_rs1_val), .d_rs2_val(id_rs2_val),
    .d_rs1_sec(rf_sec1 && !id_byp1), .d_rs2_sec(rf_sec2 && !id_byp2),
    .d_rs1_ded(rf_ded1 && !id_byp1), .d_rs2_ded(rf_ded2 && !id_byp2),
    .q_valid(ex_valid), .q_pc(ex_pc), .q_imm(ex_imm), .q_rs1(ex_rs1), .q_rs2(ex_rs2),
    .q_rd(ex_rd), .q_funct3(ex_funct3), .q_alu_op(ex_alu_op), .q_src_a(ex_src_a),
    .q_src_b_imm(ex_src_b_imm), .q_reg_write(ex_reg_write), .q_mem_read(ex_mem_read),
    .q_mem_write(ex_mem_write), .q_branch(ex_branch), .q_jal(ex_jal), .q_jalr(ex_jalr),
    .q_uses_rs1(ex_uses_rs1), .q_uses_rs2(ex_uses_rs2), .q_exc(ex_exc_in),
    .q_rs1_val(ex_rs1_val), .q_rs2_val(ex_rs2_val), .q_rs1_sec(ex_rs1_sec),
    .q_rs2_sec(ex_rs2_sec), .q_rs1_ded(ex_rs1_ded), .q_rs2_ded(ex_rs2_ded));

  hazard_detection u_hazard (
    .id_valid(if_id_valid), .id_uses_rs1(c_uses_rs1 && id_ok), .id_uses_rs2(c_uses_rs2 && id_ok),
    .id_rs1(d_rs1), .id_rs2(d_rs2), .ex_valid(ex_valid), .ex_mem_read(ex_mem_read),
    .ex_rd(ex_rd), .ex_needs_read(ex_needs_read), .mem_valid(m_valid),
    .mem_mem_write(m_mem_write), .ex_redirect(br_redirect),
    .load_use_stall(load_use_stall), .mem_conflict_stall(mem_stall),
    .control_flush(control_flush));

  // ----------------------------------------------------------------------- EX
  forwarding_unit u_fwd (
    .ex_rs1(ex_rs1), .ex_rs2(ex_rs2), .mem_valid(m_valid), .mem_reg_write(m_reg_write),
    .mem_is_load(m_mem_read), .mem_rd(m_rd), .wb_valid(w_valid), .wb_reg_write(w_reg_write),
    .wb_rd(w_rd), .fwd_a(fwd_a), .fwd_b(fwd_b));

  assign op_a = (fwd_a == 2'b10) ? m_result : (fwd_a == 2'b01) ? w_result : ex_rs1_val;
  assign op_b = (fwd_b == 2'b10) ? m_result : (fwd_b == 2'b01) ? w_result : ex_rs2_val;

  logic [31:0] op_a_x;
  assign op_a_x = op_a ^ operand_mask;
  assign alu_a  = (ex_src_a == `SRCA_PC) ? ex_pc : (ex_src_a == `SRCA_ZERO) ? 32'd0 : op_a_x;
  assign alu_b  = ex_src_b_imm ? ex_imm : op_b;
  assign ex_ctrl = ex_branch || ex_jal || ex_jalr;

  generate
    if (FT_ENABLE != 0) begin : g_ex_on
      datapath_checker u_chk (
        .alu_op(ex_alu_op), .alu_a(alu_a), .alu_b(alu_b), .funct3(ex_funct3),
        .is_branch(ex_branch), .is_jal(ex_jal), .is_jalr(ex_jalr),
        .rs1_val(op_a_x), .rs2_val(op_b), .pc(ex_pc), .imm(ex_imm),
        .inj_alu_primary(alu_mask), .inj_alu_redundant(alu_chk_mask),
        .inj_branch_taken(br_flip && ex_ctrl), .inj_branch_target(ex_ctrl ? br_tgt_mask : 32'd0),
        .result(alu_y), .taken(br_taken), .target(br_target), .mismatch(dp_mismatch));
    end else begin : g_ex_off
      logic [31:0] y, t;
      logic        k;
      alu u_alu (.op(ex_alu_op), .a(alu_a), .b(alu_b), .y(y));
      branch_unit u_br (.funct3(ex_funct3), .is_branch(ex_branch), .is_jal(ex_jal),
                        .is_jalr(ex_jalr), .rs1_val(op_a_x), .rs2_val(op_b), .pc(ex_pc),
                        .imm(ex_imm), .taken(k), .target(t));
      assign alu_y       = y ^ alu_mask;
      assign br_taken    = k ^ (br_flip && ex_ctrl);
      assign br_target   = t ^ (ex_ctrl ? br_tgt_mask : 32'd0);
      assign dp_mismatch = 1'b0;
    end
  endgenerate

  // A register-file double-bit error matters only if the value is actually
  // used from the register file (not replaced by forwarding).
  assign ex_reg_ded = ex_valid && ((ex_uses_rs1 && fwd_a == 2'b00 && ex_rs1_ded) ||
                                   (ex_uses_rs2 && fwd_b == 2'b00 && ex_rs2_ded));
  assign ex_reg_sec = {1'b0, ex_uses_rs1 && fwd_a == 2'b00 && ex_rs1_sec} +
                      {1'b0, ex_uses_rs2 && fwd_b == 2'b00 && ex_rs2_sec};

  // Reading the old word is needed by loads and, with ECC, by sub-word stores.
  assign ex_needs_read = ex_mem_read ||
                         (FT_ENABLE != 0 && ex_mem_write && ex_funct3[1:0] != 2'b10);

  assign ex_fire = run && ex_valid && !mem_stall && !trap && !fetch_kill;
  assign ex_eval = ex_fire && (ex_exc_in == `CAUSE_NONE) && !ex_reg_ded;
  assign target_misaligned = br_taken && br_target[1:0] != 2'b00;
  assign br_redirect = ex_eval && ex_ctrl && br_taken && !dp_mismatch && !target_misaligned;

  assign ex_exc = (ex_exc_in != `CAUSE_NONE) ? ex_exc_in :
                  ex_reg_ded                 ? `CAUSE_REG_DED :
                  dp_mismatch                ? `CAUSE_DATAPATH :
                  (ex_ctrl && target_misaligned) ? `CAUSE_MISALIGN : `CAUSE_NONE;
  assign ex_kill_effects = (ex_exc != `CAUSE_NONE);
  assign ex_result = (ex_jal || ex_jalr) ? ex_pc + 32'd4 : alu_y;

  ex_mem u_ex_mem (
    .clk(clk), .rst_n(rst_n), .en(run),
    .flush(run && (trap || replay || mem_stall || fetch_kill)),
    .d_valid(ex_valid), .d_pc(ex_pc), .d_result(ex_result), .d_addr(alu_y),
    .d_store_data(op_b ^ store_mask), .d_rd(ex_rd), .d_funct3(ex_funct3),
    .d_reg_write(ex_reg_write && !ex_kill_effects),
    .d_mem_read(ex_mem_read && !ex_kill_effects),
    .d_mem_write(ex_mem_write && !ex_kill_effects),
    .d_exc(ex_valid ? ex_exc : `CAUSE_NONE), .d_reg_sec(ex_reg_sec),
    .d_is_branch(ex_ctrl && !ex_kill_effects), .d_taken(br_redirect),
    .q_valid(m_valid), .q_pc(m_pc), .q_result(m_result), .q_addr(m_addr),
    .q_store_data(m_store_data), .q_rd(m_rd), .q_funct3(m_funct3),
    .q_reg_write(m_reg_write), .q_mem_read(m_mem_read), .q_mem_write(m_mem_write),
    .q_exc(m_exc), .q_reg_sec(m_reg_sec), .q_is_branch(m_is_branch), .q_taken(m_taken));

  // ---------------------------------------------------------------------- MEM
  assign dm_off    = m_addr - DMEM_BASE;
  assign m_acc     = m_mem_read || m_mem_write;
  assign m_is_mmio = (m_addr[31:12] == `MMIO_PAGE);
  assign m_in_dmem = dm_off < 32'(DMEM_DEPTH * 4);
  assign m_misaligned = m_acc && ((m_funct3[1:0] == 2'b01 && m_addr[0]) ||
                                  (m_funct3[1:0] == 2'b10 && m_addr[1:0] != 2'b00));
  assign m_needs_old = m_mem_read || (m_mem_write && m_funct3[1:0] != 2'b10);
  assign mem_ded_ev  = m_needs_old && m_in_dmem && !m_misaligned && dm_ded;

  assign mem_exc = (m_exc != `CAUSE_NONE) ? m_exc :
                   m_misaligned           ? `CAUSE_MISALIGN :
                   (m_acc && !m_in_dmem && !m_is_mmio)              ? `CAUSE_ACCESS :
                   (m_acc && m_is_mmio && m_funct3[1:0] != 2'b10)   ? `CAUSE_ACCESS :
                   mem_ded_ev             ? `CAUSE_MEM_DED : `CAUSE_NONE;
  assign trap         = run && m_valid && (mem_exc != `CAUSE_NONE);
  assign store_commit = run && m_valid && m_mem_write && (mem_exc == `CAUSE_NONE);
  assign mem_sec_ev   = run && m_valid && m_needs_old && m_in_dmem &&
                        (mem_exc == `CAUSE_NONE) && dm_sec;

  // byte-lane placement
  always_comb begin
    case (m_funct3[1:0])
      2'b00: begin st_data = {4{m_store_data[7:0]}};  st_strb = 4'b0001 << m_addr[1:0]; end
      2'b01: begin st_data = {2{m_store_data[15:0]}}; st_strb = m_addr[1] ? 4'b1100 : 4'b0011; end
      default: begin st_data = m_store_data;          st_strb = 4'b1111; end
    endcase
  end

  // Data RAM port: EX read address, MEM write, or injector.
  logic           dm_rd_en, dm_wr_en;
  logic [DAW-1:0] dm_rd_addr, dm_wr_addr;
  logic [31:0]    ex_off;
  assign ex_off     = alu_y - DMEM_BASE;
  assign dm_rd_en   = (run && ex_valid && ex_needs_read && !mem_stall) ||
                      (freeze && ij_dm && (phase_read || phase_restore));
  assign dm_rd_addr = (freeze && ij_dm && phase_read)    ? ij_addr[DAW-1:0] :
                      (freeze && ij_dm && phase_restore) ? dm_off[DAW+1:2] : ex_off[DAW+1:2];
  assign dm_wr_en   = store_commit && m_in_dmem;
  assign dm_wr_addr = (freeze && ij_dm) ? ij_addr[DAW-1:0] : dm_off[DAW+1:2];

  generate
    if (FT_ENABLE != 0) begin : g_dmem_on
      logic [38:0] raw;
      logic [5:0]  syn;
      ecc_data_memory #(.DEPTH(DMEM_DEPTH), .INIT_FILE(DMEM_INIT)) u_ram (
        .clk(clk), .rd_en(dm_rd_en), .rd_addr(dm_rd_addr), .rd_data(dm_rdata),
        .sec_error(dm_sec), .ded_error(dm_ded), .error_syndrome(syn),
        .wr_en(dm_wr_en), .wr_addr(dm_wr_addr), .wr_strb(st_strb), .wr_data(st_data),
        .raw_wr_en(freeze && ij_dm && phase_write), .raw_wr_data(raw ^ ij_mask),
        .raw_rd_data(raw));
    end else begin : g_dmem_off
      logic inj_wr;
      assign inj_wr = freeze && ij_dm && phase_write;
      assign dm_sec = 1'b0;
      assign dm_ded = 1'b0;
      data_memory #(.DEPTH(DMEM_DEPTH), .INIT_FILE(DMEM_INIT)) u_ram (
        .clk(clk), .rd_en(dm_rd_en), .rd_addr(dm_rd_addr), .rd_data(dm_rdata),
        .wr_en(dm_wr_en || inj_wr), .wr_addr(dm_wr_addr),
        .wr_strb(inj_wr ? 4'b1111 : st_strb),
        .wr_data(inj_wr ? (dm_rdata ^ ij_mask[31:0]) : st_data));
    end
  endgenerate

  // loads (data RAM or MMIO)
  always_comb begin
    case (m_addr[11:0])
      `MMIO_GPIO:   load_raw = gpio;
      `MMIO_MCAUSE: load_raw = {28'd0, mcause};
      `MMIO_MEPC:   load_raw = mepc;
      default:      load_raw = 32'd0;
    endcase
    if (!m_is_mmio) load_raw = dm_rdata;
  end
  logic [7:0]  ld_byte;
  logic [15:0] ld_half;
  assign ld_byte = load_raw[8*m_addr[1:0] +: 8];
  assign ld_half = m_addr[1] ? load_raw[31:16] : load_raw[15:0];
  always_comb begin
    case (m_funct3)
      3'b000:  load_val = {{24{ld_byte[7]}}, ld_byte};
      3'b001:  load_val = {{16{ld_half[15]}}, ld_half};
      3'b100:  load_val = {24'd0, ld_byte};
      3'b101:  load_val = {16'd0, ld_half};
      default: load_val = load_raw;
    endcase
  end
  assign wb_in = m_mem_read ? load_val : m_result;

  // MMIO writes and program end
  logic fault_ack;
  assign fault_ack  = store_commit && m_is_mmio && m_addr[11:0] == `MMIO_FAULTACK;
  assign tohost_wr  = store_commit && m_is_mmio && m_addr[11:0] == `MMIO_TOHOST;
  assign fetch_kill = tohost_wr || done_q;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      gpio <= 32'd0; tohost <= 32'd0; done_q <= 1'b0; done_stop <= 1'b0;
    end else begin
      if (store_commit && m_is_mmio && m_addr[11:0] == `MMIO_GPIO) gpio <= m_store_data;
      if (tohost_wr) begin tohost <= m_store_data; done_q <= 1'b1; end
      if (done_q && !freeze) done_stop <= 1'b1;   // after the store has retired
    end
  end
  assign done = done_stop;

  mem_wb u_mem_wb (
    .clk(clk), .rst_n(rst_n), .en(run), .flush(trap),
    .d_valid(m_valid), .d_pc(m_pc), .d_result(wb_in), .d_rd(m_rd), .d_reg_write(m_reg_write),
    .d_reg_sec(m_reg_sec), .d_is_branch(m_is_branch), .d_taken(m_taken),
    .q_valid(w_valid), .q_pc(w_pc), .q_result(w_result), .q_rd(w_rd),
    .q_reg_write(w_reg_write), .q_reg_sec(w_reg_sec), .q_is_branch(w_is_branch),
    .q_taken(w_taken));

  // ----------------------------------------------------------------------- WB
  assign commit_valid = run && w_valid;
  assign commit_pc    = w_pc;
  assign commit_we    = rf_we;
  assign commit_rd    = w_rd;
  assign commit_data  = w_result;

  // ------------------------------------------------------ recovery controller
  generate
    if (FT_ENABLE != 0) begin : g_rec_on
      recovery_controller #(.MAX_RETRY(MAX_RETRY)) u_rec (
        .clk(clk), .rst_n(rst_n), .en(run), .handler_en(handler_en),
        .ex_mismatch(ex_eval && dp_mismatch), .ex_pass(ex_eval && !dp_mismatch),
        .ex_pc(ex_pc), .trap(trap), .trap_cause(mem_exc), .trap_pc(m_pc),
        .fault_ack(fault_ack), .replay(replay), .exhausted(exhausted),
        .take_handler(take_handler), .fault_detected(fault_detected),
        .fault_type(fault_type), .pipeline_flush(pipeline_flush),
        .pipeline_stall(pipeline_stall), .recovery_start(recovery_start),
        .recovery_complete(recovery_complete), .recovery_failed(rec_failed),
        .machine_check(machine_check), .halted(core_halted), .mcause(mcause),
        .mepc(mepc), .latency(rec_latency));
    end else begin : g_rec_off
      // Baseline: any architectural trap halts.
      logic       h;
      logic [3:0] cause_q;
      logic [31:0] epc_q;
      always_ff @(posedge clk) begin
        if (!rst_n)    begin h <= 1'b0; cause_q <= 4'd0; epc_q <= 32'd0; end
        else if (trap) begin h <= 1'b1; cause_q <= mem_exc; epc_q <= m_pc; end
      end
      assign core_halted = h;
      assign mcause = cause_q;
      assign mepc = epc_q;
      assign replay = 1'b0;
      assign exhausted = 1'b0;
      assign take_handler = 1'b0;
      assign fault_detected = 1'b0;
      assign fault_type = 4'd0;
      assign pipeline_flush = trap;
      assign pipeline_stall = h;
      assign recovery_start = 1'b0;
      assign recovery_complete = 1'b0;
      assign rec_failed = 1'b0;
      assign machine_check = 1'b0;
      assign rec_latency = 32'd0;
    end
  endgenerate
  assign halted      = core_halted;
  assign instr_fault = trap && (mem_exc == `CAUSE_IPARITY);

  // ------------------------------------------------------------ fault injector
  generate
    if (INJECT_ENABLE != 0) begin : g_inj_on
      fault_injector u_inj (
        .clk(clk), .rst_n(rst_n), .cmd_valid(inj_valid), .cmd_target(inj_target),
        .cmd_addr(inj_addr), .cmd_mask(inj_mask), .cmd_sticky(inj_sticky),
        .cmd_clear(inj_clear), .busy(inj_busy), .freeze(freeze), .phase_read(phase_read),
        .phase_write(phase_write), .phase_restore(phase_restore), .target(ij_target),
        .addr(ij_addr), .mask(ij_mask), .ex_fire(ex_eval), .ex_is_ctrl(ex_ctrl),
        .ex_is_store(ex_mem_write), .alu_mask(alu_mask), .alu_chk_mask(alu_chk_mask),
        .br_flip(br_flip), .br_target_mask(br_tgt_mask), .operand_mask(operand_mask),
        .store_mask(store_mask));
    end else begin : g_inj_off
      assign inj_busy = 1'b0;
      assign freeze = 1'b0;
      assign phase_read = 1'b0;
      assign phase_write = 1'b0;
      assign phase_restore = 1'b0;
      assign ij_target = 4'd0;
      assign ij_addr = 32'd0;
      assign ij_mask = 39'd0;
      assign alu_mask = 32'd0;
      assign alu_chk_mask = 32'd0;
      assign br_flip = 1'b0;
      assign br_tgt_mask = 32'd0;
      assign operand_mask = 32'd0;
      assign store_mask = 32'd0;
    end
  endgenerate

  // ------------------------------------------------------- performance counters
  logic [1:0] sec_count;
  assign sec_count = ((commit_valid) ? w_reg_sec : 2'd0) + {1'b0, mem_sec_ev};
  assign sec_event = (sec_count != 2'd0);

  performance_counters u_perf (
    .clk(clk), .rst_n(rst_n), .cycle_en(run), .retire(commit_valid),
    .stall(run && !trap && !replay && (mem_stall || load_use_stall)),
    .flush(pipeline_flush || (run && br_redirect)),
    .branch(commit_valid && w_is_branch), .taken(commit_valid && w_taken),
    .sec_count(sec_count),
    .ded(trap && (mem_exc == `CAUSE_REG_DED || mem_exc == `CAUSE_MEM_DED)),
    .iparity(instr_fault), .dp_mismatch(run && ex_eval && dp_mismatch),
    .rec_ok(recovery_complete), .rec_fail(rec_failed), .rec_latency(rec_latency),
    .sel(perf_sel), .data(perf_data));
endmodule
