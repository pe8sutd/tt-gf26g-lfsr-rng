/*
 * Copyright (c) 2026 pe8sutd
 * SPDX-License-Identifier: Apache-2.0
 *
 * UART receiver, 8N1, LSB first. `valid` pulses for one clock per good byte.
 * Bytes with a bad stop bit are dropped, and a line stuck low is ignored.
 */
`default_nettype none

module rng_uart_rx #(
    parameter DIV = 217  // clocks per bit
) (
    input  wire       clk,
    input  wire       rst,   // synchronous, active high
    input  wire       rxd,   // asynchronous input
    output reg  [7:0] data,
    output reg        valid
);
  localparam [8:0] DIV_M1  = DIV - 1;
  localparam [8:0] HALF_M1 = DIV / 2 - 1;

  reg [2:0] sync;  // sync[1] = current level, sync[2] = previous level
  reg [8:0] baud;
  reg [3:0] bits;  // 0 = idle, 10 = start bit, 9..2 = data, 1 = stop bit

  wire line = sync[1];
  wire fall = sync[2] & ~sync[1];

  always @(posedge clk) begin
    if (rst) begin
      sync  <= 3'b000;  // a real falling edge is needed after reset
      baud  <= 9'd0;
      bits  <= 4'd0;
      data  <= 8'd0;
      valid <= 1'b0;
    end else begin
      sync  <= {sync[1:0], rxd};
      valid <= 1'b0;
      if (bits == 4'd0) begin
        baud <= HALF_M1;
        if (fall) bits <= 4'd10;
      end else if (baud != 9'd0) begin
        baud <= baud - 9'd1;
      end else begin
        // middle of a bit
        baud <= DIV_M1;
        bits <= bits - 4'd1;
        if (bits == 4'd10) begin
          if (line) bits <= 4'd0;  // glitch, not a start bit
        end else if (bits == 4'd1) begin
          valid <= line;  // stop bit must be high
        end else begin
          data <= {line, data[7:1]};
        end
      end
    end
  end
endmodule
