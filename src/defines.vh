`ifndef DEFINES_VH
`define DEFINES_VH

// ------------------------------------------------------------
// Global widths / basic parameters
// ------------------------------------------------------------
`define XLEN               32     // 32 b/c we're using RISCV-32I
`define ICACHE_ADDR_WIDTH   9     // 2^9 = 512 words = 2 KB icache

// ------------------------------------------------------------
// Rename / OOO parameters
// ------------------------------------------------------------
`define NUM_ARCH_REGS      32     // RV32I has 32 architectural registers
`define NUM_PHYS_REGS      64     // Number of physical registers (for rename)
`define PHYS_REG_WIDTH      6     // log2(NUM_PHYS_REGS) = 6 bits
`define ROB_SIZE           16     // Reorder Buffer size (per spec)
`define ROB_IDX_WIDTH       4     // log2(ROB_SIZE) = 4 bits

// ------------------------------------------------------------
// Dispatch / Reservation Station parameters
// ------------------------------------------------------------
`define RS_ALU_SIZE         8     // ALU Reservation Station size
`define RS_BRANCH_SIZE      8     // Branch Reservation Station size
`define RS_LSU_SIZE         8     // Load/Store Unit Reservation Station size
`define RS_IDX_WIDTH        3     // log2(8) = 3 bits
`define PRF_SIZE          128     // Physical Register File size
`define PRF_ADDR_WIDTH      7     // log2(128) = 7 bits

// ------------------------------------------------------------
// RISC-V base opcodes (RV32I)
// ------------------------------------------------------------
`define OPCODE_OP          7'b0110011  // R-type ALU
`define OPCODE_OP_IMM      7'b0010011  // I-type ALU (ADDI, ANDI, ...)
`define OPCODE_LUI         7'b0110111
`define OPCODE_AUIPC       7'b0010111
`define OPCODE_JAL         7'b1101111
`define OPCODE_JALR        7'b1100111
`define OPCODE_BRANCH      7'b1100011
`define OPCODE_LOAD        7'b0000011
`define OPCODE_STORE       7'b0100011

// ------------------------------------------------------------
// funct3 values (from the ISA)
// ------------------------------------------------------------

// Branch funct3
`define F3_BNE   3'b001

// Load funct3
`define F3_LB    3'b000
`define F3_LH    3'b001
`define F3_LW    3'b010
`define F3_LBU   3'b100
`define F3_LHU   3'b101

// Store funct3
`define F3_SB    3'b000
`define F3_SH    3'b001
`define F3_SW    3'b010

// OP / OP-IMM ALU funct3
`define F3_ADD_SUB 3'b000
`define F3_SLL     3'b001
`define F3_SLT     3'b010
`define F3_SLTU    3'b011
`define F3_XOR     3'b100
`define F3_SRL_SRA 3'b101
`define F3_OR      3'b110
`define F3_AND     3'b111

// funct7 variants for OP (R-type)
`define F7_ADD_SRL 7'b0000000
`define F7_SUB_SRA 7'b0100000

// ------------------------------------------------------------
// Immediate type encodings (for decode + imm gen)
// ------------------------------------------------------------
`define IMM_I      3'd0
`define IMM_S      3'd1
`define IMM_B      3'd2
`define IMM_U      3'd3
`define IMM_J      3'd4
`define IMM_NONE   3'd7

// ------------------------------------------------------------
// Functional unit IDs (for decode control output)
// ------------------------------------------------------------
`define FU_NONE    3'd0
`define FU_ALU     3'd1
`define FU_BRANCH  3'd2
`define FU_LS      3'd3   // load/store unit
`define FU_JUMP    3'd4   // JALR

// ------------------------------------------------------------
// ALU operation encoding (4 bits, used inside ctrl bus)
// ------------------------------------------------------------
`define ALU_NOP    4'd0
`define ALU_ADD    4'd1
`define ALU_SUB    4'd2
`define ALU_AND    4'd3
`define ALU_OR     4'd4
`define ALU_XOR    4'd5
`define ALU_SLL    4'd6
`define ALU_SRL    4'd7
`define ALU_SRA    4'd8
`define ALU_SLT    4'd9
`define ALU_SLTU   4'd10
`define ALU_COPY_A 4'd11   // pass-through (e.g., LUI/AUIPC)
`define ALU_COPY_B 4'd12

// ------------------------------------------------------------
// Branch type encoding (for control)
// ------------------------------------------------------------
`define BR_NONE    3'd0
`define BR_EQ      3'd1
`define BR_NE      3'd2
`define BR_LT      3'd3
`define BR_GE      3'd4
`define BR_LTU     3'd5
`define BR_GEU     3'd6

// ------------------------------------------------------------
// Load/store size encoding (for control)
// ------------------------------------------------------------
`define LS_SIZE_BYTE  2'd0
`define LS_SIZE_HALF  2'd1
`define LS_SIZE_WORD  2'd2

// ------------------------------
// Control-word bit map (16 bits)
// ------------------------------
// [0]   REGWRITE
// [1]   MEMREAD
// [2]   MEMWRITE
// [3]   BRANCH
// [4]   JUMP
// [5]   ALUSRC_IMM   (1: use imm as srcB, 0: use rs2)
// [9:6] ALUOP[3:0]   (uses `ALU_*` macros)
// [11:10] MSIZE[1:0] (uses `LS_SIZE_*` for LD/ST sizes)
// [12]  LD_UNSIGNED  (for LBU/LHU)
// [13]  LUI          (datapath: result = imm_U)
// [14]  AUIPC        (unused here)
// [15]  reserved
// [18:16] BR_TYPE[2:0] (uses `BR_*` macros)
`define C_REGWRITE    0
`define C_MEMREAD     1
`define C_MEMWRITE    2
`define C_BRANCH      3
`define C_JUMP        4
`define C_ALUSRC_IMM  5
`define C_ALUOP_L     6
`define C_ALUOP_H     9
`define C_MSIZE_L     10
`define C_MSIZE_H     11
`define C_LD_UNSIGNED 12
`define C_LUI         13
`define C_AUIPC       14
`define C_BR_TYPE_L   16
`define C_BR_TYPE_H   18

`endif // DEFINES_VH
