// decode.v
// Decode stage = combinational decode logic + immediate generator,
// wrapped in a ready/valid shell. clk/rst are present for future
// pipelining but not used in this Phase.

module decode #(
    parameter CTRL_WIDTH = 16
)(
    input                  clk,       // unused for now (placeholder)
    input                  rst,       // unused for now (placeholder)

    // Input ready/valid channel from previous skid buffer
    input                  in_valid,
    output                 in_ready,
    input      [31:0]      in_pc,
    input      [31:0]      in_instr,

    // Output ready/valid channel to next skid buffer
    output                 out_valid,
    input                  out_ready,
    output     [31:0]      out_pc,
    output     [31:0]      out_instr,
    output     [31:0]      out_imm,     // generated immediate
    output     [4:0]       out_rs1,
    output     [4:0]       out_rs2,
    output     [4:0]       out_rd,
    output     [CTRL_WIDTH-1:0] out_ctrl
);

    // ------------------------------
    // Handshake passthrough
    // ------------------------------
    // Decode is combinational, so we just wire valid/ready through.
    assign in_ready  = out_ready;
    assign out_valid = in_valid;

    // Pass PC and raw instr straight through
    assign out_pc    = in_pc;
    assign out_instr = in_instr;

    // ------------------------------
    // Field extraction
    // ------------------------------
    wire [6:0] opcode = in_instr[6:0];
    wire [2:0] funct3 = in_instr[14:12];
    wire [6:0] funct7 = in_instr[31:25];

    // For CA1-style RISC-V
    wire [4:0] rs1_idx = in_instr[19:15];
    wire [4:0] rs2_idx = in_instr[24:20];
    wire [4:0] rd_idx  = in_instr[11:7];

    assign out_rs1 = rs1_idx;
    assign out_rs2 = rs2_idx;
    assign out_rd  = rd_idx;

    // ------------------------------
    // Control + imm_type decode
    // ------------------------------

    // imm_type encodings (local to this module)
    localparam IMM_I = 3'd0;
    localparam IMM_S = 3'd1;
    localparam IMM_B = 3'd2;
    localparam IMM_U = 3'd3;
    localparam IMM_J = 3'd4;
    localparam IMM_NONE = 3'd7;

    reg [2:0]           imm_type;
    reg [CTRL_WIDTH-1:0] ctrl_reg;
    reg [31:0]          imm_reg;

    assign out_ctrl = ctrl_reg;
    assign out_imm  = imm_reg;

    // Main combinational decode
    always @(*) begin
        // -------- defaults --------
        imm_type = IMM_NONE;
        ctrl_reg = {CTRL_WIDTH{1'b0}};
        imm_reg  = 32'b0;

        // -------- control decode (opcode/funct3/funct7) --------
        // NOTE: fill this in with your CA1 subset.
        // Example structure:

        case (opcode)
            // R-type ALU (ADD, SUB, AND, OR, etc.)
            7'b0110011: begin
                // ALU operation encoded in ctrl_reg, no immediate
                imm_type = IMM_NONE;
                // ctrl_reg[...] = ...
            end

            // I-type ALU (ADDI, ANDI, ORI, etc.)
            7'b0010011: begin
                imm_type = IMM_I;
                // ctrl_reg[...] = ...
            end

            // Loads (e.g., LW, LH, LB)
            7'b0000011: begin
                imm_type = IMM_I;
                // ctrl_reg[...] = mark as load, choose load unit, etc.
            end

            // Stores (e.g., SW, SH, SB)
            7'b0100011: begin
                imm_type = IMM_S;
                // ctrl_reg[...] = mark as store
            end

            // Branches (e.g., BEQ, BNE, BLT, etc.)
            7'b1100011: begin
                imm_type = IMM_B;
                // ctrl_reg[...] = mark as branch, branch type from funct3
            end

            // LUI / AUIPC
            7'b0110111: begin // LUI
                imm_type = IMM_U;
                // ctrl_reg[...] = ...
            end
            7'b0010111: begin // AUIPC
                imm_type = IMM_U;
                // ctrl_reg[...] = ...
            end

            // Jumps (JAL/JALR if you support them)
            7'b1101111: begin // JAL
                imm_type = IMM_J;
                // ctrl_reg[...] = ...
            end
            7'b1100111: begin // JALR
                imm_type = IMM_I;
                // ctrl_reg[...] = ...
            end

            default: begin
                imm_type = IMM_NONE;
                // ctrl_reg stays default (e.g., “illegal” or NOP)
            end
        endcase

        // -------- immediate generation (imm_gen inlined) --------
        case (imm_type)
            IMM_I: imm_reg = {{20{in_instr[31]}}, in_instr[31:20]};
            IMM_S: imm_reg = {{20{in_instr[31]}}, in_instr[31:25], in_instr[11:7]};
            IMM_B: imm_reg = {{19{in_instr[31]}},
                              in_instr[31],
                              in_instr[7],
                              in_instr[30:25],
                              in_instr[11:8],
                              1'b0};
            IMM_U: imm_reg = {in_instr[31:12], 12'b0};
            IMM_J: imm_reg = {{11{in_instr[31]}},
                              in_instr[31],
                              in_instr[19:12],
                              in_instr[20],
                              in_instr[30:21],
                              1'b0};
            default: imm_reg = 32'b0;
        endcase
    end

endmodule
