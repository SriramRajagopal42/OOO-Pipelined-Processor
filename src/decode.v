`include "defines.vh"

module decode #(
    parameter CTRL_WIDTH = 16
)(
    input                  clk,
    input                  rst,
    input                  in_valid,
    output                 in_ready,
    input      [`XLEN-1:0] in_pc,
    input      [`XLEN-1:0] in_instr,

    output                 out_valid,
    input                  out_ready,
    output     [`XLEN-1:0] out_pc,
    output     [`XLEN-1:0] out_instr,
    output     [`XLEN-1:0] out_imm,
    output     [4:0]       out_rs1,
    output     [4:0]       out_rs2,
    output     [4:0]       out_rd,
    output     [CTRL_WIDTH-1:0] out_ctrl
);

    // ------------------------------
    // Pass-through handshake/fields
    // ------------------------------
    assign in_ready  = out_ready;
    assign out_valid = in_valid;
    assign out_pc    = in_pc;
    assign out_instr = in_instr;

    // ------------------------------
    // Field extraction
    // ------------------------------
    wire [6:0] opcode = in_instr[6:0];
    wire [2:0] funct3 = in_instr[14:12];
    wire [6:0] funct7 = in_instr[31:25];

    wire [4:0] rs1_idx = in_instr[19:15];
    wire [4:0] rs2_idx = in_instr[24:20];
    wire [4:0] rd_idx  = in_instr[11:7];

    assign out_rs1 = rs1_idx;
    assign out_rs2 = rs2_idx;
    assign out_rd  = rd_idx;

    // ------------------------------
    // Control + immediates
    // ------------------------------
    reg  [2:0]            imm_type;
    reg  [CTRL_WIDTH-1:0] ctrl_reg;
    reg  [`XLEN-1:0]      imm_reg;

    assign out_ctrl = ctrl_reg;
    assign out_imm  = imm_reg;

    // ------------------------------
    // Main combinational decode
    // ------------------------------
    always @* begin
        // defaults
        imm_type = `IMM_NONE;
        ctrl_reg = {CTRL_WIDTH{1'b0}};
        imm_reg  = {`XLEN{1'b0}};

        case (opcode)

            // ---------- R-type: only SRA, SUB, AND ----------
            `OPCODE_OP: begin
                // SRA
                if (funct3==`F3_SRL_SRA && funct7==`F7_SUB_SRA) begin
                    ctrl_reg[`C_REGWRITE]   = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM] = 1'b0; // rs2
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L] = `ALU_SRA;
                end
                // SUB
                if (funct3==`F3_ADD_SUB && funct7==`F7_SUB_SRA) begin
                    ctrl_reg[`C_REGWRITE]   = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM] = 1'b0; // rs2
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L] = `ALU_SUB;
                end
                // AND
                if (funct3==`F3_AND && funct7==`F7_ADD_SRL) begin
                    ctrl_reg[`C_REGWRITE]   = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM] = 1'b0; // rs2
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L] = `ALU_AND;
                end
            end

            // ---------- I-type ALU: ADDI, ORI, SLTIU ----------
            `OPCODE_OP_IMM: begin
                // ADDI
                if (funct3==`F3_ADD_SUB) begin
                    imm_type                          = `IMM_I;
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                end
                // ORI
                if (funct3==`F3_OR) begin
                    imm_type                          = `IMM_I;
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_OR;
                end
                // SLTIU
                if (funct3==`F3_SLTU) begin
                    imm_type                          = `IMM_I;
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_SLTU;
                end
            end

            // ---------- LUI ----------
            `OPCODE_LUI: begin
                imm_type                      = `IMM_U;
                ctrl_reg[`C_REGWRITE]         = 1'b1;
                ctrl_reg[`C_LUI]              = 1'b1;
            end

            // ---------- LOAD ----------
            `OPCODE_LOAD: begin
                // LBU
                if (funct3==`F3_LBU) begin
                    imm_type                          = `IMM_I;
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_MEMREAD]              = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                    ctrl_reg[`C_MSIZE_H:`C_MSIZE_L]   = `LS_SIZE_BYTE;
                    ctrl_reg[`C_LD_UNSIGNED]          = 1'b1;
                end
                // LW
                if (funct3==`F3_LW) begin
                    imm_type                          = `IMM_I;
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_MEMREAD]              = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                    ctrl_reg[`C_MSIZE_H:`C_MSIZE_L]   = `LS_SIZE_WORD;
                    // LD_UNSIGNED stays 0 (default) for LW
                end
            end

            // ---------- STOREs: only SH, SW ----------
            `OPCODE_STORE: begin
                if (funct3==`F3_SH || funct3==`F3_SW) begin
                    imm_type                          = `IMM_S;
                    ctrl_reg[`C_MEMWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                    ctrl_reg[`C_MSIZE_H:`C_MSIZE_L]   =
                        (funct3==`F3_SH) ? `LS_SIZE_HALF : `LS_SIZE_WORD;
                end
            end

            // ---------- BRANCH ----------
            `OPCODE_BRANCH: begin
                imm_type                          = `IMM_B;
                ctrl_reg[`C_BRANCH]               = 1'b1;
                // ALU can do rs1 - rs2 if you compare via zero/nonzero:
                ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_SUB;
                
                case (funct3)
                    3'b000: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_EQ;
                    3'b001: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_NE;
                    3'b100: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_LT;
                    3'b101: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_GE;
                    3'b110: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_LTU;
                    3'b111: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_GEU;
                    default: ctrl_reg[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_NONE;
                endcase
            end

            // ---------- JALR ----------
            `OPCODE_JALR: begin
                imm_type                          = `IMM_I;
                ctrl_reg[`C_JUMP]                 = 1'b1;
                ctrl_reg[`C_REGWRITE]             = 1'b1;
                ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
            end

            default: begin
            end
        endcase

        // ------------------------------
        // Immediate generation (RV32I)
        // ------------------------------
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
            default: imm_reg = {`XLEN{1'b0}};
        endcase
    end

endmodule
