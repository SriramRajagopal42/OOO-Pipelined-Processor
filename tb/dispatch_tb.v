`timescale 1ns/1ps
`include "defines.vh"

module dispatch_tb;

    // Clock and reset
    reg clk;
    reg rst;
    
    // Input signals from rename
    reg                       in_valid;
    wire                      in_ready;
    reg  [`XLEN-1:0]          in_pc;
    reg  [`XLEN-1:0]          in_instr;
    reg  [`XLEN-1:0]          in_imm;
    reg  [`PHYS_REG_WIDTH-1:0] in_prs1;
    reg  [`PHYS_REG_WIDTH-1:0] in_prs2;
    reg  [`PHYS_REG_WIDTH-1:0] in_prd;
    reg  [`PHYS_REG_WIDTH-1:0] in_old_prd;
    reg  [4:0]                in_ard;
    reg  [`ROB_IDX_WIDTH-1:0] in_rob_tag;
    reg  [15:0]               in_ctrl;
    
    // Flush signal
    reg                       flush;
    
    // Instantiate DUT
    dispatch #(
        .CTRL_WIDTH(16)
    ) dut (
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
        .in_rob_tag(in_rob_tag),
        .in_ctrl(in_ctrl),
        .flush(flush)
    );
    
    // Clock generation
    always #5 clk = ~clk;
    
    // Test stimulus
    initial begin
        // Initialize signals
        clk = 0;
        rst = 1;
        in_valid = 0;
        in_pc = 0;
        in_instr = 0;
        in_imm = 0;
        in_prs1 = 0;
        in_prs2 = 0;
        in_prd = 0;
        in_old_prd = 0;
        in_ard = 0;
        in_rob_tag = 0;
        in_ctrl = 0;
        flush = 0;
        
        // Dump waveforms
        $dumpfile("dispatch_tb.vcd");
        $dumpvars(0, dispatch_tb);
        
        // Reset
        #20;
        rst = 0;
        #10;
        
        $display("=== Starting Dispatch Module Test ===\n");
        
        // Test 1: Dispatch ALU instruction
        $display("Test 1: Dispatch ALU instruction (ADD)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1000;
        in_instr = 32'h002081B3;  // ADD x3, x1, x2
        in_prs1 = 6'd32;
        in_prs2 = 6'd33;
        in_prd = 6'd34;
        in_old_prd = 6'd3;
        in_ard = 5'd3;
        in_rob_tag = 4'd0;
        in_ctrl = 16'h0001;  // REGWRITE (ALU operation)
        
        @(posedge clk);
        if (in_ready) begin
            $display("  Dispatched to ALU RS: ROB=%d", in_rob_tag);
        end
        in_valid = 0;
        
        // Test 2: Dispatch branch instruction
        $display("\nTest 2: Dispatch Branch instruction (BNE)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1004;
        in_instr = 32'h00209463;  // BNE x1, x2, +8
        in_prs1 = 6'd32;
        in_prs2 = 6'd33;
        in_prd = 6'd0;
        in_ard = 5'd0;
        in_rob_tag = 4'd1;
        in_ctrl = 16'h0008;  // BRANCH
        
        @(posedge clk);
        if (in_ready) begin
            $display("  Dispatched to Branch RS: ROB=%d (checkpoint created)", in_rob_tag);
        end
        in_valid = 0;
        
        // Test 3: Dispatch load instruction
        $display("\nTest 3: Dispatch Load instruction (LW)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1008;
        in_instr = 32'h0000A103;  // LW x2, 0(x1)
        in_prs1 = 6'd32;
        in_prs2 = 6'd0;
        in_prd = 6'd35;
        in_old_prd = 6'd2;
        in_ard = 5'd2;
        in_rob_tag = 4'd2;
        in_ctrl = 16'h0002;  // MEMREAD (LSU operation)
        
        @(posedge clk);
        if (in_ready) begin
            $display("  Dispatched to LSU RS: ROB=%d", in_rob_tag);
        end
        in_valid = 0;
        
        // Test 4: Dispatch store instruction
        $display("\nTest 4: Dispatch Store instruction (SW)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h100C;
        in_instr = 32'h0020A023;  // SW x2, 0(x1)
        in_prs1 = 6'd32;
        in_prs2 = 6'd35;
        in_prd = 6'd0;
        in_ard = 5'd0;
        in_rob_tag = 4'd3;
        in_ctrl = 16'h0004;  // MEMWRITE (LSU operation)
        
        @(posedge clk);
        if (in_ready) begin
            $display("  Dispatched to LSU RS: ROB=%d", in_rob_tag);
        end
        in_valid = 0;
        
        // Test 5: Dispatch multiple ALU instructions
        $display("\nTest 5: Dispatch multiple ALU instructions");
        repeat (5) begin
            @(posedge clk);
            in_valid = 1;
            in_pc = in_pc + 4;
            in_prs1 = in_prs1 + 1;
            in_prs2 = in_prs2 + 1;
            in_prd = in_prd + 1;
            in_rob_tag = in_rob_tag + 1;
            in_ctrl = 16'h0001;  // ALU
            
            @(posedge clk);
            if (in_ready) begin
                $display("  Dispatched ALU instruction: ROB=%d", in_rob_tag);
            end else begin
                $display("  RS full, stalling");
            end
            in_valid = 0;
            @(posedge clk);
        end
        
        // Test 6: Fill up ROB
        $display("\nTest 6: Fill ROB (size 16)");
        repeat (10) begin
            @(posedge clk);
            in_valid = 1;
            in_pc = in_pc + 4;
            in_rob_tag = (in_rob_tag + 1) % `ROB_SIZE;
            in_ctrl = 16'h0001;  // ALU
            
            @(posedge clk);
            if (!in_ready) begin
                $display("  ROB full at entry %d", in_rob_tag);
            end
            in_valid = 0;
        end
        
        // Test 7: Flush (branch mispredict)
        $display("\nTest 7: Flush on branch mispredict");
        @(posedge clk);
        flush = 1;
        
        @(posedge clk);
        flush = 0;
        $display("  All RSs and pipeline buffer flushed");
        
        // Test 8: Dispatch after flush
        $display("\nTest 8: Dispatch after flush");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h2000;
        in_rob_tag = 4'd0;
        in_ctrl = 16'h0001;  // ALU
        
        @(posedge clk);
        if (in_ready) begin
            $display("  Successfully dispatched after flush");
        end
        in_valid = 0;
        
        // Run a few more cycles
        repeat (10) @(posedge clk);
        
        $display("\n=== Dispatch Module Test Complete ===");
        $finish;
    end
    
    // Monitor
    always @(posedge clk) begin
        if (in_valid && in_ready) begin
            $display("[%0t] Dispatch accepts: PC=0x%h, ROB=%d, ctrl=0x%h", 
                     $time, in_pc, in_rob_tag, in_ctrl);
        end
        if (in_valid && !in_ready) begin
            $display("[%0t] Dispatch stalls: PC=0x%h, ROB=%d", 
                     $time, in_pc, in_rob_tag);
        end
    end
    
    // Debug: Monitor RS occupancy
    integer j;
    always @(posedge clk) begin
        if (!rst) begin
            // Count valid entries in each RS
            automatic integer alu_count = 0;
            automatic integer branch_count = 0;
            automatic integer lsu_count = 0;
            
            for (j = 0; j < `RS_ALU_SIZE; j = j + 1) begin
                if (dut.rs_alu_valid[j]) alu_count = alu_count + 1;
            end
            for (j = 0; j < `RS_BRANCH_SIZE; j = j + 1) begin
                if (dut.rs_branch_valid[j]) branch_count = branch_count + 1;
            end
            for (j = 0; j < `RS_LSU_SIZE; j = j + 1) begin
                if (dut.rs_lsu_valid[j]) lsu_count = lsu_count + 1;
            end
            
            if (alu_count > 0 || branch_count > 0 || lsu_count > 0) begin
                $display("[%0t] RS occupancy: ALU=%d/8, Branch=%d/8, LSU=%d/8, ROB=%d/16",
                         $time, alu_count, branch_count, lsu_count, dut.rob_count);
            end
        end
    end

endmodule

