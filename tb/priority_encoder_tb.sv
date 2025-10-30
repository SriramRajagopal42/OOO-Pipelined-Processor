`timescale 1ns/1ps

module priority_encoder_tb;

    localparam int W = 4;

    logic [W-1:0] in;
    logic [$clog2(W)-1:0] out;
    logic valid;

    priority_encoder #(
        .WIDTH(W)
    ) dut (
        .in   (in),
        .out  (out),
        .valid(valid)
    );

    initial begin
        $display(" time |  in   | valid out");
        in = 4'b0000; #10;
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b0001; #10;  
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b0010; #10;   
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b0100; #10;  
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b1000; #10; 
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b1010; #10;  
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        in = 4'b0111; #10; 
        $display("%4t | %b |   %0b    %0d", $time, in, valid, out);

        $finish;
    end

endmodule
