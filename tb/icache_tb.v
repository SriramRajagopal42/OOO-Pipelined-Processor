`timescale 1ns/1ps

module icache_tb;

// Setup I/O
reg clk;
reg [31:0] pc;
wire [31:0] instruction;

// Registers to handle 2-cycle read latency
reg [31:0] old_pc;
reg [31:0] old_old_pc;

// Instantiate DUT
icache dut (
    .clk         (clk),
    .pc          (pc),
    .instruction (instruction)
);

// 10ns period clk
always #5 clk = ~clk;

initial begin
    // Initialize inputs
    clk = 0;
    pc = 0;
    old_pc = 0;
    old_old_pc = 0;

    // Run for a couple of cycles (Don't want to wait for all 512 instructions to run)
    repeat (20) @(posedge clk);

    // End sim
    $finish;
end

always @(posedge clk) begin
    // Increment pc
    pc <= pc + 4;
    old_pc <= pc;
    old_old_pc <= old_pc;

    // Display info every cycle
    $display("Time %0t: PC issued at this cycle=0x%08h, Instr received at this cycle=0x%08h", $time, pc, instruction);
    $display("Time %0t: PC issued two cycles ago=0x%08h, Instr received at this cycle=0x%08h", $time, old_old_pc, instruction);
end

endmodule