`include "defines.vh"

module decode #(
    parameter CTRL_WIDTH = 19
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

    // We'll drive outputs from regs so we can zero unused fields cleanly
    reg [4:0] rs1_reg, rs2_reg, rd_reg;

    assign out_rs1 = rs1_reg;
    assign out_rs2 = rs2_reg;
    assign out_rd  = rd_reg;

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

        // default register fields = extracted
        rs1_reg = rs1_idx;
        rs2_reg = rs2_idx;
        rd_reg  = rd_idx;

        case (opcode)

            // ---------- R-type: only SRA, SUB, AND ----------
            `OPCODE_OP: begin
                // Uses rs1, rs2, writes rd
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
                imm_type = `IMM_I;

                // Uses rs1, writes rd, NO rs2
                rs2_reg = 5'd0;

                // ADDI
                if (funct3==`F3_ADD_SUB) begin
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                end
                // ORI
                if (funct3==`F3_OR) begin
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_OR;
                end
                // SLTIU
                if (funct3==`F3_SLTU) begin
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_SLTU;
                end
            end

            // ---------- LUI ----------
            `OPCODE_LUI: begin
                imm_type                      = `IMM_U;

                // LUI does NOT use rs1/rs2, writes rd
                rs1_reg = 5'd0;
                rs2_reg = 5'd0;

                ctrl_reg[`C_REGWRITE]         = 1'b1;
                ctrl_reg[`C_ALUSRC_IMM]       = 1'b1;
                ctrl_reg[`C_ALUOP_H:`C_ALUOP_L] = `ALU_COPY_B; // result = imm
                ctrl_reg[`C_LUI]              = 1'b1;         // keep your flag if other modules use it
            end

            // ---------- LOAD ----------
            `OPCODE_LOAD: begin
                imm_type = `IMM_I;

                // Uses rs1(base), writes rd, NO rs2
                rs2_reg = 5'd0;

                // LBU
                if (funct3==`F3_LBU) begin
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_MEMREAD]              = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                    ctrl_reg[`C_MSIZE_H:`C_MSIZE_L]   = `LS_SIZE_BYTE;
                    ctrl_reg[`C_LD_UNSIGNED]          = 1'b1;
                end
                // LW
                if (funct3==`F3_LW) begin
                    ctrl_reg[`C_REGWRITE]             = 1'b1;
                    ctrl_reg[`C_MEMREAD]              = 1'b1;
                    ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                    ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
                    ctrl_reg[`C_MSIZE_H:`C_MSIZE_L]   = `LS_SIZE_WORD;
                    // LD_UNSIGNED stays 0 (default)
                end
            end

            // ---------- STOREs: only SH, SW ----------
            `OPCODE_STORE: begin
                if (funct3==`F3_SH || funct3==`F3_SW) begin
                    imm_type                          = `IMM_S;

                    // Uses rs1(base), rs2(store data), does NOT write rd
                    rd_reg = 5'd0;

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

                // Uses rs1, rs2, does NOT write rd
                rd_reg = 5'd0;

                ctrl_reg[`C_BRANCH]               = 1'b1;
                // You don't actually need ALU_SUB for compares since your branch unit compares directly,
                // but keeping this doesn't hurt.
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

                // Uses rs1, writes rd, NO rs2
                rs2_reg = 5'd0;

                ctrl_reg[`C_JUMP]                 = 1'b1;
                ctrl_reg[`C_REGWRITE]             = 1'b1;
                ctrl_reg[`C_ALUSRC_IMM]           = 1'b1;
                ctrl_reg[`C_ALUOP_H:`C_ALUOP_L]   = `ALU_ADD;
            end

            default: begin
                // Keep defaults (no-op)
                // A safe choice is: rd_reg=0 when we don't recognize the opcode,
                // but I'll leave it as-is unless you want strict NOP behavior.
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

        // Final safety: if not writing a register, force rd=0
        // (Catches STORE/BRANCH plus any other non-regwrite op you add later.)
        if (!ctrl_reg[`C_REGWRITE]) begin
            rd_reg = 5'd0;
        end
    end

endmodule
