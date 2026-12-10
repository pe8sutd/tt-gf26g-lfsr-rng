![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg)

# LFSR Random Number Generator, -15 to +15 (Tiny Tapeout GF180)

A new random number every second on the 7-segment display, with the decimal point as the minus sign. Each number is also sent over UART. The seed comes from the input switches or over UART.

- [How it works and how to test it](docs/info.md)
- `src/project.v`: top level `tt_um_pe8sutd_lfsr_rng`, button, commands and pins
- `src/rng_core.v`: LFSR and 1-second timer
- `src/uart_tx.v`, `src/uart_rx.v`: UART, 115200 8N1
- `src/hex7seg.v`: display decoder

## Tests

- `cd test && make` runs the cocotb tests against a Python model of the generator. The same tests run on the gate-level netlist in the GDS workflow.
- `test/fullspeed/run.sh` checks the real 1-second interval with Verilator.

Built from the [Tiny Tapeout GF Verilog template](https://github.com/TinyTapeout/ttgf-verilog-template).
