`include "defines.vh"

module phase1_top #(
    parameter ICACHE_ADDR_WIDTH = 9,
    parameter DEC_CTRL_WIDTH    = 24
)(
    input clk,
    input rst,
    
    // Debug outputs
    output [31:0] dbg_commit_pc // Placeholder
);

    // ============================================================
    // Forward declarations for recovery signals
    // ============================================================
    wire flush_signal;
    wire [31:0] redirect_target;
    
    // ============================================================
    // 1. I-Cache & Fetch
    // ============================================================
    wire [ICACHE_ADDR_WIDTH-1:0] icache_addr;
    wire [31:0] icache_instr;
    
    icache icache_inst (
        .clk(clk),
        .addr(icache_addr),
        .instr(icache_instr)
    );
    
    wire fetch_out_valid;
    wire fetch_out_ready;
    wire [31:0] fetch_out_pc;
    wire [31:0] fetch_out_instr;
    
    fetch #(
        .ICACHE_ADDR_WIDTH(ICACHE_ADDR_WIDTH)
    ) fetch_inst (
        .clk(clk),
        .rst(rst),
        .redirect_valid(flush_signal),      // Connect misprediction redirect
        .redirect_pc(redirect_target),       // Connect correct target PC
        .icache_addr(icache_addr),
        .icache_instr(icache_instr),
        .out_valid(fetch_out_valid),
        .out_ready(fetch_out_ready),
        .out_pc(fetch_out_pc),
        .out_instr(fetch_out_instr)
    );
    
    // ============================================================
    // 2. Decode
    // ============================================================
    // Buffer Fetch -> Decode
    wire f2d_valid, f2d_ready;
    wire [63:0] f2d_data;
    wire [63:0] f2d_out_data;
    wire f2d_out_valid, f2d_out_ready;
    
    assign f2d_valid = fetch_out_valid;
    assign fetch_out_ready = f2d_ready;
    assign f2d_data = {fetch_out_pc, fetch_out_instr};
    
    pipeline_buffer #(.WIDTH(64)) f2d_buf (
        .clk(clk), .rst(rst), .flush(flush_signal),
        .in_valid(f2d_valid), .in_ready(f2d_ready), .in_data(f2d_data),
        .out_valid(f2d_out_valid), .out_ready(f2d_out_ready), .out_data(f2d_out_data)
    );
    
    wire [31:0] dec_in_pc = f2d_out_data[63:32];
    wire [31:0] dec_in_instr = f2d_out_data[31:0];
    
    wire dec_out_valid, dec_out_ready;
    wire [31:0] dec_out_pc, dec_out_instr, dec_out_imm;
    wire [4:0] dec_out_rs1, dec_out_rs2, dec_out_rd;
    wire [DEC_CTRL_WIDTH-1:0] dec_out_ctrl;
    
    decode #(.CTRL_WIDTH(DEC_CTRL_WIDTH)) decode_inst (
        .clk(clk), .rst(rst),
        .in_valid(f2d_out_valid), .in_ready(f2d_out_ready),
        .in_pc(dec_in_pc), .in_instr(dec_in_instr),
        .out_valid(dec_out_valid), .out_ready(dec_out_ready),
        .out_pc(dec_out_pc), .out_instr(dec_out_instr), .out_imm(dec_out_imm),
        .out_rs1(dec_out_rs1), .out_rs2(dec_out_rs2), .out_rd(dec_out_rd),
        .out_ctrl(dec_out_ctrl)
    );
    
    // ============================================================
    // 3. Rename
    // ============================================================
    // Buffer Decode -> Rename
    // Packet: pc, instr, imm, rs1, rs2, rd, ctrl
    localparam D2R_WIDTH = 32+32+32+5+5+5+DEC_CTRL_WIDTH;
    wire d2r_valid, d2r_ready;
    wire [D2R_WIDTH-1:0] d2r_data = {dec_out_pc, dec_out_instr, dec_out_imm, dec_out_rs1, dec_out_rs2, dec_out_rd, dec_out_ctrl};
    wire d2r_out_valid, d2r_out_ready;
    wire [D2R_WIDTH-1:0] d2r_out_data;
    
    assign d2r_valid = dec_out_valid;
    assign dec_out_ready = d2r_ready;
    
    pipeline_buffer #(.WIDTH(D2R_WIDTH)) d2r_buf (
        .clk(clk), .rst(rst), .flush(flush_signal),
        .in_valid(d2r_valid), .in_ready(d2r_ready), .in_data(d2r_data),
        .out_valid(d2r_out_valid), .out_ready(d2r_out_ready), .out_data(d2r_out_data)
    );
    
    wire [31:0] ren_in_pc, ren_in_instr, ren_in_imm;
    wire [4:0] ren_in_rs1, ren_in_rs2, ren_in_rd;
    wire [DEC_CTRL_WIDTH-1:0] ren_in_ctrl;
    assign {ren_in_pc, ren_in_instr, ren_in_imm, ren_in_rs1, ren_in_rs2, ren_in_rd, ren_in_ctrl} = d2r_out_data;
    
    wire ren_out_valid, ren_out_ready;
    wire [31:0] ren_out_pc, ren_out_instr, ren_out_imm;
    wire [`PHYS_REG_WIDTH-1:0] ren_out_prs1, ren_out_prs2, ren_out_prd, ren_out_old_prd;
    wire [4:0] ren_out_ard;
    wire [`ROB_IDX_WIDTH-1:0] ren_out_rob_tag;
    wire [DEC_CTRL_WIDTH-1:0] ren_out_ctrl;
    
    // Checkpoint restore signal: restore rename state on misprediction
    wire checkpoint_restore = flush_signal;
    
    // Commit Signals
    wire commit_valid;
    wire [4:0] commit_ard;
    wire [`PHYS_REG_WIDTH-1:0] commit_prd;
    wire [`PHYS_REG_WIDTH-1:0] commit_old_prd;
    
    rename #(.CTRL_WIDTH(DEC_CTRL_WIDTH)) rename_inst (
        .clk(clk), .rst(rst),
        .in_valid(d2r_out_valid), .in_ready(d2r_out_ready),
        .in_pc(ren_in_pc), .in_instr(ren_in_instr), .in_imm(ren_in_imm),
        .in_rs1(ren_in_rs1), .in_rs2(ren_in_rs2), .in_rd(ren_in_rd), .in_ctrl(ren_in_ctrl),
        .out_valid(ren_out_valid), .out_ready(ren_out_ready),
        .out_pc(ren_out_pc), .out_instr(ren_out_instr), .out_imm(ren_out_imm),
        .out_prs1(ren_out_prs1), .out_prs2(ren_out_prs2), .out_prd(ren_out_prd),
        .out_old_prd(ren_out_old_prd), .out_ard(ren_out_ard), .out_rob_tag(ren_out_rob_tag),
        .out_ctrl(ren_out_ctrl),
        .commit_valid(commit_valid),
        .commit_ard(commit_ard),
        .commit_prd(commit_prd),
        .commit_old_prd(commit_old_prd),
        .branch_mispredict(flush_signal),
        .checkpoint_restore(checkpoint_restore)
    );
    
    // ============================================================
    // 4. Dispatch
    // ============================================================
    
    // Issue Signals
    wire alu_iss_valid, br_iss_valid, lsu_iss_valid;
    wire [31:0] alu_iss_pc, br_iss_pc, lsu_iss_pc;
    wire [31:0] alu_iss_imm, br_iss_imm, lsu_iss_imm;
    wire [`PHYS_REG_WIDTH-1:0] alu_iss_prs1, alu_iss_prs2, alu_iss_prd;
    wire [`PHYS_REG_WIDTH-1:0] br_iss_prs1, br_iss_prs2, br_iss_prd;
    wire [`PHYS_REG_WIDTH-1:0] lsu_iss_prs1, lsu_iss_prs2, lsu_iss_prd;
    wire [`ROB_IDX_WIDTH-1:0] alu_iss_rob, br_iss_rob, lsu_iss_rob;
    wire [DEC_CTRL_WIDTH-1:0] alu_iss_ctrl, br_iss_ctrl, lsu_iss_ctrl;
    
    wire alu_out_valid;
    wire [31:0] alu_out_result;
    wire [`PHYS_REG_WIDTH-1:0] alu_out_prd;
    wire [`ROB_IDX_WIDTH-1:0] alu_out_rob;
    
    wire br_out_valid;
    wire br_out_mispredict;
    wire [31:0] br_out_target;
    wire [31:0] br_out_result;
    wire [`PHYS_REG_WIDTH-1:0] br_out_prd;
    wire [`ROB_IDX_WIDTH-1:0] br_out_rob;
    
    wire lsu_out_valid;
    wire [31:0] lsu_out_result;
    wire [`PHYS_REG_WIDTH-1:0] lsu_out_prd;
    wire [`ROB_IDX_WIDTH-1:0] lsu_out_rob;

    
    dispatch #(.CTRL_WIDTH(DEC_CTRL_WIDTH)) dispatch_inst (
        .clk(clk), .rst(rst),
        .in_valid(ren_out_valid), .in_ready(ren_out_ready),
        .in_pc(ren_out_pc), .in_instr(ren_out_instr), .in_imm(ren_out_imm),
        .in_prs1(ren_out_prs1), .in_prs2(ren_out_prs2), .in_prd(ren_out_prd),
        .in_old_prd(ren_out_old_prd), .in_ard(ren_out_ard), .in_rob_tag(ren_out_rob_tag),
        .in_ctrl(ren_out_ctrl),
        .flush(flush_signal),
        
        // Issue Outputs
        .alu_issue_valid(alu_iss_valid), .alu_issue_pc(alu_iss_pc), .alu_issue_imm(alu_iss_imm),
        .alu_issue_prs1(alu_iss_prs1), .alu_issue_prs2(alu_iss_prs2), .alu_issue_prd(alu_iss_prd),
        .alu_issue_rob_tag(alu_iss_rob), .alu_issue_ctrl(alu_iss_ctrl),
        
        .br_issue_valid(br_iss_valid), .br_issue_pc(br_iss_pc), .br_issue_imm(br_iss_imm),
        .br_issue_prs1(br_iss_prs1), .br_issue_prs2(br_iss_prs2), .br_issue_prd(br_iss_prd),
        .br_issue_rob_tag(br_iss_rob), .br_issue_ctrl(br_iss_ctrl),
        
        .lsu_issue_valid(lsu_iss_valid), .lsu_issue_pc(lsu_iss_pc), .lsu_issue_imm(lsu_iss_imm),
        .lsu_issue_prs1(lsu_iss_prs1), .lsu_issue_prs2(lsu_iss_prs2), .lsu_issue_prd(lsu_iss_prd),
        .lsu_issue_rob_tag(lsu_iss_rob), .lsu_issue_ctrl(lsu_iss_ctrl),
        
        // Commit Outputs
        .commit_valid(commit_valid),
        .commit_ard(commit_ard),
        .commit_prd(commit_prd),
        .commit_old_prd(commit_old_prd),
        
        // Writeback / CDB Inputs
        .wb_alu_valid(alu_out_valid), .wb_alu_prd(alu_out_prd), .wb_alu_result(alu_out_result),
        .wb_br_valid(br_out_valid), .wb_br_prd(br_out_prd), .wb_br_result(br_out_result),
        .wb_lsu_valid(lsu_out_valid), .wb_lsu_prd(lsu_out_prd), .wb_lsu_result(lsu_out_result)
    );
    
    // ============================================================
    // 5. Physical Register File
    // ============================================================
    wire [`PHYS_REG_WIDTH-1:0] prf_raddr1, prf_raddr2, prf_raddr3, prf_raddr4;
    wire [31:0] prf_rdata1, prf_rdata2, prf_rdata3, prf_rdata4;
    
    physical_regfile prf_inst (
        .clk(clk), .rst(rst),
        .rd_addr1(prf_raddr1), .rd_data1(prf_rdata1),
        .rd_addr2(prf_raddr2), .rd_data2(prf_rdata2),
        .rd_addr3(prf_raddr3), .rd_data3(prf_rdata3),
        .rd_addr4(prf_raddr4), .rd_data4(prf_rdata4),
        
        // Write Ports (ALU, Branch, LSU)
        .wr_en1(alu_out_valid), .wr_addr1(alu_out_prd), .wr_data1(alu_out_result),
        .wr_en2(br_out_valid && (br_out_prd != 0)), .wr_addr2(br_out_prd), .wr_data2(br_out_result),
        .wr_en3(lsu_out_valid), .wr_addr3(lsu_out_prd), .wr_data3(lsu_out_result)
    );
    
    // ============================================================
    // 6. Execute
    // ============================================================
    
    execute #(.CTRL_WIDTH(DEC_CTRL_WIDTH)) execute_inst (
        .clk(clk), .rst(rst), .flush(flush_signal),
        
        .alu_valid(alu_iss_valid), .alu_pc(alu_iss_pc), .alu_imm(alu_iss_imm),
        .alu_prs1(alu_iss_prs1), .alu_prs2(alu_iss_prs2), .alu_prd(alu_iss_prd),
        .alu_rob_tag(alu_iss_rob), .alu_ctrl(alu_iss_ctrl),
        
        .br_valid(br_iss_valid), .br_pc(br_iss_pc), .br_imm(br_iss_imm),
        .br_prs1(br_iss_prs1), .br_prs2(br_iss_prs2), .br_prd(br_iss_prd),
        .br_rob_tag(br_iss_rob), .br_ctrl(br_iss_ctrl),
        
        .lsu_valid(lsu_iss_valid), .lsu_pc(lsu_iss_pc), .lsu_imm(lsu_iss_imm),
        .lsu_prs1(lsu_iss_prs1), .lsu_prs2(lsu_iss_prs2), .lsu_prd(lsu_iss_prd),
        .lsu_rob_tag(lsu_iss_rob), .lsu_ctrl(lsu_iss_ctrl),
        
        .prf_raddr1(prf_raddr1), .prf_rdata1(prf_rdata1),
        .prf_raddr2(prf_raddr2), .prf_rdata2(prf_rdata2),
        .prf_raddr3(prf_raddr3), .prf_rdata3(prf_rdata3),
        .prf_raddr4(prf_raddr4), .prf_rdata4(prf_rdata4),
        
        .alu_out_valid(alu_out_valid), .alu_out_result(alu_out_result),
        .alu_out_prd(alu_out_prd), .alu_out_rob_tag(alu_out_rob),
        
        .br_out_valid(br_out_valid), .br_out_mispredict(br_out_mispredict),
        .br_out_target(br_out_target), .br_out_result(br_out_result),
        .br_out_prd(br_out_prd), .br_out_rob_tag(br_out_rob),
        
        .lsu_out_valid(lsu_out_valid), .lsu_out_result(lsu_out_result),
        .lsu_out_prd(lsu_out_prd), .lsu_out_rob_tag(lsu_out_rob)
    );
    
    // ============================================================
    // Recovery Logic
    // ============================================================
    // Flush signal: triggered when branch/jump mispredicts
    // With "not-taken" prediction, any taken branch or any jump is a mispredict
    assign flush_signal = br_out_valid && br_out_mispredict;
    
    // Redirect target: the correct branch/jump destination
    assign redirect_target = br_out_target;
    
    // Debug: commit PC placeholder
    assign dbg_commit_pc = 32'h0;

endmodule
