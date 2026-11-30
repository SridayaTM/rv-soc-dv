"""Constrained-random and directed tests of uart_apb, driven only over APB.

Scoreboard: every byte written to TXDATA (loopback on) must come back from
RXDATA unchanged and in order. Functional coverage is tracked in Python.
Run with SEED=<n> to reproduce a run exactly.
"""
import os
import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge

SEED = int(os.environ.get("SEED", random.SystemRandom().randrange(1, 10**6)))

A_CTRL, A_STATUS, A_TXDATA, A_RXDATA = 0x00, 0x04, 0x08, 0x0C
A_BAUDDIV, A_IRQ_EN, A_IRQ_STAT = 0x10, 0x14, 0x18
NAMES = {A_CTRL: "CTRL", A_STATUS: "STATUS", A_TXDATA: "TXDATA", A_RXDATA: "RXDATA",
         A_BAUDDIV: "BAUDDIV", A_IRQ_EN: "IRQ_EN", A_IRQ_STAT: "IRQ_STAT"}
READABLE = [A_CTRL, A_STATUS, A_RXDATA, A_BAUDDIV, A_IRQ_EN, A_IRQ_STAT]
WRITABLE = [A_CTRL, A_TXDATA, A_BAUDDIV, A_IRQ_EN, A_IRQ_STAT]


class Coverage:
    """Functional coverage bins (replaces SystemVerilog covergroups)."""
    def __init__(self):
        names = []
        names += [f"read_{NAMES[a]}" for a in READABLE]
        names += [f"write_{NAMES[a]}" for a in WRITABLE]
        names += ["outstanding_0", "outstanding_1_4", "outstanding_5_8", "outstanding_9_11"]
        names += [f"irq_en_{v}" for v in range(8)]
        names += ["irq_pin_high", "irq_pin_low",
                  "event_tx_empty", "event_rx_ready", "event_error",
                  "unmapped_access", "tx_full_ignored", "overrun", "frame_error"]
        self.bins = {n: 0 for n in names}

    def hit(self, name):
        self.bins[name] += 1

    def report(self):
        hit = sum(1 for v in self.bins.values() if v)
        for k, v in self.bins.items():
            print(f"  cover {k:20s} hits={v}")
        print(f"  functional coverage: {hit}/{len(self.bins)} bins ({100 * hit // len(self.bins)}%)")
        return [k for k, v in self.bins.items() if not v]


COV = Coverage()


def make_clock(dut):
    try:
        return Clock(dut.pclk, 10, unit="ns")    # cocotb 2.x
    except TypeError:
        return Clock(dut.pclk, 10, units="ns")   # cocotb 1.x


async def clocks(dut, n):
    for _ in range(n):
        await RisingEdge(dut.pclk)


async def reset(dut):
    dut.psel.value = 0
    dut.penable.value = 0
    dut.pwrite.value = 0
    dut.paddr.value = 0
    dut.pwdata.value = 0
    dut.rxd.value = 1
    dut.presetn.value = 0
    await clocks(dut, 4)
    await FallingEdge(dut.pclk)
    dut.presetn.value = 1
    await clocks(dut, 2)


async def apb_write(dut, addr, data):
    """APB write. Returns pslverr."""
    await FallingEdge(dut.pclk)
    dut.psel.value = 1
    dut.pwrite.value = 1
    dut.paddr.value = addr
    dut.pwdata.value = data
    dut.penable.value = 0
    await FallingEdge(dut.pclk)
    dut.penable.value = 1
    await RisingEdge(dut.pclk)              # access phase: sample before the edge takes effect
    err = int(dut.pslverr.value)
    await FallingEdge(dut.pclk)
    dut.psel.value = 0
    dut.penable.value = 0
    dut.pwrite.value = 0
    if addr in WRITABLE:
        COV.hit(f"write_{NAMES[addr]}")
    return err


