`timescale 1ns / 1ps
`include "defines.vh"

module phase2_tb;

    // -------------------------------------------------------------
    // 1. Parameters & Signals
    // -------------------------------------------------------------
    parameter DATA_WIDTH = 32;
    parameter PREG_WIDTH = 7;
    parameter ROB_WIDTH  = 4;
    parameter RS_SIZE    = 8;
    parameter LREG_WIDTH = 5;

    // Clock & Reset
    reg clk;
    reg rst;

    // Inputs (Simulating Decode)
    reg        i_decode_valid;
    wire       o_decode_ready;
    reg [4:0]  i_rs1, i_rs2, i_rd;
    reg [31:0] i_imm, i_pc;
    reg [3:0]  i_alu_op;
    reg [1:0]  i_fu_type;
    reg        i_reg_write;

    // Inputs (Simulating Writeback/CDB)
    reg        i_cdb_valid;
    reg [ROB_WIDTH-1:0]  i_cdb_rob_tag;
    reg [PREG_WIDTH-1:0] i_cdb_preg_tag;
    reg        i_cdb_mispredict;
    
    reg        i_wb_wen;
    reg [PREG_WIDTH-1:0] i_wb_waddr;
    reg [31:0] i_wb_wdata;

    // Outputs (Monitoring Issue Ports)
    wire        o_alu_issue_valid;
    wire [3:0]  o_alu_issue_opcode;
    wire [31:0] o_alu_rs1_data, o_alu_rs2_data;
    wire [PREG_WIDTH-1:0] o_alu_pd;
    wire [ROB_WIDTH-1:0]  o_alu_rob_tag;

    wire        o_br_issue_valid;
    wire [31:0] o_br_rs1_data, o_br_rs2_data;
    wire [PREG_WIDTH-1:0] o_br_pd;
    
    wire        o_lsu_issue_valid;

    // Global Signals
    wire        o_flush_pipeline;
    wire [31:0] o_commit_pc;

    // -------------------------------------------------------------
    // 2. DUT Instantiation
    // -------------------------------------------------------------
    phase2_top #(
        .DATA_WIDTH(DATA_WIDTH),
        .PREG_WIDTH(PREG_WIDTH),
        .ROB_WIDTH(ROB_WIDTH),
        .RS_SIZE(RS_SIZE),
        .LREG_WIDTH(LREG_WIDTH)
    ) u_dut (
        .clk(clk),
        .rst(rst),

        // Decode Interface
        .i_decode_valid (i_decode_valid),
        .o_decode_ready (o_decode_ready),
        .i_rs1(i_rs1), .i_rs2(i_rs2), .i_rd(i_rd),
        .i_imm(i_imm), .i_pc(i_pc),
        .i_alu_op(i_alu_op), .i_fu_type(i_fu_type),
        .i_reg_write(i_reg_write),
        .i_mem_write(1'b0), // Unused in this test

        // CDB Interface
        .i_cdb_valid(i_cdb_valid),
        .i_cdb_rob_tag(i_cdb_rob_tag),
        .i_cdb_preg_tag(i_cdb_preg_tag),
        .i_cdb_mispredict(i_cdb_mispredict),
        .i_wb_wen(i_wb_wen),
        .i_wb_waddr(i_wb_waddr),
        .i_wb_wdata(i_wb_wdata),

        // Issue Outputs
        .o_alu_issue_valid(o_alu_issue_valid),
        .o_alu_issue_opcode(o_alu_issue_opcode),
        .o_alu_rs1_data(o_alu_rs1_data),
        .o_alu_rs2_data(o_alu_rs2_data),
        .o_alu_pd(o_alu_pd),
        .o_alu_rob_tag(o_alu_rob_tag),

        .o_br_issue_valid(o_br_issue_valid),
        .o_br_rs1_data(o_br_rs1_data),
        .o_br_rs2_data(o_br_rs2_data),
        .o_br_pd(o_br_pd),
        .o_br_rob_tag(), // Unused

        .o_lsu_issue_valid(o_lsu_issue_valid),
        // ... (Other LSU signals ignored for brevity)

        .o_flush_pipeline(o_flush_pipeline),
        .o_commit_pc(o_commit_pc)
    );

    // -------------------------------------------------------------
    // 3. Clock Generation
    // -------------------------------------------------------------
    initial begin
        clk = 0;
        forever #5 clk = ~clk; // 100MHz
    end

    // -------------------------------------------------------------
    // 4. Test Scenario
    // -------------------------------------------------------------
    
    // Helper task to send instructions
    task send_inst;
        input [4:0] rs1, rs2, rd;
        input [31:0] imm;
        input [1:0] fu;
        input [3:0] op;
        input reg_wr;
        begin
            wait(o_decode_ready); // Wait for Rename to be ready
            @(posedge clk);
            i_decode_valid = 1;
            i_rs1 = rs1;
            i_rs2 = rs2;
            i_rd  = rd;
            i_imm = imm;
            i_fu_type = fu;
            i_alu_op = op;
            i_reg_write = reg_wr;
            i_pc = i_pc + 4;
            @(posedge clk);
            i_decode_valid = 0;
        end
    endtask

    // Helper task to Simulate CDB Broadcast (Execution Finish)
    task simulate_cdb;
        input [ROB_WIDTH-1:0] rob_tag;
        input [PREG_WIDTH-1:0] preg_tag;
        input [31:0] result_data;
        begin
            @(posedge clk);
            $display("[TB] CDB Broadcast: ROB#%0d wrote PREG p%0d = %h", rob_tag, preg_tag, result_data);
            
            // 1. Write Data to PRF
            i_wb_wen = 1;
            i_wb_waddr = preg_tag;
            i_wb_wdata = result_data;

            // 2. Broadcast Tag for Wakeup
            i_cdb_valid = 1;
            i_cdb_rob_tag = rob_tag;
            i_cdb_preg_tag = preg_tag;
            i_cdb_mispredict = 0;

            @(posedge clk);
            i_cdb_valid = 0;
            i_wb_wen = 0;
        end
    endtask

    initial begin
        $dumpfile("phase2_wave.vcd");
        $dumpvars(0, phase2_tb);

        // --- Init ---
        rst = 1;
        i_decode_valid = 0;
        i_cdb_valid = 0;
        i_wb_wen = 0;
        i_pc = 32'h1000;
        #20;
        rst = 0;
        $display("\n=== TEST START ===\n");

        // ---------------------------------------------------------
        // INSTRUCTION 1: ADDI x1, x0, 10
        // ---------------------------------------------------------
        // RS1=x0(p0), Imm=10. Destination x1.
        $display("[TB] Sending: ADDI x1, x0, 10");
        send_inst(0, 0, 1, 10, `FU_ALU, `ALU_ADD, 1);
        
        // Wait for it to issue
        wait(o_alu_issue_valid);
        $display("[TB] Inst 1 Issued to ALU. (Dest PREG p%0d, ROB #%0d)", o_alu_pd, o_alu_rob_tag);
        
        // Save the tags assigned to Inst 1 (to simulate completion later)
        // Note: In real TB, we'd capture these from the wire.
        // Let's assume Rename assigned: p32 (start of free list), ROB 0.
        
        // ---------------------------------------------------------
        // INSTRUCTION 2: ADD x2, x1, x0
        // ---------------------------------------------------------
        // RS1=x1 (Dependency on Inst 1), RS2=x0. Destination x2.
        // This should STALL in the RS until Inst 1 finishes.
        $display("[TB] Sending: ADD x2, x1, x0 (Should wait for x1)");
        send_inst(1, 0, 2, 0, `FU_ALU, `ALU_ADD, 1);

        // Allow some time. Inst 2 should NOT issue yet because x1 is not ready.
        repeat (3) @(posedge clk); 
        if (o_alu_issue_valid) $display("[ERROR] Inst 2 issued too early!");
        else $display("[TB] Verified: Inst 2 is waiting in RS...");

        // ---------------------------------------------------------
        // EXECUTE INST 1: Broadcast Result
        // ---------------------------------------------------------
        // We simulate that Inst 1 finished. Write 10 to p32.
        // ROB Tag 0, PREG Tag 32 (Default free list start).
        simulate_cdb(0, 32, 32'd10);

        // Now Inst 2 should wake up and issue immediately
        wait(o_alu_issue_valid); 
        // Inst 2 reads p32 (value 10) and p0 (value 0).
        $display("[TB] Inst 2 Issued! (Src1 Data: %h, Expect: 0000000a)", o_alu_rs1_data);

        // ---------------------------------------------------------
        // INSTRUCTION 3: BRANCH (BNE x2, x0, Label)
        // ---------------------------------------------------------
        // Uses x2 (Dependency on Inst 2).
        $display("[TB] Sending: BRANCH x2, x0");
        send_inst(2, 0, 0, 8, `FU_BR, `ALU_SUB, 0);

        // Finish Inst 2 (p33, ROB 1) -> Result 10
        simulate_cdb(1, 33, 32'd10);
        
        // Branch should issue now
        wait(o_br_issue_valid);
        $display("[TB] Branch Issued.");

        // ---------------------------------------------------------
        // MISPREDICTION SCENARIO
        // ---------------------------------------------------------
        $display("[TB] Simulating Branch Misprediction (Rollback)...");
        // Simulate Branch (ROB 2) returning 'Mispredicted'
        @(posedge clk);
        i_cdb_valid = 1;
        i_cdb_rob_tag = 2; // The Branch's ROB ID
        i_cdb_mispredict = 1;
        @(posedge clk);
        i_cdb_valid = 0;

        // Check Flush Signal
        @(posedge clk);
        if (o_flush_pipeline) 
            $display("[TB] SUCCESS: Pipeline Flush Signal Detected!");
        else 
            $display("[TB] ERROR: No Flush Signal detected.");

        #50;
        $finish;
    end

endmodule