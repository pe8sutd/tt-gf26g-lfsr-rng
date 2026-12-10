/*
 * Copyright (c) 2026 pe8sutd
 * SPDX-License-Identifier: Apache-2.0
 *
 * Random number generator, -15..+15, one number per second.
 *   - 7-segment shows the magnitude 0..F, the decimal point is the minus sign
 *   - reset button: press = stop and reset (display shows "-"), press again = start
 *   - every number is sent over UART (115200 8N1) as text, e.g. "-15\r\n"
 *   - seed from ui_in, or over UART with "S" + two hex digits, e.g. "S5A"
 */
`default_nettype none

module tt_um_pe8sutd_lfsr_rng (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // high while the design is selected
    input  wire       clk,      // clock, 25 MHz
    input  wire       rst_n     // reset_n - low to reset
);
  localparam CLK_HZ = 25_000_000;
  localparam DIV    = CLK_HZ / 115_200;

  // ------------------------------------------------------------------
  // Button section. This state must survive rst_n, because rst_n is the button.
  // It is cleared by ena, which is low until the design is selected.
  // ------------------------------------------------------------------
  reg  [ 2:0] rst_sync;    // synchronised rst_n, [2] = previous level
  reg         pressed;     // debounced button
  reg  [17:0] debounce;    // time since the last edge, stops at 2^18 clocks = 10.5 ms
  reg         run;         // toggles on every debounced press
  reg  [ 7:0] uart_seed;
  reg         uart_seed_on;

  wire        rst = ~rst_sync[1];
  wire        edge_seen = (rst_sync[2] != rst_sync[1]);
  wire        settled = (&debounce) & ~edge_seen;  // button steady for 10.5 ms
  wire        press = settled & rst & ~pressed;
  wire        seed_load;
  wire [ 7:0] seed_rx;

  always @(posedge clk or negedge ena) begin
    if (!ena) begin
      rst_sync     <= 3'b000;
      pressed      <= 1'b1;  // reset held during power-up is not a press
      debounce     <= 18'd0;
      run          <= 1'b0;
      uart_seed    <= 8'd0;
      uart_seed_on <= 1'b0;
    end else begin
      rst_sync <= {rst_sync[1:0], rst_n};

      if (edge_seen) debounce <= 18'd0;
      else if (!settled) debounce <= debounce + 18'd1;

      if (settled) pressed <= rst;

      if (press) begin
        run <= ~run;
        if (run) uart_seed_on <= 1'b0;  // reset press: back to the switch seed
      end else if (seed_load) begin
        uart_seed    <= seed_rx;
        uart_seed_on <= 1'b1;
      end
    end
  end

  // Running: started, and the button is released and steady. Contact bounce
  // therefore cannot restart the generator for a moment during a stop press.
  // Registered, because it drives most of the design (timing).
  reg active;
  always @(posedge clk or negedge ena) begin
    if (!ena) active <= 1'b0;
    else      active <= run & settled & ~pressed & ~rst;
  end

  // ------------------------------------------------------------------
  // Seed
  // ------------------------------------------------------------------
  reg [7:0] sw_meta, sw;
  always @(posedge clk) begin
    sw_meta <= ui_in;
    sw      <= sw_meta;
  end
  wire [7:0] seed = uart_seed_on ? uart_seed : sw;

  // ------------------------------------------------------------------
  // UART receive: "S" + 2 hex digits = seed, "F" = fast, "N" = normal speed
  // ------------------------------------------------------------------
  wire [7:0] rx_data;
  wire       rx_valid;

  rng_uart_rx #(.DIV(DIV)) u_rx (
      .clk(clk), .rst(rst), .rxd(uio_in[2]), .data(rx_data), .valid(rx_valid)
  );

  wire [7:0] ch = {rx_data[7:6], rx_data[5] & ~rx_data[6], rx_data[4:0]};  // to upper case
  wire is_digit = (ch >= "0") & (ch <= "9");
  wire is_af    = (ch >= "A") & (ch <= "F");
  wire is_hex   = is_digit | is_af;
  wire [3:0] nibble = is_digit ? ch[3:0] : ch[3:0] + 4'd9;

  reg [1:0] parse;  // 0 = command, 1 = high digit, 2 = low digit
  reg [3:0] seed_hi;
  reg       fast;
  reg       reload;

  assign seed_load = rx_valid & (parse == 2'd2) & is_hex;
  assign seed_rx   = {seed_hi, nibble};

  always @(posedge clk) begin
    if (rst) begin
      parse   <= 2'd0;
      seed_hi <= 4'd0;
      fast    <= 1'b0;
      reload  <= 1'b0;
    end else begin
      reload <= seed_load;  // restart the sequence once the new seed is stored
      if (rx_valid) begin
        if (ch == "S") begin
          parse <= 2'd1;
        end else if (parse == 2'd1 && is_hex) begin
          seed_hi <= nibble;
          parse   <= 2'd2;
        end else begin
          parse <= 2'd0;
          if (parse == 2'd0) begin
            if (ch == "F") fast <= 1'b1;
            if (ch == "N") fast <= 1'b0;
          end
        end
      end
    end
  end

  // ------------------------------------------------------------------
  // Random numbers and display
  // ------------------------------------------------------------------
  wire [4:0] num;
  wire       ready, new_num;

  rng_core #(.TICK(CLK_HZ), .TICK_FAST(CLK_HZ / 1000)) u_core (
      .clk(clk), .hold(~active | reload), .fast(fast), .seed(seed),
      .num(num), .ready(ready), .new_num(new_num)
  );

  wire [6:0] digit;
  rng_hex7seg u_seg (.hex(num[3:0]), .seg(digit));

  assign uo_out[6:0] = ready ? digit : 7'h40;  // "-" when stopped
  assign uo_out[7]   = ready & num[4];         // DP = minus

  // ------------------------------------------------------------------
  // UART transmit: sign, tens, ones, CR, LF
  // ------------------------------------------------------------------
  reg  [2:0] pos;      // character to send, 5 = nothing to send
  reg        pending;
  reg  [4:0] msg;      // copy, so a line is never a mix of two numbers
  reg        beat;
  wire       tx_busy, txd;
  wire       ten  = (msg[3:0] >= 4'd10);
  wire [3:0] ones = ten ? msg[3:0] - 4'd10 : msg[3:0];

  reg  [7:0] tx_char;
  always @(*) begin
    case (pos)
      3'd0:    tx_char = msg[4] ? "-" : "+";
      3'd1:    tx_char = {7'b0011000, ten};
      3'd2:    tx_char = {4'b0011, ones};
      3'd3:    tx_char = 8'h0D;
      default: tx_char = 8'h0A;
    endcase
  end

  wire sending  = (pos != 3'd5);
  wire tx_start = sending & ~tx_busy;

  rng_uart_tx #(.DIV(DIV)) u_tx (
      .clk(clk), .rst(~active), .start(tx_start), .data(tx_char),
      .txd(txd), .busy(tx_busy)
  );

  always @(posedge clk) begin
    if (!active) begin
      pos     <= 3'd5;
      pending <= 1'b0;
      msg     <= 5'd0;
      beat    <= 1'b0;
    end else begin
      if (tx_start) pos <= pos + 3'd1;
      if (pending && !sending) begin
        msg     <= num;
        pos     <= 3'd0;
        pending <= 1'b0;
      end
      if (new_num) begin
        pending <= 1'b1;
        beat    <= ~beat;
      end
    end
  end

  // ------------------------------------------------------------------
  // Bidirectional pins: uio[1] = TX, uio[2] = RX, uio[6:4] = status
  // ------------------------------------------------------------------
  assign uio_out = {1'b0, uart_seed_on, beat, active, 2'b00, txd, 1'b0};
  assign uio_oe  = 8'b0111_0010;

  // List all unused inputs to prevent warnings
  wire _unused = &{uio_in[7:3], uio_in[1:0], 1'b0};

endmodule