async def apb_read(dut, addr):
    """APB read. Returns (data, pslverr, irq) all sampled in the access phase."""
    await FallingEdge(dut.pclk)
    dut.psel.value = 1
    dut.pwrite.value = 0
    dut.paddr.value = addr
    dut.penable.value = 0
    await FallingEdge(dut.pclk)
    dut.penable.value = 1
    await RisingEdge(dut.pclk)
    data = int(dut.prdata.value)
    err = int(dut.pslverr.value)
    irq = int(dut.irq.value)
    await FallingEdge(dut.pclk)
    dut.psel.value = 0
    dut.penable.value = 0
    if addr in READABLE:
        COV.hit(f"read_{NAMES[addr]}")
    return data, err, irq


async def wait_status(dut, bit, val, limit=4000):
    for _ in range(limit):
        st, _, _ = await apb_read(dut, A_STATUS)
        if ((st >> bit) & 1) == val:
            return True
    return False


async def send_frame(dut, byte, stop, bit_clks=16):
    dut.rxd.value = 0
    await clocks(dut, bit_clks)
    for i in range(8):
        dut.rxd.value = (byte >> i) & 1
        await clocks(dut, bit_clks)
    dut.rxd.value = stop
    await clocks(dut, bit_clks)
    dut.rxd.value = 1


def outstanding_bin(n):
    if n == 0: return "outstanding_0"
    if n <= 4: return "outstanding_1_4"
    if n <= 8: return "outstanding_5_8"
    return "outstanding_9_11"


def finish(name, errors, extra=""):
    for e in errors[:6]:
        print("  ERROR:", e)
    print(f"RESULT: {'PASS' if not errors else 'FAIL'} {name} seed={SEED} errors={len(errors)} {extra}")
    assert not errors, f"{len(errors)} errors, first: {errors[0]}"


# ------------------------------------------------------------------ tests

@cocotb.test()
async def apb_reset_and_unmapped(dut):
    """Reset values and unmapped-address behaviour."""
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    errors = []
    expect = {A_CTRL: 0, A_STATUS: 0x6, A_BAUDDIV: 27, A_IRQ_EN: 0, A_IRQ_STAT: 0, A_RXDATA: 0}
    for addr, val in expect.items():
        d, err, irq = await apb_read(dut, addr)
        if d != val or err:
            errors.append(f"reset value of {NAMES[addr]} = {d:#x} (expected {val:#x}) err={err}")
        if irq:
            errors.append("irq high after reset")
    for addr in (0x01C, 0x020, 0x100, 0x002, 0x00D):
        d, err, _ = await apb_read(dut, addr)
        if not err or d != 0:
            errors.append(f"read of {addr:#x}: err={err} data={d:#x}")
        if not await apb_write(dut, addr, 0xFFFFFFFF):
            errors.append(f"write to {addr:#x} did not raise pslverr")
        COV.hit("unmapped_access")
    d, _, _ = await apb_read(dut, A_CTRL)
    if d != 0:
        errors.append("unmapped write changed CTRL")
    finish("apb_reset_and_unmapped", errors)


