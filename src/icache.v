module icache (
    input clk,
    input en,
    input [31:0] pc,
    output [31:0] instruction
);

// Instantiate BRAM
instruction_memory bram(
    .clka  (clk),
    .ena   (en),
    .addra (pc),
    .douta (instruction)
);

endmodule