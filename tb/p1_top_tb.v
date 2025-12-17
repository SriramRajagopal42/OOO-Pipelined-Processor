`timescale 1ns / 1ps
`include "defines.vh"

module phase1_tb;

    // -------------------------------------------------------------------------
    // 1. Signal Declarations
    // -------------------------------------------------------------------------
    reg clk;
    reg rst;
    reg execute_ready; // The brake pedal

    // Outputs from DUT
    wire [31:0] current_pc;
    wire [31:0] current_instruction;
    
    // Decoded Control Signals
    wire [4:0]  rs1, rs2, rd;
    wire [31:0] immediate;
    wire [3:0]  alu_op;
    wire        alu_src_b_sel;
    wire [1:0]  fu_type;
    wire        mem_write_en;
    wire        mem_read_en;
    wire        reg_write_en;
    wire        decode_valid_out;

    // -------------------------------------------------------------------------
    // 2. DUT Instantiation
    // -------------------------------------------------------------------------
    phase1_top u_dut (
        .clk                 (clk),
        .rst                 (rst),
        .execute_ready       (execute_ready),
        
        .current_pc          (current_pc),
        .current_instruction (current_instruction),
        .rs1                 (rs1),
        .rs2                 (rs2),
        .rd                  (rd),
        .immediate           (immediate),
        .alu_op              (alu_op),
        .alu_src_b_sel       (alu_src_b_sel),
        .fu_type             (fu_type),
        .mem_write_en        (mem_write_en),
        .mem_read_en         (mem_read_en),
        .mem_mask            (), // Unused for basic TB
        .mem_unsigned        (), // Unused for basic TB
        .reg_write_en        (reg_write_en),
        .wb_src_sel          (), // Unused for basic TB
        .decode_valid_out    (decode_valid_out)
    );

    // -------------------------------------------------------------------------
    // 3. Clock Generation (100MHz)
    // -------------------------------------------------------------------------
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // -------------------------------------------------------------------------
    // 4. Test Stimulus
    // -------------------------------------------------------------------------
    initial begin
        // Setup Waveform Dumping (Optional, works with Verilator/Vivado)
        $dumpfile("phase1_wave.vcd");
        $dumpvars(0, phase1_tb);

        // --- STEP 1: Reset System ---
        $display("\n=== [T=0] Asserting Reset ===");
        rst = 1;
        execute_ready = 0; // Downstream is NOT ready initially
        #20;
        rst = 0;
        $display("=== [T=20] Reset Released, Pipeline Empty ===");
        
        // --- STEP 2: Start Flow (Execute Ready) ---
        $display("\n=== [T=30] Enabling Execute Stage (execute_ready=1) ===");
        execute_ready = 1;
        
        // Let it run for 5 cycles to fill pipeline and process a few instructions
        repeat (5) @(posedge clk);

        // --- STEP 3: Apply Backpressure (Stall) ---
        $display("\n=== [T=80] STALLING PIPELINE (execute_ready=0) ===");
        execute_ready = 0;

        // Monitor what happens for 4 cycles
        // Expected: 
        // 1. Decode valid stays HIGH (holding current inst)
        // 2. PC eventually stops changing (Fetch stalls)
        repeat (4) @(posedge clk);

        // --- STEP 4: Resume Flow ---
        $display("\n=== [T=120] RELEASING STALL (execute_ready=1) ===");
        execute_ready = 1;

        // Let it run to verify it picks up exactly where it left off
        repeat (5) @(posedge clk);

        $display("\n=== Test Complete ===");
        $finish;
    end

    // -------------------------------------------------------------------------
    // 5. Output Monitor
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst) begin
            $display("Time: %4t | PC: %8h | Inst: %8h | Valid: %b | Ready: %b | ALU_OP: %d | RegWr: %b",
                     $time, current_pc, current_instruction, decode_valid_out, execute_ready, alu_op, reg_write_en);
        end
    end

endmodule