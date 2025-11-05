`include "defines.vh"

module decode #(
    parameter CTRL_WIDTH = 16
)(
    input              clk,      // unused in Phase 1
    input              rst,      // unused in Phase 1
    input              in_valid,
    output             in_ready,
    input      [31:0]  in_pc,
    input      [31:0]  in_instr,

    output             out_valid,
    input              out_ready,
    output     [31:0]  out_pc,
    output     [31:0]  out_instr,
    output     [31:0]  out_imm,
    output     [4:0]   out_rs1,
    output     [4:0]   out_rs2,
    output     [4:0]   out_rd,
    output     [CTRL_WIDTH-1:0] out_ctrl
);

    // pass-through handshake & passthrough fields
    assign in_ready  = out_ready;
    assign out_valid = in_valid;
    assign out_pc    = in_pc;
    assign out_instr = in_instr;

    // fields
    wire [6:0] opcode = in_instr[6:0];
    wire [2:0] funct3 = in_instr[14:12];
    wire [6:0] funct7 = in_instr[31:25];

    wire [4:0] rs1_idx = in_instr[19:15];
    wire [4:0] rs2_idx = in_instr[24:20];
    wire [4:0] rd_idx  = in_instr[11:7];

    assign out_rs1 = rs1_idx;
    assign out_rs2 = rs2_idx;
    assign out_rd  = rd_idx;

    // -------- control map bits (same as before) --------
    localparam C_REGWRITE     = 0;
    localparam C_MEMREAD      = 1;
    localparam C_MEMWRITE     = 2;
    localparam C_BRANCH       = 3;
    localparam C_JUMP         = 4;
    localparam C_ALUSRC_IMM   = 5;
    localparam C_ALUOP_L      = 6;
    localparam C_ALUOP_H      = 9;
    localparam C_MSIZE_L      = 10; // (we reuse for load/store size OR branch subtype)
    localparam C_MSIZE_H      = 11;
    localparam C_LD_UNSIGNED  = 12;
    localparam C_LUI          = 13;
    localparam C_AUIPC        = 14; // unused here

    // ALU ops we actually need
    localparam [3:0] ALU_ADD  = 4'd0;
    localparam [3:0] ALU_SUB  = 4'd1;
    localparam [3:0] ALU_AND  = 4'd2;
    localparam [3:0] ALU_OR   = 4'd3;
    localparam [3:0] ALU_SRA  = 4'd7;
    localparam [3:0] ALU_SLTU = 4'd9;

    // load/store sizes
    localparam [1:0] SZ_BYTE = 2'b00;
    localparam [1:0] SZ_HALF = 2'b01;
    localparam [1:0] SZ_WORD = 2'b10;

    // control + immediates
    reg  [2:0]            imm_type;
    reg  [CTRL_WIDTH-1:0] ctrl_reg;
    reg  [31:0]           imm_reg;

    assign out_ctrl = ctrl_reg;
    assign out_imm  = imm_reg;

    // ------------- DECODE -------------
    always @* begin
        // defaults = NOP/illegal
        imm_type = `IMM_NONE;
        ctrl_reg = {CTRL_WIDTH{1'b0}};
        imm_reg  = 32'b0;

        case (opcode)

            // ---------- R-type (only SRA, SUB, AND) ----------
            `OPCODE_OP: begin
                // default R-type setup (only if one of our three matches)
                if ((funct3==3'b101 && funct7==7'b0100000) || // SRA
                    (funct3==3'b000 && funct7==7'b0100000) || // SUB
                    (funct3==3'b111 && funct7==7'b0000000))   // AND
                begin
                    ctrl_reg[C_REGWRITE]           = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]         = 1'b0;
                    // select ALU op
                    if (funct3==3'b101 && funct7==7'b0100000) begin
                        ctrl_reg[C_ALUOP_H:C_ALUOP_L] = ALU_SRA; // SRA
                    end else if (funct3==3'b000 && funct7==7'b0100000) begin
                        ctrl_reg[C_ALUOP_H:C_ALUOP_L] = ALU_SUB; // SUB
                    end else begin
                       ctrl_reg[C_ALUOP_H:C_ALUOP_L] = ALU_AND; // AND
                    end
                end
                // else: leave defaults (not implemented)
            end

            // ---------- I-type ALU: ADDI, ORI, SLTIU ----------
            `OPCODE_OP_IMM: begin
                // Only handle the three you want; others stay default
                if (funct3==3'b000) begin
                    // ADDI
                    imm_type                         = `IMM_I;
                    ctrl_reg[C_REGWRITE]             = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_ADD;
                end else if (funct3==3'b110) begin
                    // ORI
                    imm_type                         = `IMM_I;
                    ctrl_reg[C_REGWRITE]             = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_OR;
                end else if (funct3==3'b011) begin
                    // SLTIU
                    imm_type                         = `IMM_I;
                    ctrl_reg[C_REGWRITE]             = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_SLTU;
                end
            end

            // ---------- LUI ----------
            `OPCODE_LUI: begin
                imm_type                         = `IMM_U;
                ctrl_reg[C_REGWRITE]             = 1'b1;
                ctrl_reg[C_LUI]                  = 1'b1;  // datapath should mux imm directly
            end

            // ---------- LOADs: only LBU, LW ----------
            `OPCODE_LOAD: begin
                if (funct3==3'b100 || funct3==3'b010) begin
                    imm_type                         = `IMM_I;
                    ctrl_reg[C_REGWRITE]             = 1'b1;
                    ctrl_reg[C_MEMREAD]              = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_ADD; // addr = rs1 + imm
                    if (funct3==3'b100) begin
                        // LBU
                        ctrl_reg[C_MSIZE_H:C_MSIZE_L] = SZ_BYTE;
                        ctrl_reg[C_LD_UNSIGNED]       = 1'b1;
                    end else begin
                        // LW
                        ctrl_reg[C_MSIZE_H:C_MSIZE_L] = SZ_WORD;
                        ctrl_reg[C_LD_UNSIGNED]       = 1'b0;
                    end
                end
            end

            // ---------- STOREs: only SH, SW ----------
            `OPCODE_STORE: begin
                if (funct3==3'b001 || funct3==3'b010) begin
                    imm_type                         = `IMM_S;
                    ctrl_reg[C_MEMWRITE]             = 1'b1;
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_ADD; // addr = rs1 + imm
                    ctrl_reg[C_MSIZE_H:C_MSIZE_L]    = (funct3==3'b001) ? SZ_HALF : SZ_WORD; // SH / SW
                end
            end

            // ---------- BRANCH: only BNE ----------
            `OPCODE_BRANCH: begin
                if (funct3==3'b001) begin
                    // BNE
                    imm_type                         = `IMM_B;
                    ctrl_reg[C_BRANCH]               = 1'b1;
                    ctrl_reg[C_MSIZE_H:C_MSIZE_L]    = 2'b01; // carry subtype (BNE) if you want
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_SUB; // typical compare via rs1-rs2
                end
            end

            // ---------- JALR only ----------
            `OPCODE_JALR: begin
                if (funct3==3'b000) begin
                    imm_type                         = `IMM_I;
                    ctrl_reg[C_JUMP]                 = 1'b1;
                    ctrl_reg[C_REGWRITE]             = 1'b1;   // write link to rd
                    ctrl_reg[C_ALUSRC_IMM]           = 1'b1;   // rs1 + imm
                    ctrl_reg[C_ALUOP_H:C_ALUOP_L]    = ALU_ADD;
                end
            end

            default: begin
                // not implemented → remain defaults
            end
        endcase

        // immediate generator
        case (imm_type)
            `IMM_I: imm_reg = {{20{in_instr[31]}}, in_instr[31:20]};
            `IMM_S: imm_reg = {{20{in_instr[31]}}, in_instr[31:25], in_instr[11:7]};
            `IMM_B: imm_reg = {{19{in_instr[31]}},
                               in_instr[31],
                               in_instr[7],
                               in_instr[30:25],
                               in_instr[11:8],
                               1'b0};
            `IMM_U: imm_reg = {in_instr[31:12], 12'b0};
            `IMM_J: imm_reg = {{11{in_instr[31]}},
                               in_instr[31],
                               in_instr[19:12],
                               in_instr[20],
                               in_instr[30:21],
                               1'b0};
            default: imm_reg = 32'b0;
        endcase
    end

endmodule
