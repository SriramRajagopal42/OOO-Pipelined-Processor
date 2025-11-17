`include "defines.vh"

module rename #(
    parameter CTRL_WIDTH = 16
)(
    input                       clk,
    input                       rst,
    
    // Input from decode stage
    input                       in_valid,
    output                      in_ready,
    input      [`XLEN-1:0]      in_pc,
    input      [`XLEN-1:0]      in_instr,
    input      [`XLEN-1:0]      in_imm,
    input      [4:0]            in_rs1,        // architectural register
    input      [4:0]            in_rs2,        // architectural register
    input      [4:0]            in_rd,         // architectural register
    input      [CTRL_WIDTH-1:0] in_ctrl,
    
    // Output to dispatch stage
    output reg                  out_valid,
    input                       out_ready,
    output reg [`XLEN-1:0]      out_pc,
    output reg [`XLEN-1:0]      out_instr,
    output reg [`XLEN-1:0]      out_imm,
    output reg [`PHYS_REG_WIDTH-1:0] out_prs1,  // physical register
    output reg [`PHYS_REG_WIDTH-1:0] out_prs2,  // physical register
    output reg [`PHYS_REG_WIDTH-1:0] out_prd,   // physical register (destination)
    output reg [`PHYS_REG_WIDTH-1:0] out_old_prd, // old physical reg for rd (for recovery)
    output reg [4:0]            out_ard,        // architectural rd (for map table update at commit)
    output reg [`ROB_IDX_WIDTH-1:0] out_rob_tag,
    output reg [CTRL_WIDTH-1:0] out_ctrl,
    
    // Commit interface (from ROB)
    input                       commit_valid,
    input      [4:0]            commit_ard,     // architectural register to commit
    input      [`PHYS_REG_WIDTH-1:0] commit_prd, // physical register to commit
    input      [`PHYS_REG_WIDTH-1:0] commit_old_prd, // old physical register to free
    
    // Branch resolution / misspeculation recovery
    input                       branch_mispredict,
    input                       checkpoint_restore   // restore from checkpoint
);

    // ============================================================
    // Map Table: Architectural -> Physical Register Mapping
    // ============================================================
    
    // Current map table (speculative state)
    reg [`PHYS_REG_WIDTH-1:0] map_table [`NUM_ARCH_REGS-1:0];
    
    // Checkpointed map table (for recovery from misspeculation)
    reg [`PHYS_REG_WIDTH-1:0] map_table_checkpoint [`NUM_ARCH_REGS-1:0];
    
    // ============================================================
    // Free List: Track free physical registers
    // ============================================================
    
    // Circular buffer implementation: track range of free registers
    reg [`PHYS_REG_WIDTH-1:0] free_list_head;  // points to next free register to allocate
    reg [`PHYS_REG_WIDTH-1:0] free_list_tail;  // points to last free register
    reg [`PHYS_REG_WIDTH:0]   free_count;      // number of free registers (needs extra bit)
    
    // Checkpointed free list for recovery
    reg [`PHYS_REG_WIDTH-1:0] free_list_head_checkpoint;
    reg [`PHYS_REG_WIDTH-1:0] free_list_tail_checkpoint;
    reg [`PHYS_REG_WIDTH:0]   free_count_checkpoint;
    
    // ============================================================
    // ROB Tag Counter
    // ============================================================
    
    reg [`ROB_IDX_WIDTH-1:0] rob_tag_counter;
    reg [`ROB_IDX_WIDTH-1:0] rob_tag_counter_checkpoint;
    
    // ============================================================
    // Handshaking
    // ============================================================
    
    wire needs_preg = in_ctrl[`C_REGWRITE] && (in_rd != 5'd0); // x0 doesn't need physical reg
    wire has_free_preg = (free_count > 0);
    wire can_accept = has_free_preg || !needs_preg;
    
    assign in_ready = out_ready && can_accept;
    wire fire = in_valid && in_ready;
    
    // ============================================================
    // Register Mapping Logic
    // ============================================================
    
    wire [`PHYS_REG_WIDTH-1:0] prs1_mapped = map_table[in_rs1];
    wire [`PHYS_REG_WIDTH-1:0] prs2_mapped = map_table[in_rs2];
    wire [`PHYS_REG_WIDTH-1:0] old_prd_mapped = map_table[in_rd];
    
    // Allocate new physical register from free list
    wire [`PHYS_REG_WIDTH-1:0] new_prd = free_list_head;
    
    // ============================================================
    // Main Sequential Logic
    // ============================================================
    
    integer i;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // Reset map table: architectural reg i -> physical reg i
            for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                map_table[i] <= i[`PHYS_REG_WIDTH-1:0];
                map_table_checkpoint[i] <= i[`PHYS_REG_WIDTH-1:0];
            end
            
            // Initialize free list: registers 32-63 are free initially
            // (0-31 are mapped to architectural registers initially)
            free_list_head <= `NUM_ARCH_REGS;
            free_list_tail <= `NUM_PHYS_REGS - 1;
            free_count <= `NUM_PHYS_REGS - `NUM_ARCH_REGS;
            
            free_list_head_checkpoint <= `NUM_ARCH_REGS;
            free_list_tail_checkpoint <= `NUM_PHYS_REGS - 1;
            free_count_checkpoint <= `NUM_PHYS_REGS - `NUM_ARCH_REGS;
            
            // Reset ROB tag counter
            rob_tag_counter <= 0;
            rob_tag_counter_checkpoint <= 0;
            
            // Reset outputs
            out_valid <= 0;
            out_pc <= 0;
            out_instr <= 0;
            out_imm <= 0;
            out_prs1 <= 0;
            out_prs2 <= 0;
            out_prd <= 0;
            out_old_prd <= 0;
            out_ard <= 0;
            out_rob_tag <= 0;
            out_ctrl <= 0;
            
        end else begin
            // ------------------------------------------------------------
            // Misspeculation Recovery
            // ------------------------------------------------------------
            if (checkpoint_restore) begin
                // Restore map table from checkpoint
                for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                    map_table[i] <= map_table_checkpoint[i];
                end
                
                // Restore free list from checkpoint
                free_list_head <= free_list_head_checkpoint;
                free_list_tail <= free_list_tail_checkpoint;
                free_count <= free_count_checkpoint;
                
                // Restore ROB tag counter
                rob_tag_counter <= rob_tag_counter_checkpoint;
                
                // Invalidate output
                out_valid <= 0;
            end
            
            // ------------------------------------------------------------
            // Normal Operation: Rename + Allocate
            // ------------------------------------------------------------
            else if (fire) begin
                // Update output registers
                out_valid <= 1'b1;
                out_pc <= in_pc;
                out_instr <= in_instr;
                out_imm <= in_imm;
                out_ctrl <= in_ctrl;
                out_ard <= in_rd;
                out_rob_tag <= rob_tag_counter;
                
                // Map source registers
                out_prs1 <= prs1_mapped;
                out_prs2 <= prs2_mapped;
                
                // Handle destination register
                if (needs_preg) begin
                    // Allocate new physical register
                    out_prd <= new_prd;
                    out_old_prd <= old_prd_mapped;
                    
                    // Update map table (speculative)
                    map_table[in_rd] <= new_prd;
                    
                    // Update free list head
                    free_list_head <= (free_list_head + 1) % `NUM_PHYS_REGS;
                    free_count <= free_count - 1;
                end else begin
                    // No destination register (e.g., stores, branches)
                    out_prd <= 0;
                    out_old_prd <= old_prd_mapped;
                end
                
                // Increment ROB tag counter
                rob_tag_counter <= (rob_tag_counter + 1) % `ROB_SIZE;
                
            end else if (out_ready) begin
                // Output consumed, clear valid
                out_valid <= 1'b0;
            end
            
            // ------------------------------------------------------------
            // Commit: Update checkpointed map table and free old register
            // ------------------------------------------------------------
            if (commit_valid) begin
                // Update checkpointed map table
                if (commit_ard != 5'd0) begin  // x0 never updates
                    map_table_checkpoint[commit_ard] <= commit_prd;
                end
                
                // Free the old physical register (if not x0's mapping)
                if (commit_old_prd >= `NUM_ARCH_REGS) begin
                    // Add to tail of free list
                    free_list_tail <= (free_list_tail + 1) % `NUM_PHYS_REGS;
                    free_count <= free_count + 1;
                end
            end
            
            // ------------------------------------------------------------
            // Branch checkpoint (taken on branch instructions)
            // ------------------------------------------------------------
            if (fire && in_ctrl[`C_BRANCH]) begin
                // Create checkpoint of current map table state
                for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                    map_table_checkpoint[i] <= map_table[i];
                end
                
                // Checkpoint free list state
                free_list_head_checkpoint <= free_list_head;
                free_list_tail_checkpoint <= free_list_tail;
                free_count_checkpoint <= free_count;
                
                // Checkpoint ROB tag counter
                rob_tag_counter_checkpoint <= rob_tag_counter;
            end
        end
    end

endmodule

