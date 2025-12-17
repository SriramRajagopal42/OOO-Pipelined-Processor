`include "defines.vh"

module fetch #(
    parameter ICACHE_ADDR_WIDTH = 9
)(
    input                      clk,
    input                      rst,
    
    // Redirect interface (from branch unit / execute)
    input                      redirect_valid,
    input      [31:0]          redirect_pc,

    // Interface to i-cache
    output     [ICACHE_ADDR_WIDTH-1:0] icache_addr,  // word index
    input      [31:0]          icache_instr,

    // ============================================================
    // Branch Predictor Interface
    // ============================================================
    // Lookup (to predictor)
    output     [31:0]          bp_lookup_pc,
    // Prediction (from predictor)
    input                      bp_pred_valid,      // BTB hit
    input                      bp_pred_taken,      // Predicted taken
    input      [31:0]          bp_pred_target,     // Predicted target

    // ============================================================
    // Ready/valid output to next stage
    // ============================================================
    output reg                 out_valid,
    input                      out_ready,
    output reg [31:0]          out_pc,
    output reg [31:0]          out_instr,
    // Pass prediction info downstream for verification
    output reg                 out_pred_valid,     // Was there a BTB hit?
    output reg                 out_pred_taken      // What did we predict?
);

    // ------------------------------------------------------------
    // PC and request/response tracking
    // ------------------------------------------------------------
    reg [31:0] pc_r;                    // next PC to issue
    reg [31:0] issue_pc_r;              // PC paired with the in-flight icache read
    reg        pend;                    // 1 if a read was issued last cycle (data returns now)
    
    // Store prediction for the in-flight fetch
    reg        issue_pred_valid_r;
    reg        issue_pred_taken_r;

    // Registered i-cache address (word index)
    reg [ICACHE_ADDR_WIDTH-1:0] icache_addr_r;
    assign icache_addr = icache_addr_r;
    
    // Branch predictor lookup uses current PC
    assign bp_lookup_pc = pc_r;

    // Handshake
    wire fire = out_valid && out_ready;     // downstream consumed our packet
    
    // Next PC calculation with branch prediction
    // If BTB hits and predicts taken, use predicted target; else PC+4
    wire [31:0] next_pc = (bp_pred_valid && bp_pred_taken) ? bp_pred_target : (pc_r + 32'd4);

    // ------------------------------------------------------------
    // Sequencing rules:
    //  - Only advance PC when (out_valid && out_ready).
    //  - I-cache is synchronous: addr at cycle N -> data at N+1.
    //  - If stalled (out_valid && !out_ready), hold outputs.
    //  - If idle (no valid & no pending), kick off first read.
    // ------------------------------------------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc_r              <= 32'h0000_0000;
            issue_pc_r        <= 32'b0;
            icache_addr_r     <= {ICACHE_ADDR_WIDTH{1'b0}};
            out_valid         <= 1'b0;
            out_pc            <= 32'b0;
            out_instr         <= 32'b0;
            out_pred_valid    <= 1'b0;
            out_pred_taken    <= 1'b0;
            pend              <= 1'b0;
            issue_pred_valid_r <= 1'b0;
            issue_pred_taken_r <= 1'b0;
        end else begin
            // ====================================================
            // 1) Redirect (highest priority): kill old work & refetch
            // ====================================================
            if (redirect_valid) begin
                pc_r          <= redirect_pc;

                // squash any in-flight/visible instruction
                out_valid     <= 1'b0;
                pend          <= 1'b0;

                // immediately issue icache read for redirect_pc
                issue_pc_r    <= redirect_pc;
                icache_addr_r <= redirect_pc[ICACHE_ADDR_WIDTH+1:2];
                pend          <= 1'b1;
                
                // No prediction for redirect (we're recovering)
                issue_pred_valid_r <= 1'b0;
                issue_pred_taken_r <= 1'b0;
            end
            else begin
                // ====================================================
                // 2) Normal data return (if we have a pending read)
                // ====================================================
                if (pend && !out_valid) begin
                    out_pc         <= issue_pc_r;
                    out_instr      <= icache_instr;
                    out_valid      <= 1'b1;
                    out_pred_valid <= issue_pred_valid_r;
                    out_pred_taken <= issue_pred_taken_r;
                    pend           <= 1'b0;
                end

                // ====================================================
                // 3) If downstream consumed current packet, issue next
                // ====================================================
                if (fire) begin
                    // consume current packet
                    out_valid  <= 1'b0;

                    // Use branch-predicted next PC
                    pc_r       <= next_pc;

                    // issue next read immediately
                    issue_pc_r    <= next_pc;
                    icache_addr_r <= next_pc[ICACHE_ADDR_WIDTH+1:2];
                    pend          <= 1'b1;
                    
                    // Record prediction for this fetch
                    issue_pred_valid_r <= bp_pred_valid;
                    issue_pred_taken_r <= bp_pred_taken;
                end
                // ====================================================
                // 4) If totally idle, kick off first read
                // ====================================================
                else if (!out_valid && !pend) begin
                    issue_pc_r    <= pc_r;
                    icache_addr_r <= pc_r[ICACHE_ADDR_WIDTH+1:2];
                    pend          <= 1'b1;
                    
                    // Record prediction
                    issue_pred_valid_r <= bp_pred_valid;
                    issue_pred_taken_r <= bp_pred_taken;
                end
                // else: stall, hold everything
            end
        end
    end

endmodule
