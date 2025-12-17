`include "defines.vh"

module rename #(
    parameter CTRL_WIDTH = 19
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
    // Map tables
    // ============================================================

    // Speculative map table (used for renaming)
    reg [`PHYS_REG_WIDTH-1:0] map_table [`NUM_ARCH_REGS-1:0];

    // Committed map table (optional but useful sanity-wise)
    reg [`PHYS_REG_WIDTH-1:0] committed_map_table [`NUM_ARCH_REGS-1:0];

    // Single branch checkpoint snapshot
    reg [`PHYS_REG_WIDTH-1:0] chkpt_map_table [`NUM_ARCH_REGS-1:0];

    
    // ============================================================
    //  Free List FIFO
    // ============================================================

    reg [`PHYS_REG_WIDTH-1:0] freelist [0:`NUM_PHYS_REGS-1];
    reg [`PHYS_REG_WIDTH-1:0] head_ptr;
    reg [`PHYS_REG_WIDTH-1:0] tail_ptr;
    reg [`PHYS_REG_WIDTH:0]   free_count;

    // Checkpoint pointers/counters (NOTE: does NOT checkpoint freelist contents)
    reg [`PHYS_REG_WIDTH-1:0] chkpt_head_ptr;
    reg [`PHYS_REG_WIDTH-1:0] chkpt_tail_ptr;
    reg [`PHYS_REG_WIDTH:0]   chkpt_free_count;

    
    // ============================================================
    // ROB Tag Counter
    // ============================================================
    
    reg [`ROB_IDX_WIDTH-1:0] rob_tag_counter;
    reg [`ROB_IDX_WIDTH-1:0] chkpt_rob_tag_counter;
    
    // ============================================================
    // Handshaking + allocate/free decisions
    // ============================================================

    wire needs_preg = in_ctrl[`C_REGWRITE] && (in_rd != 5'd0);

    wire free_from_commit = commit_valid && (commit_old_prd >= `NUM_ARCH_REGS);
    wire has_free_preg    = (free_count > 0) || free_from_commit; // allow same-cycle commit to unblock
    wire can_accept       = has_free_preg || !needs_preg;

    assign in_ready = out_ready && can_accept;
    wire fire = in_valid && in_ready;

    wire do_alloc = fire && needs_preg;
    wire do_free  = free_from_commit;
    
    // ============================================================
    // Register Mapping Logic
    // ============================================================
    
    wire [`PHYS_REG_WIDTH-1:0] prs1_mapped = map_table[in_rs1];
    wire [`PHYS_REG_WIDTH-1:0] prs2_mapped = map_table[in_rs2];
    wire [`PHYS_REG_WIDTH-1:0] old_prd_mapped = map_table[in_rd];

    // Next allocated PRD comes from freelist head
    wire [`PHYS_REG_WIDTH-1:0] new_prd = freelist[head_ptr];
    
    // ============================================================
    // Main Sequential Logic
    // ============================================================
    // Wrap helpers
    function [`PHYS_REG_WIDTH-1:0] inc_ptr;
        input [`PHYS_REG_WIDTH-1:0] p;
        begin
            if (p == (`NUM_PHYS_REGS-1)) inc_ptr = {`PHYS_REG_WIDTH{1'b0}};
            else                         inc_ptr = p + 1'b1;
        end
    endfunction

    
    integer i;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            // Init map tables: arch i -> phys i
            for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                map_table[i] <= i[`PHYS_REG_WIDTH-1:0];
                committed_map_table[i] <= i[`PHYS_REG_WIDTH-1:0];
                chkpt_map_table[i] <= i[`PHYS_REG_WIDTH-1:0];
            end

            // Init freelist with 32..NUM_PHYS_REGS-1
            // Fill starting at freelist[0]
            for (i = 0; i < (`NUM_PHYS_REGS - `NUM_ARCH_REGS); i = i + 1) begin
                freelist[i] <= (`NUM_ARCH_REGS + i);
            end
            // (rest don't-care, but init to 0 for cleanliness)
            for (i = (`NUM_PHYS_REGS - `NUM_ARCH_REGS); i < `NUM_PHYS_REGS; i = i + 1) begin
                freelist[i] <= {`PHYS_REG_WIDTH{1'b0}};
            end

            head_ptr    <= {`PHYS_REG_WIDTH{1'b0}};
            tail_ptr <= (`NUM_PHYS_REGS - `NUM_ARCH_REGS); 
            free_count  <= (`NUM_PHYS_REGS - `NUM_ARCH_REGS);

            chkpt_head_ptr   <= {`PHYS_REG_WIDTH{1'b0}};
            chkpt_tail_ptr <= (`NUM_PHYS_REGS - `NUM_ARCH_REGS); 
            chkpt_free_count <= (`NUM_PHYS_REGS - `NUM_ARCH_REGS);

            rob_tag_counter <= {`ROB_IDX_WIDTH{1'b0}};
            chkpt_rob_tag_counter <= {`ROB_IDX_WIDTH{1'b0}};

            out_valid <= 1'b0;
            out_pc <= {`XLEN{1'b0}};
            out_instr <= {`XLEN{1'b0}};
            out_imm <= {`XLEN{1'b0}};
            out_prs1 <= {`PHYS_REG_WIDTH{1'b0}};
            out_prs2 <= {`PHYS_REG_WIDTH{1'b0}};
            out_prd  <= {`PHYS_REG_WIDTH{1'b0}};
            out_old_prd <= {`PHYS_REG_WIDTH{1'b0}};
            out_ard <= 5'd0;
            out_rob_tag <= {`ROB_IDX_WIDTH{1'b0}};
            out_ctrl <= {CTRL_WIDTH{1'b0}};
        end else begin
            // ------------------------------------------------------------
            // Restore from checkpoint (single snapshot)
            // ------------------------------------------------------------
            if (checkpoint_restore) begin
                for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                    map_table[i] <= chkpt_map_table[i];
                end
                head_ptr   <= chkpt_head_ptr;
                tail_ptr   <= chkpt_tail_ptr;
                free_count <= chkpt_free_count;
                rob_tag_counter <= chkpt_rob_tag_counter;

                out_valid <= 1'b0;
            end else begin
                // ------------------------------------------------------------
                // Normal rename/dispatch output
                // ------------------------------------------------------------
                if (fire) begin
                    out_valid <= 1'b1;
                    out_pc    <= in_pc;
                    out_instr <= in_instr;
                    out_imm   <= in_imm;
                    out_ctrl  <= in_ctrl;
                    out_ard   <= in_rd;
                    out_rob_tag <= rob_tag_counter;

                    out_prs1  <= prs1_mapped;
                    out_prs2  <= prs2_mapped;

                    if (needs_preg) begin
                        out_prd     <= new_prd;
                        out_old_prd <= old_prd_mapped;

                        // speculative update
                        map_table[in_rd] <= new_prd;
                    end else begin
                        out_prd     <= {`PHYS_REG_WIDTH{1'b0}};
                        out_old_prd <= old_prd_mapped;
                    end

                    // bump ROB tag
                    rob_tag_counter <= (rob_tag_counter + 1'b1);
                end else if (out_ready) begin
                    out_valid <= 1'b0;
                end

                // ------------------------------------------------------------
                // Free list updates (handle alloc/free in same cycle safely)
                // ------------------------------------------------------------
                if (do_alloc) begin
                    head_ptr <= inc_ptr(head_ptr);
                end

                if (do_free) begin
                    freelist[tail_ptr] <= commit_old_prd;
                    tail_ptr <= inc_ptr(tail_ptr);
                end

                case ({do_alloc, do_free})
                    2'b10: free_count <= free_count - 1'b1;
                    2'b01: free_count <= free_count + 1'b1;
                    2'b11: free_count <= free_count;        // net 0
                    default: free_count <= free_count;
                endcase

                // ------------------------------------------------------------
                // Commit: update committed map table (and nothing else here)
                // ------------------------------------------------------------
                if (commit_valid) begin
                    if (commit_ard != 5'd0) begin
                        committed_map_table[commit_ard] <= commit_prd;
                    end
                end

                // ------------------------------------------------------------
                // Take checkpoint on branch OR jump instruction
                // Since we use not-taken prediction, both branches and jumps
                // can cause mispredictions and need recovery
                // ------------------------------------------------------------
                if (fire && (in_ctrl[`C_BRANCH] || in_ctrl[`C_JUMP])) begin
                    for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
                        // Checkpoint the map table state AFTER this instruction's rename
                        // (so the branch/jump's own mapping is included)
                        if (needs_preg && (in_rd == i[4:0])) begin
                            chkpt_map_table[i] <= new_prd;
                        end else begin
                            chkpt_map_table[i] <= map_table[i];
                        end
                    end
                    // Checkpoint freelist state AFTER allocation
                    if (needs_preg) begin
                        chkpt_head_ptr   <= inc_ptr(head_ptr);
                        chkpt_free_count <= free_count - 1'b1;
                    end else begin
                        chkpt_head_ptr   <= head_ptr;
                        chkpt_free_count <= free_count;
                    end
                    chkpt_tail_ptr <= tail_ptr;
                    chkpt_rob_tag_counter <= rob_tag_counter + 1'b1;
                end
            end
        end
    end


endmodule

