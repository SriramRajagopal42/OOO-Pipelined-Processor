module skid_buffer_struct #(
    parameter type T = logic
)(
    input logic     clk, 
    input logic     reset,
    
    //upstream
    input logic     valid_in,
    output logic    ready_in,
    input T         data_in,
    
    //downstream (skid -> consumer)
    output logic    valid_out,
    input logic     ready_out,
    output T        data_out, 
);
    // holds 1 item when downstream stalls
    logic        temp_valid;
    T            temp_data;

    always_ff @(posedge clk) begin
        if (reset) begin
            // clear everything
            temp_valid <= 1'b0;
            temp_data  <= '0;
            valid_out  <= 1'b0;
            data_out   <= '0;
            ready_in   <= 1'b1;
        end else begin
            // default values; we override below
            valid_out <= 1'b0;
            ready_in  <= 1'b1;
            if (temp_valid) begin
                // present the held data
                valid_out <= 1'b1;
                data_out  <= temp_data;
                // since we're full, tell upstream to stop
                ready_in  <= 1'b0;
                // if downstream finally takes it, clear the hold
                if (ready_out) begin
                    temp_valid <= 1'b0;
                end
            end else begin
                // if upstream has data
                if (valid_in) begin
                    // and downstream is ready ? pass through
                    if (ready_out) begin
                        valid_out <= 1'b1;
                        data_out  <= data_in;
                    end
                    // upstream has data but downstream is NOT ready ? SKID
                    else begin
                        // store it
                        temp_valid <= 1'b1;
                        temp_data  <= data_in;
                        ready_in   <= 1'b0;
                    end
                end
            end
        end
    end

endmodule
