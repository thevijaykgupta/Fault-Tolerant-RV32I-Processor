`timescale 1ns/1ps
// System testbench. Behaviour is controlled by plusargs:
//   +imem=F +dmem=F        memory images       +loader      load code through the ld_* port
//   +maxcycles=N           watchdog            +trace=F     retirement trace
//   +handler_en +handler_pc=H                  +inj=F       injection schedule
//   +dump=F                final raw register file and data RAM
module tb_top;
`ifdef TB_FT
  localparam FT = 1;
`else
  localparam FT = 0;
`endif
  parameter IDEPTH = 4096;
  parameter DDEPTH = 4096;

  logic clk = 0;
  always #5 clk = ~clk;

  logic        rst_n = 0, handler_en = 0, ld_we = 0, inj_valid = 0, inj_sticky = 0, inj_clear = 0;
  logic [31:0] handler_pc = 0, ld_addr = 0, ld_data = 0, inj_addr = 0;
  logic [3:0]  inj_target = 0, perf_sel = 0;
  logic [38:0] inj_mask = 0;
  logic        inj_busy, done, halted, machine_check, instr_fault, fault_detected, pipeline_flush,
               pipeline_stall, recovery_start, recovery_complete, sec_event, commit_valid, commit_we;
  logic [31:0] tohost, gpio, mepc, perf_data, commit_pc, commit_data;
  logic [3:0]  fault_type, mcause;
  logic [4:0]  commit_rd;

  riscv_top #(.FT_ENABLE(FT), .INJECT_ENABLE(1), .IMEM_DEPTH(IDEPTH), .DMEM_DEPTH(DDEPTH)) dut (.*);

  string imem_f, dmem_f, trace_f, inj_f, dump_f;
  integer trace_fd = 0, inj_fd = 0, maxcycles = 200000, cycle = 0, n, i;
  integer next_cycle = -1, next_target, next_sticky;
  logic [31:0] next_addr;
  logic [63:0] next_mask;
  logic [31:0] plain [0:IDEPTH-1];
  // external observation of data-memory writes (duplicate-store checking)
  integer stores = 0, mmio_stores = 0;

  // Backdoor load and dump. The hierarchical paths differ between builds.
  generate
    begin : g_mem
`ifdef TB_FT
      initial begin
        #1;
        if (imem_f != "" && !$test$plusargs("loader")) $readmemh(imem_f, dut.g_imem_on.u_ram.mem);
        if (dmem_f != "") $readmemh(dmem_f, dut.g_dmem_on.u_ram.mem);
      end
      task automatic dump(input integer fd);
        integer k;
        for (k = 0; k < 32; k = k + 1) $fdisplay(fd, "r %0d %h", k, dut.g_rf_on.u_rf.u_store.regs[k]);
        for (k = 0; k < DDEPTH; k = k + 1) $fdisplay(fd, "m %0d %h", k, dut.g_dmem_on.u_ram.mem[k]);
      endtask
`else
      initial begin
        #1;
        if (imem_f != "" && !$test$plusargs("loader")) $readmemh(imem_f, dut.g_imem_off.u_ram.mem);
        if (dmem_f != "") begin
          $readmemh({dmem_f, ".b0"}, dut.g_dmem_off.u_ram.lane[0].mem);
          $readmemh({dmem_f, ".b1"}, dut.g_dmem_off.u_ram.lane[1].mem);
          $readmemh({dmem_f, ".b2"}, dut.g_dmem_off.u_ram.lane[2].mem);
          $readmemh({dmem_f, ".b3"}, dut.g_dmem_off.u_ram.lane[3].mem);
        end
      end
      task automatic dump(input integer fd);
        integer k;
        for (k = 0; k < 32; k = k + 1) $fdisplay(fd, "r %0d %h", k, dut.g_rf_off.u_rf.regs[k]);
        for (k = 0; k < DDEPTH; k = k + 1)
          $fdisplay(fd, "m %0d %h", k, {dut.g_dmem_off.u_ram.lane[3].mem[k], dut.g_dmem_off.u_ram.lane[2].mem[k],
                                       dut.g_dmem_off.u_ram.lane[1].mem[k], dut.g_dmem_off.u_ram.lane[0].mem[k]});
      endtask
