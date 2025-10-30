module fifo #(
    parameter type T = logic [31:0],
    parameter          DEPTH = 8
) (
    input logic  clk,
    input logic  reset,

    input logic  write_en,
    input T      write_data,
    input logic  read_en,
    output T     read_data,
    output logic full,
    output logic empty
);

localparam ADDR_WIDTH = (DEPTH == 1) ? 1 : $clog2(DEPTH);
localparam COUNT_WIDTH = $clog2(DEPTH + 1);

T mem[DEPTH];
T read_data_q;

logic [ADDR_WIDTH - 1:0] wptr, rptr;
logic [COUNT_WIDTH - 1:0] count;

wire do_read = read_en && !empty;
wire do_write = write_en && (!full || do_read);

wire [ADDR_WIDTH - 1:0] wptr_next = do_write ? ((wptr == DEPTH-1) ? '0 : wptr + 1) : wptr;
wire [ADDR_WIDTH - 1:0] rptr_next = do_read  ? ((rptr == DEPTH-1) ? '0 : rptr + 1) : rptr;

wire [COUNT_WIDTH-1:0] count_next = count + COUNT_WIDTH'(do_write) - COUNT_WIDTH'(do_read);

wire full_next = (count_next == DEPTH);
wire empty_next = (count_next == 0);

always_ff @(posedge clk) begin
    if (reset) begin
        wptr <= '0;
        rptr <= '0;
        count <= '0;
        full <= 0;
        empty <= 1;
        read_data_q <= '0;
    end else begin
        if (do_write) begin
            mem[wptr] <= write_data;
        end

        if (do_read) begin
            read_data_q <= mem[rptr];
        end

        wptr <= wptr_next;
        rptr <= rptr_next;
        full <= full_next;
        empty <= empty_next;
        count <= count_next;
    end
end

assign read_data = read_data_q;

endmodule