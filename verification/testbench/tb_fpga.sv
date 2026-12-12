`timescale 1ns/1ps
// Simulated run of the board demonstration: press reset, pick a scenario,
// press inject, read the status LEDs. One scenario per +scenario=N.
module tb_fpga;
  logic clk = 0;
  always #5 clk = ~clk;
  logic btn_reset = 1, btn_inject = 0, sw_handler = 0, ld_en = 0, ld_sck = 0, ld_sdi = 0;
  logic [2:0] sw_scenario = 0;
  logic [4:0] sw_sel = 0;
  logic [1:0] sw_byte = 0;
  logic [7:0] led_status, led_debug;

  fpga_top #(.IMEM_INIT(`IMEM), .DMEM_INIT(`DMEM)) dut (.*);

  integer s, h, k;
  logic [31:0] v;
  task read(input [4:0] sel, output [31:0] val);
    for (k = 0; k < 4; k = k + 1) begin
      sw_sel = sel; sw_byte = k; repeat (2) @(negedge clk); val[8*k +: 8] = led_debug;
    end
  endtask

  initial begin
    if (!$value$plusargs("scenario=%d", s)) s = 0;
    if (!$value$plusargs("handler=%d", h)) h = 0;
    sw_scenario = s; sw_handler = h;
    repeat (5) @(negedge clk); btn_reset = 0;
    repeat (200) @(negedge clk);
    btn_inject = 1; repeat (4) @(negedge clk); btn_inject = 0;
    repeat (600) @(negedge clk);
    $write("DEMO scenario=%0d handler=%0d status=%b", s, h, led_status);
    read(5'd7, v);  $write(" corrected=%0d", v);
    read(5'd8, v);  $write(" ded=%0d", v);
    read(5'd9, v);  $write(" iparity=%0d", v);
    read(5'd10, v); $write(" mismatch=%0d", v);
    read(5'd11, v); $write(" recovered=%0d", v);
    read(5'd12, v); $write(" failed=%0d", v);
    read(5'd16, v); $write(" mcause=%0d", v);
    read(5'd19, v); $write(" gpio=%0d", v);
    read(5'd1, v);  $display(" instret=%0d", v);
    $finish;
  end
endmodule
