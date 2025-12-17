`timescale 1ns / 1ps

module rs_branch #(
    parameter integer RS_SIZE    = 8,
    parameter integer ROB_WIDTH  = 4,
    parameter integer PREG_WIDTH = 7,
    parameter integer IMM_WIDTH  = 32
) (
    input  wire clk,
    input  wire rst,

    // Dispatch Interface
    input  wire        i_dispatch_valid,
    output wire        o_full,
    input  wire [3:0]            i_alu_op,
    input  wire [ROB_WIDTH-1:0]  i_rob_tag,
    input  wire [PREG_WIDTH-1:0] i_ps1,
    input  wire [PREG_WIDTH-1:0] i_ps2,
    input  wire [PREG_WIDTH-1:0] i_pd,
    input  wire [31:0]           i_pc,
    input  wire [31:0]           i_imm,
    input  wire                  i_ps1_ready,
    input  wire                  i_ps2_ready,

    // Issue Interface
    output wire                  o_issue_valid,
    output wire [PREG_WIDTH-1:0] o_issue_ps1,
    output wire [PREG_WIDTH-1:0] o_issue_ps2,
    output wire [PREG_WIDTH-1:0] o_issue_pd,
    output wire [ROB_WIDTH-1:0]  o_issue_rob_tag,
    output wire [3:0]            o_issue_opcode,
    output wire [31:0]           o_issue_pc,
    output wire [31:0]           o_issue_imm,

    // CDB / Wakeup
    input  wire                  i_cdb_valid,
    input  wire [ROB_WIDTH-1:0]  i_cdb_tag,
    input  wire                  i_rollback
);

    // Internal Storage Arrays
    reg                  valid [0:RS_SIZE-1];
    reg [3:0]            opcodes [0:RS_SIZE-1];
    reg [ROB_WIDTH-1:0]  tags [0:RS_SIZE-1];
    reg [PREG_WIDTH-1:0] ps1 [0:RS_SIZE-1];
    reg [PREG_WIDTH-1:0] ps2 [0:RS_SIZE-1];
    reg [PREG_WIDTH-1:0] pd [0:RS_SIZE-1];
    reg [31:0]           pcs [0:RS_SIZE-1];
    reg [31:0]           imms [0:RS_SIZE-1];
    
    reg                  ps1_ready [0:RS_SIZE-1];
    reg                  ps2_ready [0:RS_SIZE-1];

    // Logic Variables
    reg [$clog2(RS_SIZE)-1:0] alloc_idx;
    reg                       alloc_found;
    reg [$clog2(RS_SIZE)-1:0] issue_idx;
    reg                       issue_found;

    integer i;
    integer k;

    // -----------------------------------------------------------------
    // Combinational: Priority Decoder for Allocation (Find First Free)
    // -----------------------------------------------------------------
    always @(*) begin
        alloc_found = 0;
        alloc_idx   = 0;
        for (i = 0; i < RS_SIZE; i = i + 1) begin
            if (!valid[i] && !alloc_found) begin
                alloc_idx   = i[$clog2(RS_SIZE)-1:0];
                alloc_found = 1;
            end
        end
    end
    assign o_full = !alloc_found;

    // -----------------------------------------------------------------
    // Combinational: Priority Decoder for Issue (Find First Ready)
    // -----------------------------------------------------------------
    always @(*) begin
        issue_found = 0;
        issue_idx   = 0;
        for (i = 0; i < RS_SIZE; i = i + 1) begin
            if (valid[i] && ps1_ready[i] && ps2_ready[i] && !issue_found) begin
                issue_idx   = i[$clog2(RS_SIZE)-1:0];
                issue_found = 1;
            end
        end
    end

    assign o_issue_valid   = issue_found;
    assign o_issue_ps1     = ps1[issue_idx];
    assign o_issue_ps2     = ps2[issue_idx];
    assign o_issue_pd      = pd[issue_idx];
    assign o_issue_rob_tag = tags[issue_idx];
    assign o_issue_opcode  = opcodes[issue_idx];
    assign o_issue_pc      = pcs[issue_idx];
    assign o_issue_imm     = imms[issue_idx];

    // -----------------------------------------------------------------
    // Sequential Logic
    // -----------------------------------------------------------------
    always @(posedge clk) begin
        if (rst || i_rollback) begin
            for (k = 0; k < RS_SIZE; k = k + 1) begin
                valid[k] <= 0;
            end
        end else begin
            
            // 1. ALLOCATION
            if (i_dispatch_valid && !o_full) begin
                valid[alloc_idx]     <= 1'b1;
                opcodes[alloc_idx]   <= i_alu_op;
                tags[alloc_idx]      <= i_rob_tag;
                ps1[alloc_idx]       <= i_ps1;
                ps2[alloc_idx]       <= i_ps2;
                pd[alloc_idx]        <= i_pd;
                pcs[alloc_idx]       <= i_pc;
                imms[alloc_idx]      <= i_imm;

                // Initial Ready State Check (including CDB forwarding corner case)
                if (i_ps1_ready) 
                    ps1_ready[alloc_idx] <= 1'b1;
                else if (i_cdb_valid && (i_ps1 == i_cdb_tag)) 
                    ps1_ready[alloc_idx] <= 1'b1;
                else 
                    ps1_ready[alloc_idx] <= 1'b0;

                if (i_ps2_ready) 
                    ps2_ready[alloc_idx] <= 1'b1;
                else if (i_cdb_valid && (i_ps2 == i_cdb_tag)) 
                    ps2_ready[alloc_idx] <= 1'b1;
                else 
                    ps2_ready[alloc_idx] <= 1'b0;
            end

            // 2. WAKEUP (Snoop CDB)
            if (i_cdb_valid) begin
                for (k = 0; k < RS_SIZE; k = k + 1) begin
                    if (valid[k]) begin
                        if (!ps1_ready[k] && (ps1[k] == i_cdb_tag))
                            ps1_ready[k] <= 1'b1;
                        if (!ps2_ready[k] && (ps2[k] == i_cdb_tag))
                            ps2_ready[k] <= 1'b1;
                    end
                end
            end

            // 3. ISSUE
            if (issue_found) begin
                valid[issue_idx] <= 1'b0;
            end
        end
    end

endmodule