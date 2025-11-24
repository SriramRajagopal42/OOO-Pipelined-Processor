module skid_buffer #(
    parameter integer DATA_WIDTH = 64
) (
    // Neutral I/O
    input clk,
    input rst,

    // Write-side I/O
    output wire o_ready, // Is buffer ready to take something in (wire b/c it is combinational)
    input [DATA_WIDTH - 1:0] i_data, // Input data
    input i_valid, // Is data from write side valid

    // Read-side I/O
    input i_ready, // Is read-side ready to read from the buffer?
    output reg [DATA_WIDTH - 1:0] o_data, // Output data (buffer)
    output reg o_valid // Is the data from the buffer valid? (think of it as buffer full/empty)
);

// o_ready (Can the buffer take in new data):
// If consumer wants to read when buffer is full -> read happens and buffer empties, so you can let in new data to replace it
// If consumer wants to read when buffer is empty -> consumer can't read (read condition is i_ready && o_valid), so you can let in new data to fill the empty buffer
// If consumer doesn't want to read when buffer is empty -> buffer is still empty, so you can let in new data
// data from write side being valid doesn't affect if buffer can take in new data
// Only if (buffer empty) OR (consumer wants to read) -> !o_valid || i_ready

// o_data (buffer):
// buffer gets updated when buffer is ready to take something in and data from write side is valid -> o_ready && i_valid

// o_valid (Is buffer valid?):
// If o_ready, o_valid = i_valid (i lowk don't understand the logic for this)

// -----------------------------------------------------------------

// o_ready update (logic in comments above)
// Combinational b/c backpressure needs to be instant (imagine 100 modules in a row, if there was 1-cycle backpressure it would take 100 cycles for the first module to get any signal, in which time it could send out more data)
assign o_ready = !o_valid || i_ready;

always @(posedge clk) begin
    if (rst) begin
        o_valid <= 0;
        o_data <= 0; // Technically not needed, but probably useful for debugging
    end
    else begin
        // o_data update (logic in comments above)
        if (o_ready && i_valid) begin
            o_data <= i_data;
        end

        // o_valid update (logic in comments above)
        if (o_ready) begin
            o_valid <= i_valid;
        end
    end
end

endmodule