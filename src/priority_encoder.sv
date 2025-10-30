module priority_encoder #(
    parameter int WIDTH = 4
) (
    input  wire [WIDTH-1:0]          in,
    output logic [$clog2(WIDTH)-1:0] out,
    output logic                     valid
);
    always_comb begin
        valid = 1'b0;
        out   = '0;

        for (int i = WIDTH-1; i >= 0; i--) begin
            if (!valid && in[i]) begin
                valid = 1'b1;
                out   = i[$clog2(WIDTH)-1:0];
            end
        end
    end
endmodule
