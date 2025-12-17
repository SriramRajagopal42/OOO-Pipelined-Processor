`timescale 1ns / 1ps
`include "defines.vh"

module dispatch #(
    parameter integer ROB_SIZE   = 16,
    parameter integer RS_SIZE    = 8,
    parameter integer ROB_WIDTH  = 4,
    parameter integer PREG_WIDTH = 7,
    parameter integer NUM_PREGS  = 128
) (
    input  wire clk,
    input  wire rst,

    // Rename Interface
    input  wire        i_rename_valid,
    output wire        o_rename_ready,
    input  wire [PREG_WIDTH-1:0] i_ps1,
    input  wire [PREG_WIDTH-1:0] i_ps2,
    input  wire [PREG_WIDTH-1:0] i_pd,
    input  wire [PREG_WIDTH-1:0] i_old_pd,
    input  wire [ROB_WIDTH-1:0]  i_rob_tag,
    input  wire [3:0]            i_alu_op,
    input  wire [1:0]            i_fu_type,
    input  wire [31:0]           i_imm,
    input  wire [31:0]           i_pc,
    input  wire                  i_reg_write,
    input  wire                  i_is_branch,
    input  wire [4:0]            i_rd,

    // CDB Input
    input  wire                  i_cdb_valid,
    input  wire [ROB_WIDTH-1:0]  i_cdb_rob_tag,
    input  wire [PREG_WIDTH-1:0] i_cdb_preg_tag,
    input  wire                  i_cdb_mispredict,

    // --------------------------------------------------------
    // Issue Outputs (Connected to Phase 2 Top)
    // --------------------------------------------------------
    
    // ALU Issue Port
    output wire                  o_alu_issue_valid,
    output wire [PREG_WIDTH-1:0] o_alu_issue_ps1,
    output wire [PREG_WIDTH-1:0] o_alu_issue_ps2,
    output wire [PREG_WIDTH-1:0] o_alu_issue_pd,
    output wire [ROB_WIDTH-1:0]  o_alu_issue_rob_tag,
    output wire [3:0]            o_alu_issue_opcode,

    // Branch Issue Port
    output wire                  o_br_issue_valid,
    output wire [PREG_WIDTH-1:0] o_br_issue_ps1,
    output wire [PREG_WIDTH-1:0] o_br_issue_ps2,
    output wire [PREG_WIDTH-1:0] o_br_issue_pd,
    output wire [ROB_WIDTH-1:0]  o_br_issue_rob_tag,
    output wire [3:0]            o_br_issue_opcode,
    output wire [31:0]           o_br_issue_pc,
    output wire [31:0]           o_br_issue_imm,

    // LSU Issue Port
    output wire                  o_lsu_issue_valid,
    output wire [PREG_WIDTH-1:0] o_lsu_issue_ps1,
    output wire [PREG_WIDTH-1:0] o_lsu_issue_ps2,
    output wire [PREG_WIDTH-1:0] o_lsu_issue_pd,
    output wire [ROB_WIDTH-1:0]  o_lsu_issue_rob_tag,
    output wire [3:0]            o_lsu_issue_opcode,
    output wire [31:0]           o_lsu_issue_imm,
    
    // --------------------------------------------------------
    // Commit / Global Outputs
    // --------------------------------------------------------
    output wire                  o_commit_valid,
    output wire                  o_commit_mispredict,
    output wire                  o_commit_is_branch,
    output wire [31:0]           o_commit_pc,
    output wire [PREG_WIDTH-1:0] o_commit_old_pd,
    output wire                  o_commit_reg_write,
    output wire                  o_rollback
);

    // ========================================================
    // 1. Pipeline Buffer (Between Rename and Dispatch)
    // ========================================================
    reg        buff_valid;
    reg [PREG_WIDTH-1:0] b_ps1, b_ps2, b_pd, b_old_pd;
    reg [ROB_WIDTH-1:0]  b_rob_tag;
    reg [3:0]            b_alu_op;
    reg [1:0]            b_fu_type;
    reg [31:0]           b_imm, b_pc;
    reg                  b_reg_write, b_is_branch;
    reg [4:0]            b_rd;

    // Flow Control Wires
    wire rob_ready;
    wire alu_rs_full; 
    wire br_rs_full;
    wire lsu_rs_full;
    reg  rs_target_full;
    wire buff_stall;
    wire do_dispatch;

    // Dispatch Enables
    wire dispatch_alu;
    wire dispatch_br;
    wire dispatch_lsu;

    // Scoreboard (Track Ready Bits)
    reg [NUM_PREGS-1:0] preg_ready_bit;
    wire ps1_is_ready, ps2_is_ready;

    assign o_rename_ready = !buff_valid || !buff_stall;

    always @(posedge clk) begin
        if (rst || o_rollback) begin
            buff_valid <= 0;
        end
        else if (o_rename_ready) begin
            buff_valid <= i_rename_valid;
            if (i_rename_valid) begin
                b_ps1       <= i_ps1;
                b_ps2       <= i_ps2;
                b_pd        <= i_pd;
                b_old_pd    <= i_old_pd;
                b_rob_tag   <= i_rob_tag;
                b_alu_op    <= i_alu_op;
                b_fu_type   <= i_fu_type;
                b_imm       <= i_imm;
                b_pc        <= i_pc;
                b_reg_write <= i_reg_write;
                b_is_branch <= i_is_branch;
                b_rd        <= i_rd;
            end
        end
    end

    // ========================================================
    // 2. Scoreboard (Ready Bit Table)
    // ========================================================
    always @(posedge clk) begin
        if (rst || o_rollback) begin
            preg_ready_bit <= {NUM_PREGS{1'b1}}; // All ready on reset/flush
        end else begin
            // Clear ready bit for destination on dispatch
            if (do_dispatch && b_reg_write && (b_pd != 0))
                preg_ready_bit[b_pd] <= 1'b0;
            
            // Set ready bit when CDB broadcasts
            if (i_cdb_valid && (i_cdb_preg_tag != 0))
                preg_ready_bit[i_cdb_preg_tag] <= 1'b1;
        end
    end

    // Check if sources are ready
    // Note: p0 is always ready.
    assign ps1_is_ready = (b_ps1 == 0) ? 1'b1 : preg_ready_bit[b_ps1];
    assign ps2_is_ready = (b_ps2 == 0) ? 1'b1 : preg_ready_bit[b_ps2];

    // ========================================================
    // 3. Routing Logic (Dispatch Logic)
    // ========================================================
    
    // Select which RS 'Full' signal to listen to based on FU Type
    always @(*) begin
        rs_target_full = 1'b1; // Default to full (block if unknown type)
        case (b_fu_type)
            `FU_ALU: rs_target_full = alu_rs_full;
            `FU_BR:  rs_target_full = br_rs_full;
            `FU_LSU: rs_target_full = lsu_rs_full;
            // `FU_MUL, etc. can be added here
            default: rs_target_full = 0; // If type is invalid, don't stall? Or stall?
        endcase
    end

    assign buff_stall   = rs_target_full || !rob_ready;
    assign do_dispatch  = buff_valid && !buff_stall;
    
    // Dispatch Signals per Unit
    assign dispatch_alu = do_dispatch && (b_fu_type == `FU_ALU);
    assign dispatch_br  = do_dispatch && (b_fu_type == `FU_BR);
    assign dispatch_lsu = do_dispatch && (b_fu_type == `FU_LSU);

    assign o_rollback = o_commit_mispredict;

    // ========================================================
    // 4. Submodule Instantiations
    // ========================================================

    // Reorder Buffer
    reorder_buffer #(
        .ROB_SIZE(ROB_SIZE),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_rob (
        .clk(clk), .rst(rst),
        .i_alloc_req(do_dispatch),
        .o_ready(rob_ready),
        .i_pd(b_pd), .i_old_pd(b_old_pd), .i_rd(b_rd),
        .i_is_branch(b_is_branch), .i_pc(b_pc),
        
        .i_complete_valid(i_cdb_valid),
        .i_complete_tag(i_cdb_rob_tag),
        .i_complete_mispredict(i_cdb_mispredict),
        
        .o_commit_valid(o_commit_valid),
        .o_commit_is_branch(o_commit_is_branch),
        .o_commit_mispredict(o_commit_mispredict),
        .o_commit_pc(o_commit_pc),
        .o_commit_old_pd(o_commit_old_pd),
        .o_commit_reg_write(o_commit_reg_write)
    );

    // ALU Reservation Station
    rs_alu #(
        .RS_SIZE(RS_SIZE),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_rs_alu (
        .clk(clk), .rst(rst), .i_rollback(o_rollback),
        .i_dispatch_valid(dispatch_alu),
        .o_full(alu_rs_full),
        .i_alu_op(b_alu_op),
        .i_rob_tag(b_rob_tag),
        .i_ps1(b_ps1), .i_ps2(b_ps2), .i_pd(b_pd),
        .i_ps1_ready(ps1_is_ready), .i_ps2_ready(ps2_is_ready),
        .i_cdb_valid(i_cdb_valid),
        .i_cdb_tag(i_cdb_preg_tag),
        
        .o_issue_valid(o_alu_issue_valid),
        .o_issue_ps1(o_alu_issue_ps1),
        .o_issue_ps2(o_alu_issue_ps2),
        .o_issue_pd(o_alu_issue_pd),
        .o_issue_rob_tag(o_alu_issue_rob_tag),
        .o_issue_opcode(o_alu_issue_opcode)
    );

    // Branch Reservation Station
    rs_branch #(
        .RS_SIZE(RS_SIZE),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_rs_branch (
        .clk(clk), .rst(rst), .i_rollback(o_rollback),
        .i_dispatch_valid(dispatch_br),
        .o_full(br_rs_full),
        .i_alu_op(b_alu_op),
        .i_rob_tag(b_rob_tag),
        .i_ps1(b_ps1), .i_ps2(b_ps2), .i_pd(b_pd),
        .i_pc(b_pc), .i_imm(b_imm),
        .i_ps1_ready(ps1_is_ready), .i_ps2_ready(ps2_is_ready),
        .i_cdb_valid(i_cdb_valid),
        .i_cdb_tag(i_cdb_preg_tag),
        
        .o_issue_valid(o_br_issue_valid),
        .o_issue_ps1(o_br_issue_ps1),
        .o_issue_ps2(o_br_issue_ps2),
        .o_issue_pd(o_br_issue_pd),
        .o_issue_rob_tag(o_br_issue_rob_tag),
        .o_issue_opcode(o_br_issue_opcode),
        .o_issue_pc(o_br_issue_pc),
        .o_issue_imm(o_br_issue_imm)
    );

    // LSU Reservation Station
    rs_lsu #(
        .RS_SIZE(RS_SIZE),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_rs_lsu (
        .clk(clk), .rst(rst), .i_rollback(o_rollback),
        .i_dispatch_valid(dispatch_lsu),
        .o_full(lsu_rs_full),
        .i_alu_op(b_alu_op),
        .i_rob_tag(b_rob_tag),
        .i_ps1(b_ps1), .i_ps2(b_ps2), .i_pd(b_pd),
        .i_imm(b_imm),
        .i_ps1_ready(ps1_is_ready), .i_ps2_ready(ps2_is_ready),
        .i_cdb_valid(i_cdb_valid),
        .i_cdb_tag(i_cdb_preg_tag),
        
        .o_issue_valid(o_lsu_issue_valid),
        .o_issue_ps1(o_lsu_issue_ps1),
        .o_issue_ps2(o_lsu_issue_ps2),
        .o_issue_pd(o_lsu_issue_pd),
        .o_issue_rob_tag(o_lsu_issue_rob_tag),
        .o_issue_opcode(o_lsu_issue_opcode),
        .o_issue_imm(o_lsu_issue_imm)
    );

endmodule