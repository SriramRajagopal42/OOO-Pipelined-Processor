`include "defines.vh"

module fetch (
    input                      clk,
    input                      rst,
    
    // Redirect interface (from branch unit / execute)
    input                      redirect_valid,
    input      [31:0]          redirect_pc,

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
    reg [31:0] issue_pc_r;              // PC paired with the in-flight icache read
    reg        pend;                    // 1 if a read was issued last cycle (data returns now)

    // Registered i-cache address (word index)
    reg [`ICACHE_ADDR_WIDTH-1:0] icache_addr_r;
    assign icache_addr = icache_addr_r;

    // Handshake + next PC
    wire fire       = out_valid && out_ready;     // downstream consumed our packet
    wire [31:0] pc_plus4 = pc_r + 32'd4;
   // wire [31:0] npc = pc_r + 32'd4;

    // ------------------------------------------------------------
    // Sequencing rules:
    //  - Only advance PC when (out_valid && out_ready).
    //  - I-cache is synchronous: addr at cycle N -> data at N+1.
    //  - If stalled (out_valid && !out_ready), hold outputs and don't issue new reads.
    //  - If idle (no valid & no pending), kick off first read.
    // ------------------------------------------------------------
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            pc_r          <= 32'h0000_0000;                       // reset PC
            issue_pc_r    <= 32'b0;
            icache_addr_r <= {`ICACHE_ADDR_WIDTH{1'b0}};
            out_valid     <= 1'b0;
            out_pc        <= 32'b0;
            out_instr     <= 32'b0;
            pend          <= 1'b0;
        end else begin
            // ====================================================
            // 1) Redirect (highest priority): kill old work & refetch
            // ====================================================
            if (redirect_valid) begin
                pc_r          <= redirect_pc;

                // squash any in-flight/visible instruction
                out_valid     <= 1'b0;
                pend          <= 1'b0;

                // immediately issue icache read for redirect_pc
                issue_pc_r    <= redirect_pc;
                icache_addr_r <= redirect_pc[`ICACHE_ADDR_WIDTH+1:2];
                pend          <= 1'b1;
            end
            else begin
                // ====================================================
                // 2) Normal data return (if we have a pending read)
                //    If we're stalled (out_valid && !out_ready), we
                //    should NOT overwrite out_* (so only accept return
                //    when out_valid is not already holding something).
                // ====================================================
                if (pend && !out_valid) begin
                    out_pc    <= issue_pc_r;
                    out_instr <= icache_instr;
                    out_valid <= 1'b1;
                    pend      <= 1'b0;
                end

                // ====================================================
                // 3) If downstream consumed current packet, issue next
                // ====================================================
                if (fire) begin
                    // consume current packet
                    out_valid  <= 1'b0;

                    // advance sequential PC
                    pc_r       <= pc_r + 32'd4;

                    // issue next read immediately (for pc_r+4)
                    issue_pc_r    <= pc_r + 32'd4;
                    icache_addr_r <= pc_plus4[`ICACHE_ADDR_WIDTH+1:2];
                    pend          <= 1'b1;
                end
                // ====================================================
                // 4) If totally idle, kick off first read
                // ====================================================
                else if (!out_valid && !pend) begin
                    issue_pc_r    <= pc_r;
                    icache_addr_r <= pc_r[`ICACHE_ADDR_WIDTH+1:2];
                    pend          <= 1'b1;
                end
                // else: stall, hold everything
            end
        end
    end

endmodule
