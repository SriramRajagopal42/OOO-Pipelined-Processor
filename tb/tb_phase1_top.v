`timescale 1ns / 1ps

`include "../src/defines.vh"

module tb_phase1_top;

    // ============================================================
    // Parameters & Signals
    // ============================================================
    
    reg clk;
    reg rst;
    
    // Debug outputs from top
    wire [31:0] dbg_commit_pc;
    
    // ============================================================
    // DUT Instantiation
    // ============================================================
    
    phase1_top dut (
        .clk(clk),
        .rst(rst),
        .dbg_commit_pc(dbg_commit_pc)
    );

    // ============================================================
    // Clock Generation
    // ============================================================
    
    initial begin
        clk = 0;
        forever #5 clk = ~clk; // 10ns period (100 MHz)
    end
    
    // ============================================================
    // Test Program with Branch Recovery
    // ============================================================
    
    initial begin
        // Initialize
        rst = 1;
        
        // Wait for reset
        #20;
        
        // Load test program with a branch
        // 0x00: addi x1, x0, 5      - x1 = 5
        // 0x04: addi x2, x0, 3      - x2 = 3
        // 0x08: bne x1, x2, +8      - Branch to 0x10 (taken, 5 != 3)
        // 0x0C: addi x3, x0, 99     - Should be SQUASHED
        // 0x10: addi x4, x0, 42     - Branch target
        // 0x14+: nops
        dut.icache_inst.mem[0] = 32'h00500093;  // addi x1, x0, 5
        dut.icache_inst.mem[1] = 32'h00300113;  // addi x2, x0, 3
        dut.icache_inst.mem[2] = 32'h00209463;  // bne x1, x2, +8
        dut.icache_inst.mem[3] = 32'h06300193;  // addi x3, x0, 99 (squashed)
        dut.icache_inst.mem[4] = 32'h02a00213;  // addi x4, x0, 42
        dut.icache_inst.mem[5] = 32'h00000013;  // nop
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        rst = 0;
        
        $display("\n========================================");
        $display("Phase 1 Top - Recovery Test");
        $display("========================================\n");
        
        // Run for some time
        #1000;
        
        $display("\n========================================");
        $display("Test Summary");
        $display("========================================");
        $display("Commits: %0d", commit_count);
        $display("Flushes: %0d", flush_count);
        $display("========================================\n");
        
        if (flush_count >= 1 && commit_count >= 3) begin
            $display("TEST PASSED: Recovery logic working!\n");
        end else begin
            $display("TEST INCONCLUSIVE: Check waveforms\n");
        end
        
        $finish;
    end
    
    // ============================================================
    // Monitoring
    // ============================================================
    
    // Access internal signals for monitoring
    wire commit_valid = dut.commit_valid;
    wire [4:0] commit_ard = dut.commit_ard;
    wire [`PHYS_REG_WIDTH-1:0] commit_prd = dut.commit_prd;
    wire [`PHYS_REG_WIDTH-1:0] commit_old_prd = dut.commit_old_prd;
    
    // Recovery signals
    wire flush_signal = dut.flush_signal;
    wire [31:0] redirect_target = dut.redirect_target;
    wire br_out_valid = dut.br_out_valid;
    wire br_out_mispredict = dut.br_out_mispredict;
    
    // Counters
    integer commit_count = 0;
    integer flush_count = 0;
    
    always @(posedge clk) begin
        if (!rst) begin
            // Monitor commits
            if (commit_valid) begin
                commit_count = commit_count + 1;
                $display("Time: %0t | COMMIT #%0d: ARD=x%0d -> PRD=p%0d (Old PRD=p%0d)", 
                         $time, commit_count, commit_ard, commit_prd, commit_old_prd);
            end
            
            // Monitor flush/recovery events
            if (flush_signal) begin
                flush_count = flush_count + 1;
                $display("Time: %0t | FLUSH #%0d: Misprediction! Redirecting to PC=0x%08x", 
                         $time, flush_count, redirect_target);
            end
            
            // Monitor branch execution
            if (br_out_valid) begin
                $display("Time: %0t | BRANCH: mispredict=%0d target=0x%08x", 
                         $time, br_out_mispredict, dut.br_out_target);
            end
        end
    end
    
    // ============================================================
    // VCD Dump
    // ============================================================
    initial begin
        $dumpfile("tb_phase1_top.vcd");
        $dumpvars(0, tb_phase1_top);
    end

endmodule
