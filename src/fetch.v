`include "defines.vh"

module fetch (
    input                      clk,
    input                      rst,

    // Interface to i-cache
    output     [`ICACHE_ADDR_WIDTH-1:0] icache_addr,  // word index
    input      [31:0]          icache_instr,

    // Ready/valid output to next stage (skid buffer)
    output reg                 out_valid,
    input                      out_ready,
    output reg [31:0]          out_pc,
    output reg [31:0]          out_instr
);

    // ------------------------------------------------------------
    // PC and request/response tracking
    // ------------------------------------------------------------
    reg [31:0] pc_r;                    // next PC to issue (increments by +4)
    reg [31:0] issue_pc_r;              // PC associated with the in-flight icache read
    reg        pend;                    // a read was issued last cycle; data returns now

    // Registered icache address (drive port via assign to keep your port style)
    reg [`ICACHE_ADDR_WIDTH-1:0] icache_addr_r;
    assign icache_addr = icache_addr_r;

    wire fire     = out_valid && out_ready;  
    wire [31:0] pc_plus4 = pc_r + 32'd4;

    // Convert byte PC -> word index for i-cache: PC[ICACHE_ADDR_WIDTH+1:2]
    function [`ICACHE_ADDR_WIDTH-1:0] word_index(input [31:0] pc);
        word_index = pc[`ICACHE_ADDR_WIDTH+1:2];
    endfunction

    // ------------------------------------------------------------
    // Seq logic
    // Rules:
    // 1) Only advance PC when (out_valid && out_ready).
    // 2) I-cache is synchronous: issue addr in cycle N, data arrives in N+1.
    // 3) If stalled (out_valid && !out_ready), hold outputs; don't issue new reads.
    // ------------------------------------------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc_r          <= 32'h0000_0000;
            issue_pc_r    <= 32'h0000_0000;
            icache_addr_r <= {`ICACHE_ADDR_WIDTH{1'b0}};
            out_valid     <= 1'b0;
            out_pc        <= 32'b0;
            out_instr     <= 32'b0;
            pend          <= 1'b0;
        end else begin
            // Data return phase for the previously issued read
            if (pend) begin
                out_pc    <= issue_pc_r;
                out_instr <= icache_instr;
                out_valid <= 1'b1;
                pend      <= 1'b0;
            end

            // If downstream consumed our packet, immediately issue next read for pc+4
            if (fire) begin
                out_valid     <= 1'b0;               // current packet consumed
                pc_r          <= pc_plus4;           // advance architectural PC
                issue_pc_r    <= pc_plus4;           // tag next read with its PC
                icache_addr_r <= word_index(pc_plus4);
                pend          <= 1'b1;               // expect data next cycle
            end
            // If idle (no valid output and nothing pending), kick off the very first read
            else if (!out_valid && !pend) begin
                issue_pc_r    <= pc_r;
                icache_addr_r <= word_index(pc_r);
                pend          <= 1'b1;               // data next cycle
            end

        end
    end

endmodule
