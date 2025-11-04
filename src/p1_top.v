// src/phase1_top.v
module phase1_top #(
    parameter ICACHE_ADDR_WIDTH = 9,
    parameter DEC_CTRL_WIDTH    = 16,
    parameter F2D_DEPTH         = 1,  // Fetch->Decode buffer depth
    parameter D2X_DEPTH         = 1   // Decode->Next buffer depth
)(
    input                  clk,
    input                  rst,

    // Debug outputs (for LEDs/ILA/sim)
    output [31:0]          dbg_fetch_pc,
    output [31:0]          dbg_fetch_instr,
    output [31:0]          dbg_decode_pc,
    output [31:0]          dbg_decode_instr,
    output [DEC_CTRL_WIDTH-1:0] dbg_decode_ctrl
);

    // ------------------------------------------------------------
    // 1. i-Cache instance
    // ------------------------------------------------------------

    wire [ICACHE_ADDR_WIDTH-1:0] icache_addr;
    wire [31:0]                  icache_instr;

    icache #(
        .ADDR_WIDTH(ICACHE_ADDR_WIDTH)
    ) icache_inst (
        .clk  (clk),
        .addr (icache_addr),
        .instr(icache_instr)
    );

    // ------------------------------------------------------------
    // 2. Fetch stage
    // ------------------------------------------------------------

    wire        fetch_out_valid;
    wire        fetch_out_ready;
    wire [31:0] fetch_out_pc;
    wire [31:0] fetch_out_instr;

    fetch #(
        .ICACHE_ADDR_WIDTH(ICACHE_ADDR_WIDTH)
    ) fetch_inst (
        .clk         (clk),
        .rst         (rst),
        // icache interface
        .icache_addr (icache_addr),
        .icache_instr(icache_instr),
        // RV channel to buffer
        .out_valid   (fetch_out_valid),
        .out_ready   (fetch_out_ready),
        .out_pc      (fetch_out_pc),
        .out_instr   (fetch_out_instr)
    );

    assign dbg_fetch_pc    = fetch_out_pc;
    assign dbg_fetch_instr = fetch_out_instr;

    // ------------------------------------------------------------
    // 3. Skid / pipeline buffer between Fetch and Decode
    // ------------------------------------------------------------

    localparam F2D_PKT_WIDTH = 32 + 32;  // {pc, instr}

    wire                    f2d_in_valid  = fetch_out_valid;
    wire                    f2d_in_ready;
    wire [F2D_PKT_WIDTH-1:0] f2d_in_data  = {fetch_out_pc, fetch_out_instr};

    wire                    f2d_out_valid;
    wire                    f2d_out_ready;
    wire [F2D_PKT_WIDTH-1:0] f2d_out_data;

    pipeline_buffer #(
        .WIDTH(F2D_PKT_WIDTH),
        .DEPTH(F2D_DEPTH)
    ) fetch_decode_buf (
        .clk      (clk),
        .rst      (rst),
        .in_valid (f2d_in_valid),
        .in_ready (f2d_in_ready),
        .in_data  (f2d_in_data),
        .out_valid(f2d_out_valid),
        .out_ready(f2d_out_ready),
        .out_data (f2d_out_data)
    );

    // Hook buffer’s backpressure to fetch
    assign fetch_out_ready = f2d_in_ready;

    // Unpack packet to feed Decode
    wire [31:0] dec_in_pc;
    wire [31:0] dec_in_instr;

    assign {dec_in_pc, dec_in_instr} = f2d_out_data;

    // ------------------------------------------------------------
    // 4. Decode stage
    // ------------------------------------------------------------

    wire        dec_in_valid  = f2d_out_valid;
    wire        dec_in_ready;
    wire        dec_out_valid;
    wire        dec_out_ready;
    wire [31:0] dec_out_pc;
    wire [31:0] dec_out_instr;
    wire [DEC_CTRL_WIDTH-1:0] dec_out_ctrl;

    decode #(
        .CTRL_WIDTH(DEC_CTRL_WIDTH)
    ) decode_inst (
        .clk       (clk),
        .rst       (rst),

        .in_valid  (dec_in_valid),
        .in_ready  (dec_in_ready),
        .in_pc     (dec_in_pc),
        .in_instr  (dec_in_instr),

        .out_valid (dec_out_valid),
        .out_ready (dec_out_ready),
        .out_pc    (dec_out_pc),
        .out_instr (dec_out_instr),
        .out_ctrl  (dec_out_ctrl)
    );

    assign f2d_out_ready = dec_in_ready;  // backpressure from decode into buffer

    // Expose decode outputs for debug
    assign dbg_decode_pc    = dec_out_pc;
    assign dbg_decode_instr = dec_out_instr;
    assign dbg_decode_ctrl  = dec_out_ctrl;

    // ------------------------------------------------------------
    // 5. Skid / pipeline buffer after Decode
    // ------------------------------------------------------------

    // Bundle decode outputs into a packet for the next stage
    localparam D2X_PKT_WIDTH = 32 + 32 + DEC_CTRL_WIDTH;  // {pc, instr, ctrl}

    wire                    d2x_in_valid  = dec_out_valid;
    wire                    d2x_in_ready;
    wire [D2X_PKT_WIDTH-1:0] d2x_in_data  = {dec_out_pc, dec_out_instr, dec_out_ctrl};

    wire                    d2x_out_valid;
    wire                    d2x_out_ready;
    wire [D2X_PKT_WIDTH-1:0] d2x_out_data;

    pipeline_buffer #(
        .WIDTH(D2X_PKT_WIDTH),
        .DEPTH(D2X_DEPTH)
    ) decode_next_buf (
        .clk      (clk),
        .rst      (rst),
        .in_valid (d2x_in_valid),
        .in_ready (d2x_in_ready),
        .in_data  (d2x_in_data),
        .out_valid(d2x_out_valid),
        .out_ready(d2x_out_ready),
        .out_data (d2x_out_data)
    );

    // For Phase 1, you might not have a real "next stage" yet.
    // So just always ready to accept data from the buffer:
    assign d2x_out_ready = 1'b1;

    // And feed backpressure from this buffer into decode:
    assign dec_out_ready = d2x_in_ready;

    // You can optionally tap d2x_out_data for some future stage, or ignore it here.

endmodule
