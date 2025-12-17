`timescale 1ns / 1ps

module rename #(
    parameter integer LREG_WIDTH = 5,
    parameter integer PREG_WIDTH = 7,
    parameter integer ROB_WIDTH  = 4
) (
    input  wire clk,
    input  wire rst,

    // Decode Inputs
    input  wire        i_valid,
    output wire        o_ready,
    input  wire [LREG_WIDTH-1:0] i_rs1,
    input  wire [LREG_WIDTH-1:0] i_rs2,
    input  wire [LREG_WIDTH-1:0] i_rd,
    input  wire        i_reg_write,
    input  wire        i_branch_valid,

    // Dispatch Outputs
    input  wire        i_dispatch_ready,
    output wire        o_valid,
    output wire [PREG_WIDTH-1:0] o_ps1,
    output wire [PREG_WIDTH-1:0] o_ps2,
    output wire [PREG_WIDTH-1:0] o_pd,
    output wire [PREG_WIDTH-1:0] o_old_pd,
    output wire [ROB_WIDTH-1:0]  o_rob_tag,

    // Commit Inputs
    input  wire        i_commit_en,
    input  wire        i_rollback
);

    wire [PREG_WIDTH-1:0] fl_new_preg;
    wire                  fl_ready;
    wire                  needs_alloc;
    wire                  stall;
    wire                  transaction_en;

    assign needs_alloc = i_reg_write && (i_rd != 0);
    assign stall = (needs_alloc && !fl_ready) || !i_dispatch_ready;
    assign o_ready = !stall;
    assign o_valid = i_valid && !stall;
    assign transaction_en = i_valid && !stall;

    free_list #(
        .PREG_WIDTH(PREG_WIDTH)
    ) u_free_list (
        .clk            (clk),
        .rst            (rst),
        .i_dispatch_req (transaction_en && needs_alloc),
        .o_ready        (fl_ready),
        .o_new_preg     (fl_new_preg),
        .i_commit_en    (i_commit_en),
        .i_branch_valid (i_branch_valid),
        .i_rollback     (i_rollback)
    );

    map_table #(
        .LREG_WIDTH(LREG_WIDTH),
        .PREG_WIDTH(PREG_WIDTH)
    ) u_map_table (
        .clk            (clk),
        .rst            (rst),
        .i_rs1          (i_rs1),
        .i_rs2          (i_rs2),
        .i_rd           (i_rd),
        .i_reg_write    (i_reg_write),
        .i_valid        (transaction_en),
        .i_new_preg     (fl_new_preg),
        .o_ps1          (o_ps1),
        .o_ps2          (o_ps2),
        .o_pd           (o_pd),
        .o_old_pd       (o_old_pd),
        .i_branch_valid (i_branch_valid),
        .i_rollback     (i_rollback)
    );

    rob_tag_tracker #(
        .ROB_WIDTH(ROB_WIDTH)
    ) u_rob_tracker (
        .clk            (clk),
        .rst            (rst),
        .i_valid        (i_valid),
        .i_ready        (!stall),
        .o_rob_tag      (o_rob_tag),
        .i_branch_valid (i_branch_valid),
        .i_rollback     (i_rollback)
    );

endmodule