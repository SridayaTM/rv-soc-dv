import os
import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge

DEPTH = 16
SEED = int(os.environ.get("SEED", random.SystemRandom().randrange(1, 10**6)))


def make_clock(dut):
    try:
        return Clock(dut.clk, 10, unit="ns")    # cocotb 2.x
    except TypeError:
        return Clock(dut.clk, 10, units="ns")   # cocotb 1.x


class Coverage:
    """Tiny functional-coverage tracker (replaces SV covergroups)."""
    def __init__(self):
        self.bins = {
            "empty": 0, "low(1-4)": 0, "mid(5-11)": 0, "high(12-15)": 0, "full": 0,
            "write_when_full": 0, "read_when_empty": 0, "simul_rw": 0,
        }

    def sample(self, count, wr, rd):
        if count == 0: self.bins["empty"] += 1
        elif count <= 4: self.bins["low(1-4)"] += 1
        elif count <= 11: self.bins["mid(5-11)"] += 1
        elif count < DEPTH: self.bins["high(12-15)"] += 1
        else: self.bins["full"] += 1
        if wr and count == DEPTH: self.bins["write_when_full"] += 1
        if rd and count == 0: self.bins["read_when_empty"] += 1
        if wr and rd: self.bins["simul_rw"] += 1

    def report(self):
        hit = sum(1 for v in self.bins.values() if v)
        for k, v in self.bins.items():
            print(f"  cover {k:18s} hits={v}")
        print(f"  functional coverage: {hit}/{len(self.bins)} bins "
              f"({100 * hit // len(self.bins)}%)")
        return hit == len(self.bins)


async def reset(dut):
    dut.wr_en.value = 0
    dut.rd_en.value = 0
    dut.wdata.value = 0
    dut.rst_n.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


def check(dut, model, errors, tag):
    """Scoreboard: DUT outputs must equal the reference model."""
    count = int(dut.count.value)
    exp = len(model)
    if count != exp:
        errors.append(f"{tag}: count={count} expected={exp}")
    if int(dut.full.value) != (exp == DEPTH):
        errors.append(f"{tag}: full flag wrong (model count={exp})")
    if int(dut.empty.value) != (exp == 0):
        errors.append(f"{tag}: empty flag wrong (model count={exp})")
    if exp > 0 and int(dut.rdata.value) != model[0]:
        errors.append(f"{tag}: rdata={int(dut.rdata.value):#x} expected={model[0]:#x}")


@cocotb.test()
async def fifo_random(dut):
    """FIFO-004: ordering under constrained-random traffic, with coverage."""
    rng = random.Random(SEED)
    cov = Coverage()
    errors = []
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    model = deque()

    # phases bias traffic toward filling, draining, and balanced
    phases = [(0.8, 0.2), (0.2, 0.8), (0.5, 0.5), (0.95, 0.05), (0.05, 0.95)]
    for p_wr, p_rd in phases:
        for _ in range(300):
            check(dut, model, errors, "pre")
            wr = rng.random() < p_wr
            rd = rng.random() < p_rd
            data = rng.randrange(256)
            dut.wr_en.value = int(wr)
            dut.rd_en.value = int(rd)
            dut.wdata.value = data
            cov.sample(len(model), wr, rd)
            # reference model of the same handshake rules
            do_wr = wr and len(model) < DEPTH
            do_rd = rd and len(model) > 0
            if do_rd:
                model.popleft()
            if do_wr:
                model.append(data)
            await FallingEdge(dut.clk)

    closed = cov.report()
    ok = not errors and closed
    for e in errors[:5]:
        print("  ERROR:", e)
    print(f"RESULT: {'PASS' if ok else 'FAIL'} fifo_random seed={SEED} "
          f"errors={len(errors)} cov_closed={closed}")
    assert not errors, f"{len(errors)} mismatches, first: {errors[0]}"
    assert closed, "functional coverage not closed"


@cocotb.test()
async def fifo_reset_midflight(dut):
    """FIFO-005: reset in the middle of traffic returns the FIFO to empty."""
    cocotb.start_soon(make_clock(dut).start())
    await reset(dut)
    for i in range(7):
        dut.wr_en.value = 1
        dut.wdata.value = i
        await FallingEdge(dut.clk)
    dut.wr_en.value = 0
    assert int(dut.count.value) == 7
    dut.rst_n.value = 0
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)
    ok = int(dut.count.value) == 0 and int(dut.empty.value) == 1
    print(f"RESULT: {'PASS' if ok else 'FAIL'} fifo_reset_midflight seed={SEED}")
    assert ok, "FIFO not empty after reset"
