`timescale 1ns/1ps
`include "defines.vh"

// Uncomment if your rename still has out_rob_tag port
// `define RENAME_HAS_ROB_TAG

module rename_tb;

  localparam CTRL_WIDTH = 19;

  // ----------------------------
  // Clock / Reset
  // ----------------------------
  reg clk;
  reg rst;

  initial begin
    clk = 0;
    forever #5 clk = ~clk; // 100MHz
  end

  // ----------------------------
  // DUT inputs
  // ----------------------------
  reg                    in_valid;
  wire                   in_ready;
  reg  [`XLEN-1:0]        in_pc;
  reg  [`XLEN-1:0]        in_instr;
  reg  [`XLEN-1:0]        in_imm;
  reg  [4:0]              in_rs1;
  reg  [4:0]              in_rs2;
  reg  [4:0]              in_rd;
  reg  [CTRL_WIDTH-1:0]   in_ctrl;

  // Output handshake to dispatch
  wire                   out_valid;
  reg                    out_ready;

  // DUT outputs
  wire [`XLEN-1:0]                out_pc;
  wire [`XLEN-1:0]                out_instr;
  wire [`XLEN-1:0]                out_imm;
  wire [`PHYS_REG_WIDTH-1:0]      out_prs1;
  wire [`PHYS_REG_WIDTH-1:0]      out_prs2;
  wire [`PHYS_REG_WIDTH-1:0]      out_prd;
  wire [`PHYS_REG_WIDTH-1:0]      out_old_prd;
  wire [4:0]                      out_ard;
  wire [CTRL_WIDTH-1:0]           out_ctrl;

`ifdef RENAME_HAS_ROB_TAG
  wire [`ROB_IDX_WIDTH-1:0]       out_rob_tag;
