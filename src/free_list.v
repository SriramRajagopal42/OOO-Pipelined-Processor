`timescale 1ns / 1ps

module free_list #(
    parameter integer PREG_WIDTH = 7,
    parameter integer NUM_PREGS  = 128
) (
    input  wire clk,
    input  wire rst,

    // Rename/Dispatch Interface
    input  wire                  i_dispatch_req, 
    output wire                  o_ready,
    output wire [PREG_WIDTH-1:0] o_new_preg,

    // Commit Interface
    input  wire                  i_commit_en,

    // Speculation
    input  wire                  i_branch_valid,
    input  wire                  i_rollback
);

    // Internal State
    reg [PREG_WIDTH-1:0] head_ptr;
    reg [PREG_WIDTH-1:0] recovery_head_ptr;

    // Using clog2 for width calculation
    // Note: $clog2 is standard in Verilog-2005. 
    reg [$clog2(NUM_PREGS):0] num_free_count;
    reg [$clog2(NUM_PREGS):0] recovery_free_count;

    assign o_new_preg = head_ptr;
    assign o_ready = (num_free_count > 0);

    always @(posedge clk) begin
        if (rst) begin
            // Start allocating from P32 (P0-P31 used by arch regs)
            head_ptr            <= 32;
            num_free_count      <= NUM_PREGS - 32;
            
            recovery_head_ptr   <= 32;
            recovery_free_count <= NUM_PREGS - 32;
        end
        else if (i_rollback) begin
            head_ptr       <= recovery_head_ptr;
            num_free_count <= recovery_free_count;
        end
        else begin
            // 1. Checkpointing
            if (i_branch_valid && i_dispatch_req) begin
                recovery_head_ptr   <= head_ptr + 1; 
                recovery_free_count <= num_free_count - 1;
            end
            else if (i_branch_valid) begin
                recovery_head_ptr   <= head_ptr;
                recovery_free_count <= num_free_count;
            end

            // 2. Allocation
            if (i_dispatch_req && o_ready) begin
                head_ptr       <= head_ptr + 1;
                num_free_count <= num_free_count - 1;
            end

            // 3. De-allocation (Commit)
            if (i_commit_en) begin
                if (num_free_count < NUM_PREGS) begin
                    num_free_count <= num_free_count + 1;
                end
            end
            
            // Simultaneous Alloc + Commit correction
            if (i_dispatch_req && o_ready && i_commit_en) begin
                num_free_count <= num_free_count;
            end
        end
    end

endmodule