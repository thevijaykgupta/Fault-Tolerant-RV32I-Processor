`include "rv_defs.svh"
// Main decoder for RV32I. Anything not recognised raises `illegal` and has
// every side-effect control deasserted.
module control_unit (
  input  logic [31:0] instr,
  output logic [3:0]  alu_op,
  output logic [1:0]  src_a,
  output logic        src_b_imm,
  output logic [2:0]  imm_type,
  output logic        reg_write,
  output logic        mem_read,
  output logic        mem_write,
  output logic        branch,
  output logic        jal,
  output logic        jalr,
  output logic        uses_rs1,
  output logic        uses_rs2,
  output logic        system,    // ECALL / EBREAK
  output logic        illegal
);
  logic [6:0] opcode;
  logic [2:0] f3;
  logic [6:0] f7;
  assign opcode = instr[6:0];
  assign f3     = instr[14:12];
  assign f7     = instr[31:25];

  logic [3:0] f3_op;
  always_comb begin
    case (f3)
      3'b000:  f3_op = `ALU_ADD;
      3'b001:  f3_op = `ALU_SLL;
      3'b010:  f3_op = `ALU_SLT;
      3'b011:  f3_op = `ALU_SLTU;
      3'b100:  f3_op = `ALU_XOR;
      3'b101:  f3_op = `ALU_SRL;
      3'b110:  f3_op = `ALU_OR;
      default: f3_op = `ALU_AND;
    endcase
  end

  always_comb begin
    alu_op    = `ALU_ADD;
    src_a     = `SRCA_RS1;
    src_b_imm = 1'b1;
    imm_type  = `IMM_I;
    reg_write = 1'b0;
    mem_read  = 1'b0;
    mem_write = 1'b0;
    branch    = 1'b0;
    jal       = 1'b0;
    jalr      = 1'b0;
    uses_rs1  = 1'b0;
    uses_rs2  = 1'b0;
    system    = 1'b0;
    illegal   = 1'b0;

    case (opcode)
      7'b0110111: begin // LUI
        src_a = `SRCA_ZERO; imm_type = `IMM_U; reg_write = 1'b1;
      end
      7'b0010111: begin // AUIPC
        src_a = `SRCA_PC; imm_type = `IMM_U; reg_write = 1'b1;
      end
      7'b1101111: begin // JAL
        imm_type = `IMM_J; reg_write = 1'b1; jal = 1'b1;
      end
      7'b1100111: begin // JALR
        if (f3 == 3'b000) begin
          reg_write = 1'b1; jalr = 1'b1; uses_rs1 = 1'b1;
        end else illegal = 1'b1;
      end
      7'b1100011: begin // branches
        if (f3 == 3'b010 || f3 == 3'b011) illegal = 1'b1;
        else begin
          imm_type = `IMM_B; branch = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
          src_b_imm = 1'b0; alu_op = `ALU_SUB;
        end
      end
      7'b0000011: begin // loads
        if (f3 == 3'b011 || f3 == 3'b110 || f3 == 3'b111) illegal = 1'b1;
        else begin
          reg_write = 1'b1; mem_read = 1'b1; uses_rs1 = 1'b1;
        end
      end
      7'b0100011: begin // stores
        if (f3 > 3'b010) illegal = 1'b1;
        else begin
          imm_type = `IMM_S; mem_write = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
        end
      end
      7'b0010011: begin // OP-IMM
        alu_op = f3_op; reg_write = 1'b1; uses_rs1 = 1'b1;
        if (f3 == 3'b001 && f7 != 7'b0000000) illegal = 1'b1;
        if (f3 == 3'b101) begin
          if (f7 == 7'b0100000)      alu_op = `ALU_SRA;
          else if (f7 != 7'b0000000) illegal = 1'b1;
        end
      end
      7'b0110011: begin // OP
        alu_op = f3_op; reg_write = 1'b1; uses_rs1 = 1'b1; uses_rs2 = 1'b1;
        src_b_imm = 1'b0;
        if (f7 == 7'b0100000 && f3 == 3'b000)      alu_op = `ALU_SUB;
        else if (f7 == 7'b0100000 && f3 == 3'b101) alu_op = `ALU_SRA;
        else if (f7 != 7'b0000000)                 illegal = 1'b1;
      end
      7'b0001111: begin // FENCE: no-op on this single-hart, in-order core
        if (f3 != 3'b000) illegal = 1'b1;
      end
      7'b1110011: begin // ECALL / EBREAK only
        if (instr == 32'h0000_0073 || instr == 32'h0010_0073) system = 1'b1;
        else illegal = 1'b1;
      end
      default: illegal = 1'b1;
    endcase

    if (illegal) begin
      reg_write = 1'b0; mem_read = 1'b0; mem_write = 1'b0;
      branch = 1'b0; jal = 1'b0; jalr = 1'b0;
      uses_rs1 = 1'b0; uses_rs2 = 1'b0;
    end
  end
endmodule
