# ADR-0003: Testbench framework for block-level verification

**Status:** Accepted (feasibility confirmed: cocotb + system Icarus, random seeds, scoreboard, 8/8 coverage bins; see tb/block/cocotb_fifo)

## Context
Block-level tests need constrained-random stimulus, a reference model, a scoreboard and functional coverage. Full UVM requires a commercial simulator. Verilator's SystemVerilog class and coverage support is partial.

## Decision (provisional)
Use cocotb (Python) for block-level testbenches, with Icarus Verilog or Verilator as the simulator, and Python-side functional coverage. Plain Verilog self-checking testbenches (like fifo_tb.v) remain for quick directed tests and the SoC level.

## Consequences
- (+) Python makes randomization, reference models and scoreboards short and readable.
- (+) Works with the open toolchain and runs in CI.
- (-) Functional coverage is hand-built in Python instead of using SystemVerilog covergroups.
- (-) Simulation is slower than pure RTL testbenches.

## Open check
Run the FIFO through a cocotb test with the OSS CAD Suite simulator and confirm that it runs, produces the RESULT log line, and can be driven by random seeds. Update this ADR to Accepted or Rejected with the outcome.

## Alternatives considered
- SystemVerilog with Verilator only: weaker random and coverage support.
- UVM on a commercial simulator: not reproducible with open tools.

## Outcome
Feasibility test passed. One issue found: the OSS CAD Suite's `vvp` wrapper sets `PYTHONHOME` to its bundled Python, which breaks cocotb loaded from a venv. Workaround: run cocotb against the system Icarus Verilog (`ICARUS_BIN_DIR=/usr/bin`). The rest of the flow keeps using the OSS CAD Suite tools. The Docker image will make this split explicit.
