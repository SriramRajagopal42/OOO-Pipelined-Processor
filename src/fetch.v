// src/fetch.v
module fetch #(
    parameter ICACHE_ADDR_WIDTH = 9
)(
    input                      clk,
    input                      rst,

    // Interface to i-cache
    output     [ICACHE_ADDR_WIDTH-1:0] icache_addr,  // word index
    input      [31:0]          icache_instr,

    // Ready/valid output to next stage (skid buffer)
    output reg                 out_valid,
    input                      out_ready,
    output reg [31:0]          out_pc,
    output reg [31:0]          out_instr
);

    // Internal PC register and control go here.
    // The key rule: only advance PC when (out_valid && out_ready).
    // out_pc/out_instr hold a "packet" when out_valid=1.

endmodule
