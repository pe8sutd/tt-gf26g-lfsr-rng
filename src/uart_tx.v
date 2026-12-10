/*
 * Copyright (c) 2026 pe8sutd
 * SPDX-License-Identifier: Apache-2.0
 *
 * UART transmitter, 8N1, LSB first. Pulse `start` while `busy` is low.
 */
`default_nettype none

module rng_uart_tx #(
    parameter DIV = 217  // clocks per bit
) (
    input  wire       clk,
    input  wire       rst,    // synchronous, active high
    input  wire       start,
    input  wire [7:0] data,
    output wire       txd,
    output wire       busy
);
  localparam [8:0] DIV_M1 = DIV - 1;

  reg [8:0] baud;
  reg [3:0] bits;   // bits left to send, 0 = idle
  reg [8:0] shift;  // shift[0] drives the line

  assign busy = (bits != 4'd0);
  assign txd  = shift[0];

  always @(posedge clk) begin
    if (rst) begin
      baud  <= 9'd0;
      bits  <= 4'd0;
      shift <= 9'h1FF;
    end else if (!busy) begin
      baud <= 9'd0;
      if (start) begin
        shift <= {data, 1'b0};  // start bit first
        bits  <= 4'd10;
      end
    end else if (baud == DIV_M1) begin
      baud  <= 9'd0;
      shift <= {1'b1, shift[8:1]};  // stop bit shifts in behind the data
      bits  <= bits - 4'd1;
    end else begin
      baud <= baud + 9'd1;
    end
  end
endmodule
