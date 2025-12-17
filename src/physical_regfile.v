`timescale 1ns / 1ps

module physical_regfile #(
    parameter integer DATA_WIDTH = 32,
    parameter integer PREG_WIDTH = 7,
    parameter integer NUM_PREGS  = 128
) (
    input  wire clk,
    input  wire rst,

    // Read Ports
    input  wire [PREG_WIDTH-1:0]  i_alu_rs1_addr,
    input  wire [PREG_WIDTH-1:0]  i_alu_rs2_addr,
    output wire [DATA_WIDTH-1:0]  o_alu_rs1_data,
    output wire [DATA_WIDTH-1:0]  o_alu_rs2_data,

    input  wire [PREG_WIDTH-1:0]  i_br_rs1_addr,
    input  wire [PREG_WIDTH-1:0]  i_br_rs2_addr,
    output wire [DATA_WIDTH-1:0]  o_br_rs1_data,
    output wire [DATA_WIDTH-1:0]  o_br_rs2_data,

    input  wire [PREG_WIDTH-1:0]  i_lsu_rs1_addr,
    input  wire [PREG_WIDTH-1:0]  i_lsu_rs2_addr,
    output wire [DATA_WIDTH-1:0]  o_lsu_rs1_data,
    output wire [DATA_WIDTH-1:0]  o_lsu_rs2_data,

    // Write Ports
    input  wire                   i_alu_wen,
    input  wire [PREG_WIDTH-1:0]  i_alu_waddr,
    input  wire [DATA_WIDTH-1:0]  i_alu_wdata,

    input  wire                   i_br_wen,
    input  wire [PREG_WIDTH-1:0]  i_br_waddr,
    input  wire [DATA_WIDTH-1:0]  i_br_wdata,

    input  wire                   i_lsu_wen,
    input  wire [PREG_WIDTH-1:0]  i_lsu_waddr,
    input  wire [DATA_WIDTH-1:0]  i_lsu_wdata
);

    reg [DATA_WIDTH-1:0] registers [0:NUM_PREGS-1];
    integer i;

    // Async Read (with check for x0/p0)
    assign o_alu_rs1_data = (i_alu_rs1_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_alu_rs1_addr];
    assign o_alu_rs2_data = (i_alu_rs2_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_alu_rs2_addr];

    assign o_br_rs1_data  = (i_br_rs1_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_br_rs1_addr];
    assign o_br_rs2_data  = (i_br_rs2_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_br_rs2_addr];

    assign o_lsu_rs1_data = (i_lsu_rs1_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_lsu_rs1_addr];
    assign o_lsu_rs2_data = (i_lsu_rs2_addr == 0) ? {DATA_WIDTH{1'b0}} : registers[i_lsu_rs2_addr];

    // Sync Write
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < NUM_PREGS; i = i + 1) begin
                registers[i] <= 0;
            end
        end else begin
            if (i_alu_wen && (i_alu_waddr != 0)) registers[i_alu_waddr] <= i_alu_wdata;
            if (i_br_wen && (i_br_waddr != 0))   registers[i_br_waddr] <= i_br_wdata;
            if (i_lsu_wen && (i_lsu_waddr != 0)) registers[i_lsu_waddr] <= i_lsu_wdata;
        end
    end

endmodule