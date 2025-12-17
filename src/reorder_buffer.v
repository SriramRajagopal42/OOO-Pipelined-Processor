`timescale 1ns / 1ps

module reorder_buffer #(
    parameter integer ROB_SIZE   = 16,
    parameter integer ROB_WIDTH  = 4,
    parameter integer PREG_WIDTH = 7,
    parameter integer LREG_WIDTH = 5
) (
    input  wire clk,
    input  wire rst,

    // Dispatch
    input  wire        i_alloc_req,
    output wire        o_ready,
    output wire [ROB_WIDTH-1:0] o_rob_tail_idx,

    input  wire [PREG_WIDTH-1:0] i_pd,
    input  wire [PREG_WIDTH-1:0] i_old_pd,
    input  wire [LREG_WIDTH-1:0] i_rd,
    input  wire                  i_is_branch,
    input  wire [31:0]           i_pc,

    // Complete
    input  wire                  i_complete_valid,
    input  wire [ROB_WIDTH-1:0]  i_complete_tag,
    input  wire                  i_complete_mispredict,

    // Commit
    output wire                  o_commit_valid,
    output wire                  o_commit_is_branch,
    output wire                  o_commit_mispredict,
    output wire [31:0]           o_commit_pc,
    output wire [PREG_WIDTH-1:0] o_commit_old_pd,
    output wire                  o_commit_reg_write
);

    // Arrays (Unpacked for Verilog)
    reg                  entry_valid [0:ROB_SIZE-1];
    reg                  entry_done [0:ROB_SIZE-1];
    reg                  entry_mispredicted [0:ROB_SIZE-1];
    reg                  entry_is_branch [0:ROB_SIZE-1];
    reg [PREG_WIDTH-1:0] entry_pd [0:ROB_SIZE-1];
    reg [PREG_WIDTH-1:0] entry_old_pd [0:ROB_SIZE-1];
    reg [LREG_WIDTH-1:0] entry_rd [0:ROB_SIZE-1];
    reg [31:0]           entry_pc [0:ROB_SIZE-1];

    reg [ROB_WIDTH-1:0] head_ptr;
    reg [ROB_WIDTH-1:0] tail_ptr;
    reg [$clog2(ROB_SIZE):0] count;
    
    integer i;

    // Status
    assign o_ready = (count < ROB_SIZE);
    assign o_rob_tail_idx = tail_ptr;

    // Head Logic
    wire head_can_commit;
    assign head_can_commit = entry_valid[head_ptr] && entry_done[head_ptr];

    assign o_commit_valid      = head_can_commit;
    assign o_commit_mispredict = head_can_commit && entry_mispredicted[head_ptr];
    assign o_commit_is_branch  = entry_is_branch[head_ptr];
    assign o_commit_pc         = entry_pc[head_ptr];
    assign o_commit_old_pd     = entry_old_pd[head_ptr];
    assign o_commit_reg_write  = head_can_commit && !o_commit_mispredict;

    always @(posedge clk) begin
        if (rst) begin
            head_ptr <= 0;
            tail_ptr <= 0;
            count    <= 0;
            // Clear valid bits
            for(i=0; i<ROB_SIZE; i=i+1) begin
                entry_valid[i] <= 0;
                entry_done[i]  <= 0;
            end
        end 
        else if (o_commit_mispredict) begin
            // FLUSH
            head_ptr    <= 0;
            tail_ptr    <= 0;
            count       <= 0;
            for(i=0; i<ROB_SIZE; i=i+1) begin
                entry_valid[i] <= 0;
                entry_done[i]  <= 0;
            end
        end
        else begin
            // 1. DISPATCH
            if (i_alloc_req && o_ready) begin
                entry_valid[tail_ptr]        <= 1'b1;
                entry_done[tail_ptr]         <= 1'b0;
                entry_mispredicted[tail_ptr] <= 1'b0;
                entry_pd[tail_ptr]           <= i_pd;
                entry_old_pd[tail_ptr]       <= i_old_pd;
                entry_rd[tail_ptr]           <= i_rd;
                entry_is_branch[tail_ptr]    <= i_is_branch;
                entry_pc[tail_ptr]           <= i_pc;
                tail_ptr <= tail_ptr + 1;
            end

            // 2. COMPLETE
            if (i_complete_valid) begin
                entry_done[i_complete_tag]         <= 1'b1;
                entry_mispredicted[i_complete_tag] <= i_complete_mispredict;
            end

            // 3. COMMIT
            if (head_can_commit) begin
                entry_valid[head_ptr] <= 1'b0;
                head_ptr <= head_ptr + 1;
            end

            // 4. COUNT
            if ((i_alloc_req && o_ready) && !head_can_commit)
                count <= count + 1;
            else if (!(i_alloc_req && o_ready) && head_can_commit)
                count <= count - 1;
            // else same
        end
    end

endmodule