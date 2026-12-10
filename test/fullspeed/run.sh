#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Real 1-second timing check (125 million clocks). Needs verilator.
set -e
cd "$(dirname "$0")"
verilator --cc --exe --build -O3 -CFLAGS -O2 -Wno-fatal --top-module tt_um_pe8sutd_lfsr_rng \
  ../../src/project.v ../../src/rng_core.v ../../src/uart_tx.v ../../src/uart_rx.v ../../src/hex7seg.v \
  tb_fullspeed.cpp >/dev/null
./obj_dir/Vtt_um_pe8sutd_lfsr_rng
