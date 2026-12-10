# SPDX-FileCopyrightText: © 2026 pe8sutd
# SPDX-License-Identifier: Apache-2.0
#
# The same tests run on the RTL and on the gate-level netlist. Only pins are used.
# The 1-second interval (25 million clocks) is checked by test/fullspeed.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

CLK_NS = 40
DIV = 217
DEBOUNCE = 1 << 18
FAST_TICK = 25_000
SEG = [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07,
       0x7F, 0x6F, 0x77, 0x7C, 0x39, 0x5E, 0x79, 0x71]
DASH = 0x40


def model(seed):
    """Reference model: yields the numbers for an 8-bit seed."""
    s = (seed << 8) | (seed ^ 0xFF)
    while True:
        for _ in range(16):
            fb = (s >> 15 ^ s >> 14 ^ s >> 12 ^ s >> 3) & 1
            s = (s << 1 | fb) & 0xFFFF
        if s & 31 != 16:
            yield -(s & 15) if s & 16 else s & 15


def display(n):
    return SEG[abs(n)] | (0x80 if n < 0 else 0)


def line(n):
    return f"{'-' if n < 0 else '+'}{abs(n):02d}\r\n"


class Chip:
    def __init__(self, dut):
        self.dut = dut
        self.rx = []
        cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())

    async def power_up(self, seed):
        d = self.dut
        d.ena.value = 0
        d.ui_in.value = seed
        d.uio_in.value = 0x04  # RX idles high
        d.rst_n.value = 0
        await ClockCycles(d.clk, 10)
        d.ena.value = 1
        await ClockCycles(d.clk, 10)
        d.rst_n.value = 1
        await ClockCycles(d.clk, DEBOUNCE + 20)
        assert d.uio_oe.value == 0b01110010
        self.check_stopped()
        cocotb.start_soon(self.uart_monitor())

    def check_stopped(self):
        assert self.dut.uo_out.value == DASH
        assert self.dut.uio_out.value[4] == 0, "RUN"
        assert self.dut.uio_out.value[1] == 1, "TX idles high"

    async def bounce(self, final):
        for i in range(5):
            self.dut.rst_n.value = (i & 1) ^ final ^ 1
            await ClockCycles(self.dut.clk, 900 + 137 * i)
        self.dut.rst_n.value = final

    async def press(self):
        """Push and release the reset button, with contact bounce."""
        await self.bounce(0)
        await ClockCycles(self.dut.clk, DEBOUNCE + 50)
        await self.bounce(1)
        await ClockCycles(self.dut.clk, DEBOUNCE - 50)
        self.check_stopped()
        await ClockCycles(self.dut.clk, 200)

    async def send(self, text):
        for c in text.encode():
            for bit in [0] + [(c >> i) & 1 for i in range(8)] + [1]:
                self.dut.uio_in.value = bit << 2
                await ClockCycles(self.dut.clk, DIV)

    async def uart_monitor(self):
        """Decode TX. Waits by time, not clocks, like a real terminal."""
        bit = Timer(round(1e9 / 115200), unit="ns")
        half = Timer(round(0.5e9 / 115200), unit="ns")
        tx = self.dut.uio_out
        prev = 1
        while True:
            await tx.value_change
            now = int(tx.value[1])
            if prev == 1 and now == 0:
                await half
                assert tx.value[1] == 0, "start bit"
                byte = 0
                for i in range(8):
                    await bit
                    byte |= int(tx.value[1]) << i
                await bit
                assert tx.value[1] == 1, "stop bit"
                self.rx.append(chr(byte))
                now = 1
            prev = now

    async def next_number(self, timeout_clocks=FAST_TICK + 100):
        """Wait for the NEW pin to toggle, return the displayed pattern."""
        old = int(self.dut.uio_out.value[5])
        for _ in range(timeout_clocks // 50):
            await ClockCycles(self.dut.clk, 50)
            if int(self.dut.uio_out.value[5]) != old:
                return int(self.dut.uo_out.value)
        raise AssertionError("no new number")


@cocotb.test()
async def test_switch_seed_start_stop(dut):
    """Switch seed, start, numbers on display and UART, stop, same seed repeats."""
    chip = Chip(dut)
    await chip.power_up(0x3C)

    for _ in range(2):
        chip.rx.clear()
        await chip.press()  # start
        assert dut.uio_out.value[4] == 1, "RUN"
        gen = model(0x3C)
        expected = [next(gen)]
        assert dut.uo_out.value == display(expected[0]), "first number right after start"
        await chip.send("F")
        for _ in range(12):
            expected.append(next(gen))
            assert await chip.next_number() == display(expected[-1])
        await ClockCycles(dut.clk, 15_000)
        assert "".join(chip.rx) == "".join(line(n) for n in expected)
        dut._log.info(f"seed 0x3C: {expected}")

        sent = len(chip.rx)
        await chip.press()  # reset, with bounce: nothing more may be sent
        chip.check_stopped()
        assert len(chip.rx) == sent, "stray UART output while stopping"


@cocotb.test()
async def test_uart_seed(dut):
    """Seed over UART while stopped and while running; reset returns to the switches."""
    chip = Chip(dut)
    await chip.power_up(0x00)

    await chip.send("S5a")
    assert dut.uio_out.value[6] == 1, "UART seed active"
    chip.check_stopped()
    await chip.press()  # start
    gen = model(0x5A)
    assert dut.uo_out.value == display(next(gen)), "UART seed survives the start press"

    # commands that must be ignored: bad hex, noise
    await chip.send("S1x?S-")
    assert dut.uo_out.value == display(next(model(0x5A)))

    await chip.send("FSE7")  # new seed while running restarts the sequence
    await ClockCycles(dut.clk, 100)
    gen = model(0xE7)
    assert dut.uo_out.value == display(next(gen))
    for _ in range(5):
        assert await chip.next_number() == display(next(gen))

    # back to one number per second: nothing may change for two fast periods
    await chip.send("N")
    beat, shown = int(dut.uio_out.value[5]), int(dut.uo_out.value)
    await ClockCycles(dut.clk, 2 * FAST_TICK)
    assert int(dut.uio_out.value[5]) == beat and int(dut.uo_out.value) == shown

    await chip.press()  # reset
    assert dut.uio_out.value[6] == 0
    await chip.press()  # start, seed 0 from the switches must not lock up
    gen = model(0x00)
    assert dut.uo_out.value == display(next(gen))
    await chip.send("F")
    for _ in range(5):
        assert await chip.next_number() == display(next(gen))


@cocotb.test()
async def test_all_displayed_values(dut):
    """Run until all 31 values were seen on the display and over UART."""
    chip = Chip(dut)
    await chip.power_up(0xFF)
    await chip.press()
    gen = model(0xFF)
    seen = {next(gen)}
    await chip.send("F")
    count = 1
    gate_level = hasattr(dut, "VPWR")  # slow: a short run is enough there
    while len(seen) < (12 if gate_level else 31):
        n = next(gen)
        assert await chip.next_number() == display(n)
        seen.add(n)
        count += 1
    assert gate_level or seen == set(range(-15, 16))
    await ClockCycles(dut.clk, 15_000)
    gen = model(0xFF)
    assert "".join(chip.rx) == "".join(line(next(gen)) for _ in range(count))
    dut._log.info(f"{len(seen)} different values seen after {count} numbers")
