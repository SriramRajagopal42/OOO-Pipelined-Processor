`include "defines.vh"

// ============================================================
// DISPATCH MODULE - Updated (ROB complete by tag + flush fix + wakeup)
// ============================================================

module dispatch #(
    parameter CTRL_WIDTH = 19
)(
    input                       clk,
    input                       rst,

    // Input from rename stage
    input                       in_valid,
    output                      in_ready,
    input      [`XLEN-1:0]      in_pc,
    input      [`XLEN-1:0]      in_instr,
    input      [`XLEN-1:0]      in_imm,
    input      [`PHYS_REG_WIDTH-1:0] in_prs1,
    input      [`PHYS_REG_WIDTH-1:0] in_prs2,
    input      [`PHYS_REG_WIDTH-1:0] in_prd,
    input      [`PHYS_REG_WIDTH-1:0] in_old_prd,
    input      [4:0]            in_ard,
    input      [`ROB_IDX_WIDTH-1:0] in_rob_tag,  // unused (dispatch owns tags)
    input      [CTRL_WIDTH-1:0] in_ctrl,

    // Branch prediction info (from fetch via rename)
    input                       in_pred_valid,
    input                       in_pred_taken,

    // Flush (from mispredict recovery)
    input                       flush,

    // ============================================================
    // Issue Interfaces (to Execute)
    // ============================================================
    output reg                  alu_issue_valid,
    output reg [`XLEN-1:0]      alu_issue_pc,
    output reg [`XLEN-1:0]      alu_issue_imm,
    output reg [`PHYS_REG_WIDTH-1:0] alu_issue_prs1,
    output reg [`PHYS_REG_WIDTH-1:0] alu_issue_prs2,
    output reg [`PHYS_REG_WIDTH-1:0] alu_issue_prd,
    output reg [`ROB_IDX_WIDTH-1:0]  alu_issue_rob_tag,
    output reg [CTRL_WIDTH-1:0]      alu_issue_ctrl,

    output reg                  br_issue_valid,
    output reg [`XLEN-1:0]      br_issue_pc,
    output reg [`XLEN-1:0]      br_issue_imm,
    output reg [`PHYS_REG_WIDTH-1:0] br_issue_prs1,
    output reg [`PHYS_REG_WIDTH-1:0] br_issue_prs2,
    output reg [`PHYS_REG_WIDTH-1:0] br_issue_prd,
    output reg [`ROB_IDX_WIDTH-1:0]  br_issue_rob_tag,
    output reg [CTRL_WIDTH-1:0]      br_issue_ctrl,
    output reg                  br_issue_pred_valid,
    output reg                  br_issue_pred_taken,

    output reg                  lsu_issue_valid,
    output reg [`XLEN-1:0]      lsu_issue_pc,
    output reg [`XLEN-1:0]      lsu_issue_imm,
    output reg [`PHYS_REG_WIDTH-1:0] lsu_issue_prs1,
    output reg [`PHYS_REG_WIDTH-1:0] lsu_issue_prs2,
    output reg [`PHYS_REG_WIDTH-1:0] lsu_issue_prd,
    output reg [`ROB_IDX_WIDTH-1:0]  lsu_issue_rob_tag,
    output reg [CTRL_WIDTH-1:0]      lsu_issue_ctrl,

    // ============================================================
    // Writeback / CDB Interfaces (from Execute)
    // ============================================================
    input                       wb_alu_valid,
    input [`PHYS_REG_WIDTH-1:0] wb_alu_prd,
    input [`XLEN-1:0]           wb_alu_result,
    input [`ROB_IDX_WIDTH-1:0]  wb_alu_rob_tag,   // NEW

    input                       wb_br_valid,
    input [`PHYS_REG_WIDTH-1:0] wb_br_prd,
    input [`XLEN-1:0]           wb_br_result,
    input [`ROB_IDX_WIDTH-1:0]  wb_br_rob_tag,    // NEW

    input                       wb_lsu_valid,
    input [`PHYS_REG_WIDTH-1:0] wb_lsu_prd,
    input [`XLEN-1:0]           wb_lsu_result,
    input [`ROB_IDX_WIDTH-1:0]  wb_lsu_rob_tag,   // NEW

    // ============================================================
    // Commit Interface Outputs (to Rename)
    // ============================================================
    output reg                  commit_valid,
    output reg [4:0]            commit_ard,
    output reg [`PHYS_REG_WIDTH-1:0] commit_prd,
    output reg [`PHYS_REG_WIDTH-1:0] commit_old_prd
);

    // ============================================================
    // Small helpers
    // ============================================================
    function [`ROB_IDX_WIDTH-1:0] rob_inc;
        input [`ROB_IDX_WIDTH-1:0] x;
        begin
            if (x == (`ROB_SIZE-1)) rob_inc = {`ROB_IDX_WIDTH{1'b0}};
            else                    rob_inc = x + 1'b1;
        end
    endfunction

    // ============================================================
    // Pipe buffer (1-entry)
    // ============================================================
    reg                         pipe_buf_valid;
    reg [`XLEN-1:0]             pipe_buf_pc;
    reg [`XLEN-1:0]             pipe_buf_instr;
    reg [`XLEN-1:0]             pipe_buf_imm;
    reg [`PHYS_REG_WIDTH-1:0]   pipe_buf_prs1;
    reg [`PHYS_REG_WIDTH-1:0]   pipe_buf_prs2;
    reg [`PHYS_REG_WIDTH-1:0]   pipe_buf_prd;
    reg [`PHYS_REG_WIDTH-1:0]   pipe_buf_old_prd;
    reg [4:0]                   pipe_buf_ard;
    reg [CTRL_WIDTH-1:0]        pipe_buf_ctrl;
    reg                         pipe_buf_pred_valid;
    reg                         pipe_buf_pred_taken;

    wire is_alu_op    = !pipe_buf_ctrl[`C_BRANCH] && !pipe_buf_ctrl[`C_JUMP] &&
                        !pipe_buf_ctrl[`C_MEMREAD] && !pipe_buf_ctrl[`C_MEMWRITE];

    wire is_branch_op =  pipe_buf_ctrl[`C_BRANCH] || pipe_buf_ctrl[`C_JUMP];
    wire is_lsu_op    =  pipe_buf_ctrl[`C_MEMREAD] || pipe_buf_ctrl[`C_MEMWRITE];

    // ============================================================
    // ROB
    // ============================================================
    reg                         rob_busy     [`ROB_SIZE-1:0];
    reg                         rob_complete [`ROB_SIZE-1:0];
    reg [4:0]                   rob_ard      [`ROB_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rob_prd      [`ROB_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rob_old_prd  [`ROB_SIZE-1:0];

    reg [`ROB_IDX_WIDTH-1:0]    rob_head;
    reg [`ROB_IDX_WIDTH-1:0]    rob_tail;
    reg [`ROB_IDX_WIDTH:0]      rob_count;

    // Checkpoint (single, taken on branch/jump dispatch)
    reg [`ROB_IDX_WIDTH-1:0]    rob_head_checkpoint;
    reg [`ROB_IDX_WIDTH-1:0]    rob_tail_checkpoint;
    reg [`ROB_IDX_WIDTH:0]      rob_count_checkpoint;

    wire rob_full  = (rob_count == `ROB_SIZE);
    wire rob_empty = (rob_count == 0);

    // ============================================================
    // Busy table (+ checkpoint)
    // ============================================================
    reg [`NUM_PHYS_REGS-1:0] phys_reg_busy;
    reg [`NUM_PHYS_REGS-1:0] phys_reg_busy_checkpoint;

    // ============================================================
    // Reservation stations
    // ============================================================
    reg                         rs_alu_valid      [`RS_ALU_SIZE-1:0];
    reg                         rs_alu_op1_ready  [`RS_ALU_SIZE-1:0];
    reg                         rs_alu_op2_ready  [`RS_ALU_SIZE-1:0];
    reg [`XLEN-1:0]             rs_alu_pc         [`RS_ALU_SIZE-1:0];
    reg [`XLEN-1:0]             rs_alu_imm        [`RS_ALU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_alu_prs1       [`RS_ALU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_alu_prs2       [`RS_ALU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_alu_prd        [`RS_ALU_SIZE-1:0];
    reg [`ROB_IDX_WIDTH-1:0]    rs_alu_rob_tag    [`RS_ALU_SIZE-1:0];
    reg [CTRL_WIDTH-1:0]        rs_alu_ctrl       [`RS_ALU_SIZE-1:0];

    reg                         rs_branch_valid     [`RS_BRANCH_SIZE-1:0];
    reg                         rs_branch_op1_ready [`RS_BRANCH_SIZE-1:0];
    reg                         rs_branch_op2_ready [`RS_BRANCH_SIZE-1:0];
    reg [`XLEN-1:0]             rs_branch_pc        [`RS_BRANCH_SIZE-1:0];
    reg [`XLEN-1:0]             rs_branch_imm       [`RS_BRANCH_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_branch_prs1      [`RS_BRANCH_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_branch_prs2      [`RS_BRANCH_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_branch_prd       [`RS_BRANCH_SIZE-1:0];
    reg [`ROB_IDX_WIDTH-1:0]    rs_branch_rob_tag   [`RS_BRANCH_SIZE-1:0];
    reg [CTRL_WIDTH-1:0]        rs_branch_ctrl      [`RS_BRANCH_SIZE-1:0];
    reg                         rs_branch_pred_valid[`RS_BRANCH_SIZE-1:0];
    reg                         rs_branch_pred_taken[`RS_BRANCH_SIZE-1:0];

    reg                         rs_lsu_valid      [`RS_LSU_SIZE-1:0];
    reg                         rs_lsu_op1_ready  [`RS_LSU_SIZE-1:0];
    reg                         rs_lsu_op2_ready  [`RS_LSU_SIZE-1:0];
    reg [`XLEN-1:0]             rs_lsu_pc         [`RS_LSU_SIZE-1:0];
    reg [`XLEN-1:0]             rs_lsu_imm        [`RS_LSU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_lsu_prs1       [`RS_LSU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_lsu_prs2       [`RS_LSU_SIZE-1:0];
    reg [`PHYS_REG_WIDTH-1:0]   rs_lsu_prd        [`RS_LSU_SIZE-1:0];
    reg [`ROB_IDX_WIDTH-1:0]    rs_lsu_rob_tag    [`RS_LSU_SIZE-1:0];
    reg [CTRL_WIDTH-1:0]        rs_lsu_ctrl       [`RS_LSU_SIZE-1:0];

    // ============================================================
    // Find free slots + "has space" helpers
    // ============================================================
    function [`RS_IDX_WIDTH-1:0] find_free_alu_slot;
        input dummy;
        integer j;
        begin : F
            find_free_alu_slot = {`RS_IDX_WIDTH{1'b0}};
            for (j = 0; j < `RS_ALU_SIZE; j = j + 1) begin
                if (!rs_alu_valid[j]) begin
                    find_free_alu_slot = j[`RS_IDX_WIDTH-1:0];
                    disable F;
                end
            end
        end
    endfunction

    function [`RS_IDX_WIDTH-1:0] find_free_branch_slot;
        input dummy;
        integer j;
        begin : F
            find_free_branch_slot = {`RS_IDX_WIDTH{1'b0}};
            for (j = 0; j < `RS_BRANCH_SIZE; j = j + 1) begin
                if (!rs_branch_valid[j]) begin
                    find_free_branch_slot = j[`RS_IDX_WIDTH-1:0];
                    disable F;
                end
            end
        end
    endfunction

    function [`RS_IDX_WIDTH-1:0] find_free_lsu_slot;
        input dummy;
        integer j;
        begin : F
            find_free_lsu_slot = {`RS_IDX_WIDTH{1'b0}};
            for (j = 0; j < `RS_LSU_SIZE; j = j + 1) begin
                if (!rs_lsu_valid[j]) begin
                    find_free_lsu_slot = j[`RS_IDX_WIDTH-1:0];
                    disable F;
                end
            end
        end
    endfunction

    function rs_alu_has_space;
        input dummy;
        integer j;
        begin : F
            rs_alu_has_space = 1'b0;
            for (j = 0; j < `RS_ALU_SIZE; j = j + 1)
                if (!rs_alu_valid[j]) begin rs_alu_has_space = 1'b1; disable F; end
        end
    endfunction

    function rs_branch_has_space;
        input dummy;
        integer j;
        begin : F
            rs_branch_has_space = 1'b0;
            for (j = 0; j < `RS_BRANCH_SIZE; j = j + 1)
                if (!rs_branch_valid[j]) begin rs_branch_has_space = 1'b1; disable F; end
        end
    endfunction

    function rs_lsu_has_space;
        input dummy;
        integer j;
        begin : F
            rs_lsu_has_space = 1'b0;
            for (j = 0; j < `RS_LSU_SIZE; j = j + 1)
                if (!rs_lsu_valid[j]) begin rs_lsu_has_space = 1'b1; disable F; end
        end
    endfunction

    // ============================================================
    // Handshake
    // ============================================================
    wire target_rs_has_space = (is_alu_op    && rs_alu_has_space(1'b0))    ||
                               (is_branch_op && rs_branch_has_space(1'b0)) ||
                               (is_lsu_op    && rs_lsu_has_space(1'b0));

    wire rob_has_space = !rob_full;
    wire pipe_buf_can_dispatch = pipe_buf_valid && target_rs_has_space && rob_has_space;

    assign in_ready = (!pipe_buf_valid || pipe_buf_can_dispatch) && rob_has_space;

    // Dispatch owns ROB tags
    wire [`ROB_IDX_WIDTH-1:0] alloc_rob_tag = rob_tail;

    // Temporary vars used during enqueue
    reg op1_rdy, op2_rdy;
    reg [`RS_IDX_WIDTH-1:0] slot_idx;

    integer i;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pipe_buf_valid <= 0;

            for (i = 0; i < `ROB_SIZE; i = i + 1) begin
                rob_busy[i] <= 0;
                rob_complete[i] <= 0;
                rob_ard[i] <= 0;
                rob_prd[i] <= 0;
                rob_old_prd[i] <= 0;
            end
            rob_head <= 0;
            rob_tail <= 0;
            rob_count <= 0;

            rob_head_checkpoint <= 0;
            rob_tail_checkpoint <= 0;
            rob_count_checkpoint <= 0;

            phys_reg_busy <= 0;
            phys_reg_busy_checkpoint <= 0;

            for (i = 0; i < `RS_ALU_SIZE; i = i + 1) begin
                rs_alu_valid[i] <= 0;
                rs_alu_op1_ready[i] <= 0;
                rs_alu_op2_ready[i] <= 0;
            end
            for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) begin
                rs_branch_valid[i] <= 0;
                rs_branch_op1_ready[i] <= 0;
                rs_branch_op2_ready[i] <= 0;
            end
            for (i = 0; i < `RS_LSU_SIZE; i = i + 1) begin
                rs_lsu_valid[i] <= 0;
                rs_lsu_op1_ready[i] <= 0;
                rs_lsu_op2_ready[i] <= 0;
            end

            alu_issue_valid <= 0;
            br_issue_valid  <= 0;
            lsu_issue_valid <= 0;

            br_issue_pred_valid <= 0;
            br_issue_pred_taken <= 0;

            commit_valid <= 0;
            commit_ard <= 0;
            commit_prd <= 0;
            commit_old_prd <= 0;

        end else begin

            // Default outputs each cycle (unless set)
            alu_issue_valid <= 0;
            br_issue_valid  <= 0;
            lsu_issue_valid <= 0;
            commit_valid    <= 0;

            // =====================================================
            // Flush recovery: restore pointers + busy checkpoint + clear RS/pipe
            // IMPORTANT: DO NOT wipe the entire ROB.
            // =====================================================
            if (flush) begin
                pipe_buf_valid <= 0;

                rob_head  <= rob_head_checkpoint;
                rob_tail  <= rob_tail_checkpoint;
                rob_count <= rob_count_checkpoint;

                phys_reg_busy <= phys_reg_busy_checkpoint;

                for (i = 0; i < `RS_ALU_SIZE; i = i + 1) rs_alu_valid[i] <= 0;
                for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) rs_branch_valid[i] <= 0;
                for (i = 0; i < `RS_LSU_SIZE; i = i + 1) rs_lsu_valid[i] <= 0;

            end else begin
                // =====================================================
                // Wakeup / busy clear on WB (multiple can happen per cycle)
                // =====================================================
                if (wb_alu_valid && wb_alu_prd != 0) phys_reg_busy[wb_alu_prd] <= 1'b0;
                if (wb_br_valid  && wb_br_prd  != 0) phys_reg_busy[wb_br_prd]  <= 1'b0;
                if (wb_lsu_valid && wb_lsu_prd != 0) phys_reg_busy[wb_lsu_prd] <= 1'b0;

                // ROB completion by ROB TAG (FIX)
                if (wb_alu_valid) rob_complete[wb_alu_rob_tag] <= 1'b1;
                if (wb_br_valid)  rob_complete[wb_br_rob_tag]  <= 1'b1;
                if (wb_lsu_valid) rob_complete[wb_lsu_rob_tag] <= 1'b1;

                // RS wakeup (mark operands ready when their PRD hits CDB)
                if (wb_alu_valid && wb_alu_prd != 0) begin
                    for (i = 0; i < `RS_ALU_SIZE; i = i + 1) begin
                        if (rs_alu_valid[i]) begin
                            if (!rs_alu_op1_ready[i] && rs_alu_prs1[i] == wb_alu_prd) rs_alu_op1_ready[i] <= 1'b1;
                            if (!rs_alu_op2_ready[i] && rs_alu_prs2[i] == wb_alu_prd) rs_alu_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) begin
                        if (rs_branch_valid[i]) begin
                            if (!rs_branch_op1_ready[i] && rs_branch_prs1[i] == wb_alu_prd) rs_branch_op1_ready[i] <= 1'b1;
                            if (!rs_branch_op2_ready[i] && rs_branch_prs2[i] == wb_alu_prd) rs_branch_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_LSU_SIZE; i = i + 1) begin
                        if (rs_lsu_valid[i]) begin
                            if (!rs_lsu_op1_ready[i] && rs_lsu_prs1[i] == wb_alu_prd) rs_lsu_op1_ready[i] <= 1'b1;
                            if (!rs_lsu_op2_ready[i] && rs_lsu_prs2[i] == wb_alu_prd) rs_lsu_op2_ready[i] <= 1'b1;
                        end
                    end
                end

                if (wb_br_valid && wb_br_prd != 0) begin
                    for (i = 0; i < `RS_ALU_SIZE; i = i + 1) begin
                        if (rs_alu_valid[i]) begin
                            if (!rs_alu_op1_ready[i] && rs_alu_prs1[i] == wb_br_prd) rs_alu_op1_ready[i] <= 1'b1;
                            if (!rs_alu_op2_ready[i] && rs_alu_prs2[i] == wb_br_prd) rs_alu_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) begin
                        if (rs_branch_valid[i]) begin
                            if (!rs_branch_op1_ready[i] && rs_branch_prs1[i] == wb_br_prd) rs_branch_op1_ready[i] <= 1'b1;
                            if (!rs_branch_op2_ready[i] && rs_branch_prs2[i] == wb_br_prd) rs_branch_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_LSU_SIZE; i = i + 1) begin
                        if (rs_lsu_valid[i]) begin
                            if (!rs_lsu_op1_ready[i] && rs_lsu_prs1[i] == wb_br_prd) rs_lsu_op1_ready[i] <= 1'b1;
                            if (!rs_lsu_op2_ready[i] && rs_lsu_prs2[i] == wb_br_prd) rs_lsu_op2_ready[i] <= 1'b1;
                        end
                    end
                end

                if (wb_lsu_valid && wb_lsu_prd != 0) begin
                    for (i = 0; i < `RS_ALU_SIZE; i = i + 1) begin
                        if (rs_alu_valid[i]) begin
                            if (!rs_alu_op1_ready[i] && rs_alu_prs1[i] == wb_lsu_prd) rs_alu_op1_ready[i] <= 1'b1;
                            if (!rs_alu_op2_ready[i] && rs_alu_prs2[i] == wb_lsu_prd) rs_alu_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) begin
                        if (rs_branch_valid[i]) begin
                            if (!rs_branch_op1_ready[i] && rs_branch_prs1[i] == wb_lsu_prd) rs_branch_op1_ready[i] <= 1'b1;
                            if (!rs_branch_op2_ready[i] && rs_branch_prs2[i] == wb_lsu_prd) rs_branch_op2_ready[i] <= 1'b1;
                        end
                    end
                    for (i = 0; i < `RS_LSU_SIZE; i = i + 1) begin
                        if (rs_lsu_valid[i]) begin
                            if (!rs_lsu_op1_ready[i] && rs_lsu_prs1[i] == wb_lsu_prd) rs_lsu_op1_ready[i] <= 1'b1;
                            if (!rs_lsu_op2_ready[i] && rs_lsu_prs2[i] == wb_lsu_prd) rs_lsu_op2_ready[i] <= 1'b1;
                        end
                    end
                end

                // =====================================================
                // Accept rename -> pipe buffer
                // =====================================================
                if (in_valid && in_ready) begin
                    pipe_buf_valid <= 1'b1;
                    pipe_buf_pc    <= in_pc;
                    pipe_buf_instr <= in_instr;
                    pipe_buf_imm   <= in_imm;
                    pipe_buf_prs1  <= in_prs1;
                    pipe_buf_prs2  <= in_prs2;
                    pipe_buf_prd   <= in_prd;
                    pipe_buf_old_prd <= in_old_prd;
                    pipe_buf_ard   <= in_ard;
                    pipe_buf_ctrl  <= in_ctrl;
                    pipe_buf_pred_valid <= in_pred_valid;
                    pipe_buf_pred_taken <= in_pred_taken;
                end

                // =====================================================
                // Dispatch pipe buffer -> ROB + RS
                // =====================================================
                if (pipe_buf_can_dispatch) begin
                    // Allocate ROB entry at tail
                    rob_busy[alloc_rob_tag]     <= 1'b1;
                    rob_complete[alloc_rob_tag] <= 1'b0;
                    rob_ard[alloc_rob_tag]      <= pipe_buf_ard;
                    rob_prd[alloc_rob_tag]      <= pipe_buf_prd;
                    rob_old_prd[alloc_rob_tag]  <= pipe_buf_old_prd;

                    rob_tail  <= rob_inc(rob_tail);
                    rob_count <= rob_count + 1'b1;

                    // Operand readiness (uses phys_reg_busy + same-cycle WB forwarding)
                    op1_rdy = 1'b1;
                    if (pipe_buf_prs1 != 0) begin
                        op1_rdy = (!phys_reg_busy[pipe_buf_prs1]) ||
                                 ((wb_alu_valid && wb_alu_prd == pipe_buf_prs1) ||
                                  (wb_br_valid  && wb_br_prd  == pipe_buf_prs1) ||
                                  (wb_lsu_valid && wb_lsu_prd == pipe_buf_prs1));
                    end

                    op2_rdy = 1'b1;
                    if (pipe_buf_prs2 != 0) begin
                        op2_rdy = (!phys_reg_busy[pipe_buf_prs2]) ||
                                 ((wb_alu_valid && wb_alu_prd == pipe_buf_prs2) ||
                                  (wb_br_valid  && wb_br_prd  == pipe_buf_prs2) ||
                                  (wb_lsu_valid && wb_lsu_prd == pipe_buf_prs2));
                    end

                    // Mark dest busy only for regwrite ops
                    if (pipe_buf_ctrl[`C_REGWRITE] && pipe_buf_prd != 0) begin
                        phys_reg_busy[pipe_buf_prd] <= 1'b1;
                    end

                    // STORE HACK: if store, mark complete immediately and don't enqueue LSU
                    if (pipe_buf_ctrl[`C_MEMWRITE]) begin
                        rob_complete[alloc_rob_tag] <= 1'b1;
                        pipe_buf_valid <= 1'b0;
                    end else begin
                        // Normal enqueue to RS
                        if (is_alu_op) begin
                            slot_idx = find_free_alu_slot(1'b0);
                            rs_alu_valid[slot_idx]     <= 1'b1;
                            rs_alu_op1_ready[slot_idx] <= op1_rdy;
                            rs_alu_op2_ready[slot_idx] <= op2_rdy;
                            rs_alu_pc[slot_idx]        <= pipe_buf_pc;
                            rs_alu_imm[slot_idx]       <= pipe_buf_imm;
                            rs_alu_prs1[slot_idx]      <= pipe_buf_prs1;
                            rs_alu_prs2[slot_idx]      <= pipe_buf_prs2;
                            rs_alu_prd[slot_idx]       <= pipe_buf_prd;
                            rs_alu_rob_tag[slot_idx]   <= alloc_rob_tag;
                            rs_alu_ctrl[slot_idx]      <= pipe_buf_ctrl;

                        end else if (is_branch_op) begin
                            slot_idx = find_free_branch_slot(1'b0);
                            rs_branch_valid[slot_idx]     <= 1'b1;
                            rs_branch_op1_ready[slot_idx] <= op1_rdy;
                            rs_branch_op2_ready[slot_idx] <= op2_rdy;
                            rs_branch_pc[slot_idx]        <= pipe_buf_pc;
                            rs_branch_imm[slot_idx]       <= pipe_buf_imm;
                            rs_branch_prs1[slot_idx]      <= pipe_buf_prs1;
                            rs_branch_prs2[slot_idx]      <= pipe_buf_prs2;
                            rs_branch_prd[slot_idx]       <= pipe_buf_prd;
                            rs_branch_rob_tag[slot_idx]   <= alloc_rob_tag;
                            rs_branch_ctrl[slot_idx]      <= pipe_buf_ctrl;
                            rs_branch_pred_valid[slot_idx] <= pipe_buf_pred_valid;
                            rs_branch_pred_taken[slot_idx] <= pipe_buf_pred_taken;

                            // Checkpoint AFTER inserting branch/jump into ROB (single snapshot)
                            rob_head_checkpoint  <= rob_head;
                            rob_tail_checkpoint  <= rob_inc(rob_tail);     // tail after allocation
                            rob_count_checkpoint <= rob_count + 1'b1;

                            // Busy table checkpoint after marking dest busy
                            if (pipe_buf_ctrl[`C_REGWRITE] && pipe_buf_prd != 0)
                                phys_reg_busy_checkpoint <= phys_reg_busy | ({{(`NUM_PHYS_REGS-1){1'b0}},1'b1} << pipe_buf_prd);
                            else
                                phys_reg_busy_checkpoint <= phys_reg_busy;

                        end else if (is_lsu_op) begin
                            slot_idx = find_free_lsu_slot(1'b0);
                            rs_lsu_valid[slot_idx]     <= 1'b1;
                            rs_lsu_op1_ready[slot_idx] <= op1_rdy;
                            rs_lsu_op2_ready[slot_idx] <= op2_rdy;
                            rs_lsu_pc[slot_idx]        <= pipe_buf_pc;
                            rs_lsu_imm[slot_idx]       <= pipe_buf_imm;
                            rs_lsu_prs1[slot_idx]      <= pipe_buf_prs1;
                            rs_lsu_prs2[slot_idx]      <= pipe_buf_prs2;
                            rs_lsu_prd[slot_idx]       <= pipe_buf_prd;
                            rs_lsu_rob_tag[slot_idx]   <= alloc_rob_tag;
                            rs_lsu_ctrl[slot_idx]      <= pipe_buf_ctrl;
                        end

                        pipe_buf_valid <= 1'b0;
                    end
                end

                // =====================================================
                // Issue select (single-issue): Branch > LSU > ALU
                // =====================================================
                // Branch
                for (i = 0; i < `RS_BRANCH_SIZE; i = i + 1) begin
                    if (rs_branch_valid[i] && rs_branch_op1_ready[i] && rs_branch_op2_ready[i] &&
                        !br_issue_valid && !lsu_issue_valid && !alu_issue_valid) begin
                        br_issue_valid   <= 1'b1;
                        br_issue_pc      <= rs_branch_pc[i];
                        br_issue_imm     <= rs_branch_imm[i];
                        br_issue_prs1    <= rs_branch_prs1[i];
                        br_issue_prs2    <= rs_branch_prs2[i];
                        br_issue_prd     <= rs_branch_prd[i];
                        br_issue_rob_tag <= rs_branch_rob_tag[i];
                        br_issue_ctrl    <= rs_branch_ctrl[i];
                        br_issue_pred_valid <= rs_branch_pred_valid[i];
                        br_issue_pred_taken <= rs_branch_pred_taken[i];
                        rs_branch_valid[i] <= 1'b0;
                    end
                end

                // LSU
                for (i = 0; i < `RS_LSU_SIZE; i = i + 1) begin
                    if (rs_lsu_valid[i] && rs_lsu_op1_ready[i] && rs_lsu_op2_ready[i] &&
                        !br_issue_valid && !lsu_issue_valid && !alu_issue_valid) begin
                        lsu_issue_valid   <= 1'b1;
                        lsu_issue_pc      <= rs_lsu_pc[i];
                        lsu_issue_imm     <= rs_lsu_imm[i];
                        lsu_issue_prs1    <= rs_lsu_prs1[i];
                        lsu_issue_prs2    <= rs_lsu_prs2[i];
                        lsu_issue_prd     <= rs_lsu_prd[i];
                        lsu_issue_rob_tag <= rs_lsu_rob_tag[i];
                        lsu_issue_ctrl    <= rs_lsu_ctrl[i];
                        rs_lsu_valid[i] <= 1'b0;
                    end
                end

                // ALU
                for (i = 0; i < `RS_ALU_SIZE; i = i + 1) begin
                    if (rs_alu_valid[i] && rs_alu_op1_ready[i] && rs_alu_op2_ready[i] &&
                        !br_issue_valid && !lsu_issue_valid && !alu_issue_valid) begin
                        alu_issue_valid   <= 1'b1;
                        alu_issue_pc      <= rs_alu_pc[i];
                        alu_issue_imm     <= rs_alu_imm[i];
                        alu_issue_prs1    <= rs_alu_prs1[i];
                        alu_issue_prs2    <= rs_alu_prs2[i];
                        alu_issue_prd     <= rs_alu_prd[i];
                        alu_issue_rob_tag <= rs_alu_rob_tag[i];
                        alu_issue_ctrl    <= rs_alu_ctrl[i];
                        rs_alu_valid[i] <= 1'b0;
                    end
                end

                // =====================================================
                // Commit (in-order)
                // =====================================================
                if (!rob_empty && rob_busy[rob_head] && rob_complete[rob_head]) begin
                    commit_valid   <= 1'b1;
                    commit_ard     <= rob_ard[rob_head];
                    commit_prd     <= rob_prd[rob_head];
                    commit_old_prd <= rob_old_prd[rob_head];

                    rob_busy[rob_head]     <= 1'b0;
                    rob_complete[rob_head] <= 1'b0;

                    rob_head  <= rob_inc(rob_head);
                    rob_count <= rob_count - 1'b1;
                end
            end
        end
    end

endmodule
