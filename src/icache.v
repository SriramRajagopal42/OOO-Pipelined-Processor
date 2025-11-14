module icache (
    input clk,
    input [31:0] pc,
    output reg [31:0] instruction
);

instruction_memory bram(
    .clka(clk),
    .addra(pc[31:2]),
    .douta(instruction)
);

endmodule