@cocotb.test()
async def apb_random_loopback(dut):
    """Constrained-random software-style traffic with a scoreboard."""
    rng = random.Random(SEED)
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    errors = []
    model = deque()                 # bytes written and not yet read back
    irq_en = 0
    await apb_write(dut, A_BAUDDIV, 1)
    await apb_write(dut, A_CTRL, 7)           # loopback + TX + RX

    async def pop_rx():
        d, _, _ = await apb_read(dut, A_RXDATA)
        if not model:
            errors.append("RXDATA returned a byte the model never sent")
        else:
            exp = model.popleft()
            if d != exp:
                errors.append(f"RXDATA {d:#04x} expected {exp:#04x}")

    ops = ["w", "w", "w", "r", "r", "r", "s", "i", "e", "c", "u", "idle"]
    n_ops = 500
    for _ in range(n_ops):
        op = rng.choice(ops)
        if op == "w" and len(model) < 12:
            st, _, _ = await apb_read(dut, A_STATUS)
            if not (st & 1):                        # TX not full
                b = rng.randrange(256)
                COV.hit(outstanding_bin(len(model)))
                await apb_write(dut, A_TXDATA, b)
                model.append(b)
        elif op == "r":
            st, _, _ = await apb_read(dut, A_STATUS)
            if not ((st >> 2) & 1):                 # RX not empty
                await pop_rx()
        elif op == "s":
            st, _, _ = await apb_read(dut, A_STATUS)
            if (st & 1) and (st & 2):
                errors.append("TX_FULL and TX_EMPTY both set")
            if (st & 4) and (st & 8):
                errors.append("RX_EMPTY and RX_FULL both set")
            if st & 0x30:
                errors.append(f"sticky error flag set with no error injected: {st:#x}")
            if st >> 7:
                errors.append(f"reserved STATUS bits set: {st:#x}")
        elif op == "i":
            s, _, irq = await apb_read(dut, A_IRQ_STAT)
            if irq != int((s & irq_en) != 0):
                errors.append(f"irq pin {irq} but IRQ_STAT={s:#x} IRQ_EN={irq_en:#x}")
            if s & 4:
                errors.append("ERROR interrupt with no error injected")
        elif op == "e":
            v = rng.randrange(2**32)
            await apb_write(dut, A_IRQ_EN, v)
            irq_en = v & 7
        elif op == "c":
            await apb_write(dut, A_IRQ_STAT, rng.randrange(2**32))
        elif op == "u":
            addr = rng.choice([0x01C, 0x020, 0x100, 0x7FC, 0x001, 0x002, 0x00D, 0x019])
            if rng.random() < 0.5:
                err = await apb_write(dut, addr, rng.randrange(2**32))
            else:
                _, err, _ = await apb_read(dut, addr)
            if not err:
                errors.append(f"no pslverr for address {addr:#x}")
            COV.hit("unmapped_access")
        else:
            await clocks(dut, rng.randrange(1, 40))

    # drain: everything written must come back
    for _ in range(4000):
        if not model:
            break
        st, _, _ = await apb_read(dut, A_STATUS)
        if not ((st >> 2) & 1):
            await pop_rx()
        else:
            await clocks(dut, 8)
    if model:
        errors.append(f"{len(model)} bytes never came back")

    # one deterministic byte so the interrupt events are observed
    await apb_write(dut, A_IRQ_STAT, 7)
    await apb_write(dut, A_TXDATA, 0x5A)
    model.append(0x5A)
    await clocks(dut, 400)
    s, _, _ = await apb_read(dut, A_IRQ_STAT)
    if (s & 3) != 3:
        errors.append(f"TX_EMPTY/RX_READY not both set after a byte: {s:#x}")
    if s & 1: COV.hit("event_tx_empty")
    if s & 2: COV.hit("event_rx_ready")
    await pop_rx()

    # sweep every IRQ_EN value against a known IRQ_STAT
    s, _, _ = await apb_read(dut, A_IRQ_STAT)
    for v in range(8):
        await apb_write(dut, A_IRQ_EN, v)
        s, _, irq = await apb_read(dut, A_IRQ_STAT)
        COV.hit(f"irq_en_{v}")
        COV.hit("irq_pin_high" if irq else "irq_pin_low")
        if irq != int((s & v) != 0):
            errors.append(f"sweep: irq={irq} IRQ_STAT={s:#x} IRQ_EN={v}")

    # registers must hold what software last wrote
    d, _, _ = await apb_read(dut, A_CTRL)
    if d != 7: errors.append(f"CTRL changed to {d:#x}")
    d, _, _ = await apb_read(dut, A_BAUDDIV)
    if d != 1: errors.append(f"BAUDDIV changed to {d:#x}")
    finish("apb_random_loopback", errors, f"ops={n_ops}")


