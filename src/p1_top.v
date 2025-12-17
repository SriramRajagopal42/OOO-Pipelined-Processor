`include "defines.vh"

module phase1_top (
    input clk,
    input rst,

    // -------------------------------------------------------------
    // Testbench Control (To simulate backpressure from Execute)
    // -------------------------------------------------------------
    input wire execute_ready, // Simulate "Execute stage is free"

    // -------------------------------------------------------------
    // Outputs (For Waveform Debugging)
    // -------------------------------------------------------------
    // PC Monitoring
    output wire [31:0] current_pc,
    output wire [31:0] current_instruction,

    // Decoded Signals (To verify Decode logic)
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,
    output wire [31:0] immediate,
    output wire [3:0]  alu_op,
    output wire        alu_src_b_sel,
    output wire [1:0]  fu_type,
    output wire        mem_write_en,
    output wire        mem_read_en,
    output wire [1:0]  mem_mask,
    output wire        mem_unsigned,
    output wire        reg_write_en,
    output wire [1:0]  wb_src_sel,

    // Pipeline Status
    output wire        decode_valid_out // "I have a valid decoded instruction"
);

    // =========================================================================
    // Internal Wires
    // =========================================================================

    // 1. Fetch -> Skid Buffer Interface
    wire        fetch_ready;     // Fetch sees this (Are we allowed to send?)
    wire        fetch_valid;     // Fetch sends this
    wire [31:0] fetch_pc;
    wire [31:0] fetch_inst;
    wire [63:0] fetch_packet;    // Combined {Inst, PC} for the buffer

    // 2. Skid Buffer -> Decode Interface
    wire        skid_ready;      // Decode sees this (Is buffer full?)
    wire        skid_valid;      // Buffer sends this
    wire [63:0] skid_data_out;   // Combined {Inst, PC} leaving buffer
    wire [31:0] decode_pc;
    wire [31:0] decode_inst;

    // 3. Decode -> Execute Interface
    wire        decode_ready_in; // From downstream (Execute)


    // =========================================================================
    // 1. FETCH STAGE
    // =========================================================================
    // Packing the PC and Instruction into one 64-bit bus for the Skid Buffer
    assign fetch_packet = {fetch_inst, fetch_pc};

    fetch u_fetch (
        .clk        (clk),
        .rst        (rst),
        // Flow Control
        .ready    (fetch_ready),  // Stop fetching if Skid Buffer is full
        .valid    (fetch_valid),  // "I have a new instruction"
        // Data Output
        .pc       (fetch_pc),
        .instruction     (fetch_inst)
    );

    // =========================================================================
    // 2. SKID BUFFER (Fetch -> Decode)
    // =========================================================================
    // Buffer stores 64 bits: [63:32] = Instruction, [31:0] = PC
    
    skid_buffer #(
        .DATA_WIDTH(64)
    ) u_skid_buffer_fd (
        .clk        (clk),
        .rst        (rst),

        // Write Side (From Fetch)
        .i_valid    (fetch_valid),
        .i_data     (fetch_packet),
        .o_ready    (fetch_ready),  // Output to Fetch

        // Read Side (To Decode)
        .i_ready    (skid_ready),   // From Decode
        .o_valid    (skid_valid),
        .o_data     (skid_data_out)
    );

    // Unpack the buffer output for the Decode stage
    assign decode_inst = skid_data_out[63:32];
    assign decode_pc   = skid_data_out[31:0];

    // Debug assignments (so you can see them on top-level pins)
    assign current_pc          = decode_pc;
    assign current_instruction = decode_inst;

    // =========================================================================
    // 3. DECODE STAGE
    // =========================================================================
    
    // In Phase 1, we simulate the Execute stage's readiness using the input pin.
    assign decode_ready_in = execute_ready; 

    decode u_decode (
        // General Inputs
        .instruction    (decode_inst),
        .pc             (decode_pc),

        // Decoded Outputs (Connected to Top-Level ports for observation)
        .rs1            (rs1),
        .rs2            (rs2),
        .rd             (rd),
        .immediate      (immediate),
        .alu_op         (alu_op),
        .alu_src_b_sel  (alu_src_b_sel),
        .fu_type        (fu_type),
        .mem_write_en   (mem_write_en),
        .mem_read_en    (mem_read_en),
        .mem_mask       (mem_mask),
        .mem_unsigned   (mem_unsigned),
        .reg_write_en   (reg_write_en),
        .wb_src_sel     (wb_src_sel),

        // Flow Control
        .i_valid        (skid_valid),      // Valid if Skid Buffer has data
        .o_ready        (skid_ready),      // Tell Skid Buffer we are ready
        
        .o_valid        (decode_valid_out), // Output to next stage
        .i_ready        (decode_ready_in)   // Backpressure from next stage
    );

endmodule