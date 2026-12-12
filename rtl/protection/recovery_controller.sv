`include "rv_defs.svh"
// Runtime recovery. Recovery boundary = instruction commit.
//
// Datapath mismatch (detected in EX, before the instruction has any side
// effect): flush it and everything younger and refetch from its PC. Older
// instructions complete normally, so the committed registers and memory are
// the checkpoint and no store can be repeated. After MAX_RETRY failed replays
// the instruction is passed on as a DATAPATH trap.
//
// Traps (reported from MEM, before commit): redirect to the fault handler if
// one is enabled and not already running, otherwise halt.
module recovery_controller #(
  parameter MAX_RETRY = 3
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        en,
  input  logic        handler_en,
  input  logic        ex_mismatch,
  input  logic        ex_pass,
  input  logic [31:0] ex_pc,
  input  logic        trap,
  input  logic [3:0]  trap_cause,
  input  logic [31:0] trap_pc,
  input  logic        fault_ack,

  output logic        replay,
  output logic        exhausted,
  output logic        take_handler,
  output logic        fault_detected,
  output logic [3:0]  fault_type,
  output logic        pipeline_flush,
  output logic        pipeline_stall,
  output logic        recovery_start,
  output logic        recovery_complete,
  output logic        recovery_failed,
  output logic        machine_check,   // sticky: uncorrectable data/datapath fault, or unrecovered hardware fault
  output logic        halted,
  output logic [3:0]  mcause,
  output logic [31:0] mepc,
  output logic [31:0] latency          // valid with recovery_complete
);
  logic        replaying, in_handler, episode;
  logic [31:0] replay_pc, timer;
  logic [3:0]  retries;

  logic same_pc, hw_fault, replay_done, handler_done, halting;
  assign same_pc   = replaying && (ex_pc == replay_pc);
  assign exhausted = same_pc && (retries >= MAX_RETRY[3:0]);
  assign replay    = en && ex_mismatch && !exhausted;
  assign hw_fault  = (trap_cause == `CAUSE_IPARITY) || (trap_cause == `CAUSE_REG_DED) ||
                     (trap_cause == `CAUSE_MEM_DED) || (trap_cause == `CAUSE_DATAPATH);

  assign take_handler = en && trap && handler_en && !in_handler;
  assign halting      = en && trap && !(handler_en && !in_handler);

  assign replay_done  = en && same_pc && ex_pass && !in_handler;
  assign handler_done = en && in_handler && fault_ack;

  assign recovery_start    = (replay || (en && trap && hw_fault)) && !episode;
  assign recovery_complete = episode && (replay_done || handler_done);
  assign recovery_failed   = halting && (hw_fault || episode);

  assign fault_detected = replay || (en && ex_mismatch && exhausted) || (en && trap && hw_fault);
  assign fault_type     = (en && trap) ? trap_cause :
                          (en && ex_mismatch) ? `CAUSE_DATAPATH : `CAUSE_NONE;
  assign pipeline_flush = replay || (en && trap);
  assign pipeline_stall = halted;
  assign latency        = episode ? timer : 32'd0;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      replaying <= 1'b0; in_handler <= 1'b0; episode <= 1'b0; halted <= 1'b0;
      replay_pc <= 32'd0; retries <= 4'd0; timer <= 32'd0;
      machine_check <= 1'b0; mcause <= `CAUSE_NONE; mepc <= 32'd0;
    end else if (en) begin
      if (episode) timer <= timer + 32'd1;
      if (recovery_start) begin episode <= 1'b1; timer <= 32'd1; end

      if (trap) begin
        replaying <= 1'b0; mcause <= trap_cause; mepc <= trap_pc;
        if (trap_cause == `CAUSE_REG_DED || trap_cause == `CAUSE_MEM_DED ||
            trap_cause == `CAUSE_DATAPATH || (halting && hw_fault))
          machine_check <= 1'b1;
        if (take_handler) in_handler <= 1'b1;
        else begin halted <= 1'b1; episode <= 1'b0; end
      end else begin
        if (replay) begin
          replaying <= 1'b1; replay_pc <= ex_pc;
          retries <= same_pc ? retries + 4'd1 : 4'd1;
        end else if (same_pc && ex_pass) begin
          replaying <= 1'b0; retries <= 4'd0;
        end
        if (handler_done) in_handler <= 1'b0;
        if (recovery_complete) episode <= 1'b0;
      end
    end
  end
endmodule
