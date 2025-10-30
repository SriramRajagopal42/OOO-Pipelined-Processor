`timescale 1ns/1ps

// ----------------------------------------------
// DUT import (assumes fifo.sv is in your compile)
// module fifo #(parameter type T=logic[31:0], parameter int DEPTH=8) (...);
// ----------------------------------------------

module tb;
  // ---- Parameters you can tweak ----
  localparam int   DEPTH      = 5;          // try 1, 5, 8, etc.
  localparam int   CLK_PERIOD = 10;         // ns
  typedef logic [31:0] T;                   // match FIFO's default T

  // ---- Clock/Reset ----
  logic clk = 0, reset = 1;
  always #(CLK_PERIOD/2) clk = ~clk;

  // ---- DUT I/O ----
  logic  write_en;
  T      write_data;
  logic  read_en;
  T      read_data;
  logic  full, empty;

  // ---- DUT ----
  fifo #(.T(T), .DEPTH(DEPTH)) dut (
    .clk, .reset,
    .write_en, .write_data,
    .read_en,  .read_data,
    .full, .empty
  );

  // ---- Testbench bookkeeping ----
  // Sequence we expect to come out: 0,1,2,... written in order
  int unsigned wr_count;
  int unsigned rd_expected;     // expected value at the next valid read_data
  logic        prev_do_read;    // pipeline stage for registered output

  // ---- Writer: push until full ----
  // As long as FIFO isn't full, assert write_en and send an incrementing value.
  task automatic writer_fill_until_full();
    write_en   = 0;
    write_data = '0;
    wr_count   = 0;
    @(negedge reset); // wait until reset deasserted
    @(posedge clk);
    while (!full) begin
      write_en   <= 1'b1;
      write_data <= T'(wr_count);
      @(posedge clk);
      // Write is accepted when !full; in this phase we never read, so it's safe.
      if (!full) wr_count++;
    end
    // Stop driving once full
    write_en <= 1'b0;
  endtask

  // ---- Reader: wait for full, then drain ----
  // Because the DUT is non-FWFT, data appears 1 cycle after a successful read.
  task automatic reader_drain_when_full();
    read_en      = 1'b0;
    rd_expected  = 0;
    prev_do_read = 1'b0;

    // Wait until full goes high, then start asserting read_en until empty.
    @(negedge reset);
    wait(full);
    @(posedge clk);

    while (!empty) begin
      // Check result from the previous cycle's read (if there was one)
      if (prev_do_read) begin
        if (read_data !== T'(rd_expected)) begin
          $error("[%0t] MISMATCH: got %0d, expected %0d", $time, read_data, T'(rd_expected));
          $fatal(1);
        end
        rd_expected++;
      end

      // Request a read this cycle if not empty
      read_en <= !empty;
      @(posedge clk);

      // Track that we issued a read in the *previous* cycle
      prev_do_read = read_en && !empty;
    end

    // One last check: if we issued a read on the last loop iteration,
    // consume and check that final word now.
    if (prev_do_read) begin
      if (read_data !== T'(rd_expected)) begin
        $error("[%0t] MISMATCH (final): got %0d, expected %0d", $time, read_data, T'(rd_expected));
        $fatal(1);
      end
      rd_expected++;
    end

    // Done
    read_en <= 1'b0;
  endtask

  // ---- Reset & Run ----
  initial begin
    // Waves
    $dumpfile("fifo_tb.vcd");
    $dumpvars(0, tb);

    // Apply reset
    reset = 1'b1;
    write_en = 1'b0;
    read_en  = 1'b0;
    repeat (3) @(posedge clk);
    reset = 1'b0;

    // Parallel writer/reader per your guidelines
    fork
      writer_fill_until_full();   // Module 1
      reader_drain_when_full();   // Module 2
    join

    // Post-conditions
    if (!empty) begin
      $error("FIFO not empty after drain");
      $fatal(1);
    end
    if (full) begin
      $error("FIFO still full after drain");
      $fatal(1);
    end

    $display("[%0t] TEST PASS: wrote %0d items, read %0d items", $time, wr_count, rd_expected);
    # (2*CLK_PERIOD);
    $finish;
  end

endmodule
