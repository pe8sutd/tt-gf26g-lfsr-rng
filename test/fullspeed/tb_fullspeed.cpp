// SPDX-License-Identifier: Apache-2.0
// Real-time check with Verilator: 50 MHz clock, 1 number per second, 115200 baud.
// Decodes TX by nanosecond time, like a real terminal would.
#include "Vtt_um_pe8sutd_lfsr_rng.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <string>
static Vtt_um_pe8sutd_lfsr_rng *d;
static uint64_t cyc = 0;
static std::string text;
static double rx_next = 0; static int rx_bit = -1, rx_byte = 0, prev = 1;
static void step() {
  d->clk = 1; d->eval(); d->clk = 0; d->eval(); cyc++;
  double t = cyc * 20.0, bit = 1e9 / 115200;
  int tx = (d->uio_out >> 1) & 1;
  if (rx_bit < 0) { if (prev && !tx) { rx_bit = 0; rx_byte = 0; rx_next = t + 0.5 * bit; } }
  else if (t >= rx_next) {
    if (rx_bit == 0) { if (tx) rx_bit = -2; }        // glitch, not a start bit
    else if (rx_bit < 9) rx_byte |= tx << (rx_bit - 1);
    else { if (!tx) { puts("FAIL: stop bit"); exit(1); } text += (char)rx_byte; rx_bit = -2; }
    rx_bit++; rx_next += bit;
  }
  prev = tx;
}
static void run(uint64_t n) { while (n--) step(); }
int main() {
  d = new Vtt_um_pe8sutd_lfsr_rng;
  d->ena = 0; d->rst_n = 0; d->ui_in = 0x3C; d->uio_in = 4; run(10);
  d->ena = 1; run(10); d->rst_n = 1; run(1000000);
  if (d->uo_out != 0x40) { puts("FAIL: not stopped"); return 1; }
  d->rst_n = 0; run(2000000); d->rst_n = 1;          // 40 ms press
  uint64_t last = 0; int beat = 0, seen = 0, ok = 1;
  while (seen < 6) {
    step();
    int b = (d->uio_out >> 5) & 1;
    if (b != beat) {
      beat = b;
      if (last) { double s = (cyc - last) * 20e-9; printf("interval %.7f s\n", s); ok &= s > 0.99999 && s < 1.00001; }
      last = cyc; seen++;
    }
  }
  run(100000);
  printf("UART:\n%s", text.c_str());
  ok &= text.size() == 30;
  puts(ok ? "PASS" : "FAIL"); return !ok;
}
