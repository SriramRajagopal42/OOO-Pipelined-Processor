`timescale 1ns/1ps
`include "defines.vh"

module execute_tb;

  logic clk, rst, flush;
  initial clk = 0;
  always #5 clk = ~clk;

  localparam CTRL_WIDTH = 19;

  logic alu_valid;
  logic [`XLEN-1:0] alu_pc, alu_imm;
  logic [`PHYS_REG_WIDTH-1:0] alu_prs1, alu_prs2, alu_prd;
  logic [`ROB_IDX_WIDTH-1:0]  alu_rob_tag;
  logic [CTRL_WIDTH-1:0]      alu_ctrl;

  logic br_valid;
  logic [`XLEN-1:0] br_pc, br_imm;
  logic [`PHYS_REG_WIDTH-1:0] br_prs1, br_prs2, br_prd;
  logic [`ROB_IDX_WIDTH-1:0]  br_rob_tag;
  logic [CTRL_WIDTH-1:0]      br_ctrl;

  logic lsu_valid;
  logic [`XLEN-1:0] lsu_pc, lsu_imm;
  logic [`PHYS_REG_WIDTH-1:0] lsu_prs1, lsu_prs2, lsu_prd;
  logic [`ROB_IDX_WIDTH-1:0]  lsu_rob_tag;
  logic [CTRL_WIDTH-1:0]      lsu_ctrl;

  wire [`PHYS_REG_WIDTH-1:0] prf_raddr1, prf_raddr2, prf_raddr3, prf_raddr4;
  logic [`XLEN-1:0]          prf_rdata1, prf_rdata2, prf_rdata3, prf_rdata4;

  wire alu_out_valid;
  wire [`XLEN-1:0] alu_out_result;
  wire [`PHYS_REG_WIDTH-1:0] alu_out_prd;
  wire [`ROB_IDX_WIDTH-1:0]  alu_out_rob_tag;

  wire br_out_valid;
  wire br_out_mispredict;
  wire [`XLEN-1:0] br_out_target;
  wire [`XLEN-1:0] br_out_result;
  wire [`PHYS_REG_WIDTH-1:0] br_out_prd;
  wire [`ROB_IDX_WIDTH-1:0]  br_out_rob_tag;

  wire lsu_out_valid;
  wire [`XLEN-1:0] lsu_out_result;
  wire [`PHYS_REG_WIDTH-1:0] lsu_out_prd;
  wire [`ROB_IDX_WIDTH-1:0]  lsu_out_rob_tag;

  execute #(.CTRL_WIDTH(CTRL_WIDTH)) dut (
    .clk(clk),
    .rst(rst),
    .flush(flush),

    .alu_valid(alu_valid), .alu_pc(alu_pc), .alu_imm(alu_imm),
    .alu_prs1(alu_prs1), .alu_prs2(alu_prs2), .alu_prd(alu_prd),
    .alu_rob_tag(alu_rob_tag), .alu_ctrl(alu_ctrl),

    .br_valid(br_valid), .br_pc(br_pc), .br_imm(br_imm),
    .br_prs1(br_prs1), .br_prs2(br_prs2), .br_prd(br_prd),
    .br_rob_tag(br_rob_tag), .br_ctrl(br_ctrl),

    .lsu_valid(lsu_valid), .lsu_pc(lsu_pc), .lsu_imm(lsu_imm),
    .lsu_prs1(lsu_prs1), .lsu_prs2(lsu_prs2), .lsu_prd(lsu_prd),
    .lsu_rob_tag(lsu_rob_tag), .lsu_ctrl(lsu_ctrl),

    .prf_raddr1(prf_raddr1), .prf_rdata1(prf_rdata1),
    .prf_raddr2(prf_raddr2), .prf_rdata2(prf_rdata2),
    .prf_raddr3(prf_raddr3), .prf_rdata3(prf_rdata3),
    .prf_raddr4(prf_raddr4), .prf_rdata4(prf_rdata4),

    .alu_out_valid(alu_out_valid), .alu_out_result(alu_out_result),
    .alu_out_prd(alu_out_prd), .alu_out_rob_tag(alu_out_rob_tag),

    .br_out_valid(br_out_valid), .br_out_mispredict(br_out_mispredict),
    .br_out_target(br_out_target), .br_out_result(br_out_result),
    .br_out_prd(br_out_prd), .br_out_rob_tag(br_out_rob_tag),

    .lsu_out_valid(lsu_out_valid), .lsu_out_result(lsu_out_result),
    .lsu_out_prd(lsu_out_prd), .lsu_out_rob_tag(lsu_out_rob_tag)
  );

  task automatic drive_alu(input [3:0] aluop, input int a, input int b, input int imm, input bit use_imm, input int expect);
    begin
      alu_ctrl = '0;
      alu_ctrl[9:6] = aluop;
      alu_ctrl[`C_ALUSRC_IMM] = use_imm;

      prf_rdata1 = a;
      prf_rdata2 = b;
      alu_imm    = imm;

      alu_valid = 1'b1;
      @(posedge clk);
      alu_valid = 1'b0;

      #1;
      if (!alu_out_valid) $fatal(1, "ALU out_valid not asserted");
      if (alu_out_result !== expect) $fatal(1, "ALU result mismatch: got %0d expect %0d", alu_out_result, expect);
      $display("[EXEC_TB] ALU op=%0d PASS (got %0d)", aluop, alu_out_result);
    end
  endtask

  task automatic drive_branch_eq(input int a, input int b, input bit expect_taken);
    begin
      br_ctrl = '0;
      br_ctrl[`C_BRANCH] = 1'b1;
      br_ctrl[`C_BR_TYPE_H:`C_BR_TYPE_L] = `BR_EQ;

      prf_rdata3 = a;
      prf_rdata4 = b;

      br_valid = 1'b1;
      @(posedge clk);
      br_valid = 1'b0;

      #1;
      if (!br_out_valid) $fatal(1, "BR out_valid not asserted");
      if (br_out_mispredict !== expect_taken) $fatal(1, "BR mispredict mismatch: got %0d expect %0d", br_out_mispredict, expect_taken);
      $display("[EXEC_TB] BR_EQ PASS (mispredict/taken=%0d)", br_out_mispredict);
    end
  endtask

  initial begin
    rst = 1; flush = 0;
    alu_valid = 0; br_valid = 0; lsu_valid = 0;
    alu_pc = 0; br_pc = 0; lsu_pc = 0;
    alu_prs1 = 0; alu_prs2 = 0; br_prs1 = 0; br_prs2 = 0; lsu_prs1 = 0; lsu_prs2 = 0;
    alu_prd = 1; br_prd = 2; lsu_prd = 3;
    alu_rob_tag = 0; br_rob_tag = 0; lsu_rob_tag = 0;
    prf_rdata1 = 0; prf_rdata2 = 0; prf_rdata3 = 0; prf_rdata4 = 0;
    alu_ctrl = '0; br_ctrl = '0; lsu_ctrl = '0;
    alu_imm = 0; br_imm = 0; lsu_imm = 0;

    repeat (3) @(posedge clk);
    rst = 0;

    drive_alu(`ALU_ADD, 10, 7, 0, 0, 17);
    drive_alu(`ALU_SUB, 10, 7, 0, 0, 3);
    drive_alu(`ALU_AND, 8'hF0, 8'h0F, 0, 0, 0);
    drive_alu(`ALU_OR,  8'hF0, 8'h0F, 0, 0, 8'hFF);
    drive_alu(`ALU_SRA, -16, 2, 0, 0, -4);
    drive_alu(`ALU_ADD, 5, 999, 3, 1, 8);

    drive_branch_eq(12, 12, 1'b1);
    drive_branch_eq(12, 13, 1'b0);

    $display("\n[EXEC_TB] ALL PASS\n");
    $finish;
  end

endmodule
