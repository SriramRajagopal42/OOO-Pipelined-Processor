`timescale 1ns/1ps

module fetch_tb;

// Setup I/O
reg clk;
reg rst;
reg ready;
wire [31:0] instruction;
wire [31:0] pc;
wire valid;

// Instantiate DUT
fetch dut (
    .clk         (clk),
    .rst         (rst),
    .ready       (ready),
    .instruction (instruction),
    .pc          (pc),
    .valid       (valid)
);

// 10ns period clock
always #5 clk = ~clk;

initial begin
    // Initialize inputs
    clk = 0;
    rst = 1; // Start by resetting
    ready = 1; // Start by enabling

    repeat (2) @(posedge clk); // Let pc reset

    rst = 0;

    repeat (2) @(posedge clk); // Run regularly

    ready = 0; // Simulate backpressure

    repeat (4) @(posedge clk); // Everything should stall

    ready = 1; // Enabled again

    repeat (6) @(posedge clk); // Let run so all instructions can be fetched

    // End sim
    $finish;
end

// Display logic
always @(posedge clk) begin
    if (valid) begin
        $display("Time %0t: PC=0x%08h, Instr=0x%08h", $time, pc, instruction);
    end
    else begin
        $display("Time %0t: invalid rn", $time);
    end
end

endmodule