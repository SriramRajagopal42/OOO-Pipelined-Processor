`ifndef DEFINES
`define DEFINES

// ------------------------------------
// General Widths
// ------------------------------------
`define CONTROL_WIDTH 32 
`define ALU_WIDTH 4 
`define FU_WIDTH 2 

// ------------------------------------
// ALU Operations (alu_op)
// ------------------------------------
`define ALU_ADD     4'd0
`define ALU_SUB     4'd1
`define ALU_AND     4'd2
`define ALU_OR      4'd3
`define ALU_SLTU    4'd4  // Set Less Than Unsigned (SLTIU)
`define ALU_SRA     4'd5  // Shift Right Arithmetic (SRA)
`define ALU_PASS_B  4'd6  // Just pass Immediate (Useful for LUI)

// ------------------------------------
// Functional Unit Types (fu_type)
// ------------------------------------
`define FU_ALU      2'd0
`define FU_MEM      2'd1
`define FU_BR       2'd2
`define FU_LSU      2'd3

// ------------------------------------
// Memory Access Size (mem_mask)
// ------------------------------------
`define MEM_WORD    2'b00
`define MEM_HALF    2'b01
`define MEM_BYTE    2'b10

// ------------------------------------
// Writeback Source (wb_src_sel)
// ------------------------------------
`define WB_ALU      2'd0 // Result comes from ALU
`define WB_MEM      2'd1 // Result comes from Memory
`define WB_PC4      2'd2 // Result is PC+4 (for JALR)

// ------------------------------------
// RISC-V Opcodes
// ------------------------------------
`define OP_R_TYPE   7'b0110011 // ADD, SUB, SRA, AND
`define OP_I_TYPE   7'b0010011 // ADDI, SLTIU, ORI
`define OP_LOAD     7'b0000011 // LB, LW, LBU
`define OP_STORE    7'b0100011 // SB, SW, SH
`define OP_BRANCH   7'b1100011 // BNE
`define OP_JALR     7'b1100111 // JALR
`define OP_LUI      7'b0110111 // LUI

`endif // DEFINES