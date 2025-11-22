`timescale 1ns/1ps

module icache_tb;

// Setup I/O
reg clk;
reg en;
reg [31:0] pc;
wire [31:0] instruction;

// Registers to handle 2-cycle read latency
reg [31:0] old_pc;
reg [31:0] old_old_pc;

// Instantiate DUT
icache dut (
    .clk         (clk),
    .en          (en),
    .pc          (pc),
    .instruction (instruction)
);

// 10ns period clk
always #5 clk = ~clk;

initial begin
    // Initialize inputs
    clk = 0;
    en = 1;
    pc = 0;
    old_pc = 0;
    old_old_pc = 0;

    repeat (4) @(posedge clk); // Wait for 2 cycle delay to pass

    en = 0; // Disable reading + pc incrementing

    repeat (4) @(posedge clk); // Let some cycles run

    en = 1; // Enable reading + pc incrementing again

    // Run for a couple of cycles (Don't want to wait for all 512 instructions to run)
    repeat (6) @(posedge clk);

    // End sim
    $finish;
end

// Rudimentary fetch logic
always @(posedge clk) begin
    // Increment pc
    if (en) begin
        pc <= pc + 4;
        old_pc <= pc;
    end

    old_old_pc <= old_pc;

    // Display info every cycle
    if (old_pc != 0) begin
        $display("Time %0t: PC=0x%08h, Instr=0x%08h", $time, old_old_pc, instruction);
    end
end

endmodule