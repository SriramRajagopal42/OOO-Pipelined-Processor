`include "defines.vh"

module decode (
    // -----------------------------------------------------------
    // General Data I/O
    // -----------------------------------------------------------
    input  wire [31:0] instruction,
    input  wire [31:0] pc,

    // Outputs to Register File
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,

    // Outputs to Execute/ALU
    output reg  [31:0] immediate,
    output reg  [3:0]  alu_op,      // Using width from defines.vh
    output reg         alu_src_b_sel, // 0=Reg, 1=Imm

    // Outputs for Functional Unit Routing
    output reg  [1:0]  fu_type,     // ALU, MEM, or BRANCH

    // Memory Control Signals
    output reg         mem_write_en,
    output reg         mem_read_en,
    output reg  [1:0]  mem_mask,    // Byte, Half, Word
    output reg         mem_unsigned, // Load Unsigned?

    // Writeback Control Signals
    output reg         reg_write_en,
    output reg  [1:0]  wb_src_sel,  // ALU, MEM, or PC+4

    // -----------------------------------------------------------
    // Pipeline Handshake (Combinational Pass-through)
    // -----------------------------------------------------------
    // Upstream (from Fetch Skid Buffer)
    input  wire        i_valid,
    output wire        o_ready,

    // Downstream (to Execute Skid Buffer)
    output wire        o_valid,
    input  wire        i_ready
);

    // -----------------------------------------------------------
    // 1. Handshake Logic
    // -----------------------------------------------------------
    // Since Decode is purely combinational, we just pass the signals through.
    // We are ready for new data if the downstream stage is ready for us.
    assign o_ready = i_ready;
    // Our output is valid if the input is valid.
    assign o_valid = i_valid;

    // -----------------------------------------------------------
    // 2. Field Extraction (Slicing)
    // -----------------------------------------------------------
    wire [6:0] opcode = instruction[6:0];
    wire [2:0] funct3 = instruction[14:12];
    wire [6:0] funct7 = instruction[31:25];

    assign rd  = instruction[11:7];
    assign rs1 = instruction[19:15];
    assign rs2 = instruction[24:20];

    // -----------------------------------------------------------
    // 3. Immediate Generator
    // -----------------------------------------------------------
    always @(*) begin
        case (opcode)
            `OP_I_TYPE, `OP_LOAD, `OP_JALR: begin
                // I-Type: Sign-extend 12 bits
                immediate = {{20{instruction[31]}}, instruction[31:20]};
            end
            `OP_STORE: begin
                // S-Type: {inst[31:25], inst[11:7]}
                immediate = {{20{instruction[31]}}, instruction[31:25], instruction[11:7]};
            end
            `OP_BRANCH: begin
                // B-Type: Scrambled bit ordering + Implicit 0 at LSB
                immediate = {{20{instruction[31]}}, instruction[7], instruction[30:25], instruction[11:8], 1'b0};
            end
            `OP_LUI: begin
                // U-Type: Upper 20 bits, lower 12 are zero
                immediate = {instruction[31:12], 12'b0};
            end
            default: begin
                immediate = 32'b0;
            end
        endcase
    end

    // -----------------------------------------------------------
    // 4. Control Unit
    // -----------------------------------------------------------
    always @(*) begin
        // Defaults (Safety first: prevent latches)
        alu_op        = `ALU_ADD;
        alu_src_b_sel = 0;       // Default Reg
        fu_type       = `FU_ALU;
        reg_write_en  = 0;
        mem_write_en  = 0;
        mem_read_en   = 0;
        mem_mask      = `MEM_WORD;
        mem_unsigned  = 0;
        wb_src_sel    = `WB_ALU;

        case (opcode)
            `OP_R_TYPE: begin // ADD, SUB, AND, SRA
                reg_write_en  = 1;
                alu_src_b_sel = 0; // Use Register
                fu_type       = `FU_ALU;
                
                // Funct3/Funct7 Decoding
                case (funct3)
                    3'b000: alu_op = (funct7[5]) ? `ALU_SUB : `ALU_ADD; // ADD vs SUB
                    3'b111: alu_op = `ALU_AND;
                    3'b101: alu_op = `ALU_SRA; // Assuming only SRA supported per CA1
                    default: alu_op = `ALU_ADD;
                endcase
            end

            `OP_I_TYPE: begin // ADDI, SLTIU, ORI
                reg_write_en  = 1;
                alu_src_b_sel = 1; // Use Immediate
                fu_type       = `FU_ALU;

                case (funct3)
                    3'b000: alu_op = `ALU_ADD;  // ADDI
                    3'b011: alu_op = `ALU_SLTU; // SLTIU
                    3'b110: alu_op = `ALU_OR;   // ORI
                    default: alu_op = `ALU_ADD;
                endcase
            end

            `OP_LUI: begin // Load Upper Immediate
                reg_write_en  = 1;
                alu_src_b_sel = 1;         // Pass Immediate
                alu_op        = `ALU_PASS_B; // Custom ALU op to just pass B through
                fu_type       = `FU_ALU;
            end

            `OP_LOAD: begin // LB, LW, LBU
                reg_write_en  = 1;
                mem_read_en   = 1;
                alu_src_b_sel = 1; // Address = rs1 + offset
                alu_op        = `ALU_ADD;
                fu_type       = `FU_MEM;
                wb_src_sel    = `WB_MEM; // Result comes from Memory

                case (funct3)
                    3'b000: begin mem_mask = `MEM_BYTE; mem_unsigned = 0; end // LB
                    3'b010: begin mem_mask = `MEM_WORD; mem_unsigned = 0; end // LW
                    3'b100: begin mem_mask = `MEM_BYTE; mem_unsigned = 1; end // LBU
                    default: mem_mask = `MEM_WORD;
                endcase
            end

            `OP_STORE: begin // SB, SW, SH
                reg_write_en  = 0; // Stores don't write back
                mem_write_en  = 1;
                alu_src_b_sel = 1; // Address = rs1 + offset
                alu_op        = `ALU_ADD;
                fu_type       = `FU_MEM;

                case (funct3)
                    3'b000: mem_mask = `MEM_BYTE; // SB
                    3'b001: mem_mask = `MEM_HALF; // SH
                    3'b010: mem_mask = `MEM_WORD; // SW
                    default: mem_mask = `MEM_WORD;
                endcase
            end

            `OP_BRANCH: begin // BNE
                reg_write_en  = 0;
                alu_src_b_sel = 0; // Compare rs1 vs rs2
                alu_op        = `ALU_SUB; // BNE checks if (rs1 - rs2) != 0
                fu_type       = `FU_BR;
            end

            `OP_JALR: begin // JALR
                reg_write_en  = 1;
                alu_src_b_sel = 1; // Target = rs1 + imm
                alu_op        = `ALU_ADD;
                fu_type       = `FU_BR;
                wb_src_sel    = `WB_PC4; // Special: Write PC+4 to rd
            end

            default: begin
                // Invalid instruction or bubble
                reg_write_en = 0;
                mem_write_en = 0;
            end
        endcase
    end

endmodule