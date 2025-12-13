`timescale 1ns/1ps
`include "defines.vh"

module dispatch_tb;

  logic clk, rst, flush;
  initial clk = 0;
  always #5 clk = ~clk;

  localparam CTRL_WIDTH = 19;

  logic in_valid;
  wire  in_ready;
  logic [`XLEN-1:0] in_pc, in_instr, in_imm;
  logic [`PHYS_REG_WIDTH-1:0] in_prs1, in_prs2, in_prd, in_old_prd;
  logic [4:0] in_ard;
  logic [CTRL_WIDTH-1:0] in_ctrl;

  wire alu_issue_valid;
  wire [`XLEN-1:0] alu_issue_pc, alu_issue_imm;
  wire [`PHYS_REG_WIDTH-1:0] alu_issue_prs1, alu_issue_prs2, alu_issue_prd;
  wire [`ROB_IDX_WIDTH-1:0]  alu_issue_rob_tag;
  wire [CTRL_WIDTH-1:0]      alu_issue_ctrl;

  wire br_issue_valid;
  wire [`XLEN-1:0] br_issue_pc, br_issue_imm;
  wire [`PHYS_REG_WIDTH-1:0] br_issue_prs1, br_issue_prs2, br_issue_prd;
  wire [`ROB_IDX_WIDTH-1:0]  br_issue_rob_tag;
  wire [CTRL_WIDTH-1:0]      br_issue_ctrl;

  wire lsu_issue_valid;
  wire [`XLEN-1:0] lsu_issue_pc, lsu_issue_imm;
  wire [`PHYS_REG_WIDTH-1:0] lsu_issue_prs1, lsu_issue_prs2, lsu_issue_prd;
  wire [`ROB_IDX_WIDTH-1:0]  lsu_issue_rob_tag;
  wire [CTRL_WIDTH-1:0]      lsu_issue_ctrl;

  logic wb_alu_valid;
  logic [`PHYS_REG_WIDTH-1:0] wb_alu_prd;
  logic [`XLEN-1:0] wb_alu_result;

  logic wb_br_valid;
  logic [`PHYS_REG_WIDTH-1:0] wb_br_prd;
  logic [`XLEN-1:0] wb_br_result;

  logic wb_lsu_valid;
  logic [`PHYS_REG_WIDTH-1:0] wb_lsu_prd;
  logic [`XLEN-1:0] wb_lsu_result;

  wire commit_valid;
  wire [4:0] commit_ard;
  wire [`PHYS_REG_WIDTH-1:0] commit_prd;

  dispatch #(.CTRL_WIDTH(CTRL_WIDTH)) dut (
    .clk(clk),
    .rst(rst),

    .in_valid(in_valid),
    .in_ready(in_ready),
    .in_pc(in_pc),
    .in_instr(in_instr),
    .in_imm(in_imm),
    .in_prs1(in_prs1),
    .in_prs2(in_prs2),
    .in_prd(in_prd),
    .in_old_prd(in_old_prd),
    .in_ard(in_ard),
    .in_ctrl(in_ctrl),

    .flush(flush),

    .alu_issue_valid(alu_issue_valid),
    .alu_issue_pc(alu_issue_pc),
    .alu_issue_imm(alu_issue_imm),
    .alu_issue_prs1(alu_issue_prs1),
    .alu_issue_prs2(alu_issue_prs2),
    .alu_issue_prd(alu_issue_prd),
    .alu_issue_rob_tag(alu_issue_rob_tag),
    .alu_issue_ctrl(alu_issue_ctrl),

    .br_issue_valid(br_issue_valid),
    .br_issue_pc(br_issue_pc),
    .br_issue_imm(br_issue_imm),
    .br_issue_prs1(br_issue_prs1),
    .br_issue_prs2(br_issue_prs2),
    .br_issue_prd(br_issue_prd),
    .br_issue_rob_tag(br_issue_rob_tag),
    .br_issue_ctrl(br_issue_ctrl),

    .lsu_issue_valid(lsu_issue_valid),
    .lsu_issue_pc(lsu_issue_pc),
    .lsu_issue_imm(lsu_issue_imm),
    .lsu_issue_prs1(lsu_issue_prs1),
    .lsu_issue_prs2(lsu_issue_prs2),
    .lsu_issue_prd(lsu_issue_prd),
    .lsu_issue_rob_tag(lsu_issue_rob_tag),
    .lsu_issue_ctrl(lsu_issue_ctrl),

    .wb_alu_valid(wb_alu_valid),
    .wb_alu_prd(wb_alu_prd),
    .wb_alu_result(wb_alu_result),

    .wb_br_valid(wb_br_valid),
    .wb_br_prd(wb_br_prd),
    .wb_br_result(wb_br_result),

    .wb_lsu_valid(wb_lsu_valid),
    .wb_lsu_prd(wb_lsu_prd),
    .wb_lsu_result(wb_lsu_result),

    .commit_valid(commit_valid),
    .commit_ard(commit_ard),
    .commit_prd(commit_prd)
  );

  task automatic push_instr(
    input int pc,
    input int prs1,
    input int prs2,
    input int prd,
    input int ard,
    input bit regwrite
  );
    begin
      in_ctrl = '0;
      in_ctrl[`C_REGWRITE] = regwrite;

      in_pc      = pc;
      in_instr   = 32'hDEAD_BEEF;
      in_imm     = 0;
      in_prs1    = prs1;
      in_prs2    = prs2;
      in_prd     = prd;
      in_old_prd = 0;
      in_ard     = ard;

      while (!in_ready) @(posedge clk);

      @(negedge clk);
      in_valid = 1'b1;
      @(negedge clk);
      in_valid = 1'b0;
    end
  endtask

  initial begin
    rst = 1;
    flush = 0;

    in_valid = 0;
    in_pc = 0; in_instr = 0; in_imm = 0;
    in_prs1 = 0; in_prs2 = 0; in_prd = 0; in_old_prd = 0;
    in_ard = 0; in_ctrl = '0;

    wb_alu_valid = 0; wb_alu_prd = 0; wb_alu_result = 0;
    wb_br_valid  = 0; wb_br_prd  = 0; wb_br_result  = 0;
    wb_lsu_valid = 0; wb_lsu_prd = 0; wb_lsu_result = 0;

    repeat (4) @(posedge clk);
    rst = 0;

    $display("\n[DISPATCH_TB] push producer (prd=40), then consumer uses prs1=40\n");

    push_instr(32'h0, 0, 0, 40, 1, 1'b1);
    push_instr(32'h4, 40, 0, 41, 2, 1'b1);

    repeat (6) @(posedge clk);

    if (alu_issue_valid) begin
      $fatal(1, "[DISPATCH_TB] ERROR: consumer issued too early (before wakeup)");
    end else begin
      $display("[DISPATCH_TB] OK: no premature issue before wakeup");
    end

    @(negedge clk);
    wb_alu_valid  = 1'b1;
    wb_alu_prd    = 40;
    wb_alu_result = 32'h1234;
    @(negedge clk);
    wb_alu_valid  = 1'b0;

    repeat (10) begin
      @(posedge clk);
      if (alu_issue_valid) begin
        $display("[DISPATCH_TB] PASS: issued after wakeup prs1=%0d prd=%0d rob=%0d",
                 alu_issue_prs1, alu_issue_prd, alu_issue_rob_tag);
        $finish;
      end
    end

    $fatal(1, "[DISPATCH_TB] TIMEOUT: never saw issue after wakeup");
  end

endmodule