`endif
    end
  endgenerate

  task automatic read_next_injection;
    if (inj_fd != 0) begin
      n = $fscanf(inj_fd, "%d %d %h %h %d\n", next_cycle, next_target, next_addr, next_mask, next_sticky);
      if (n != 5) next_cycle = -1;
    end
  endtask

`ifdef WITH_CHECKS
  riscv_sva #(.FT(FT)) u_sva (
    .clk(clk), .rst_n(rst_n), .run(dut.run),
    .id_valid(dut.if_id_valid), .id_exc(dut.id_exc), .rf_ra1(dut.rf_ra1), .id_rs1(dut.d_rs1), .id_rs2(dut.d_rs2),
    .rf_rdata1(dut.rf_rdata1), .rf_rdata2(dut.rf_rdata2),
    .ex_valid(dut.ex_valid), .ex_exc(dut.ex_exc), .flush_front(dut.flush_front), .redirect(dut.redirect),
    .if_id_valid(dut.if_id_valid), .m_valid(dut.m_valid), .m_exc(dut.m_exc), .mem_exc(dut.mem_exc), .m_mem_write(dut.m_mem_write),
    .m_reg_write(dut.m_reg_write), .m_mem_read(dut.m_mem_read), .m_pc(dut.m_pc),
    .trap(dut.trap), .store_commit(dut.store_commit), .mem_ded(dut.mem_ded_ev),
    .w_valid(dut.w_valid), .w_reg_write(dut.w_reg_write), .rf_we(dut.rf_we), .w_rd(dut.w_rd),
    .replay(dut.replay), .take_handler(dut.take_handler), .halted(dut.core_halted),
    .fault_detected(fault_detected), .dp_mismatch(dut.dp_mismatch), .ex_eval(dut.ex_eval),
    .commit_valid(commit_valid), .no_faults(inj_fd == 0));

  riscv_coverage u_cov (
    .clk(clk), .rst_n(rst_n), .run(dut.run), .commit_valid(commit_valid),
    .id_adv(dut.run && !dut.mem_stall), .id_instr(dut.instr), .ex_fire(dut.ex_fire), .ex_branch(dut.ex_branch),
    .taken(dut.br_taken), .ex_mem_read(dut.ex_mem_read),
    .uses_rs1(dut.ex_uses_rs1), .uses_rs2(dut.ex_uses_rs2), .fwd_a(dut.fwd_a), .fwd_b(dut.fwd_b),
    .load_use(dut.load_use_stall), .mem_stall(dut.mem_stall),
    .reg_sec(dut.ex_reg_sec), .mem_sec(dut.mem_sec_ev), .trap(dut.trap), .trap_cause(dut.mem_exc),
    .dp_mismatch(dut.dp_mismatch), .replay(dut.replay), .rec_ok(recovery_complete),
    .rec_fail(dut.rec_failed), .inj_valid(inj_valid), .inj_target(inj_target), .inj_mask(inj_mask));
`ifdef TB_FT
  ecc_shadow_checker #(.DDEPTH(DDEPTH)) u_shadow (
    .clk(clk), .rst_n(rst_n), .rf_we(dut.rf_we), .w_rd(dut.w_rd), .w_result(dut.w_result),
    .rs1(dut.d_rs1), .rs2(dut.d_rs2), .rd1(dut.rf_rdata1), .rd2(dut.rf_rdata2),
    .ded1(dut.rf_ded1), .ded2(dut.rf_ded2), .port_normal(dut.run && dut.if_id_valid),
    .dm_wr(dut.dm_wr_en), .dm_off(dut.dm_off), .st_strb(dut.st_strb), .st_data(dut.st_data),
    .dm_use(dut.run && dut.m_valid && dut.m_mem_read && dut.m_in_dmem), .dm_rdata(dut.dm_rdata),
    .dm_ded(dut.dm_ded));
`endif
`endif

  initial begin
    if (!$value$plusargs("imem=%s", imem_f)) imem_f = "";
    if (!$value$plusargs("dmem=%s", dmem_f)) dmem_f = "";
    if ($value$plusargs("maxcycles=%d", n)) maxcycles = n;
    if ($test$plusargs("handler_en")) handler_en = 1;
    if ($value$plusargs("handler_pc=%h", n)) handler_pc = n;
    if ($value$plusargs("trace=%s", trace_f)) trace_fd = $fopen(trace_f, "w");
    if ($value$plusargs("inj=%s", inj_f)) inj_fd = $fopen(inj_f, "r");
    read_next_injection();

    if ($test$plusargs("loader")) begin
      for (i = 0; i < IDEPTH; i = i + 1) plain[i] = 32'h0000_0013;
      $readmemh(imem_f, plain);
      for (i = 0; i < IDEPTH; i = i + 1) begin
        @(negedge clk); ld_we = 1; ld_addr = i; ld_data = plain[i];
      end
      @(negedge clk); ld_we = 0;
    end
    repeat (4) @(negedge clk);
    rst_n = 1;

    while (cycle < maxcycles && !done && !halted) begin
      // injection commands are accepted one per cycle, when the injector is idle
      if (next_cycle >= 0 && cycle >= next_cycle && !dut.freeze) begin
        inj_valid = 1; inj_target = next_target[3:0]; inj_addr = next_addr;
        inj_mask = next_mask[38:0]; inj_sticky = next_sticky[0];
        read_next_injection();
      end else inj_valid = 0;
      @(posedge clk);
      if (commit_valid && trace_fd != 0)
        $fdisplay(trace_fd, "%h %0d %0d %h", commit_pc, commit_we, commit_rd, commit_data);
      if (dut.store_commit) begin
        if (dut.m_is_mmio) mmio_stores = mmio_stores + 1; else stores = stores + 1;
      end
      cycle = cycle + 1;
      @(negedge clk);
    end
    inj_valid = 0;
    repeat (2) @(negedge clk);

    $write("RESULT done=%0d halted=%0d timeout=%0d tohost=%0d mcause=%0d mepc=%h gpio=%h machine_check=%0d stores=%0d mmio_stores=%0d perf=",
           done, halted, !done && !halted, tohost, mcause, mepc, gpio, machine_check, stores, mmio_stores);
    for (i = 0; i < 16; i = i + 1) begin
      perf_sel = i[3:0]; #1; $write("%0d,", perf_data);
    end
    $write("\n");
    if ($value$plusargs("dump=%s", dump_f)) begin
      n = $fopen(dump_f, "w"); g_mem.dump(n); $fclose(n);
    end
`ifdef WITH_CHECKS
    u_cov.report();
`endif
    $finish;
  end
endmodule
