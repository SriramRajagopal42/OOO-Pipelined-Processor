`timescale 1ns/1ps
`include "defines.vh"

// ============================================================
// Recovery Testbench
// Tests misprediction recovery for branches and jumps
// ============================================================

module tb_recovery;

    // ============================================================
    // Clock and Reset
    // ============================================================
    logic clk;
    logic rst;
    
    initial clk = 0;
    always #5 clk = ~clk; // 100 MHz clock
    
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
    // Test Monitoring Signals
    // ============================================================
    wire flush_signal = dut.flush_signal;
    wire [31:0] redirect_target = dut.redirect_target;
    wire [31:0] fetch_pc = dut.fetch_inst.pc_r;
    
    wire commit_valid = dut.commit_valid;
    wire [4:0] commit_ard = dut.commit_ard;
    wire [`PHYS_REG_WIDTH-1:0] commit_prd = dut.commit_prd;
    
    wire br_out_valid = dut.br_out_valid;
    wire br_out_mispredict = dut.br_out_mispredict;
    wire [31:0] br_out_target = dut.br_out_target;
    
    // Branch predictor signals
    wire bp_pred_valid = dut.bp_pred_valid;
    wire bp_pred_taken = dut.bp_pred_taken;
    wire bp_update_valid = dut.bp_update_valid;
    
    // ============================================================
    // Test Counters and State
    // ============================================================
    int commit_count = 0;
    int flush_count = 0;
    int test_phase = 0;
    string test_name = "INIT";
    
    // Expected values for verification
    logic [31:0] expected_redirect_pc;
    logic expect_flush;
    
    // ============================================================
    // Test Result Tracking
    // ============================================================
    int tests_passed = 0;
    int tests_failed = 0;
    
    task automatic check_result(string check_name, logic condition);
        if (condition) begin
            $display("[PASS] %s", check_name);
            tests_passed++;
        end else begin
            $display("[FAIL] %s", check_name);
            tests_failed++;
        end
    endtask
    
    // ============================================================
    // Monitor: Track flushes, commits, and predictions
    // ============================================================
    always @(posedge clk) begin
        if (!rst) begin
            // Track flush events
            if (flush_signal) begin
                flush_count++;
                $display("[FLUSH #%0d] Time=%0t | Redirect to PC=0x%08x", 
                         flush_count, $time, redirect_target);
            end
            
            // Track commits
            if (commit_valid) begin
                commit_count++;
                $display("[COMMIT #%0d] Time=%0t | ARD=x%0d -> PRD=p%0d", 
                         commit_count, $time, commit_ard, commit_prd);
            end
            
            // Track branch execution with prediction info
            if (br_out_valid) begin
                $display("[BRANCH] Time=%0t | Mispredict=%0d Target=0x%08x", 
                         $time, br_out_mispredict, br_out_target);
            end
            
            // Track BTB updates
            if (bp_update_valid) begin
                $display("[BTB_UPDATE] Time=%0t | PC=0x%08x Taken=%0d Target=0x%08x", 
                         $time, dut.bp_update_pc, dut.bp_update_taken, dut.bp_update_target);
            end
        end
    end
    
    // ============================================================
    // TEST 1: Branch Taken (BNE) - Should trigger flush
    // ============================================================
    // Program:
    //   0x00: addi x1, x0, 5      # x1 = 5
    //   0x04: addi x2, x0, 3      # x2 = 3  
    //   0x08: bne x1, x2, +8      # Branch to 0x10 (x1 != x2, so taken)
    //   0x0C: addi x3, x0, 99     # Should be squashed
    //   0x10: addi x4, x0, 42     # Target - should execute
    //   0x14: nop
    
    task automatic test1_branch_taken();
        test_name = "TEST1_BRANCH_TAKEN";
        $display("\n========================================");
        $display("[%s] Testing BNE branch taken scenario", test_name);
        $display("========================================\n");
        
        // Load program
        dut.icache_inst.mem[0] = 32'h00500093;  // addi x1, x0, 5
        dut.icache_inst.mem[1] = 32'h00300113;  // addi x2, x0, 3
        dut.icache_inst.mem[2] = 32'h00209463;  // bne x1, x2, +8 (to addr 0x10)
        dut.icache_inst.mem[3] = 32'h06300193;  // addi x3, x0, 99 (should be squashed)
        dut.icache_inst.mem[4] = 32'h02a00213;  // addi x4, x0, 42 (branch target)
        dut.icache_inst.mem[5] = 32'h00000013;  // nop
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset and run
        rst = 0;
        
        // Wait for commits and check for flush
        repeat (100) @(posedge clk);
        
        // Verify results
        check_result("TEST1: At least one flush occurred", flush_count >= 1);
        check_result("TEST1: Multiple instructions committed", commit_count >= 3);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // TEST 2: Branch Not Taken (BEQ with unequal operands)
    // ============================================================
    // Program:
    //   0x00: addi x1, x0, 5      # x1 = 5
    //   0x04: addi x2, x0, 3      # x2 = 3
    //   0x08: beq x1, x2, +8      # Branch to 0x10 (x1 != x2, NOT taken)
    //   0x0C: addi x3, x0, 77     # Should execute (fall through)
    //   0x10: addi x4, x0, 42     # Should also execute (sequential)
    //   0x14: nop
    
    task automatic test2_branch_not_taken();
        test_name = "TEST2_BRANCH_NOT_TAKEN";
        $display("\n========================================");
        $display("[%s] Testing BEQ branch not taken scenario", test_name);
        $display("========================================\n");
        
        // Reset
        rst = 1;
        repeat (5) @(posedge clk);
        
        // Load program
        dut.icache_inst.mem[0] = 32'h00500093;  // addi x1, x0, 5
        dut.icache_inst.mem[1] = 32'h00300113;  // addi x2, x0, 3
        dut.icache_inst.mem[2] = 32'h00208463;  // beq x1, x2, +8 (NOT taken since 5 != 3)
        dut.icache_inst.mem[3] = 32'h04d00193;  // addi x3, x0, 77 (should execute)
        dut.icache_inst.mem[4] = 32'h02a00213;  // addi x4, x0, 42 (should execute)
        dut.icache_inst.mem[5] = 32'h00000013;  // nop
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset
        rst = 0;
        
        // Wait for execution
        repeat (100) @(posedge clk);
        
        // With not-taken prediction, BEQ not taken should NOT cause flush
        check_result("TEST2: No flush for correctly predicted not-taken branch", flush_count == 0);
        check_result("TEST2: Multiple instructions committed", commit_count >= 4);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // TEST 3: JALR Jump - Should always trigger redirect
    // ============================================================
    // Program:
    //   0x00: addi x1, x0, 16     # x1 = 16 (jump target base)
    //   0x04: jalr x2, x1, 0      # Jump to addr 16, x2 = PC+4 = 8
    //   0x08: addi x3, x0, 99     # Should be squashed
    //   0x0C: addi x4, x0, 88     # Should be squashed
    //   0x10: addi x5, x0, 42     # Jump target - should execute
    //   0x14: nop
    
    task automatic test3_jalr();
        test_name = "TEST3_JALR";
        $display("\n========================================");
        $display("[%s] Testing JALR jump scenario", test_name);
        $display("========================================\n");
        
        // Reset
        rst = 1;
        repeat (5) @(posedge clk);
        
        // Load program
        dut.icache_inst.mem[0] = 32'h01000093;  // addi x1, x0, 16
        dut.icache_inst.mem[1] = 32'h00008167;  // jalr x2, x1, 0 (jump to x1+0=16)
        dut.icache_inst.mem[2] = 32'h06300193;  // addi x3, x0, 99 (squashed)
        dut.icache_inst.mem[3] = 32'h05800213;  // addi x4, x0, 88 (squashed)
        dut.icache_inst.mem[4] = 32'h02a00293;  // addi x5, x0, 42 (target)
        dut.icache_inst.mem[5] = 32'h00000013;  // nop
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset
        rst = 0;
        
        // Wait for execution
        repeat (100) @(posedge clk);
        
        // JALR should always cause a redirect (misprediction)
        check_result("TEST3: JALR triggered flush", flush_count >= 1);
        check_result("TEST3: Instructions committed after JALR", commit_count >= 2);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // TEST 4: Sequential Execution (No branches) - Sanity check
    // ============================================================
    // Program: Simple chain of ADDIs
    //   0x00: addi x1, x0, 1
    //   0x04: addi x2, x1, 2
    //   0x08: addi x3, x2, 3
    //   0x0C: addi x4, x3, 4
    //   0x10: nop
    
    task automatic test4_sequential();
        test_name = "TEST4_SEQUENTIAL";
        $display("\n========================================");
        $display("[%s] Testing sequential execution (no branches)", test_name);
        $display("========================================\n");
        
        // Reset
        rst = 1;
        repeat (5) @(posedge clk);
        
        // Load program
        dut.icache_inst.mem[0] = 32'h00100093;  // addi x1, x0, 1
        dut.icache_inst.mem[1] = 32'h00208113;  // addi x2, x1, 2
        dut.icache_inst.mem[2] = 32'h00310193;  // addi x3, x2, 3
        dut.icache_inst.mem[3] = 32'h00418213;  // addi x4, x3, 4
        dut.icache_inst.mem[4] = 32'h00000013;  // nop
        dut.icache_inst.mem[5] = 32'h00000013;  // nop
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset
        rst = 0;
        
        // Wait for execution
        repeat (100) @(posedge clk);
        
        // No branches means no flushes
        check_result("TEST4: No flushes in sequential code", flush_count == 0);
        check_result("TEST4: All 4 ADDIs committed", commit_count >= 4);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // TEST 5: Multiple Branches - Stress test recovery
    // ============================================================
    // Program: Multiple branches back-to-back
    //   0x00: addi x1, x0, 1
    //   0x04: addi x2, x0, 2  
    //   0x08: bne x1, x2, +8   # Taken -> 0x10
    //   0x0C: addi x3, x0, 99  # Squashed
    //   0x10: beq x1, x1, +8   # Taken -> 0x18 (x1 == x1)
    //   0x14: addi x4, x0, 88  # Squashed
    //   0x18: addi x5, x0, 42  # Executes
    
    task automatic test5_multiple_branches();
        test_name = "TEST5_MULTI_BRANCH";
        $display("\n========================================");
        $display("[%s] Testing multiple branches", test_name);
        $display("========================================\n");
        
        // Reset
        rst = 1;
        repeat (5) @(posedge clk);
        
        // Load program
        dut.icache_inst.mem[0] = 32'h00100093;  // addi x1, x0, 1
        dut.icache_inst.mem[1] = 32'h00200113;  // addi x2, x0, 2
        dut.icache_inst.mem[2] = 32'h00209463;  // bne x1, x2, +8 (taken to 0x10)
        dut.icache_inst.mem[3] = 32'h06300193;  // addi x3, x0, 99 (squashed)
        dut.icache_inst.mem[4] = 32'h00108463;  // beq x1, x1, +8 (taken to 0x18)
        dut.icache_inst.mem[5] = 32'h05800213;  // addi x4, x0, 88 (squashed)
        dut.icache_inst.mem[6] = 32'h02a00293;  // addi x5, x0, 42 (executes)
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset
        rst = 0;
        
        // Wait for execution (longer for multiple branches)
        repeat (150) @(posedge clk);
        
        // Should see at least 2 flushes (for the two taken branches)
        check_result("TEST5: Multiple flushes occurred", flush_count >= 2);
        check_result("TEST5: Instructions committed", commit_count >= 3);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // TEST 6: Branch Prediction Learning (Loop)
    // ============================================================
    // Program: A simple loop that executes multiple times
    // The BTB should learn the branch pattern
    //   0x00: addi x1, x0, 3      # x1 = 3 (loop counter)
    //   0x04: addi x2, x0, 0      # x2 = 0
    //   0x08: beq x1, x0, +12     # if x1==0, exit loop (to 0x14)
    //   0x0C: addi x1, x1, -1     # x1--
    //   0x10: beq x0, x0, -8      # unconditional branch back (to 0x08)
    //   0x14: addi x3, x0, 99     # Loop exit
    
    task automatic test6_branch_prediction();
        test_name = "TEST6_BP_LEARNING";
        $display("\n========================================");
        $display("[%s] Testing branch prediction learning (loop)", test_name);
        $display("========================================\n");
        
        // Reset
        rst = 1;
        repeat (5) @(posedge clk);
        
        // Load program (simple loop)
        dut.icache_inst.mem[0] = 32'h00300093;  // addi x1, x0, 3
        dut.icache_inst.mem[1] = 32'h00000113;  // addi x2, x0, 0
        dut.icache_inst.mem[2] = 32'h00008663;  // beq x1, x0, +12 (exit)
        dut.icache_inst.mem[3] = 32'hfff08093;  // addi x1, x1, -1
        dut.icache_inst.mem[4] = 32'hfe000ae3;  // beq x0, x0, -8 (loop back)
        dut.icache_inst.mem[5] = 32'h06300193;  // addi x3, x0, 99 (exit target)
        dut.icache_inst.mem[6] = 32'h00000013;  // nop
        dut.icache_inst.mem[7] = 32'h00000013;  // nop
        
        // Reset counters
        commit_count = 0;
        flush_count = 0;
        
        // Release reset
        rst = 0;
        
        // Wait for loop execution
        repeat (300) @(posedge clk);
        
        // The loop should execute, and BTB should update
        check_result("TEST6: Loop executed with some flushes", flush_count >= 1);
        check_result("TEST6: Instructions committed from loop", commit_count >= 5);
        
        $display("[%s] Commits=%0d, Flushes=%0d\n", test_name, commit_count, flush_count);
    endtask
    
    // ============================================================
    // Main Test Sequence
    // ============================================================
    initial begin
        $display("\n");
        $display("╔════════════════════════════════════════════════════════╗");
        $display("║     RECOVERY & BRANCH PREDICTION TESTBENCH             ║");
        $display("║     Testing dynamic branch prediction (BTB + BHT)      ║");
        $display("╚════════════════════════════════════════════════════════╝");
        $display("\n");
        
        // Initialize
        rst = 1;
        repeat (10) @(posedge clk);
        
        // Run tests
        test1_branch_taken();
        test2_branch_not_taken();
        test3_jalr();
        test4_sequential();
        test5_multiple_branches();
        test6_branch_prediction();
        
        // Final report
        $display("\n");
        $display("╔════════════════════════════════════════════════════════╗");
        $display("║     TEST SUMMARY                                       ║");
        $display("╠════════════════════════════════════════════════════════╣");
        $display("║  Tests Passed: %3d                                     ║", tests_passed);
        $display("║  Tests Failed: %3d                                     ║", tests_failed);
        $display("╚════════════════════════════════════════════════════════╝");
        $display("\n");
        
        if (tests_failed == 0) begin
            $display("✓ ALL TESTS PASSED!\n");
        end else begin
            $display("✗ SOME TESTS FAILED!\n");
        end
        
        $finish;
    end
    
    // ============================================================
    // Timeout watchdog
    // ============================================================
    initial begin
        #10000;
        $display("\n[ERROR] Global timeout - tests took too long!\n");
        $finish;
    end
    
    // ============================================================
    // VCD Dump for waveform viewing
    // ============================================================
    initial begin
        $dumpfile("tb_recovery.vcd");
        $dumpvars(0, tb_recovery);
    end

endmodule

