module fetch (
    input clk,
    input rst,
    input ready,
    output wire [31:0] instruction, // wire b/c it is capturing the output from the icache module
    output reg [31:0] pc, // maps to old_old_pc from icache_tb
    output reg valid
);

reg [31:0] new_new_pc; // maps to pc from icache_tb
reg [31:0] new_pc; // maps to old_pc from icache_tb

// Instantiate icache to read instructions
icache icache (
    .clk         (clk),
    .en          (ready),
    .pc          (new_new_pc),
    .instruction (instruction)
);

always @(posedge clk) begin
    // Synchronous reset logic
    if (rst) begin
        new_new_pc <= 0;
        new_pc <= 0;
        pc <= 0;
        valid <= 0;
    end
    else begin
        // Copy pc offset logic from icache_tb
        if (ready) begin
            new_new_pc <= new_new_pc + 4;
            new_pc <= new_new_pc;
        end

        pc <= new_pc;

        valid <= (new_new_pc != 0); // Copy valid logic from icache_tb (with one cycle of delay b/c of nonblocking)
    end
end

endmodule