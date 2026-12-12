// 32-bit event counters with a select/read port. CPI, IPC and mean recovery
// latency are derived by software from the raw counts (no hardware divider).
//  sel: 0 cycles, 1 instret, 2 stall cycles, 3 flushes, 4 branches/jumps,
//       5 taken, 6 mispredicts (no predictor: always 0), 7 ECC corrections,
//       8 ECC double-bit detections, 9 instruction parity errors,
//       10 datapath mismatches, 11 recoveries ok, 12 recoveries failed,
//       13 latency total, 14 latency last, 15 latency max
module performance_counters (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        cycle_en,
  input  logic        retire,
  input  logic        stall,
  input  logic        flush,
  input  logic        branch,
  input  logic        taken,
  input  logic [1:0]  sec_count,
  input  logic        ded,
  input  logic        iparity,
  input  logic        dp_mismatch,
  input  logic        rec_ok,
  input  logic        rec_fail,
  input  logic [31:0] rec_latency,
  input  logic [3:0]  sel,
  output logic [31:0] data
);
  logic [31:0] c_cycles, c_instret, c_stall, c_flush, c_branch, c_taken, c_sec, c_ded,
               c_ipar, c_dp, c_ok, c_fail, c_lat_tot, c_lat_last, c_lat_max;

  // Events are registered first so that the counter adders are never on the
  // processor's critical path. Counts therefore lag their events by one cycle.
  logic        q_cycle_en, q_retire, q_stall, q_flush, q_branch, q_taken, q_ded, q_iparity,
               q_dp_mismatch, q_rec_ok, q_rec_fail;
  logic [1:0]  q_sec_count;
  logic [31:0] q_rec_latency;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      {q_cycle_en, q_retire, q_stall, q_flush, q_branch, q_taken} <= 6'd0;
      {q_ded, q_iparity, q_dp_mismatch, q_rec_ok, q_rec_fail} <= 5'd0;
      q_sec_count <= 2'd0;
    end else begin
      {q_cycle_en, q_retire, q_stall, q_flush, q_branch, q_taken} <= {cycle_en, retire, stall, flush, branch, taken};
      {q_ded, q_iparity, q_dp_mismatch, q_rec_ok, q_rec_fail} <= {ded, iparity, dp_mismatch, rec_ok, rec_fail};
      q_sec_count <= sec_count;
    end
    q_rec_latency <= rec_latency;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      c_cycles <= 0; c_instret <= 0; c_stall <= 0; c_flush <= 0; c_branch <= 0;
      c_taken <= 0; c_sec <= 0; c_ded <= 0; c_ipar <= 0; c_dp <= 0; c_ok <= 0;
      c_fail <= 0; c_lat_tot <= 0; c_lat_last <= 0; c_lat_max <= 0;
    end else begin
      c_cycles  <= c_cycles  + {31'd0, q_cycle_en};
      c_instret <= c_instret + {31'd0, q_retire};
      c_stall   <= c_stall   + {31'd0, q_stall};
      c_flush   <= c_flush   + {31'd0, q_flush};
      c_branch  <= c_branch  + {31'd0, q_branch};
      c_taken   <= c_taken   + {31'd0, q_taken};
      c_sec     <= c_sec     + {30'd0, q_sec_count};
      c_ded     <= c_ded     + {31'd0, q_ded};
      c_ipar    <= c_ipar    + {31'd0, q_iparity};
      c_dp      <= c_dp      + {31'd0, q_dp_mismatch};
      c_ok      <= c_ok      + {31'd0, q_rec_ok};
      c_fail    <= c_fail    + {31'd0, q_rec_fail};
      if (q_rec_ok) begin
        c_lat_tot  <= c_lat_tot + q_rec_latency;
        c_lat_last <= q_rec_latency;
        if (q_rec_latency > c_lat_max) c_lat_max <= q_rec_latency;
      end
    end
  end

  always_comb begin
    case (sel)
      4'd0:  data = c_cycles;
      4'd1:  data = c_instret;
      4'd2:  data = c_stall;
      4'd3:  data = c_flush;
      4'd4:  data = c_branch;
      4'd5:  data = c_taken;
      4'd6:  data = 32'd0;
      4'd7:  data = c_sec;
      4'd8:  data = c_ded;
      4'd9:  data = c_ipar;
      4'd10: data = c_dp;
      4'd11: data = c_ok;
      4'd12: data = c_fail;
      4'd13: data = c_lat_tot;
      4'd14: data = c_lat_last;
      default: data = c_lat_max;
    endcase
  end
endmodule
