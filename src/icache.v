`include "defines.vh"

module icache (
    input                     clk,
    input      [`ICACHE_ADDR_WIDTH-1:0] addr,   
    output     [31:0]         instr     
);

`ifdef SYNTHESIS
    // =============================================================
    // ** Synthesis version: Use Xilinx Block Memory Generator IP **
    // =============================================================

    icache_bram u_icache_bram (
        .clka  (clk),
        .ena   (1'b1),
        .wea   (4'b0000),            
        .addra (addr),
        .dina  (32'b0),
        .douta (instr)
    );

`else
    // =============================================================
    // ** Simulation / fallback model **
    // =============================================================

    reg [31:0] mem [0:(1<<`ICACHE_ADDR_WIDTH)-1];

    // Optional initialization from file
    initial begin
        $readmemh("program.hex", mem);
    end

    // Synchronous read (1-cycle latency)
    reg [31:0] instr_q;
    assign instr = instr_q;

    always @(posedge clk) begin
        instr_q <= mem[addr];
    end

`endif
endmodule
