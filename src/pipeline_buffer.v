`include "defines.vh"

module pipeline_buffer #(
    parameter integer WIDTH = 32,
    parameter integer DEPTH = 1
)(
    input                     clk,
    input                     rst,
    input                     flush,      // Flush signal for misprediction recovery

    // Producer side
    input                     in_valid,
    output                    in_ready,
    input      [WIDTH-1:0]    in_data,

    // Consumer side
    output                    out_valid,
    input                     out_ready,
    output     [WIDTH-1:0]    out_data
);

    initial begin
        if (DEPTH < 1) $fatal("DEPTH must be >= 1");
    end

    localparam ADDR_W  = (DEPTH == 1) ? 1 : $clog2(DEPTH);
    localparam COUNT_W = (DEPTH == 1) ? 1 : $clog2(DEPTH + 1);

    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_W-1:0] rd_ptr;
    reg [ADDR_W-1:0] wr_ptr;
    reg [COUNT_W-1:0] count;

    wire do_read  = out_ready && (count != 0) && !flush;
    wire do_write = in_valid && (count != DEPTH) && !flush;

    assign in_ready  = (count != DEPTH) && !flush; // not full and not flushing
    assign out_valid = (count != 0) && !flush;     // not empty and not flushing
    assign out_data  = mem[rd_ptr];

    integer i;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rd_ptr <= {ADDR_W{1'b0}};
            wr_ptr <= {ADDR_W{1'b0}};
            count  <= {COUNT_W{1'b0}};
            for (i = 0; i < DEPTH; i = i + 1)
                mem[i] <= {WIDTH{1'b0}};
        end else if (flush) begin
            // On flush, clear the buffer (squash all in-flight instructions)
            rd_ptr <= {ADDR_W{1'b0}};
            wr_ptr <= {ADDR_W{1'b0}};
            count  <= {COUNT_W{1'b0}};
        end else begin
            // Write
            if (do_write) begin
                mem[wr_ptr] <= in_data;
                if (DEPTH != 1)
                    wr_ptr <= (wr_ptr == DEPTH-1) ? {ADDR_W{1'b0}} : wr_ptr + 1'b1;
            end

            // Read
            if (do_read) begin
                if (DEPTH != 1)
                    rd_ptr <= (rd_ptr == DEPTH-1) ? {ADDR_W{1'b0}} : rd_ptr + 1'b1;
            end

            // Update count
            case ({do_write, do_read})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: ; // 00 or 11
            endcase
        end
    end

endmodule
