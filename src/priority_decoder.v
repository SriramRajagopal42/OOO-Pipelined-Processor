`include "defines.vh"

// ============================================================
// PRIORITY DECODER (8-bit)
// ============================================================
// Finds the index of the first '1' bit in an 8-bit input
// Used for finding first available slot in reservation stations
// ============================================================

module priority_decoder_8 (
    input      [7:0]  valid_bits,    // 1 = slot occupied, 0 = slot free
    output reg [2:0]  first_free_idx,
    output reg        any_free
);

    always @(*) begin
        // Default: no free slot
        any_free = 1'b0;
        first_free_idx = 3'd0;
        
        // Priority: check from index 0 to 7
        if (~valid_bits[0]) begin
            first_free_idx = 3'd0;
            any_free = 1'b1;
        end
        else if (~valid_bits[1]) begin
            first_free_idx = 3'd1;
            any_free = 1'b1;
        end
        else if (~valid_bits[2]) begin
            first_free_idx = 3'd2;
            any_free = 1'b1;
        end
        else if (~valid_bits[3]) begin
            first_free_idx = 3'd3;
            any_free = 1'b1;
        end
        else if (~valid_bits[4]) begin
            first_free_idx = 3'd4;
            any_free = 1'b1;
        end
        else if (~valid_bits[5]) begin
            first_free_idx = 3'd5;
            any_free = 1'b1;
        end
        else if (~valid_bits[6]) begin
            first_free_idx = 3'd6;
            any_free = 1'b1;
        end
        else if (~valid_bits[7]) begin
            first_free_idx = 3'd7;
            any_free = 1'b1;
        end
    end

endmodule


// ============================================================
// PRIORITY DECODER FOR READY INSTRUCTIONS
// ============================================================
// Among valid AND ready instructions, selects the oldest (lowest index)
// Used for issue selection
// ============================================================

module priority_decoder_ready_8 (
    input      [7:0]  valid_bits,
    input      [7:0]  ready_bits,
    output reg [2:0]  selected_idx,
    output reg        any_ready
);

    wire [7:0] ready_and_valid;
    assign ready_and_valid = valid_bits & ready_bits;

    always @(*) begin
        // Default: nothing ready
        any_ready = 1'b0;
        selected_idx = 3'd0;
        
        // Priority: oldest instruction (lowest index) first
        if (ready_and_valid[0]) begin
            selected_idx = 3'd0;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[1]) begin
            selected_idx = 3'd1;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[2]) begin
            selected_idx = 3'd2;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[3]) begin
            selected_idx = 3'd3;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[4]) begin
            selected_idx = 3'd4;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[5]) begin
            selected_idx = 3'd5;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[6]) begin
            selected_idx = 3'd6;
            any_ready = 1'b1;
        end
        else if (ready_and_valid[7]) begin
            selected_idx = 3'd7;
            any_ready = 1'b1;
        end
    end

endmodule

