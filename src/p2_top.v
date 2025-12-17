`timescale 1ns / 1ps
`include "defines.vh"

module phase2_top #(
    parameter integer DATA_WIDTH = 32,
    parameter integer PREG_WIDTH = 7,
    parameter integer ROB_WIDTH  = 4,
    parameter integer RS_SIZE    = 8,
    parameter integer LREG_WIDTH = 5
) (
    input  wire clk,
    input  wire rst,

    // =============================================================
    // 1. INPUTS FROM PHASE 1 (Decode Stage)
    // =============================================================
    input  wire        i_decode_valid,
    output wire        o_decode_ready,

    input  wire [LREG_WIDTH-1:0] i_rs1,
    input  wire [LREG_WIDTH-1:0] i_rs2,
    input  wire [LREG_WIDTH-1:0] i_rd,
    input  wire [31:0]           i_imm,
    input  wire [31:0]           i_pc,
    input  wire [3:0]            i_alu_op,
    input  wire [1:0]            i_fu_type,
    input  wire                  i_reg_write,
    input  wire                  i_mem_write, 
    
    // =============================================================
    // 2. INPUTS FROM PHASE 3 (Execution / CDB)
    // =============================================================
    input  wire                  i_cdb_valid,
    input  wire [ROB_WIDTH-1:0]  i_cdb_rob_tag,
    input  wire [PREG_WIDTH-1:0] i_cdb_preg_tag,
    input  wire                  i_cdb_mispredict,
    
    // Writeback Data (To write into PRF - Driven by Testbench for now)
    input  wire                  i_wb_wen,
    input  wire [PREG_WIDTH-1:0] i_wb_waddr,
    input  wire [DATA_WIDTH-1:0] i_wb_wdata,

    // =============================================================
    // 3. OUTPUTS TO PHASE 3 (Execution / Issue)
    // =============================================================
    
    // ALU Issue Port
    output wire                  o_alu_issue_valid,
    output wire [3:0]            o_alu_issue_opcode,
    output wire [DATA_WIDTH-1:0] o_alu_rs1_data,
    output wire [DATA_WIDTH-1:0] o_alu_rs2_data,
    output wire [PREG_WIDTH-1:0] o_alu_pd,
    output wire [ROB_WIDTH-1:0]  o_alu_rob_tag,

    // Branch Issue Port
    output wire                  o_br_issue_valid,
    output wire [3:0]            o_br_issue_opcode,
    output wire [DATA_WIDTH-1:0] o_br_rs1_data,
    output wire [DATA_WIDTH-1:0] o_br_rs2_data,
    output wire [PREG_WIDTH-1:0] o_br_pd,
    output wire [ROB_WIDTH-1:0]  o_br_rob_tag,
    output wire [31:0]           o_br_pc,
    output wire [31:0]           o_br_imm,

    // LSU Issue Port
    output wire                  o_lsu_issue_valid,
    output wire [3:0]            o_lsu_issue_opcode,
    output wire [DATA_WIDTH-1:0] o_lsu_rs1_data,
    output wire [DATA_WIDTH-1:0] o_lsu_rs2_data,
    output wire [PREG_WIDTH-1:0] o_lsu_pd,
    output wire [ROB_WIDTH-1:0]  o_lsu_rob_tag,
    output wire [31:0]           o_lsu_imm,

    // =============================================================
    // 4. GLOBAL CONTROL OUTPUTS
    // =============================================================
    output wire                  o_flush_pipeline,
    output wire [31:0]           o_commit_pc
);

    // =============================================================
    // Internal Wires
    // =============================================================
    
    // Rename -> Dispatch Interface
    wire        rename_valid;
    wire        rename_ready; 
    
    wire [PREG_WIDTH-1:0] rn_ps1, rn_ps2, rn_pd, rn_old_pd;
    wire [ROB_WIDTH-1:0]  rn_rob_tag;
    
    // Global Rollback
    wire        rollback_en;
    assign o_flush_pipeline = rollback_en;

    // Derived Signals
    wire is_branch;
    assign is_branch = (i_fu_type == `FU_BR);

    // Issue Signals (Indices to read PRF)
    wire [PREG_WIDTH-1:0] alu_iss_ps1_idx, alu_iss_ps2_idx;
    wire [PREG_WIDTH-1:0] br_iss_ps1_idx, br_iss_ps2_idx;
    wire [PREG_WIDTH-1:0] lsu_iss_ps1_idx, lsu_iss_ps2_idx;

    // Feedback from Dispatch/ROB to Rename
    wire commit_reg_write; 

    // =============================================================
    // INSTANCE 1: RENAME STAGE
    // =============================================================
    rename #(
        .LREG_WIDTH(LREG_WIDTH),
        .PREG_WIDTH(PREG_WIDTH),
        .ROB_WIDTH (ROB_WIDTH)
    ) u_rename (
        .clk            (clk),
        .rst            (rst),

        // Decode Interface
        .i_valid        (i_decode_valid),
        .o_ready        (o_decode_ready),
        .i_rs1          (i_rs1),
        .i_rs2          (i_rs2),
        .i_rd           (i_rd),
        .i_reg_write    (i_reg_write),
        .i_branch_valid (is_branch),

        // Dispatch Interface
        .i_dispatch_ready(rename_ready),
        .o_valid         (rename_valid),
        .o_ps1           (rn_ps1),
        .o_ps2           (rn_ps2),
        .o_pd            (rn_pd),
        .o_old_pd        (rn_old_pd),
        .o_rob_tag       (rn_rob_tag),

        // Global Control
        .i_commit_en    (commit_reg_write), // Fixed connection
        .i_rollback     (rollback_en)
    );

    // =============================================================
    // INSTANCE 2: DISPATCH STAGE (ROB + RS)
    // =============================================================
    dispatch #(
        .ROB_SIZE(1 << ROB_WIDTH),
        .RS_SIZE(RS_SIZE),
        .ROB_WIDTH(ROB_WIDTH),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_dispatch (
        .clk              (clk),
        .rst              (rst),

        // Rename Interface
        .i_rename_valid   (rename_valid),
        .o_rename_ready   (rename_ready),
        .i_ps1            (rn_ps1),
        .i_ps2            (rn_ps2),
        .i_pd             (rn_pd),
        .i_old_pd         (rn_old_pd),
        .i_rob_tag        (rn_rob_tag),
        .i_alu_op         (i_alu_op),
        .i_fu_type        (i_fu_type),
        .i_imm            (i_imm),
        .i_pc             (i_pc),
        .i_reg_write      (i_reg_write),
        .i_is_branch      (is_branch),
        .i_rd             (i_rd),

        // CDB / Writeback Interface
        .i_cdb_valid      (i_cdb_valid),
        .i_cdb_rob_tag    (i_cdb_rob_tag),
        .i_cdb_preg_tag   (i_cdb_preg_tag),
        .i_cdb_mispredict (i_cdb_mispredict),

        // Issue Outputs (Addresses to PRF)
        .o_alu_issue_valid   (o_alu_issue_valid),
        .o_alu_issue_ps1     (alu_iss_ps1_idx),
        .o_alu_issue_ps2     (alu_iss_ps2_idx),
        .o_alu_issue_pd      (o_alu_pd),
        .o_alu_issue_rob_tag (o_alu_rob_tag),
        .o_alu_issue_opcode  (o_alu_issue_opcode),
        
        .o_br_issue_valid    (o_br_issue_valid),
        .o_br_issue_ps1      (br_iss_ps1_idx),
        .o_br_issue_ps2      (br_iss_ps2_idx),
        .o_br_issue_pd       (o_br_pd),
        .o_br_issue_rob_tag  (o_br_rob_tag),
        .o_br_issue_opcode   (o_br_issue_opcode),
        .o_br_issue_pc       (o_br_pc),
        .o_br_issue_imm      (o_br_imm),

        .o_lsu_issue_valid   (o_lsu_issue_valid),
        .o_lsu_issue_ps1     (lsu_iss_ps1_idx),
        .o_lsu_issue_ps2     (lsu_iss_ps2_idx),
        .o_lsu_issue_pd      (o_lsu_pd),
        .o_lsu_issue_rob_tag (o_lsu_rob_tag),
        .o_lsu_issue_opcode  (o_lsu_issue_opcode),
        .o_lsu_issue_imm     (o_lsu_imm),

        // Commit / Rollback
        .o_commit_valid      (), 
        .o_commit_mispredict (), // Internal to dispatch rollback logic
        .o_commit_is_branch  (),
        .o_commit_pc         (o_commit_pc),
        .o_commit_old_pd     (), 
        .o_commit_reg_write  (commit_reg_write),
        .o_rollback          (rollback_en)
    );

    // =============================================================
    // INSTANCE 3: PHYSICAL REGISTER FILE
    // =============================================================
    physical_regfile #(
        .DATA_WIDTH(DATA_WIDTH),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_prf (
        .clk            (clk),
        .rst            (rst),

        // Read Ports
        .i_alu_rs1_addr (alu_iss_ps1_idx),
        .i_alu_rs2_addr (alu_iss_ps2_idx),
        .o_alu_rs1_data (o_alu_rs1_data),
        .o_alu_rs2_data (o_alu_rs2_data),

        .i_br_rs1_addr  (br_iss_ps1_idx),
        .i_br_rs2_addr  (br_iss_ps2_idx),
        .o_br_rs1_data  (o_br_rs1_data),
        .o_br_rs2_data  (o_br_rs2_data),

        .i_lsu_rs1_addr (lsu_iss_ps1_idx),
        .i_lsu_rs2_addr (lsu_iss_ps2_idx),
        .o_lsu_rs1_data (o_lsu_rs1_data),
        .o_lsu_rs2_data (o_lsu_rs2_data),

        // Write Ports (Mapped to Testbench Input for now)
        .i_alu_wen      (i_wb_wen),
        .i_alu_waddr    (i_wb_waddr),
        .i_alu_wdata    (i_wb_wdata),

        .i_br_wen       (1'b0),
        .i_br_waddr     (7'b0),
        .i_br_wdata     (32'b0),

        .i_lsu_wen      (1'b0),
        .i_lsu_waddr    (7'b0),
        .i_lsu_wdata    (32'b0)
    );

endmodule