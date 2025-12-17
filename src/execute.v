`include "defines.vh"

module execute #(
    parameter CTRL_WIDTH = 19
)(
    input clk,
    input rst,
    input flush,

    // ============================================================
    // Issue Interfaces (from Dispatch)
    // ============================================================
    
    // ALU Issue
    input                   alu_valid,
    input [`XLEN-1:0]       alu_pc,
    input [`XLEN-1:0]       alu_imm,
    input [`PHYS_REG_WIDTH-1:0] alu_prs1,
    input [`PHYS_REG_WIDTH-1:0] alu_prs2,
    input [`PHYS_REG_WIDTH-1:0] alu_prd,
    input [`ROB_IDX_WIDTH-1:0] alu_rob_tag,
    input [CTRL_WIDTH-1:0]  alu_ctrl,

    // Branch Issue
    input                   br_valid,
    input [`XLEN-1:0]       br_pc,
    input [`XLEN-1:0]       br_imm,
    input [`PHYS_REG_WIDTH-1:0] br_prs1,
    input [`PHYS_REG_WIDTH-1:0] br_prs2,
    input [`PHYS_REG_WIDTH-1:0] br_prd,
    input [`ROB_IDX_WIDTH-1:0] br_rob_tag,
    input [CTRL_WIDTH-1:0]  br_ctrl,
    // Branch prediction info (from fetch via dispatch)
    input                   br_pred_valid,      // Was there a BTB hit for this branch?
    input                   br_pred_taken,      // What was predicted?

    // LSU Issue
    input                   lsu_valid,
    input [`XLEN-1:0]       lsu_pc,
    input [`XLEN-1:0]       lsu_imm,
    input [`PHYS_REG_WIDTH-1:0] lsu_prs1,
    input [`PHYS_REG_WIDTH-1:0] lsu_prs2,
    input [`PHYS_REG_WIDTH-1:0] lsu_prd,
    input [`ROB_IDX_WIDTH-1:0] lsu_rob_tag,
    input [CTRL_WIDTH-1:0]  lsu_ctrl,

    // ============================================================
    // PRF Read Interface (4 ports)
    // ============================================================
    output [`PHYS_REG_WIDTH-1:0] prf_raddr1,
    input  [`XLEN-1:0]           prf_rdata1,
    output [`PHYS_REG_WIDTH-1:0] prf_raddr2,
    input  [`XLEN-1:0]           prf_rdata2,
    output [`PHYS_REG_WIDTH-1:0] prf_raddr3,
    input  [`XLEN-1:0]           prf_rdata3,
    output [`PHYS_REG_WIDTH-1:0] prf_raddr4,
    input  [`XLEN-1:0]           prf_rdata4,

    // ============================================================
    // Outputs (Writeback / CDB)
    // ============================================================
    
    // ALU Result
    output reg                  alu_out_valid,
    output reg [`XLEN-1:0]      alu_out_result,
    output reg [`PHYS_REG_WIDTH-1:0] alu_out_prd,
    output reg [`ROB_IDX_WIDTH-1:0] alu_out_rob_tag,

    // Branch Result
    output reg                  br_out_valid,
    output reg                  br_out_mispredict,
    output reg [`XLEN-1:0]      br_out_target,
    output reg [`XLEN-1:0]      br_out_result, // For JAL/JALR link
    output reg [`PHYS_REG_WIDTH-1:0] br_out_prd,
    output reg [`ROB_IDX_WIDTH-1:0] br_out_rob_tag,
    // BTB update signals
    output reg [`XLEN-1:0]      br_out_pc,          // Branch PC for BTB update
    output reg                  br_out_taken,       // Actual taken/not-taken
    output reg                  br_out_is_branch,   // Is this a branch (not jump)?

    // LSU Result
    output reg                  lsu_out_valid,
    output reg [`XLEN-1:0]      lsu_out_result,
    output reg [`PHYS_REG_WIDTH-1:0] lsu_out_prd,
    output reg [`ROB_IDX_WIDTH-1:0] lsu_out_rob_tag
);

    `ifndef SYNTHESIS
        always @(*) begin
            if (alu_valid && lsu_valid) begin
                $display("ERROR: execute got alu_valid && lsu_valid same cycle (PRF port conflict).");
                $stop;
            end
        end
    `endif


    // ============================================================
    // 1. Register Read Logic (Read after Issue)
    // ============================================================
    
    // Mapping strategy:
    // ALU uses ports 1 & 2
    // Branch uses ports 3 & 4
    // LSU uses port 1 (shared with ALU) or port 3 (shared with Branch)?
    // Assumption: Dispatch ensures no conflict.
    // If ALU is valid, it takes ports 1 & 2.
    // If Branch is valid, it takes ports 3 & 4.
    // If LSU is valid, it needs 1 port (base addr). Let's assign it to Port 1 if ALU not valid, or Port 3 if Branch not valid.
    // For simplicity, let's hardcode:
    // Port 1: ALU src1 OR LSU src1
    // Port 2: ALU src2
    // Port 3: Branch src1
    // Port 4: Branch src2
    
    assign prf_raddr1 = (alu_valid) ? alu_prs1 :
                        (lsu_valid) ? lsu_prs1 :
                        {`PHYS_REG_WIDTH{1'b0}};  
    assign prf_raddr2 = (alu_valid) ? alu_prs2 : {`PHYS_REG_WIDTH{1'b0}}; 
    assign prf_raddr3 = (br_valid)  ? br_prs1  : {`PHYS_REG_WIDTH{1'b0}}; 
    assign prf_raddr4 = (br_valid)  ? br_prs2  : {`PHYS_REG_WIDTH{1'b0}}; 

    
    // Operand Muxing
    wire [`XLEN-1:0] alu_op1 = prf_rdata1;
    wire [`XLEN-1:0] alu_op2 = alu_ctrl[`C_ALUSRC_IMM] ? alu_imm : prf_rdata2;
    
    wire [`XLEN-1:0] br_op1 = prf_rdata3;
    wire [`XLEN-1:0] br_op2 = prf_rdata4;
    
    wire [`XLEN-1:0] lsu_base = prf_rdata1; // Shared port 1
    
    // ============================================================
    // 2. ALU Unit (1 Cycle)
    // ============================================================
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            alu_out_valid <= 0;
            alu_out_result <= 0;
            alu_out_prd <= 0;
            alu_out_rob_tag <= 0;
        end else if (flush) begin
            alu_out_valid <= 0;
        end else begin
            if (alu_valid) begin
                alu_out_valid <= 1;
                alu_out_prd <= alu_prd;
                alu_out_rob_tag <= alu_rob_tag;
                
                // ALU Operation
                case (alu_ctrl[9:6]) // ALUOP
                    `ALU_ADD:    alu_out_result <= alu_op1 + alu_op2;
                    `ALU_SUB:    alu_out_result <= alu_op1 - alu_op2;
                    `ALU_AND:    alu_out_result <= alu_op1 & alu_op2;
                    `ALU_OR:     alu_out_result <= alu_op1 | alu_op2;
                    `ALU_XOR:    alu_out_result <= alu_op1 ^ alu_op2;
                    `ALU_SLL:    alu_out_result <= alu_op1 << alu_op2[4:0];
                    `ALU_SRL:    alu_out_result <= alu_op1 >> alu_op2[4:0];
                    `ALU_SRA:    alu_out_result <= $signed(alu_op1) >>> alu_op2[4:0];
                    `ALU_SLT:    alu_out_result <= ($signed(alu_op1) < $signed(alu_op2)) ? 32'd1 : 32'd0;
                    `ALU_SLTU:   alu_out_result <= (alu_op1 < alu_op2) ? 32'd1 : 32'd0;
                    `ALU_COPY_A: alu_out_result <= alu_op1;
                    `ALU_COPY_B: alu_out_result <= alu_op2; // LUI uses this (srcB=imm)
                    default:     alu_out_result <= 0;
                endcase
            end else begin
                alu_out_valid <= 0;
            end
        end
    end

    // ============================================================
    // 3. Branch Unit (1 Cycle)
    // ============================================================
    
    reg br_taken;
    wire [2:0] br_type = br_ctrl[`C_BR_TYPE_H:`C_BR_TYPE_L];
    
    // Branch/Jump target calculation
    // For branches: PC + imm (B-type immediate)
    // For JALR: rs1 + imm (I-type immediate), with LSB cleared
    wire [`XLEN-1:0] br_target = br_ctrl[`C_JUMP] ? 
                                 ((br_op1 + br_imm) & ~32'h1) :  // JALR: (rs1 + imm) & ~1
                                 (br_pc + br_imm);               // Branch: PC + offset
    
    always @(*) begin
        case (br_type)
            `BR_EQ:  br_taken = (br_op1 == br_op2);
            `BR_NE:  br_taken = (br_op1 != br_op2);
            `BR_LT:  br_taken = ($signed(br_op1) < $signed(br_op2));
            `BR_GE:  br_taken = ($signed(br_op1) >= $signed(br_op2));
            `BR_LTU: br_taken = (br_op1 < br_op2);
            `BR_GEU: br_taken = (br_op1 >= br_op2);
            default: br_taken = 0;
        endcase
    end
    
    // Determine actual outcome for branches
    wire actual_taken = br_ctrl[`C_JUMP] ? 1'b1 : (br_ctrl[`C_BRANCH] ? br_taken : 1'b0);
    
    // Misprediction detection:
    // - If BTB hit (pred_valid): mispredict if prediction != actual
    // - If BTB miss (no pred_valid): mispredict if branch is actually taken
    //   (because we fetched PC+4 speculatively)
    wire pred_mispredict = br_pred_valid ? 
                           (br_pred_taken != actual_taken) :  // BTB hit: compare prediction
                           actual_taken;                       // BTB miss: mispredict if taken
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            br_out_valid <= 0;
            br_out_mispredict <= 0;
            br_out_target <= 0;
            br_out_result <= 0;
            br_out_prd <= 0;
            br_out_rob_tag <= 0;
            br_out_pc <= 0;
            br_out_taken <= 0;
            br_out_is_branch <= 0;
        end else if (flush) begin
            br_out_valid <= 0;
        end else begin
            if (br_valid) begin
                br_out_valid <= 1;
                br_out_rob_tag <= br_rob_tag;
                br_out_prd <= br_prd;
                
                // Target address (for recovery and BTB update)
                br_out_target <= br_target;
                
                // BTB update info
                br_out_pc <= br_pc;
                br_out_taken <= actual_taken;
                br_out_is_branch <= br_ctrl[`C_BRANCH] || br_ctrl[`C_JUMP];
                
                // Calculate result (PC+4) for JAL/JALR link register
                if (br_ctrl[`C_JUMP]) begin
                    br_out_result <= br_pc + 4;
                end else begin
                    br_out_result <= 0;
                end
                
                // Misprediction detection with dynamic prediction
                if (br_ctrl[`C_JUMP] || br_ctrl[`C_BRANCH]) begin
                    br_out_mispredict <= pred_mispredict;
                end else begin
                    br_out_mispredict <= 0;
                end
            end else begin
                br_out_valid <= 0;
            end
        end
    end

    // ============================================================
    // 4. LSU (Load Only, BRAM 2 Cycles)
    // ============================================================
    
    // Stage 1: Address Generation
    reg lsu_s1_valid;
    reg [`XLEN-1:0] lsu_s1_addr;
    reg [`PHYS_REG_WIDTH-1:0] lsu_s1_prd;
    reg [`ROB_IDX_WIDTH-1:0] lsu_s1_rob_tag;
    reg [CTRL_WIDTH-1:0] lsu_s1_ctrl;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lsu_s1_valid <= 0;
            lsu_s1_addr <= 0;
            lsu_s1_prd <= 0;
            lsu_s1_rob_tag <= 0;
            lsu_s1_ctrl <= 0;
        end else if (flush) begin
            lsu_s1_valid <= 0;
        end else begin
            if (lsu_valid) begin
                lsu_s1_valid <= 1;
                lsu_s1_addr <= lsu_base + lsu_imm;
                lsu_s1_prd <= lsu_prd;
                lsu_s1_rob_tag <= lsu_rob_tag;
                lsu_s1_ctrl <= lsu_ctrl;
            end else begin
                lsu_s1_valid <= 0;
            end
        end
    end
    
    // BRAM Instantiation
    wire [31:0] bram_dout;
    
    bram_2cycle #(
        .ADDR_WIDTH(10),
        .DATA_WIDTH(32)
    ) dmem (
        .clk(clk),
        .addr(lsu_s1_addr[11:2]), // Word aligned address
        .dout(bram_dout)
    );
    
    // Stage 2: Writeback (after BRAM latency)
    reg lsu_s2_valid;
    reg [`PHYS_REG_WIDTH-1:0] lsu_s2_prd;
    reg [`ROB_IDX_WIDTH-1:0] lsu_s2_rob_tag;
    reg [CTRL_WIDTH-1:0] lsu_s2_ctrl;
    reg [1:0] lsu_s2_byte_offset;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lsu_s2_valid <= 0;
            lsu_s2_prd <= 0;
            lsu_s2_rob_tag <= 0;
            lsu_s2_ctrl <= 0;
            lsu_s2_byte_offset <= 0;
        end else if (flush) begin
            lsu_s2_valid <= 0;
        end else begin
            lsu_s2_valid <= lsu_s1_valid;
            lsu_s2_prd <= lsu_s1_prd;
            lsu_s2_rob_tag <= lsu_s1_rob_tag;
            lsu_s2_ctrl <= lsu_s1_ctrl;
            lsu_s2_byte_offset <= lsu_s1_addr[1:0];
        end
    end
    
    // Stage 3: Format Data
    reg lsu_s3_valid;
    reg [`PHYS_REG_WIDTH-1:0] lsu_s3_prd;
    reg [`ROB_IDX_WIDTH-1:0] lsu_s3_rob_tag;
    reg [CTRL_WIDTH-1:0] lsu_s3_ctrl;
    reg [1:0] lsu_s3_byte_offset;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lsu_s3_valid <= 0;
            lsu_s3_prd <= 0;
            lsu_s3_rob_tag <= 0;
            lsu_s3_ctrl <= 0;
            lsu_s3_byte_offset <= 0;
        end else if (flush) begin
            lsu_s3_valid <= 0;
        end else begin
            lsu_s3_valid <= lsu_s2_valid;
            lsu_s3_prd <= lsu_s2_prd;
            lsu_s3_rob_tag <= lsu_s2_rob_tag;
            lsu_s3_ctrl <= lsu_s2_ctrl;
            lsu_s3_byte_offset <= lsu_s2_byte_offset;
        end
    end
    
    // Load Data Formatting
    reg [31:0] load_data;
    wire [31:0] raw_data = bram_dout;
    wire [1:0] size = lsu_s3_ctrl[`C_MSIZE_H:`C_MSIZE_L];
    wire unsigned_ld = lsu_s3_ctrl[`C_LD_UNSIGNED];
    
    always @(*) begin
        case (size)
            `LS_SIZE_BYTE: begin
                case (lsu_s3_byte_offset)
                    2'b00: load_data = unsigned_ld ? {24'b0, raw_data[7:0]}   : {{24{raw_data[7]}}, raw_data[7:0]};
                    2'b01: load_data = unsigned_ld ? {24'b0, raw_data[15:8]}  : {{24{raw_data[15]}}, raw_data[15:8]};
                    2'b10: load_data = unsigned_ld ? {24'b0, raw_data[23:16]} : {{24{raw_data[23]}}, raw_data[23:16]};
                    2'b11: load_data = unsigned_ld ? {24'b0, raw_data[31:24]} : {{24{raw_data[31]}}, raw_data[31:24]};
                endcase
            end
            `LS_SIZE_HALF: begin
                case (lsu_s3_byte_offset[1])
                    1'b0: load_data = unsigned_ld ? {16'b0, raw_data[15:0]}  : {{16{raw_data[15]}}, raw_data[15:0]};
                    1'b1: load_data = unsigned_ld ? {16'b0, raw_data[31:16]} : {{16{raw_data[31]}}, raw_data[31:16]};
                endcase
            end
            `LS_SIZE_WORD: begin
                load_data = raw_data;
            end
            default: load_data = raw_data;
        endcase
    end
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            lsu_out_valid <= 0;
            lsu_out_result <= 0;
            lsu_out_prd <= 0;
            lsu_out_rob_tag <= 0;
        end else if (flush) begin
            lsu_out_valid <= 0;
        end else begin
            lsu_out_valid <= lsu_s3_valid;
            lsu_out_result <= load_data;
            lsu_out_prd <= lsu_s3_prd;
            lsu_out_rob_tag <= lsu_s3_rob_tag;
        end
    end

endmodule

// Simple 2-cycle latency BRAM model
module bram_2cycle #(
    parameter ADDR_WIDTH = 10,
    parameter DATA_WIDTH = 32
)(
    input clk,
    input [ADDR_WIDTH-1:0] addr,
    output reg [DATA_WIDTH-1:0] dout
);
    reg [DATA_WIDTH-1:0] mem [0:(1<<ADDR_WIDTH)-1];
    reg [DATA_WIDTH-1:0] dout_reg;
    
    // Initialize memory
    integer i;
    initial begin
        for (i=0; i<(1<<ADDR_WIDTH); i=i+1) mem[i] = 0;
    end
    
    always @(posedge clk) begin
        dout_reg <= mem[addr];
        dout <= dout_reg; // 2nd cycle
    end
endmodule