`endif

  // Commit interface (from ROB)
  reg                    commit_valid;
  reg  [4:0]             commit_ard;
  reg  [`PHYS_REG_WIDTH-1:0] commit_prd;
  reg  [`PHYS_REG_WIDTH-1:0] commit_old_prd;

  // Branch / recovery
  reg branch_mispredict;
  reg checkpoint_restore;

  // ----------------------------
  // Instantiate DUT
  // ----------------------------
  rename #(.CTRL_WIDTH(CTRL_WIDTH)) dut (
    .clk(clk),
    .rst(rst),

    .in_valid(in_valid),
    .in_ready(in_ready),
    .in_pc(in_pc),
    .in_instr(in_instr),
    .in_imm(in_imm),
    .in_rs1(in_rs1),
    .in_rs2(in_rs2),
    .in_rd(in_rd),
    .in_ctrl(in_ctrl),

    .out_valid(out_valid),
    .out_ready(out_ready),
    .out_pc(out_pc),
    .out_instr(out_instr),
    .out_imm(out_imm),
    .out_prs1(out_prs1),
    .out_prs2(out_prs2),
    .out_prd(out_prd),
    .out_old_prd(out_old_prd),
    .out_ard(out_ard),
`ifdef RENAME_HAS_ROB_TAG
    .out_rob_tag(out_rob_tag),
`endif
    .out_ctrl(out_ctrl),

    .commit_valid(commit_valid),
    .commit_ard(commit_ard),
    .commit_prd(commit_prd),
    .commit_old_prd(commit_old_prd),

    .branch_mispredict(branch_mispredict),
    .checkpoint_restore(checkpoint_restore)
  );

  // ----------------------------
  // Small software model (expected)
  // ----------------------------
  reg [`PHYS_REG_WIDTH-1:0] exp_map [0:`NUM_ARCH_REGS-1];

  // FIFO freelist model: we store the actual IDs
  reg [`PHYS_REG_WIDTH-1:0] exp_freelist [0:`NUM_PHYS_REGS-1];
  integer exp_head, exp_tail;
  integer exp_free_count;

  // checkpoint snapshots (pointers + map)
  reg [`PHYS_REG_WIDTH-1:0] chk_map [0:`NUM_ARCH_REGS-1];
  integer chk_head, chk_tail;
  integer chk_free_count;

  integer i;

  // Helper: make ctrl word
  function [CTRL_WIDTH-1:0] mk_ctrl;
    input reg regwrite;
    input reg is_branch;
    input reg is_jump;
    input reg memread;
    input reg memwrite;
    reg [CTRL_WIDTH-1:0] c;
    begin
      c = {CTRL_WIDTH{1'b0}};
      c[`C_REGWRITE] = regwrite;
      c[`C_BRANCH]   = is_branch;
      c[`C_JUMP]     = is_jump;
      c[`C_MEMREAD]  = memread;
      c[`C_MEMWRITE] = memwrite;
      mk_ctrl = c;
    end
  endfunction

  // ----------------------------
  // Scoreboard checks
  // ----------------------------
  task expect_equal;
    input [255:0] msg;
    input [31:0] a;
    input [31:0] b;
    begin
      if (a !== b) begin
        $display("FAIL: %s  got=%0d (0x%0h) exp=%0d (0x%0h)  t=%0t", msg, a, a, b, b, $time);
        $stop;
      end
    end
  endtask

  // Drive one cycle valid instruction (waits for in_ready)
  task send_rename;
    input [4:0] rs1;
    input [4:0] rs2;
    input [4:0] rd;
    input reg regwrite;
    input reg is_branch;
    reg needs_preg;
    reg [`PHYS_REG_WIDTH-1:0] exp_prs1;
    reg [`PHYS_REG_WIDTH-1:0] exp_prs2;
    reg [`PHYS_REG_WIDTH-1:0] exp_old;
    reg [`PHYS_REG_WIDTH-1:0] exp_new;
    begin
      needs_preg = regwrite && (rd != 5'd0);

      // wait until ready
      while (!in_ready) begin
        @(negedge clk);
      end

      // compute expected before firing
      exp_prs1 = exp_map[rs1];
      exp_prs2 = exp_map[rs2];
      exp_old  = exp_map[rd];
      if (needs_preg) begin
        exp_new = exp_freelist[exp_head];
      end else begin
        exp_new = {`PHYS_REG_WIDTH{1'b0}};
      end

      // drive inputs on negedge, so DUT captures on next posedge
      @(negedge clk);
      in_valid = 1'b1;
      in_pc    = 32'h1000 + $random;
      in_instr = 32'h0000_0013; // NOP-ish (doesn't matter)
      in_imm   = 32'h0;
      in_rs1   = rs1;
      in_rs2   = rs2;
      in_rd    = rd;
      in_ctrl  = mk_ctrl(regwrite, is_branch, 1'b0, 1'b0, 1'b0);

      // fire on this coming posedge (since in_ready is high)
      @(posedge clk);
      // deassert valid right after
      @(negedge clk);
      in_valid = 1'b0;

      // out_valid should be asserted for one cycle (since out_ready=1)
      if (!out_valid) begin
        $display("FAIL: expected out_valid=1 after fire. t=%0t", $time);
        $stop;
      end

      // Check outputs against expected
      expect_equal("out_prs1", out_prs1, exp_prs1);
      expect_equal("out_prs2", out_prs2, exp_prs2);
      expect_equal("out_old_prd", out_old_prd, exp_old);
      expect_equal("out_ard", out_ard, rd);

      if (needs_preg) begin
        expect_equal("out_prd (alloc)", out_prd, exp_new);

        // update expected model (speculative map + freelist pop)
        exp_map[rd] = exp_new;
        exp_head = (exp_head + 1) % `NUM_PHYS_REGS;
        exp_free_count = exp_free_count - 1;
      end else begin
        expect_equal("out_prd (no alloc)", out_prd, 0);
      end
    end
  endtask

  // commit one entry (updates expected freelist on free)
  task do_commit;
    input [4:0] ard;
    input [`PHYS_REG_WIDTH-1:0] prd;
    input [`PHYS_REG_WIDTH-1:0] old_prd;
    begin
      @(negedge clk);
      commit_valid   = 1'b1;
      commit_ard     = ard;
      commit_prd     = prd;
      commit_old_prd = old_prd;

      @(posedge clk);
      @(negedge clk);
      commit_valid = 1'b0;

      // expected model: free old_prd if it's not one of the initial arch-mapped regs
      if (old_prd >= `NUM_ARCH_REGS) begin
        exp_freelist[exp_tail] = old_prd;
        exp_tail = (exp_tail + 1) % `NUM_PHYS_REGS;
        exp_free_count = exp_free_count + 1;
      end
    end
  endtask

  task take_checkpoint;
    begin
      for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
        chk_map[i] = exp_map[i];
      end
      chk_head = exp_head;
      chk_tail = exp_tail;
      chk_free_count = exp_free_count;
    end
  endtask

  task restore_checkpoint_model;
    begin
      for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
        exp_map[i] = chk_map[i];
      end
      exp_head = chk_head;
      exp_tail = chk_tail;
      exp_free_count = chk_free_count;
    end
  endtask

  // ----------------------------
  // Main test
  // ----------------------------
  initial begin
    // defaults
    in_valid = 0;
    in_pc = 0;
    in_instr = 0;
    in_imm = 0;
    in_rs1 = 0;
    in_rs2 = 0;
    in_rd  = 0;
    in_ctrl = 0;

    out_ready = 1'b1;

    commit_valid = 0;
    commit_ard = 0;
    commit_prd = 0;
    commit_old_prd = 0;

    branch_mispredict = 0;
    checkpoint_restore = 0;

    // reset
    rst = 1;
    repeat (3) @(posedge clk);
    rst = 0;
    @(negedge clk);

    // init expected map: arch i -> phys i
    for (i = 0; i < `NUM_ARCH_REGS; i = i + 1) begin
      exp_map[i] = i[`PHYS_REG_WIDTH-1:0];
    end

    // init expected freelist: NUM_ARCH_REGS .. NUM_PHYS_REGS-1
    exp_head = 0;
    exp_tail = 0;
    exp_free_count = 0;

    for (i = `NUM_ARCH_REGS; i < `NUM_PHYS_REGS; i = i + 1) begin
      exp_freelist[exp_tail] = i[`PHYS_REG_WIDTH-1:0];
      exp_tail = (exp_tail + 1) % `NUM_PHYS_REGS;
      exp_free_count = exp_free_count + 1;
    end

    $display("INFO: freelist initialized with %0d regs", exp_free_count);

    // ----------------------------------------------------------
    // Test A: allocate until full -> should stall
    // ----------------------------------------------------------
    $display("TEST A: allocate all free regs, then expect stall");

    // Allocate exactly exp_free_count regs
    // Use rd=1 repeatedly (fine: each rename allocates a new phys reg)
    while (exp_free_count > 0) begin
      send_rename(5'd0, 5'd0, 5'd1, 1'b1, 1'b0);
    end

    // Now freelist empty: in_ready should go low for regwrite rd!=0
    @(negedge clk);
    in_valid = 1'b1;
    in_rs1   = 5'd0;
    in_rs2   = 5'd0;
    in_rd    = 5'd1;
    in_ctrl  = mk_ctrl(1'b1, 1'b0, 1'b0, 1'b0, 1'b0);
    @(negedge clk);
    if (in_ready !== 1'b0) begin
      $display("FAIL: expected in_ready=0 when freelist empty");
      $stop;
    end
    in_valid = 1'b0;

    $display("PASS: stall when freelist empty");

    // ----------------------------------------------------------
    // Test B: commit frees regs -> in_ready resumes
    // We'll free a handful by committing the *old_prd* chain.
    // Because we overwrote arch reg 1 many times, most old_prd >= NUM_ARCH_REGS
    // and will be freed back into FIFO.
    // ----------------------------------------------------------
    $display("TEST B: commit frees regs, expect in_ready resumes");

    // Commit 10 times: old_prd should free (except the very first old_prd=1)
    // We don't have a full ROB model here; we just mimic commit traffic.
    // We will free phys regs: start from the current exp_map[1] chain is not tracked here,
    // so we just free a known-valid phys reg ID >= NUM_ARCH_REGS.
    // Choose some IDs that must have been allocated: NUM_ARCH_REGS .. NUM_ARCH_REGS+9.
    for (i = 0; i < 10; i = i + 1) begin
      do_commit(5'd1, (`NUM_ARCH_REGS + i), (`NUM_ARCH_REGS + i)); // free old_prd back
    end

    // Now we should be able to accept again
    @(negedge clk);
    in_valid = 1'b1;
    in_rd    = 5'd1;
    in_ctrl  = mk_ctrl(1'b1, 1'b0, 1'b0, 1'b0, 1'b0);
    @(negedge clk);
    if (in_ready !== 1'b1) begin
      $display("FAIL: expected in_ready=1 after freeing regs via commit");
      $stop;
    end
    in_valid = 1'b0;

    $display("PASS: in_ready resumes after commit frees");

    // ----------------------------------------------------------
    // Test C: checkpoint/restore sanity (no commits between)
    // ----------------------------------------------------------
    $display("TEST C: checkpoint + restore (no commits between)");

    // Fire a branch (causes checkpoint creation inside DUT),
    // we also snapshot our expected model right after the branch fires.
    send_rename(5'd2, 5'd3, 5'd4, 1'b1, 1'b1); // regwrite + branch flag set
    take_checkpoint();

    // Do a few speculative renames after the branch
    send_rename(5'd4, 5'd0, 5'd5, 1'b1, 1'b0);
    send_rename(5'd5, 5'd0, 5'd6, 1'b1, 1'b0);

    // Now restore
    @(negedge clk);
    checkpoint_restore = 1'b1;
    @(posedge clk);
    @(negedge clk);
    checkpoint_restore = 1'b0;

    // Restore our expected model too
    restore_checkpoint_model();

    // After restore, a rename should behave as if the speculative ones never happened.
    // This checks mapping/freelist pointers are back to checkpoint.
    send_rename(5'd4, 5'd0, 5'd5, 1'b1, 1'b0);

    $display("PASS: checkpoint/restore sanity");

    $display("ALL TESTS PASSED");
    $finish;
  end

endmodule
