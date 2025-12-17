`timescale 1ns / 1ps

module rob_tag_tracker #(
    parameter integer ROB_SIZE  = 16,
    parameter integer ROB_WIDTH = 4
) (
    input  wire clk,
    input  wire rst,
    input  wire i_valid, 
    input  wire i_ready,
    output wire [ROB_WIDTH-1:0] o_rob_tag,
    input  wire i_branch_valid,
    input  wire i_rollback
);

    reg [ROB_WIDTH-1:0] current_tag;
    reg [ROB_WIDTH-1:0] checkpoint_tag;

    assign o_rob_tag = current_tag;

    always @(posedge clk) begin
        if (rst) begin
            current_tag    <= 0;
            checkpoint_tag <= 0;
        end
        else if (i_rollback) begin
            current_tag <= checkpoint_tag;
        end
        else begin
            if (i_valid && i_ready && i_branch_valid) begin
                checkpoint_tag <= current_tag + 1;
            end
            if (i_valid && i_ready) begin
                current_tag <= current_tag + 1;
            end
        end
    end

endmodule