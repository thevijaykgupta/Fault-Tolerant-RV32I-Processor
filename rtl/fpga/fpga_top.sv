// Board-independent FPGA wrapper. Connect the ports to switches, buttons and
// LEDs of the chosen board (see constraints/). Buttons are assumed active high
// and already debounced enough for a demonstration (edge detected here).
//
// sw_scenario  fault injected on a press of btn_inject
//   0 none                      4 instruction single bit (parity)
//   1 register single bit       5 ALU transient (replay)
//   2 data memory single bit    6 ALU permanent (machine check)
//   3 data memory double bit    7 register double bit
// led_status   {recovery, mismatch, iparity, ded, sec, machine_check, halted, done}  (sticky)
// led_debug    byte `sw_byte` of: perf counter sw_sel (0..15), 16 mcause,
//              17 mepc, 18 tohost, 19 gpio
//
// Program loader: hold btn_reset, set ld_en, shift each 32-bit instruction MSB
// first on ld_sdi with a rising edge of ld_sck. Words are written from index 0.
module fpga_top #(
  parameter FT_ENABLE      = 1,
  parameter INJECT_ENABLE  = 1,
  parameter IMEM_DEPTH     = 1024,
  parameter DMEM_DEPTH     = 1024,
  parameter IMEM_INIT      = "",
  parameter DMEM_INIT      = "",
  parameter IMEM_TARGET    = 64,   // word index of the demo's parity victim
  parameter [31:0] HANDLER_PC = 32'h8000_0200
) (
  input  logic       clk,
  input  logic       btn_reset,
  input  logic       btn_inject,
  input  logic [2:0] sw_scenario,
  input  logic       sw_handler,
  input  logic [4:0] sw_sel,
  input  logic [1:0] sw_byte,
  input  logic       ld_en,
  input  logic       ld_sck,
  input  logic       ld_sdi,
  output logic [7:0] led_status,
  output logic [7:0] led_debug
);
  // synchronisers; reset is released synchronously
  logic [1:0] rst_sync = 2'b00;
  logic [2:0] inj_sync, sck_sync;
  logic [1:0] sdi_sync, en_sync, hen_sync;
  logic [2:0] scen_q0, scen;
  logic       rst_n;
  always_ff @(posedge clk) begin
    rst_sync <= {rst_sync[0], ~btn_reset};
    inj_sync <= {inj_sync[1:0], btn_inject};
    sck_sync <= {sck_sync[1:0], ld_sck};
    sdi_sync <= {sdi_sync[0], ld_sdi};
    en_sync  <= {en_sync[0], ld_en};
    hen_sync <= {hen_sync[0], sw_handler};
    scen_q0  <= sw_scenario;
    scen     <= scen_q0;
  end
  assign rst_n = rst_sync[1];

  // serial instruction loader
  logic [31:0] shift;
  logic [4:0]  nbits;
  logic [31:0] ld_addr;
  logic        ld_we;
  logic        sck_rise;
  assign sck_rise = sck_sync[1] && !sck_sync[2];
  always_ff @(posedge clk) begin
    ld_we <= 1'b0;
    if (!en_sync[1]) begin
      nbits <= 5'd0; ld_addr <= 32'd0;
    end else begin
      if (sck_rise) begin
        shift <= {shift[30:0], sdi_sync[1]};
        nbits <= nbits + 5'd1;
        if (nbits == 5'd31) ld_we <= 1'b1;
      end
      if (ld_we) ld_addr <= ld_addr + 32'd1;
    end
  end

  // scenario decode
  logic        inj_valid, inj_sticky;
  logic [3:0]  inj_target;
  logic [31:0] inj_addr;
  logic [38:0] inj_mask;
  assign inj_valid = inj_sync[1] && !inj_sync[2] && scen != 3'd0;
  always_comb begin
    inj_target = 4'd0; inj_addr = 32'd0; inj_mask = 39'd0; inj_sticky = 1'b0;
    case (scen)
      3'd1: begin inj_target = 4'd0; inj_addr = 32'd9; inj_mask = 39'h8; end
      3'd2: begin inj_target = 4'd1; inj_mask = 39'h20; end
      3'd3: begin inj_target = 4'd1; inj_mask = 39'h60; end
      3'd4: begin inj_target = 4'd2; inj_addr = IMEM_TARGET; inj_mask = 39'h80; end
      3'd5: begin inj_target = 4'd3; inj_mask = 39'h10; end
      3'd6: begin inj_target = 4'd3; inj_mask = 39'h10; inj_sticky = 1'b1; end
      3'd7: begin inj_target = 4'd0; inj_addr = 32'd9; inj_mask = 39'h18; end
      default: ;
    endcase
  end

  logic        done, halted, machine_check, instr_fault, fault_detected, pipeline_flush,
               pipeline_stall, recovery_start, recovery_complete, sec_event, inj_busy,
               commit_valid, commit_we;
  logic [31:0] tohost, gpio, mepc, perf_data, commit_pc, commit_data;
  logic [3:0]  fault_type, mcause;
  logic [4:0]  commit_rd;

  riscv_top #(
    .FT_ENABLE(FT_ENABLE), .INJECT_ENABLE(INJECT_ENABLE), .IMEM_DEPTH(IMEM_DEPTH),
    .DMEM_DEPTH(DMEM_DEPTH), .IMEM_INIT(IMEM_INIT), .DMEM_INIT(DMEM_INIT)
  ) u_core (
    .clk(clk), .rst_n(rst_n), .handler_en(hen_sync[1]), .handler_pc(HANDLER_PC),
    .ld_we(ld_we), .ld_addr(ld_addr), .ld_data(shift),
    .inj_valid(inj_valid), .inj_target(inj_target), .inj_addr(inj_addr), .inj_mask(inj_mask),
    .inj_sticky(inj_sticky), .inj_clear(1'b0), .inj_busy(inj_busy),
    .done(done), .tohost(tohost), .gpio(gpio), .halted(halted), .machine_check(machine_check),
    .instr_fault(instr_fault), .fault_detected(fault_detected), .fault_type(fault_type),
    .pipeline_flush(pipeline_flush), .pipeline_stall(pipeline_stall),
    .recovery_start(recovery_start), .recovery_complete(recovery_complete),
    .sec_event(sec_event), .mcause(mcause), .mepc(mepc),
    .perf_sel(sw_sel[3:0]), .perf_data(perf_data),
    .commit_valid(commit_valid), .commit_pc(commit_pc), .commit_we(commit_we),
    .commit_rd(commit_rd), .commit_data(commit_data));

  logic s_sec, s_ded, s_ipar, s_dp, s_rec;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      s_sec <= 0; s_ded <= 0; s_ipar <= 0; s_dp <= 0; s_rec <= 0;
    end else begin
      if (sec_event) s_sec <= 1'b1;
      if (fault_detected && (fault_type == 4'd2 || fault_type == 4'd3)) s_ded <= 1'b1;
      if (instr_fault) s_ipar <= 1'b1;
      if (fault_detected && fault_type == 4'd4) s_dp <= 1'b1;
      if (recovery_complete) s_rec <= 1'b1;
    end
  end

  logic [31:0] word;
  always_comb begin
    case (sw_sel)
      5'd16:   word = {28'd0, mcause};
      5'd17:   word = mepc;
      5'd18:   word = tohost;
      5'd19:   word = gpio;
      default: word = perf_data;
    endcase
  end
  always_ff @(posedge clk) begin
    led_status <= {s_rec, s_dp, s_ipar, s_ded, s_sec, machine_check, halted, done};
    led_debug  <= word[8*sw_byte +: 8];
  end
endmodule
