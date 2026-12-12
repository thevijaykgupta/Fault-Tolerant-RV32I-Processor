`include "rv_defs.svh"
// VERIFICATION / DEMONSTRATION ONLY. Instantiated only when INJECT_ENABLE=1.
//
// Storage targets (register file, data RAM, instruction RAM): the pipeline is
// frozen for three cycles while the injector reads the stored word, writes it
// back XOR mask, then lets the parent re-read what the pipeline had pending.
// Datapath targets: the mask is armed and applied to the next instruction that
// uses the signal; `sticky` keeps it applied (models a permanent fault).
module fault_injector (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        cmd_valid,
  input  logic [3:0]  cmd_target,
  input  logic [31:0] cmd_addr,    // register number or word index
  input  logic [38:0] cmd_mask,
  input  logic        cmd_sticky,
  input  logic        cmd_clear,
  output logic        busy,

  output logic        freeze,
  output logic        phase_read,
  output logic        phase_write,
  output logic        phase_restore,
  output logic [3:0]  target,
  output logic [31:0] addr,
  output logic [38:0] mask,

  input  logic        ex_fire,
  input  logic        ex_is_ctrl,
  input  logic        ex_is_store,
  output logic [31:0] alu_mask,
  output logic [31:0] alu_chk_mask,
  output logic        br_flip,
  output logic [31:0] br_target_mask,
  output logic [31:0] operand_mask,
  output logic [31:0] store_mask
);
  localparam S_IDLE = 2'd0, S_READ = 2'd1, S_WRITE = 2'd2, S_RESTORE = 2'd3;
  logic [1:0]  state;
  logic        armed, sticky;
  logic [3:0]  dp_target;
  logic [31:0] dp_mask;

  logic is_storage;
  assign is_storage = (cmd_target == `INJ_RF) || (cmd_target == `INJ_DMEM) ||
                      (cmd_target == `INJ_IMEM);

  logic consume;
  always_comb begin
    case (dp_target)
      `INJ_BR_DEC, `INJ_BR_TGT: consume = ex_fire && ex_is_ctrl;
      `INJ_STORE:               consume = ex_fire && ex_is_store;
      default:                  consume = ex_fire;
    endcase
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state <= S_IDLE; armed <= 1'b0; sticky <= 1'b0;
      target <= 4'd0; addr <= 32'd0; mask <= 39'd0; dp_target <= 4'd0; dp_mask <= 32'd0;
    end else begin
      case (state)
        S_READ:    state <= S_WRITE;
        S_WRITE:   state <= S_RESTORE;
        S_RESTORE: state <= S_IDLE;
        default: begin
          if (cmd_valid && is_storage) begin
            state <= S_READ; target <= cmd_target; addr <= cmd_addr; mask <= cmd_mask;
          end
        end
      endcase
      if (cmd_clear) armed <= 1'b0;
      else if (cmd_valid && !is_storage && state == S_IDLE) begin
        armed <= 1'b1; sticky <= cmd_sticky; dp_target <= cmd_target; dp_mask <= cmd_mask[31:0];
      end else if (consume && armed && !sticky) armed <= 1'b0;
    end
  end

  assign freeze        = (state != S_IDLE);
  assign busy          = (state != S_IDLE) || armed;
  assign phase_read    = (state == S_READ);
  assign phase_write   = (state == S_WRITE);
  assign phase_restore = (state == S_RESTORE);

  assign alu_mask       = (armed && dp_target == `INJ_ALU)     ? dp_mask : 32'd0;
  assign alu_chk_mask   = (armed && dp_target == `INJ_ALU_CHK) ? dp_mask : 32'd0;
  assign br_flip        =  armed && dp_target == `INJ_BR_DEC;
  assign br_target_mask = (armed && dp_target == `INJ_BR_TGT)  ? dp_mask : 32'd0;
  assign operand_mask   = (armed && dp_target == `INJ_OPERAND) ? dp_mask : 32'd0;
  assign store_mask     = (armed && dp_target == `INJ_STORE)   ? dp_mask : 32'd0;
endmodule
