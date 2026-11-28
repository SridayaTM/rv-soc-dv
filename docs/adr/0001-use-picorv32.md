# ADR-0001: Use PicoRV32 as the CPU core

**Status:** Accepted

## Context
The project's goal is the verification flow, not a new CPU. We need a small RV32I core that is open source, simulates quickly in Verilator, synthesizes cleanly in Yosys, and exposes a trace interface for co-simulation.

## Decision
Use PicoRV32 (YosysHQ, ISC license) unmodified, with its RVFI trace interface enabled for lockstep co-simulation.

## Consequences
- (+) Small, well known, works with the same open toolchain used for everything else.
- (+) RVFI support makes ISS lockstep checking practical.
- (-) The core is third-party and already widely tested, so the original verification work targets the UART, bus and peripherals, plus the flow itself. The README must state this clearly.
- (-) Core is not pipelined, so PPA results are not representative of modern cores.

## Alternatives considered
- Writing a custom core: too much scope, shifts focus away from verification.
- Larger cores (e.g. Ibex): heavier toolchain and SystemVerilog requirements.
