// src/decode.v
module decode #(
    parameter CTRL_WIDTH = 16  // example; adjust based on your control signals
)(
    input                      clk,
    input                      rst,

    // Input RV channel from Fetch-side buffer
    input                      in_valid,
    output                     in_ready,
    input      [31:0]          in_pc,
    input      [31:0]          in_instr,

    // Output RV channel to next-stage buffer
    output                     out_valid,
    input                      out_ready,
    output     [31:0]          out_pc,
    output     [31:0]          out_instr,
    output     [CTRL_WIDTH-1:0] out_ctrl  // decoded control bundle
);

    // For Phase 1 you can do:
    //   assign in_ready  = out_ready;
    //   assign out_valid = in_valid;
    //   assign out_pc    = in_pc;
    //   assign out_instr = in_instr;
    // and generate out_ctrl combinationally from in_instr.

endmodule
