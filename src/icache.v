`include "defines.vh"

module icache (
    input                     clk,
    input      [`ICACHE_ADDR_WIDTH-1:0] addr,   // word address (PC[ADDR_WIDTH+1:2])
    output     [31:0]         instr     // 32-bit instruction
);

    // For synthesis: instantiate BRAM IP here (blk_mem_gen, etc.)
    // For simulation: you can use reg [31:0] mem[...] + $readmemh.

    // Example skeleton (replace with IP instantiation in real design):
    /*
    reg [31:0] mem [0:(1<<`ICACHE_ADDR_WIDTH)-1];

    initial begin
        $readmemh("program.hex", mem);
    end

    reg [31:0] instr_reg;
    assign instr = instr_reg;

    always @(posedge clk) begin
        instr_reg <= mem[addr];
    end
    */

endmodule
