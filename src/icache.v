module icache (
    input clk,
    input [31:0] pc,
    output [31:0] instruction
);

assign instruction = 0;

/*
// Instantiate BRAM
instruction_memory bram(
    .clka  (clk),
    .addra ({2'b00, pc[31:2]}),
    .douta (instruction)
);
*/

endmodule