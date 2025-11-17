`timescale 1ns/1ps
`include "defines.vh"

module rename_tb;

    // Clock and reset
    reg clk;
    reg rst;
    
    // Input signals from decode
    reg                       in_valid;
    wire                      in_ready;
    reg  [`XLEN-1:0]          in_pc;
    reg  [`XLEN-1:0]          in_instr;
    reg  [`XLEN-1:0]          in_imm;
    reg  [4:0]                in_rs1;
    reg  [4:0]                in_rs2;
    reg  [4:0]                in_rd;
    reg  [15:0]               in_ctrl;
    
    // Output signals to dispatch
    wire                      out_valid;
    reg                       out_ready;
    wire [`XLEN-1:0]          out_pc;
    wire [`XLEN-1:0]          out_instr;
    wire [`XLEN-1:0]          out_imm;
    wire [`PHYS_REG_WIDTH-1:0] out_prs1;
    wire [`PHYS_REG_WIDTH-1:0] out_prs2;
    wire [`PHYS_REG_WIDTH-1:0] out_prd;
    wire [`PHYS_REG_WIDTH-1:0] out_old_prd;
    wire [4:0]                out_ard;
    wire [`ROB_IDX_WIDTH-1:0] out_rob_tag;
    wire [15:0]               out_ctrl;
    
    // Commit interface
    reg                       commit_valid;
    reg  [4:0]                commit_ard;
    reg  [`PHYS_REG_WIDTH-1:0] commit_prd;
    reg  [`PHYS_REG_WIDTH-1:0] commit_old_prd;
    
    // Branch mispredict signals
    reg                       branch_mispredict;
    reg                       checkpoint_restore;
    
    // Instantiate DUT
    rename #(
        .CTRL_WIDTH(16)
    ) dut (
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
        .out_rob_tag(out_rob_tag),
        .out_ctrl(out_ctrl),
        .commit_valid(commit_valid),
        .commit_ard(commit_ard),
        .commit_prd(commit_prd),
        .commit_old_prd(commit_old_prd),
        .branch_mispredict(branch_mispredict),
        .checkpoint_restore(checkpoint_restore)
    );
    
    // Clock generation
    always #5 clk = ~clk;
    
    // Test stimulus
    initial begin
        // Initialize signals
        clk = 0;
        rst = 1;
        in_valid = 0;
        out_ready = 1;
        in_pc = 0;
        in_instr = 0;
        in_imm = 0;
        in_rs1 = 0;
        in_rs2 = 0;
        in_rd = 0;
        in_ctrl = 0;
        commit_valid = 0;
        commit_ard = 0;
        commit_prd = 0;
        commit_old_prd = 0;
        branch_mispredict = 0;
        checkpoint_restore = 0;
        
        // Dump waveforms
        $dumpfile("rename_tb.vcd");
        $dumpvars(0, rename_tb);
        
        // Reset
        #20;
        rst = 0;
        #10;
        
        $display("=== Starting Rename Module Test ===\n");
        
        // Test 1: Simple ADD instruction (x3 = x1 + x2)
        $display("Test 1: ADD x3, x1, x2");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1000;
        in_instr = 32'h002081B3; // ADD x3, x1, x2
        in_rs1 = 5'd1;
        in_rs2 = 5'd2;
        in_rd = 5'd3;
        in_ctrl = 16'h0001; // REGWRITE
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed: ARs(%d,%d)->PRs(%d,%d), ARd(%d)->PRd(%d), old_PRd=%d, ROB=%d",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_ard, out_prd, out_old_prd, out_rob_tag);
        end
        in_valid = 0;
        
        // Test 2: ADDI instruction (x4 = x3 + 10)
        $display("\nTest 2: ADDI x4, x3, 10");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1004;
        in_instr = 32'h00A18213; // ADDI x4, x3, 10
        in_rs1 = 5'd3;
        in_rs2 = 5'd0;
        in_rd = 5'd4;
        in_imm = 32'd10;
        in_ctrl = 16'h0021; // REGWRITE + ALUSRC_IMM
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed: ARs(%d,%d)->PRs(%d,%d), ARd(%d)->PRd(%d), old_PRd=%d, ROB=%d",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_ard, out_prd, out_old_prd, out_rob_tag);
        end
        in_valid = 0;
        
        // Test 3: Store instruction (SW x4, 0(x3)) - no dest register
        $display("\nTest 3: SW x4, 0(x3)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1008;
        in_instr = 32'h0041A023; // SW x4, 0(x3)
        in_rs1 = 5'd3;
        in_rs2 = 5'd4;
        in_rd = 5'd0;
        in_ctrl = 16'h0004; // MEMWRITE
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed: ARs(%d,%d)->PRs(%d,%d), No dest, ROB=%d",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_rob_tag);
        end
        in_valid = 0;
        
        // Test 4: Simulate commit of first instruction
        $display("\nTest 4: Commit ADD (x3 mapped to physical reg)");
        @(posedge clk);
        commit_valid = 1;
        commit_ard = 5'd3;  // architectural x3
        commit_prd = 6'd32; // assume it got physical reg 32
        commit_old_prd = 6'd3; // old physical reg 3
        
        @(posedge clk);
        commit_valid = 0;
        $display("  Committed: Ar(%d)->Pr(%d), freed old Pr(%d)", 
                 commit_ard, commit_prd, commit_old_prd);
        
        // Test 5: Branch instruction with checkpoint
        $display("\nTest 5: BNE x1, x2, offset (creates checkpoint)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h100C;
        in_instr = 32'h00209463; // BNE x1, x2, +8
        in_rs1 = 5'd1;
        in_rs2 = 5'd2;
        in_rd = 5'd0;
        in_ctrl = 16'h0008; // BRANCH
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed branch: ARs(%d,%d)->PRs(%d,%d), ROB=%d (checkpoint created)",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_rob_tag);
        end
        in_valid = 0;
        
        // Test 6: More instructions after branch
        $display("\nTest 6: ADD x5, x1, x2 (speculative)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1010;
        in_instr = 32'h002082B3; // ADD x5, x1, x2
        in_rs1 = 5'd1;
        in_rs2 = 5'd2;
        in_rd = 5'd5;
        in_ctrl = 16'h0001; // REGWRITE
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed: ARs(%d,%d)->PRs(%d,%d), ARd(%d)->PRd(%d), old_PRd=%d, ROB=%d",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_ard, out_prd, out_old_prd, out_rob_tag);
        end
        in_valid = 0;
        
        // Test 7: Branch mispredict - restore checkpoint
        $display("\nTest 7: Branch mispredicted - restoring checkpoint");
        @(posedge clk);
        branch_mispredict = 1;
        checkpoint_restore = 1;
        
        @(posedge clk);
        branch_mispredict = 0;
        checkpoint_restore = 0;
        $display("  Checkpoint restored");
        
        // Test 8: After recovery, rename same instruction
        $display("\nTest 8: ADD x5, x1, x2 (after recovery)");
        @(posedge clk);
        in_valid = 1;
        in_pc = 32'h1014;
        in_instr = 32'h002082B3; // ADD x5, x1, x2
        in_rs1 = 5'd1;
        in_rs2 = 5'd2;
        in_rd = 5'd5;
        in_ctrl = 16'h0001; // REGWRITE
        
        @(posedge clk);
        if (out_valid) begin
            $display("  Renamed: ARs(%d,%d)->PRs(%d,%d), ARd(%d)->PRd(%d), old_PRd=%d, ROB=%d",
                     in_rs1, in_rs2, out_prs1, out_prs2, out_ard, out_prd, out_old_prd, out_rob_tag);
        end
        in_valid = 0;
        
        // Run a few more cycles
        repeat (10) @(posedge clk);
        
        $display("\n=== Rename Module Test Complete ===");
        $finish;
    end
    
    // Monitor for debugging
    always @(posedge clk) begin
        if (in_valid && in_ready) begin
            $display("[%0t] Rename accepts: PC=0x%h, rs1=%d, rs2=%d, rd=%d", 
                     $time, in_pc, in_rs1, in_rs2, in_rd);
        end
        if (out_valid && out_ready) begin
            $display("[%0t] Rename outputs: prs1=%d, prs2=%d, prd=%d, rob=%d", 
                     $time, out_prs1, out_prs2, out_prd, out_rob_tag);
        end
    end

endmodule

