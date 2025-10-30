`timescale 1ns/1ps

module tb_skid_buffer_struct;

    // use 8-bit data for easy viewing
    logic clk;
    logic reset;

    // upstream
    logic       valid_in;
    logic       ready_in;
    logic [7:0] data_in;

    // downstream
    logic       valid_out;
    logic       ready_out;
    logic [7:0] data_out;

    // DUT
    pipeline_skid_buffer #(
        .T (logic [7:0])
    ) dut (
        .clk       (clk),
        .reset     (reset),
        .valid_in  (valid_in),
        .ready_in  (ready_in),
        .data_in   (data_in),
        .valid_out (valid_out),
        .ready_out (ready_out),
        .data_out  (data_out)
    );

    // clock
    initial clk = 0;
    always #5 clk = ~clk;

    // stimulus
    initial begin
        // init
        reset     = 1;
        valid_in  = 0;
        data_in   = '0;
        ready_out = 0;

        // release reset
        repeat (2) @(posedge clk);
        reset = 0;

        $display("\n--- PASS-THROUGH ---");
        @(posedge clk);
        valid_in  <= 1;
        data_in   <= 8'h11;
        ready_out <= 1;          // downstream can take it
        @(posedge clk);          // expect: valid_out=1, data_out=0x11

        // stop sending for 1 cycle
        @(posedge clk);
        valid_in <= 0;

        $display("\n--- SKID / CAPTURE ---");
        @(posedge clk);
        valid_in  <= 1;
        data_in   <= 8'h22;
        ready_out <= 0;          // consumer suddenly stalls
        @(posedge clk);          // expect: DUT stores 0x22, valid_out=0, ready_in=0

        // keep upstream quiet
        @(posedge clk);
        valid_in <= 0;

        $display("\n--- HOLD/STAY STALLED ---");
        @(posedge clk);
        ready_out <= 0;          // still not ready
        // DUT should still have valid_out=1 and ready_in=0 because it's holding
        @(posedge clk);

        $display("\n--- RELEASE ---");
        @(posedge clk);
        ready_out <= 1;          // now consumer can take it
        @(posedge clk);          // expect: valid_out=1, data_out=0x22, ready_in=1 (empty again)

        $display("\n--- PASS-THROUGH AFTER RELEASE ---");
        @(posedge clk);
        valid_in  <= 1;
        data_in   <= 8'h33;
        ready_out <= 1;
        @(posedge clk);

        // done
        @(posedge clk);
        valid_in <= 0;
        #20;
        $finish;
    end

    // optional: monitor
    initial begin
        $display(" time | vin rin din | vout rout dout | hold? (inside waveform)");
        $monitor("%4t  |  %0b   %0b  %02h |  %0b    %0b   %02h",
                 $time, valid_in, ready_in, data_in,
                 valid_out, ready_out, data_out);
    end

endmodule
