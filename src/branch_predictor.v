`include "defines.vh"

// ============================================================
// Branch Predictor Module
// ============================================================
// - 8-entry fully associative BTB (Branch Target Buffer)
// - 2-bit BHT (Branch History Table) per entry - bimodal predictor
// - Lookup at fetch stage
// - Update at commit/resolution stage
// ============================================================

module branch_predictor (
    input                       clk,
    input                       rst,
    
    // ============================================================
    // Lookup Interface (from Fetch stage)
    // ============================================================
    input      [31:0]           lookup_pc,          // PC to look up
    output reg                  pred_valid,         // BTB hit - we have a prediction
    output reg                  pred_taken,         // Predicted taken/not-taken
    output reg [31:0]           pred_target,        // Predicted target address
    
    // ============================================================
    // Update Interface (from Execute/Commit stage)
    // ============================================================
    input                       update_valid,       // Update BTB
    input      [31:0]           update_pc,          // Branch PC
    input      [31:0]           update_target,      // Actual target address
    input                       update_taken,       // Was branch actually taken?
    input                       update_is_branch    // Is this a branch instruction?
);

    // ============================================================
    // BTB Parameters
    // ============================================================
    localparam BTB_SIZE = 8;
    localparam BTB_IDX_WIDTH = 3;  // log2(8) = 3
    
    // 2-bit saturating counter states
    localparam [1:0] STRONGLY_NOT_TAKEN = 2'b00;
    localparam [1:0] WEAKLY_NOT_TAKEN   = 2'b01;
    localparam [1:0] WEAKLY_TAKEN       = 2'b10;
    localparam [1:0] STRONGLY_TAKEN     = 2'b11;
    
    // ============================================================
    // BTB Storage (Fully Associative)
    // ============================================================
    reg                 btb_valid  [0:BTB_SIZE-1];   // Entry valid
    reg [31:0]          btb_tag    [0:BTB_SIZE-1];   // PC tag
    reg [31:0]          btb_target [0:BTB_SIZE-1];   // Target address
    reg [1:0]           btb_bht    [0:BTB_SIZE-1];   // 2-bit BHT counter
    
    // Replacement pointer (simple round-robin for fully associative)
    reg [BTB_IDX_WIDTH-1:0] replace_ptr;
    
    // ============================================================
    // Lookup Logic (Combinational)
    // ============================================================
    reg [BTB_IDX_WIDTH-1:0] hit_idx;
    reg                     btb_hit;
    
    integer i;
    
    always @(*) begin
        btb_hit = 1'b0;
        hit_idx = {BTB_IDX_WIDTH{1'b0}};
        pred_valid = 1'b0;
        pred_taken = 1'b0;
        pred_target = 32'h0;
        
        // Fully associative lookup - check all entries
        for (i = 0; i < BTB_SIZE; i = i + 1) begin
            if (btb_valid[i] && (btb_tag[i] == lookup_pc)) begin
                btb_hit = 1'b1;
                hit_idx = i[BTB_IDX_WIDTH-1:0];
            end
        end
        
        if (btb_hit) begin
            pred_valid = 1'b1;
            pred_target = btb_target[hit_idx];
            // Predict taken if BHT counter >= 2 (WEAKLY_TAKEN or STRONGLY_TAKEN)
            pred_taken = btb_bht[hit_idx][1];  // MSB indicates taken
        end
    end
    
    // ============================================================
    // Update Logic (Sequential)
    // ============================================================
    
    // Find if update PC exists in BTB
    reg                     update_hit;
    reg [BTB_IDX_WIDTH-1:0] update_idx;
    
    always @(*) begin
        update_hit = 1'b0;
        update_idx = {BTB_IDX_WIDTH{1'b0}};
        
        for (i = 0; i < BTB_SIZE; i = i + 1) begin
            if (btb_valid[i] && (btb_tag[i] == update_pc)) begin
                update_hit = 1'b1;
                update_idx = i[BTB_IDX_WIDTH-1:0];
            end
        end
    end
    
    // 2-bit saturating counter update function
    function [1:0] update_bht;
        input [1:0] current;
        input       taken;
        begin
            if (taken) begin
                // Increment (saturate at 11)
                case (current)
                    STRONGLY_NOT_TAKEN: update_bht = WEAKLY_NOT_TAKEN;
                    WEAKLY_NOT_TAKEN:   update_bht = WEAKLY_TAKEN;
                    WEAKLY_TAKEN:       update_bht = STRONGLY_TAKEN;
                    STRONGLY_TAKEN:     update_bht = STRONGLY_TAKEN;
                endcase
            end else begin
                // Decrement (saturate at 00)
                case (current)
                    STRONGLY_NOT_TAKEN: update_bht = STRONGLY_NOT_TAKEN;
                    WEAKLY_NOT_TAKEN:   update_bht = STRONGLY_NOT_TAKEN;
                    WEAKLY_TAKEN:       update_bht = WEAKLY_NOT_TAKEN;
                    STRONGLY_TAKEN:     update_bht = WEAKLY_TAKEN;
                endcase
            end
        end
    endfunction
    
    // Main update logic
    integer j;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // Initialize all BTB entries as invalid
            for (j = 0; j < BTB_SIZE; j = j + 1) begin
                btb_valid[j]  <= 1'b0;
                btb_tag[j]    <= 32'h0;
                btb_target[j] <= 32'h0;
                btb_bht[j]    <= WEAKLY_NOT_TAKEN;  // Start weakly not-taken
            end
            replace_ptr <= {BTB_IDX_WIDTH{1'b0}};
        end else begin
            if (update_valid && update_is_branch) begin
                if (update_hit) begin
                    // Entry exists - update BHT and target
                    btb_bht[update_idx] <= update_bht(btb_bht[update_idx], update_taken);
                    btb_target[update_idx] <= update_target;
                end else if (update_taken) begin
                    // New entry - only allocate if branch was taken
                    // (No point caching not-taken branches with no target)
                    btb_valid[replace_ptr]  <= 1'b1;
                    btb_tag[replace_ptr]    <= update_pc;
                    btb_target[replace_ptr] <= update_target;
                    btb_bht[replace_ptr]    <= WEAKLY_TAKEN;  // Start weakly taken
                    
                    // Advance replacement pointer (round-robin)
                    replace_ptr <= (replace_ptr == BTB_SIZE-1) ? 
                                   {BTB_IDX_WIDTH{1'b0}} : replace_ptr + 1'b1;
                end
            end
        end
    end

endmodule

