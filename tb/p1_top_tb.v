`timescale 1ns/1ps
`include "defines.vh"

// Testbench for the full Phase 1 top-level (top.v)
module tb_top;

    // Clock and reset
    reg clk;
    reg rst;

    // Debug outputs from top
    wire [31:0] dbg_fetch_pc;
    wire [31:0] dbg_fetch_instr;
    wire [31:0] dbg_decode_pc;
    wire [31:0] dbg_decode_instr;
    wire [15:0] dbg_decode_ctrl;  // assuming DEC_CTRL_WIDTH = 16

    // Instantiate the DUT (Design Under Test)
    // If your top-level module is called phase1_top, change `top` to `phase1_top`.
    top #(
        .ICACHE_ADDR_WIDTH(`ICACHE_ADDR_WIDTH),
        .DEC_CTRL_WIDTH(16),
        .F2D_DEPTH(1),
        .D2X_DEPTH(1)
    ) dut (
        .clk             (clk),
        .rst             (rst),
        .dbg_fetch_pc    (dbg_fetch_pc),
        .dbg_fetch_instr (dbg_fetch_instr),
        .dbg_decode_pc   (dbg_decode_pc),
        .dbg_decode_instr(dbg_decode_instr),
        .dbg_decode_ctrl (dbg_decode_ctrl)
    );

    // Clock generation: 10 ns period
    always #5 clk = ~clk;

    // ------------------------------------------------------------
    // Optional: Initialize icache contents for simulation
    // ------------------------------------------------------------
    // This assumes your icache.v uses a reg array called "mem"
    // inside the instance icache_inst (like in the earlier skeleton).
    // If you're using a BRAM IP + .coe instead, just don't define
    // USE_ICACHE_REG_MODEL and this block will be ignored.
    // ------------------------------------------------------------
`ifdef USE_ICACHE_REG_MODEL
    integer i;
    initial begin
        // Set everything to NOP (ADDI x0, x0, 0 = 0x00000013)
        for (i = 0; i < (1 << `ICACHE_ADDR_WIDTH); i = i + 1) begin
            dut.icache_inst.mem[i] = 32'h00000013;
        end

        // Overwrite the first few words with a tiny program (RV32I)
        // 0: ADDI x1, x0, 5
        // 1: LW   x2, 16(x1)
        // 2: SW   x2, 20(x1)
        // 3: BEQ  x1, x2, +8
        // 4: JAL  x0, +12

        dut.icache_inst.mem[0] = 32'h0050_0093; // addi x1, x0, 5
        dut.icache_inst.mem[1] = 32'h0100_A103; // lw   x2, 16(x1)
        dut.icache_inst.mem[2] = 32'h0200_AA23; // sw   x2, 20(x1)
        dut.icache_inst.mem[3] = 32'h0020_8463; // beq  x1, x2, +8
        dut.icache_inst.mem[4] = 32'h0000_C06F; // jal  x0, +12
    end
`endif

    // ------------------------------------------------------------
    // Main stimulus
    // ------------------------------------------------------------
    initial begin
        // VCD dump for waveforms
        $dumpfile("tb_top.vcd");
        $dumpvars(0, tb_top);

        // Initialize
        clk = 1'b0;
        rst = 1'b1;

        // Hold reset for a few cycles
        repeat (5) @(posedge clk);
        rst = 1'b0;

        $display("=== Starting top-level Phase 1 simulation ===");

        // Let the pipeline run for some cycles
        repeat (40) @(posedge clk);

        $display("=== Finished top-level Phase 1 simulation ===");
        #20;
        $finish;
    end

    // ------------------------------------------------------------
    // Simple monitor: print debug info each cycle
    // ------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst) begin
            $display("Time %0t:", $time);
            $display("  Fetch:  PC=0x%08h  Instr=0x%08h",
                     dbg_fetch_pc, dbg_fetch_instr);
            $display("  Decode: PC=0x%08h  Instr=0x%08h  Ctrl=0x%04h",
                     dbg_decode_pc, dbg_decode_instr, dbg_decode_ctrl);
            $display("");
        end
    end

endmodule
