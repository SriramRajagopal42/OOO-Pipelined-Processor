`include "defines.vh"

// ============================================================
// Physical Register File (PRF)
// ============================================================
// Multi-ported register file for out-of-order execution
// - 4 read ports (for ALU, Branch, LSU operands)
// - 3 write ports (ALU, Branch, LSU results)
// - Register 0 is always zero (read returns 0, writes ignored)

module physical_regfile (
    input                       clk,
    input                       rst,
    
    // Read ports
    input  [`PHYS_REG_WIDTH-1:0] rd_addr1,
    output [`XLEN-1:0]           rd_data1,
    input  [`PHYS_REG_WIDTH-1:0] rd_addr2,
    output [`XLEN-1:0]           rd_data2,
    input  [`PHYS_REG_WIDTH-1:0] rd_addr3,
    output [`XLEN-1:0]           rd_data3,
    input  [`PHYS_REG_WIDTH-1:0] rd_addr4,
    output [`XLEN-1:0]           rd_data4,
    
    // Write port 1 (ALU)
    input                       wr_en1,
    input  [`PHYS_REG_WIDTH-1:0] wr_addr1,
    input  [`XLEN-1:0]           wr_data1,
    
    // Write port 2 (Branch)
    input                       wr_en2,
    input  [`PHYS_REG_WIDTH-1:0] wr_addr2,
    input  [`XLEN-1:0]           wr_data2,
    
    // Write port 3 (LSU)
    input                       wr_en3,
    input  [`PHYS_REG_WIDTH-1:0] wr_addr3,
    input  [`XLEN-1:0]           wr_data3
);

    // Physical register storage
    reg [`XLEN-1:0] regs [0:`NUM_PHYS_REGS-1];
    
    // Initialize all registers to 0
    integer i;
    initial begin
        for (i = 0; i < `NUM_PHYS_REGS; i = i + 1) begin
            regs[i] = {`XLEN{1'b0}};
        end
    end
    
    // ============================================================
    // Read Logic (combinational, with write bypass)
    // ============================================================
    // Register 0 always reads as 0
    // Write bypass: if a write is happening this cycle to a reg we're reading,
    // return the new value being written
    
    // Read port 1
    assign rd_data1 = (rd_addr1 == {`PHYS_REG_WIDTH{1'b0}}) ? {`XLEN{1'b0}} :
                      (wr_en1 && wr_addr1 == rd_addr1) ? wr_data1 :
                      (wr_en2 && wr_addr2 == rd_addr1) ? wr_data2 :
                      (wr_en3 && wr_addr3 == rd_addr1) ? wr_data3 :
                      regs[rd_addr1];
    
    // Read port 2
    assign rd_data2 = (rd_addr2 == {`PHYS_REG_WIDTH{1'b0}}) ? {`XLEN{1'b0}} :
                      (wr_en1 && wr_addr1 == rd_addr2) ? wr_data1 :
                      (wr_en2 && wr_addr2 == rd_addr2) ? wr_data2 :
                      (wr_en3 && wr_addr3 == rd_addr2) ? wr_data3 :
                      regs[rd_addr2];
    
    // Read port 3
    assign rd_data3 = (rd_addr3 == {`PHYS_REG_WIDTH{1'b0}}) ? {`XLEN{1'b0}} :
                      (wr_en1 && wr_addr1 == rd_addr3) ? wr_data1 :
                      (wr_en2 && wr_addr2 == rd_addr3) ? wr_data2 :
                      (wr_en3 && wr_addr3 == rd_addr3) ? wr_data3 :
                      regs[rd_addr3];
    
    // Read port 4
    assign rd_data4 = (rd_addr4 == {`PHYS_REG_WIDTH{1'b0}}) ? {`XLEN{1'b0}} :
                      (wr_en1 && wr_addr1 == rd_addr4) ? wr_data1 :
                      (wr_en2 && wr_addr2 == rd_addr4) ? wr_data2 :
                      (wr_en3 && wr_addr3 == rd_addr4) ? wr_data3 :
                      regs[rd_addr4];
    
    // ============================================================
    // Write Logic (synchronous)
    // ============================================================
    always @(posedge clk) begin
        if (rst) begin
            // Reset all registers to 0
            for (i = 0; i < `NUM_PHYS_REGS; i = i + 1) begin
                regs[i] <= {`XLEN{1'b0}};
            end
        end else begin
            // Write port 1 (ALU) - don't write to r0
            if (wr_en1 && wr_addr1 != {`PHYS_REG_WIDTH{1'b0}}) begin
                regs[wr_addr1] <= wr_data1;
            end
            
            // Write port 2 (Branch) - don't write to r0
            if (wr_en2 && wr_addr2 != {`PHYS_REG_WIDTH{1'b0}}) begin
                regs[wr_addr2] <= wr_data2;
            end
            
            // Write port 3 (LSU) - don't write to r0
            if (wr_en3 && wr_addr3 != {`PHYS_REG_WIDTH{1'b0}}) begin
                regs[wr_addr3] <= wr_data3;
            end
        end
    end

endmodule

