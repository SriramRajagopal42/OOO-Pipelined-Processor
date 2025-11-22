`include "defines.vh"

module instruction_memory (
    input clka,
    input [31:0] addra,
    output reg [31:0] douta
);

reg [31:0] mem [0:`INST_MEM_DEPTH-1];
reg [31:0] old_addra;
reg [31:0] old_old_addra;

initial begin
    $readmemh("icache_test.hex", mem);

    old_addra = 0;
    old_old_addra = 0;
end

always @(posedge clka) begin
    old_addra <= addra;
    old_old_addra <= old_addra;

    douta <= mem[old_old_addra];
end

endmodule