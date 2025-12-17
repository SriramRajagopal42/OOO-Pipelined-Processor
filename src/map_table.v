`timescale 1ns / 1ps

module map_table #(
    parameter integer LREG_WIDTH = 5,   // 32 Logical Registers
    parameter integer PREG_WIDTH = 7,   // 128 Physical Registers
    parameter integer NUM_LREGS  = 32
) (
    input  wire clk,
    input  wire rst,

    // Decode Interface
    input  wire [LREG_WIDTH-1:0] i_rs1,
    input  wire [LREG_WIDTH-1:0] i_rs2,
    input  wire [LREG_WIDTH-1:0] i_rd,
    input  wire                  i_reg_write,
    input  wire                  i_valid,

    // Free List Interface
    input  wire [PREG_WIDTH-1:0] i_new_preg,

    // Dispatch Interface
    output reg  [PREG_WIDTH-1:0] o_ps1,
    output reg  [PREG_WIDTH-1:0] o_ps2,
    output wire [PREG_WIDTH-1:0] o_pd,
    output reg  [PREG_WIDTH-1:0] o_old_pd,

    // Speculation
    input  wire                  i_branch_valid, 
    input  wire                  i_rollback
);

    // Memory Arrays
    reg [PREG_WIDTH-1:0] rat [0:NUM_LREGS-1];
    reg [PREG_WIDTH-1:0] rat_checkpoint [0:NUM_LREGS-1];

    integer i;

    // Combinational Read Logic
    always @(*) begin
        // Source 1
        if (i_rs1 == 0) o_ps1 = {PREG_WIDTH{1'b0}};
        else            o_ps1 = rat[i_rs1];

        // Source 2
        if (i_rs2 == 0) o_ps2 = {PREG_WIDTH{1'b0}};
        else            o_ps2 = rat[i_rs2];

        // Old Destination
        if (i_rd == 0)  o_old_pd = {PREG_WIDTH{1'b0}};
        else            o_old_pd = rat[i_rd];
    end

    // Passthrough
    assign o_pd = i_new_preg;

    // Sequential Logic
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < NUM_LREGS; i = i + 1) begin
                rat[i] <= 0; 
                rat_checkpoint[i] <= 0;
            end
        end 
        else if (i_rollback) begin
            // Restore from checkpoint
            for (i = 0; i < NUM_LREGS; i = i + 1) begin
                rat[i] <= rat_checkpoint[i];
            end
        end
        else begin
            // 1. Checkpoint Creation
            if (i_valid && i_branch_valid) begin
                for (i = 0; i < NUM_LREGS; i = i + 1) begin
                    rat_checkpoint[i] <= rat[i];
                end
            end

            // 2. RAT Update
            if (i_valid && i_reg_write && (i_rd != 0)) begin
                rat[i_rd] <= i_new_preg;
            end
        end
    end

endmodule