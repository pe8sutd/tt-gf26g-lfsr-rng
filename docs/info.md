## How it works

The chip shows a new random number from -15 to +15 every second. The 7-segment display shows the magnitude as one hex digit, 0 to F, and the decimal point is the minus sign. So `F` is +15 and `F.` is -15.

- **Random numbers:** a 16-bit LFSR (x^16 + x^15 + x^13 + x^4 + 1, period 65535) advances 16 steps for every number. Five bits are then read as a sign and a 4-bit magnitude. "Minus zero" is thrown away and drawn again, so all 31 values are equally likely. The same seed always gives the same sequence.
- **Timer:** a counter divides the 25 MHz clock down to one number per second.
- **Reset button:** the first press stops and resets the generator, and the display shows `-`. The next press starts it. The button is debounced for 10 ms, so hold it at least that long. The run/stop state is kept in flip-flops that `rst_n` does not clear. They are cleared by `ena`.
- **UART TX (`uio[1]`):** every number is sent at 115200 baud, 8N1, as a line of text: sign, two decimal digits, CR, LF. For example `+07` or `-15`.
- **UART RX (`uio[2]`):** takes the commands in the table below, at 115200 baud, 8N1.

| Send | Effect |
| --- | --- |
| `S` + two hex digits, e.g. `S5A` | Use this seed instead of the switches. If the generator is running, the sequence restarts with the new seed. |
| `F` | Fast mode: 1000 numbers per second, for collecting statistics |
| `N` | Normal mode: one number per second |

Letters can be upper or lower case. Pressing the button to reset goes back to the switch seed and to normal speed.

The seed on `in0` to `in7` is read when the generator starts. Seed 0 is fine, because the LFSR is loaded with the seed and its inverse and can never be all zeros.

## How to test

Set the project clock to 25 MHz.

1. Set a seed on the input switches `in0` to `in7`.
2. Select the project. The display should show `-`, which means stopped. If it shows digits, press the reset button once.
3. Press and release the reset button to start. The first number appears at once, and a new one follows every second.
4. Press the button again to stop and reset. The display shows `-`.
5. Press again to start. With the same seed, the same sequence repeats.

First numbers to expect:

| Seed | Sequence |
| --- | --- |
| 0x00 | +9, +11, -4, +2, +4, +6, +13, -5 |
| 0x01 | +8, +12, -4, -8, +11, +11, -14, +7 |
| 0x3C | -7, +3, +6, -3, -6, -11, -10, +10 |
| 0x5A | +4, -6, -10, +9, -11, -14, -14, +10 |
| 0xFF | 0, -13, 0, +9, -10, -11, -1, +14 |

For the UART, connect a 3.3 V USB-UART adapter: `uio[1]` to the adapter's RX, `uio[2]` to the adapter's TX, and ground to ground. Open a terminal at 115200 baud, 8N1. The numbers scroll by as the display changes. Stop the generator, type `S5A`, then press the button to start from seed 0x5A.

If nothing drives `uio[2]`, tie it to 3.3 V so that noise is not read as data.

Status pins: `uio[4]` is high while running, `uio[5]` toggles on every new number, and `uio[6]` is high when the seed came from the UART.

## External hardware

- The 7-segment display, input switches and reset button on the Tiny Tapeout demo board
- Optional: a 3.3 V USB-UART adapter (the signals match a UART Pmod on the bidirectional port: pin 2 = TX from the chip, pin 3 = RX into the chip)
