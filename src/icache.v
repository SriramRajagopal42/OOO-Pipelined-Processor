module icache #(
    parameter integer ADDR_WIDTH    = 9,               
    parameter         MEM_INIT_FILE = "program.hex",   
    parameter         USE_INIT      = 1               
)(
    input                       clk,
    input      [ADDR_WIDTH-1:0] addr,   
    output     [31:0]           instr   
);
    localparam integer DEPTH = (1 << ADDR_WIDTH);

    // Inferred ROM/BRAM
    (* ram_style = "block", rom_style = "block" *)
    reg [31:0] mem [0:DEPTH-1];

    generate
        if (USE_INIT) begin : g_init
            initial begin
                if (MEM_INIT_FILE != "") begin
                    $readmemh(MEM_INIT_FILE, mem);
                end
            end
        end
    endgenerate

    // Synchronous read (1-cycle latency)
    reg [31:0] instr_q;
    assign instr = instr_q;

    always @(posedge clk) begin
        instr_q <= mem[addr];
    end
endmodule
