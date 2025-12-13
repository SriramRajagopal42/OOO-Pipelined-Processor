`timescale 1ns/1ps
`include "defines.vh"

module rename_tb;

  reg clk, rst;

  // inputs
  reg in_valid;
  wire in_ready;
  reg [`XLEN-1:0] in_pc, in_instr, in_imm;
  reg [4:0] in_rs1, in_rs2, in_rd;
  reg [18:0] in_ctrl;

  // outputs
  wire out_valid;
  reg  out_ready;
  wire [`XLEN-1:0] out_pc, out_instr, out_imm;
  wire [`PHYS_REG_WIDTH-1:0] out_prs1, out_prs2, out_prd, out_old_prd;
  wire [4:0] out_ard;
  wire [`ROB_IDX_WIDTH-1:0] out_rob_tag;
  wire [18:0] out_ctrl;

  // commit
  reg commit_valid;
  reg [4:0] commit_ard;
  reg [`PHYS_REG_WIDTH-1:0] commit_prd;
  reg [`PHYS_REG_WIDTH-1:0] commit_old_prd;

  reg branch_mispredict;
  reg checkpoint_restore;

  rename dut (
    .clk(clk), .rst(rst),

    .in_valid(in_valid), .in_ready(in_ready),
    .in_pc(in_pc), .in_instr(in_instr), .in_imm(in_imm),
    .in_rs1(in_rs1), .in_rs2(in_rs2), .in_rd(in_rd), .in_ctrl(in_ctrl),

    .out_valid(out_valid), .out_ready(out_ready),
    .out_pc(out_pc), .out_instr(out_instr), .out_imm(out_imm),
    .out_prs1(out_prs1), .out_prs2(out_prs2), .out_prd(out_prd),
    .out_old_prd(out_old_prd), .out_ard(out_ard), .out_rob_tag(out_rob_tag),
    .out_ctrl(out_ctrl),

    .commit_valid(commit_valid), .commit_ard(commit_ard),
    .commit_prd(commit_prd), .commit_old_prd(commit_old_prd),

    .branch_mispredict(branch_mispredict),
    .checkpoint_restore(checkpoint_restore)
  );

  initial clk = 0;
  always #5 clk = ~clk;

  // store old_prd values that should become freeable after the 2nd+ rename of same ARD
  integer k;
  reg [`PHYS_REG_WIDTH-1:0] old_prd_log [0:31];
  integer old_cnt;

  task send_rename_rd1;
    begin
      // 1-cycle pulse, out_ready=1 so in_ready should allow fire if freelist ok
      @(negedge clk);
      in_valid = 1'b1;
      in_pc    = in_pc + 4;
      in_rs1   = 5'd0;
      in_rs2   = 5'd0;
      in_rd    = 5'd1;              // keep renaming x1 repeatedly
      in_ctrl  = 19'b0;
      in_ctrl[`C_REGWRITE] = 1'b1;  // needs_preg
      @(negedge clk);
      in_valid = 1'b0;

      // capture outputs after they register
      @(posedge clk);
      if (out_valid) begin
        // starting from the 2nd rename of x1, old_prd should be >= NUM_ARCH_REGS (freeable)
        if (out_old_prd >= `NUM_ARCH_REGS) begin
          old_prd_log[old_cnt] = out_old_prd;
          old_cnt = old_cnt + 1;
        end
        $display("[REN] new_prd=%0d old_prd=%0d free_count=%0d", out_prd, out_old_prd, dut.free_count);
      end
    end
  endtask

  task do_commit_free(input [`PHYS_REG_WIDTH-1:0] oldp, input [`PHYS_REG_WIDTH-1:0] newp);
    begin
      @(negedge clk);
      commit_valid   = 1'b1;
      commit_ard     = 5'd1;
      commit_prd     = newp;
      commit_old_prd = oldp;
      @(negedge clk);
      commit_valid   = 1'b0;
    end
  endtask

  integer allocs;
  reg [`PHYS_REG_WIDTH-1:0] last_new_prd;

  initial begin
    // init
    rst = 1;
    in_valid = 0;
    out_ready = 1;
    in_pc = 0; in_instr = 0; in_imm = 0;
    in_rs1 = 0; in_rs2 = 0; in_rd = 0;
    in_ctrl = 0;

    commit_valid = 0; commit_ard = 0; commit_prd = 0; commit_old_prd = 0;
    branch_mispredict = 0; checkpoint_restore = 0;

    old_cnt = 0;
    last_new_prd = 0;
    allocs = 0;

    repeat (4) @(posedge clk);
    rst = 0;

    // allocate a bunch by repeatedly renaming x1
    for (k = 0; k < 12; k = k + 1) begin
      send_rename_rd1();
      allocs = allocs + 1;
      last_new_prd = out_prd;
    end

    $display("\n[REN_TB] freeing %0d old PRDs via commit...\n", old_cnt);

    // commit frees of all old PRDs we recorded
    for (k = 0; k < old_cnt; k = k + 1) begin
      do_commit_free(old_prd_log[k], last_new_prd);
      @(posedge clk);
      $display("[COMMIT] freed old_prd=%0d free_count=%0d", old_prd_log[k], dut.free_count);
    end

    // allocate again to ensure freed regs re-appear (FIFO behavior depends on your freelist)
    $display("\n[REN_TB] reallocating after frees...\n");
    for (k = 0; k < 6; k = k + 1) begin
      send_rename_rd1();
    end

    $display("\n[REN_TB] DONE\n");
    $finish;
  end

endmodule