@cocotb.test()
async def apb_tx_full_ignored(dut):
    """UART-007: a write to a full TX FIFO is ignored."""
    rng = random.Random(SEED + 1)
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    errors = []
    data = [rng.randrange(256) for _ in range(17)]
    await apb_write(dut, A_BAUDDIV, 1)
    await apb_write(dut, A_CTRL, 0)                 # TX disabled so the FIFO fills
    for b in data:
        await apb_write(dut, A_TXDATA, b)
    st, _, _ = await apb_read(dut, A_STATUS)
    if not (st & 1):
        errors.append("TX_FULL not set after 17 writes")
    await apb_write(dut, A_CTRL, 7)
    if not await wait_status(dut, 3, 1):
        errors.append("RX never became full")
    await clocks(dut, 400)
    st, _, _ = await apb_read(dut, A_STATUS)
    if st & 0x20:
        errors.append("overrun flagged: more than 16 bytes were transmitted")
    for i in range(16):
        d, _, _ = await apb_read(dut, A_RXDATA)
        if d != data[i]:
            errors.append(f"byte {i}: {d:#04x} expected {data[i]:#04x}")
    st, _, _ = await apb_read(dut, A_STATUS)
    if not ((st >> 2) & 1):
        errors.append("RX not empty: the 17th write was not ignored")
    else:
        COV.hit("tx_full_ignored")
    finish("apb_tx_full_ignored", errors)


@cocotb.test()
async def apb_overrun(dut):
    """Overrun: byte dropped, older bytes intact, flag clears with W1C."""
    rng = random.Random(SEED + 2)
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    errors = []
    data = [rng.randrange(256) for _ in range(17)]
    await apb_write(dut, A_BAUDDIV, 1)
    await apb_write(dut, A_CTRL, 7)
    for b in data[:16]:
        await apb_write(dut, A_TXDATA, b)
    if not await wait_status(dut, 3, 1):
        errors.append("RX never became full")
    await clocks(dut, 400)
    await apb_write(dut, A_TXDATA, data[16])          # one byte too many
    await clocks(dut, 500)
    st, _, _ = await apb_read(dut, A_STATUS)
    s, _, _ = await apb_read(dut, A_IRQ_STAT)
    if not (st & 0x20):
        errors.append("OVERRUN flag not set")
    else:
        COV.hit("overrun")
    if s & 4:
        COV.hit("event_error")
    else:
        errors.append("IRQ_STAT ERROR not set")
    for i in range(16):
        d, _, _ = await apb_read(dut, A_RXDATA)
        if d != data[i]:
            errors.append(f"byte {i}: {d:#04x} expected {data[i]:#04x}")
    await apb_write(dut, A_IRQ_STAT, 4)
    st, _, _ = await apb_read(dut, A_STATUS)
    s, _, _ = await apb_read(dut, A_IRQ_STAT)
    if st & 0x20 or s & 4:
        errors.append("W1C did not clear OVERRUN / ERROR")
    finish("apb_overrun", errors)


@cocotb.test()
async def apb_frame_error_pin(dut):
    """Framing error on the external pin, then recovery."""
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    errors = []
    await apb_write(dut, A_BAUDDIV, 1)
    await apb_write(dut, A_CTRL, 3)                   # TX + RX, no loopback
    await clocks(dut, 40)
    await send_frame(dut, 0x3C, 0)                    # stop bit low
    await clocks(dut, 64)
    st, _, _ = await apb_read(dut, A_STATUS)
    s, _, _ = await apb_read(dut, A_IRQ_STAT)
    if st & 0x10:
        COV.hit("frame_error")
    else:
        errors.append("FRAME_ERR not set")
    if not (s & 4):
        errors.append("IRQ_STAT ERROR not set")
    if s & 2:
        errors.append("bad frame raised RX_READY")
    await apb_write(dut, A_IRQ_STAT, 7)
    await send_frame(dut, 0x96, 1)
    await clocks(dut, 64)
    d, _, _ = await apb_read(dut, A_RXDATA)
    if d != 0x96:
        errors.append(f"byte after the error: {d:#04x}")
    finish("apb_frame_error_pin", errors)


@cocotb.test()
async def apb_coverage_closed(dut):
    """Every functional coverage bin must have been hit."""
    missing = COV.report()
    ok = not missing
    print(f"RESULT: {'PASS' if ok else 'FAIL'} apb_coverage_closed seed={SEED} missing={len(missing)}")
    assert ok, f"coverage holes: {missing}"
