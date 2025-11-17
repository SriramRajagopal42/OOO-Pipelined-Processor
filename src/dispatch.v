`include "defines.vh"

module dispatch #(
    parameter CTRL_WIDTH = 16,
    parameter DISPATCH_WIDTH = 4  // Number of dispatch slots
)(
    input                       clk,
    input                       rst,
    
    // Input from rename stage
    input                       in_valid,
    output                      in_ready,
    input      [`XLEN-1:0]      in_pc,
    input      [`XLEN-1:0]      in_instr,
    input      [`XLEN-1:0]      in_imm,
    input      [`PHYS_REG_WIDTH-1:0] in_prs1,
    input      [`PHYS_REG_WIDTH-1:0] in_prs2,
    input      [`PHYS_REG_WIDTH-1:0] in_prd,
    input      [`PHYS_REG_WIDTH-1:0] in_old_prd,
    input      [4:0]            in_ard,
    input      [`ROB_IDX_WIDTH-1:0] in_rob_tag,
    input      [CTRL_WIDTH-1:0] in_ctrl,
    
    // Output to execution units / issue stage
    output reg                  out_valid,
    input                       out_ready,
    output reg [`XLEN-1:0]      out_pc,
    output reg [`XLEN-1:0]      out_instr,
    output reg [`XLEN-1:0]      out_imm,
    output reg [`PHYS_REG_WIDTH-1:0] out_prs1,
    output reg [`PHYS_REG_WIDTH-1:0] out_prs2,
    output reg [`PHYS_REG_WIDTH-1:0] out_prd,
    output reg [`PHYS_REG_WIDTH-1:0] out_old_prd,
    output reg [4:0]            out_ard,
    output reg [`ROB_IDX_WIDTH-1:0] out_rob_tag,
    output reg [CTRL_WIDTH-1:0] out_ctrl,
    
    // Flush signal (from branch mispredict)
    input                       flush
);

    // ============================================================
    // Dispatch Queue / Buffer
    // ============================================================
    // For Phase 2, this could be a simple pass-through or a small FIFO
    // In a more complex design, this would:
    // - Hold multiple instructions
    // - Check for structural hazards
    // - Issue to multiple execution units
    // - Handle wakeup and select logic
    
    // ============================================================
    // Simple Pass-Through Implementation (Phase 2)
    // ============================================================
    
    assign in_ready = out_ready || !out_valid;
    wire fire = in_valid && in_ready;
    
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            out_valid <= 1'b0;
            out_pc <= 32'h0;
            out_instr <= 32'h0;
            out_imm <= 32'h0;
            out_prs1 <= 0;
            out_prs2 <= 0;
            out_prd <= 0;
            out_old_prd <= 0;
            out_ard <= 0;
            out_rob_tag <= 0;
            out_ctrl <= 0;
        end else begin
            // Handle flush (branch mispredict)
            if (flush) begin
                out_valid <= 1'b0;
            end
            // Accept new instruction
            else if (fire) begin
                out_valid <= 1'b1;
                out_pc <= in_pc;
                out_instr <= in_instr;
                out_imm <= in_imm;
                out_prs1 <= in_prs1;
                out_prs2 <= in_prs2;
                out_prd <= in_prd;
                out_old_prd <= in_old_prd;
                out_ard <= in_ard;
                out_rob_tag <= in_rob_tag;
                out_ctrl <= in_ctrl;
            end
            // Output consumed
            else if (out_ready) begin
                out_valid <= 1'b0;
            end
        end
    end
    
    // ============================================================
    // Future Enhancement Notes:
    // ============================================================
    // For a full out-of-order implementation, this module would include:
    // 1. Issue Queue (IQ) / Reservation Stations
    // 2. Wakeup logic (when source operands become ready)
    // 3. Select logic (choose which ready instruction to issue)
    // 4. Multi-issue capability (issue multiple instructions per cycle)
    // 5. Scoreboard / busy bit tracking for physical registers
    // ============================================================

endmodule

