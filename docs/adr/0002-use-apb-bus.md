# ADR-0002: Use APB for peripheral access

**Status:** Accepted

## Context
PicoRV32 exposes a simple native memory interface. Peripherals need a bus that is easy to implement, easy to verify, and recognised by industry.

## Decision
Bridge the core's native memory interface to AMBA APB for all peripherals (UART, GPIO, timer, interrupt controller). SRAM connects directly for speed.

## Consequences
- (+) APB is simple, so the bridge and protocol checks (APB-001 to APB-003) can be fully proved with formal methods.
- (+) APB peripherals are common in real SoCs, which makes the design relatable in interviews.
- (-) APB has no burst or pipelining, so peripheral bandwidth is low. Acceptable for a UART, GPIO and timer.

## Alternatives considered
- Wishbone: also simple, but APB is more widely recognised in industry.
- AXI-Lite: more complex, with little benefit for slow peripherals.
