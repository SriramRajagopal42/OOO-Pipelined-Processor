`timescale 1ns/1ps
`include "defines.vh"

module tb_smoke_top;

  logic clk;
  logic rst;

  initial clk = 0;
  always #5 clk = ~clk;

  wire [31:0] dbg_commit_pc;

  phase1_top dut (
    .clk(clk),
    .rst(rst),
    .dbg_commit_pc(dbg_commit_pc)
  );

  // Recovery signal monitoring
  wire flush_signal = dut.flush_signal;
  wire [31:0] redirect_target = dut.redirect_target;

  // ----------------------------
  // Program init (matches your icache.mem[])
  // ----------------------------
  initial begin
    rst = 1'b1;
    repeat (5) @(posedge clk);
    rst = 1'b0;

    // Overwrite anything read by $readmemh("program.hex")
    // addr is WORD index (pc[...:2]) which matches your fetch->icache_addr behavior.

    // addi x1, x0, 5   => 0x00500093
    // addi x2, x1, 3   => 0x00308113
    // addi x3, x2, 1   => 0x00110193
    // nop              => 0x00000013
    dut.icache_inst.mem[0] = 32'h0050_0093;
    dut.icache_inst.mem[1] = 32'h0030_8113;
    dut.icache_inst.mem[2] = 32'h0011_0193;
    dut.icache_inst.mem[3] = 32'h0000_0013;
    dut.icache_inst.mem[4] = 32'h0000_0013;
    dut.icache_inst.mem[5] = 32'h0000_0013;

    $display("\n[SMOKE] starting...\n");
  end

  int commit_count = 0;
  int wb_count     = 0;
  int flush_count  = 0;

  always @(posedge clk) begin
    if (!rst) begin
      // Monitor flush/recovery events
      if (flush_signal) begin
        flush_count++;
        $display("[FLUSH] Misprediction recovery! Redirecting to PC=0x%08x", redirect_target);
      end

      if (dut.fetch_out_valid && dut.fetch_out_ready) begin
        $display("[F] pc=%08x instr=%08x", dut.fetch_out_pc, dut.fetch_out_instr);
      end

      if (dut.alu_iss_valid) $display("[ISS] ALU  pc=%08x prs1=%0d prs2=%0d prd=%0d rob=%0d",
                                      dut.alu_iss_pc, dut.alu_iss_prs1, dut.alu_iss_prs2, dut.alu_iss_prd, dut.alu_iss_rob);
      if (dut.lsu_iss_valid) $display("[ISS] LSU  pc=%08x prs1=%0d prs2=%0d prd=%0d rob=%0d",
                                      dut.lsu_iss_pc, dut.lsu_iss_prs1, dut.lsu_iss_prs2, dut.lsu_iss_prd, dut.lsu_iss_rob);
      if (dut.br_iss_valid)  $display("[ISS] BR   pc=%08x prs1=%0d prs2=%0d prd=%0d rob=%0d",
                                      dut.br_iss_pc, dut.br_iss_prs1, dut.br_iss_prs2, dut.br_iss_prd, dut.br_iss_rob);

      if (dut.alu_out_valid) begin
        wb_count++;
        $display("[WB] ALU  prd=%0d result=%08x rob=%0d", dut.alu_out_prd, dut.alu_out_result, dut.alu_out_rob);
      end
      if (dut.br_out_valid) begin
        wb_count++;
        $display("[WB] BR   prd=%0d result=%08x rob=%0d mis=%0d tgt=%08x",
                 dut.br_out_prd, dut.br_out_result, dut.br_out_rob, dut.br_out_mispredict, dut.br_out_target);
      end
      if (dut.lsu_out_valid) begin
        wb_count++;
        $display("[WB] LSU  prd=%0d result=%08x rob=%0d", dut.lsu_out_prd, dut.lsu_out_result, dut.lsu_out_rob);
      end

      if (dut.commit_valid) begin
        commit_count++;
        $display("[C]  ard=%0d prd=%0d", dut.commit_ard, dut.commit_prd);
      end

      if (commit_count >= 1 && wb_count >= 1) begin
        $display("\n[SMOKE] PASS: saw >=1 writeback and >=1 commit");
        $display("[SMOKE] Stats: commits=%0d, writebacks=%0d, flushes=%0d\n", 
                 commit_count, wb_count, flush_count);
        $finish;
      end
    end
  end

  initial begin
    repeat (300) @(posedge clk);
    $display("\n[SMOKE] TIMEOUT (no pass condition met)\n");
    $finish;
  end

  // VCD dump for waveforms
  initial begin
    $dumpfile("tb_smoke_top.vcd");
    $dumpvars(0, tb_smoke_top);
  end

endmodule
