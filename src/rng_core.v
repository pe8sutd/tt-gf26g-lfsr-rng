/*
 * Copyright (c) 2026 pe8sutd
 * SPDX-License-Identifier: Apache-2.0
 *
 * Random number core: 16-bit maximal-length Fibonacci LFSR,
 * x^16 + x^15 + x^13 + x^4 + 1 (period 65535).
 *
 * For every number the LFSR advances 16 steps, then the 5 newest bits are read
 * as {sign, magnitude}. "Minus zero" (10000) is rejected and another 16 steps
 * are taken, so all 31 values -15..+15 are equally likely.
 */
`default_nettype none

module rng_core #(
    parameter TICK      = 25_000_000,  // clocks per number, normal speed
    parameter TICK_FAST = 25_000       // clocks per number, fast mode
) (
    input  wire       clk,
    input  wire       hold,     // 1 = stopped, (re)load the seed
    input  wire       fast,
    input  wire [7:0] seed,
    output reg  [4:0] num,      // {negative, magnitude[3:0]}
    output reg        ready,    // num holds a valid number
    output reg        new_num   // one-clock pulse when num changes
);
  localparam [24:0] TICK_M1 = TICK - 1;
  localparam [24:0] FAST_M1 = TICK_FAST - 1;

  reg [15:0] lfsr;
  reg [24:0] timer;
  reg [ 4:0] steps;  // LFSR steps left for this number
  reg        busy;

  wire feedback = lfsr[15] ^ lfsr[14] ^ lfsr[12] ^ lfsr[3];
  wire tick = (timer >= (fast ? FAST_M1 : TICK_M1));

  always @(posedge clk) begin
    new_num <= 1'b0;
    if (hold) begin
      lfsr  <= {seed, ~seed};  // never all zeros, whatever the seed
      timer <= 25'd0;
      steps <= 5'd16;
      busy  <= 1'b1;           // first number appears right after start
      num   <= 5'd0;
      ready <= 1'b0;
    end else begin
      timer <= tick ? 25'd0 : timer + 25'd1;
      if (busy) begin
        if (steps != 5'd0) begin
          lfsr  <= {lfsr[14:0], feedback};
          steps <= steps - 5'd1;
        end else if (lfsr[4:0] == 5'b10000) begin
          steps <= 5'd16;      // minus zero: draw again
        end else begin
          num     <= lfsr[4:0];
          ready   <= 1'b1;
          new_num <= 1'b1;
          busy    <= 1'b0;
        end
      end else if (tick) begin
        steps <= 5'd16;
        busy  <= 1'b1;
      end
    end
  end
endmodule
