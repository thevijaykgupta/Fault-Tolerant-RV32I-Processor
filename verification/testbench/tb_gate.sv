`timescale 1ns/1ps
// Zero-delay gate-level testbench for the synthesized riscv_top netlist.
// Uses only the top-level ports.
module tb_gate;
  logic clk = 0;
  always #5 clk = ~clk;
  logic rst_n = 0, handler_en = 0, ld_we = 0, inj_valid = 0, inj_sticky = 0, inj_clear = 0;
  logic [31:0] handler_pc = 0, ld_addr = 0, ld_data = 0, inj_addr = 0;
  logic [3:0]  inj_target = 0, perf_sel = 0;
  logic [38:0] inj_mask = 0;
  wire         inj_busy, done, halted, machine_check, instr_fault, fault_detected, pipeline_flush,
               pipeline_stall, recovery_start, recovery_complete, sec_event, commit_valid, commit_we;
  wire [31:0]  tohost, gpio, mepc, perf_data, commit_pc, commit_data;
  wire [3:0]   fault_type, mcause;
  wire [4:0]   commit_rd;

  riscv_top dut (.*);

  string trace_f;
  integer fd = 0, cycle = 0, i, icyc = -1, itgt = 0, sticky = 0, maxcycles = 3000;
  logic [31:0] iaddr = 0;
  logic [63:0] imask = 0;

  initial begin
    if ($value$plusargs("trace=%s", trace_f)) fd = $fopen(trace_f, "w");
    i = $value$plusargs("icyc=%d", icyc); i = $value$plusargs("itgt=%d", itgt);
    i = $value$plusargs("iaddr=%h", iaddr); i = $value$plusargs("imask=%h", imask);
    i = $value$plusargs("sticky=%d", sticky); i = $value$plusargs("maxcycles=%d", maxcycles);
    if ($test$plusargs("handler_en")) handler_en = 1;
    i = $value$plusargs("handler_pc=%h", handler_pc);
    repeat (4) @(negedge clk);
    rst_n = 1;
    while (cycle < maxcycles && done !== 1'b1 && halted !== 1'b1) begin
      inj_valid = (cycle == icyc);
      inj_target = itgt; inj_addr = iaddr; inj_mask = imask[38:0]; inj_sticky = sticky;
      @(posedge clk);
      if (commit_valid === 1'b1 && fd != 0)
        $fdisplay(fd, "%h %0d %0d %h", commit_pc, commit_we, commit_we ? commit_rd : 5'd0,
                  commit_we ? commit_data : 32'd0);
      cycle = cycle + 1;
      @(negedge clk);
    end
    inj_valid = 0;
    repeat (2) @(negedge clk);
    $write("GATE done=%b halted=%b tohost=%0d mcause=%0d mepc=%h gpio=%h machine_check=%b perf=",
           done, halted, tohost, mcause, mepc, gpio, machine_check);
    for (i = 0; i < 16; i = i + 1) begin
      perf_sel = i; #1; $write("%0d,", perf_data);
    end
    $display("");
    $finish;
  end
endmodule
