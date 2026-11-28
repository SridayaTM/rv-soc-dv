# rv-soc-dv

**A coverage-driven verification and PPA-regression platform for a RISC-V SoC, built on Linux with Bash, sed, awk and open-source EDA tools.**

![status](https://img.shields.io/badge/status-in%20development-orange)
![HDL](https://img.shields.io/badge/HDL-Verilog%2FSystemVerilog-blue)
![sim](https://img.shields.io/badge/sim-Verilator-green)
![formal](https://img.shields.io/badge/formal-SymbiYosys-purple)
![flow](https://img.shields.io/badge/flow-Bash%20%2B%20awk%20%2B%20SQLite-lightgrey)
![license](https://img.shields.io/badge/license-MIT-yellow)

---

## What this is

A small RISC-V SoC (PicoRV32 core, custom UART, APB peripherals) used as the **design under test**, wrapped in a verification and measurement flow that answers three questions engineers actually care about:

1. **Does it work?** Directed, constrained-random and formal verification, plus lockstep co-simulation against a golden ISS.
2. **How good is the proof?** Functional and code coverage, and a **mutation score** that measures whether the testbench catches injected bugs.
3. **Did a change make it worse?** Every commit is checked for functional regressions and for area/timing (PPA) degradation.

The SoC is the subject. **The flow is the product.**

> **Honesty note:** PicoRV32 is third-party (YosysHQ, ISC license) and is used as-is. The UART, bus bridge, peripherals, testbenches, formal properties and the entire regression platform in this repo are original work. Features are marked with their real status below.

---

## Architecture

```mermaid
flowchart TB
    subgraph L0["L0: Spec and plan"]
        SPEC[Architecture spec] --> VPLAN[Verification plan]
        VPLAN --> TRACE[Traceability matrix]
    end
    subgraph L1["L1: RTL"]
        CORE[PicoRV32] --> BRIDGE[Mem-to-APB bridge]
        BRIDGE --> UART[UART + FIFOs]
        BRIDGE --> GPIO[GPIO]
        BRIDGE --> TIMER[Timer]
        BRIDGE --> INTC[Interrupt ctrl]
        CORE --- SRAM[SRAM]
    end
    subgraph V["L2-L4: Verification"]
        BLK[Block tests: random + directed]
        FORMAL[Formal proofs]
        SOC[Firmware + riscv-tests]
        COSIM[Lockstep co-sim vs ISS]
    end
    subgraph P["L5-L6: Platform"]
        REG[Parallel regression engine]
        DB[(SQLite results DB)]
        TRIAGE[Failure triage]
        MUT[Mutation engine]
    end
    subgraph Q["L7-L8: Quality gates"]
        PPA[Yosys + OpenSTA PPA]
        CI[GitHub Actions + Docker]
        DASH[HTML dashboard]
    end
    L0 --> L1 --> V --> P --> Q
```

| Layer | Name | Contents |
|---|---|---|
| L0 | Spec and plan | Architecture, memory map, verification plan, requirement traceability |
| L1 | RTL design | PicoRV32, custom UART, FIFO, APB bridge, GPIO, timer, interrupt controller |
| L2 | Block verification | Self-checking testbenches, reference model, scoreboard, functional coverage |
| L3 | Formal | SymbiYosys proofs: FIFO, APB protocol, UART FSM |
| L4 | SoC verification | C firmware, riscv-tests, lockstep co-simulation |
| L5 | Regression engine | Parallel runner, seed management, SQLite results, awk/sed parsers |
| L6 | Quality analytics | Coverage merge, mutation testing, failure triage, flaky detection |
| L7 | PPA tracking | Area and timing per commit with regression gates |
| L8 | CI and reproducibility | Pinned Docker toolchain, GitHub Actions, dashboard |

---

## Key features

### Mutation testing engine (sed/awk)
Injects single-point faults into the RTL (operator swaps, constant flips, stuck conditions), reruns the regression, and reports the **mutation score**: the share of injected bugs the testbench catches. Survivors are reviewed and either killed with new tests or documented as equivalent mutants.

### Automated failure triage
Failure messages are normalized with sed (timestamps, seeds, addresses stripped), hashed into **signatures**, and clustered. Output looks like: *"47 failures, 3 unique root causes"*, each with first-seen commit and a one-line replay command.

### Deterministic seed replay
Every job stores seed, config and git SHA. `make replay JOB=<id>` reproduces a failure exactly, with waveforms enabled.

### Lockstep co-simulation
Retired instructions from the core's RVFI trace are compared against a golden ISS. The run halts at the first divergence and prints PC, instruction and register mismatch.

### Coverage-driven seed ranking
Seeds are ranked by incremental coverage (greedy set cover) to produce a minimized suite that keeps coverage at a fraction of the runtime.

### PPA regression gates
Yosys and OpenSTA run on every commit with fixed constraints. CI fails if area, cell count or worst negative slack degrade past set thresholds.

### Traceability
A generated report joins the verification plan with live results. Any requirement lacking a passing test or coverage hit shows as **OPEN**.

---

## Project status

Legend: `[x]` done, `[~]` in progress, `[ ]` planned.

| Phase | Scope | Status |
|---|---|---|
| A | Spec, repo, Docker toolchain, UART RTL | `[~]` |
| B | Block verification, formal, coverage closure | `[ ]` |
| C | SoC integration, firmware, riscv-tests | `[ ]` |
| D | Regression engine, SQLite, triage, replay | `[ ]` |
| E | Mutation engine, co-simulation, PPA gates | `[ ]` |
| F | Write-up, demo, v1.0 release | `[ ]` |

---

## Results

*Filled in with measured numbers as each phase lands. Nothing below is claimed until it is measured.*

| Metric | Value |
|---|---|
| Requirements traced / total | TBD |
| Functional coverage | TBD |
| Line coverage (own RTL) | TBD |
| Formal properties proved | TBD |
| Randomized tests executed | TBD |
| Regression speedup (N workers vs serial) | TBD |
| Bugs found and fixed during verification | TBD |
| Mutation score | TBD |
| Failures vs unique signatures | TBD |
| Seed suite runtime reduction at equal coverage | TBD |
| PPA (cells / area / WNS) at v1.0 | TBD |

---

## SoC memory map

| Region | Base | Size |
|---|---|---|
| SRAM | `0x0000_0000` | 64 KB |
| UART | `0x1000_0000` | 4 KB |
| GPIO | `0x1000_1000` | 4 KB |
| Timer | `0x1000_2000` | 4 KB |
| Interrupt controller | `0x1000_3000` | 4 KB |
| Sim exit (testbench only) | `0x2000_0000` | 4 B |

### UART registers

| Offset | Name | Access | Description |
|---|---|---|---|
| `0x00` | CTRL | RW | TX_EN, RX_EN, LOOPBACK |
| `0x04` | STATUS | RO | TX_FULL, TX_EMPTY, RX_EMPTY, RX_FULL, FRAME_ERR, OVERRUN |
| `0x08` | TXDATA | WO | Push byte to TX FIFO |
| `0x0C` | RXDATA | RO | Pop byte from RX FIFO |
| `0x10` | BAUDDIV | RW | Baud divider |
| `0x14` | IRQ_EN | RW | TX_EMPTY, RX_READY, ERROR |
| `0x18` | IRQ_STAT | W1C | Interrupt status |

---

## Quick start

> Commands below are the **target interface**. They become real as the phases above are completed.

```bash
git clone git@github.com:SridayaTM/rv-soc-dv.git
cd rv-soc-dv

make docker-build      # pinned toolchain image
make smoke             # < 2 min sanity regression
make regress SUITE=nightly
make report            # HTML dashboard in results/
make replay JOB=<id>   # reproduce any failure exactly
make mutate            # mutation run and score
make ppa               # synthesis + timing, gate check
```

---

## Repository layout

```
rv-soc-dv/
├── docs/        spec, vplan.csv, traceability, ADRs, diagrams
├── rtl/         uart/, bus/, periph/, soc_top
├── tb/
│   ├── block/   UART, FIFO, APB testbenches
│   ├── soc/     SoC environment, UART monitor
│   └── formal/  SymbiYosys properties
├── fw/          C firmware tests, startup, linker script
├── flow/
│   ├── regress.sh   parallel orchestrator
│   ├── parse/       awk/sed log parsers (with unit tests)
│   ├── mutate/      mutation operators and runner
│   ├── triage/      normalizer and signature hashing
│   ├── cosim/       RVFI vs ISS comparer
│   ├── ppa/         synthesis and timing scripts, gates
│   └── report/      HTML, CSV and traceability generators
├── ci/          Dockerfile, workflows
└── results/     DB and sample reports
```

---

## Engineering practices

- **Plan before code:** the verification plan is written before testbenches; every requirement maps to a test and a coverage item.
- **Self-checking only:** no waveform-eyeballing as a pass criterion.
- **Three methods on one design:** directed, constrained-random, formal.
- **Reproducible:** tool versions pinned in Docker and recorded in every results run.
- **Parsers are tested too:** log parsers have fixture-based unit tests.
- **Decisions are recorded:** Architecture Decision Records live in `docs/adr/`.
- **Disciplined Git:** feature branches, tagged phase releases, CHANGELOG, CI required to merge.

---

## Toolchain

| Area | Tools |
|---|---|
| RTL and simulation | Verilog/SystemVerilog, Verilator, cocotb, GTKWave |
| Formal | SymbiYosys, Yosys |
| Synthesis and timing | Yosys, OpenSTA |
| Firmware | RISC-V GCC, Make |
| Reference model | Spike or a Python RV32I model |
| Automation | Bash, sed, awk, GNU parallel, Python, SQLite |
| CI | Docker, GitHub Actions |

Exact versions are pinned in `ci/Dockerfile` and `docs/TOOLCHAIN.md`.

---

## Limitations (stated up front)

- Verilator's SystemVerilog and coverage support is partial; verification uses cocotb for rich stimulus and checking.
- Mutation testing is single-point and operator-based; equivalent mutants require manual review.
- PPA numbers use an open library and fixed constraints, so they are good for **trend tracking**, not signoff.
- Co-simulation covers RV32I behavior exposed through RVFI, not the full privileged spec.

---

## References and credits

- [PicoRV32](https://github.com/YosysHQ/picorv32), YosysHQ (ISC license)
- [riscv-tests](https://github.com/riscv-software-src/riscv-tests)
- [Verilator](https://www.veripool.org/verilator/), [Yosys](https://github.com/YosysHQ/yosys), [SymbiYosys](https://github.com/YosysHQ/sby), [OpenSTA](https://github.com/The-OpenROAD-Project/OpenSTA), [cocotb](https://github.com/cocotb/cocotb)

---

## License

MIT. See [LICENSE](LICENSE). Third-party components retain their original licenses.

## Author

**Sridaya TM**, VLSI and embedded systems student (B.S. Electronic Systems).
GitHub: [@SridayaTM](https://github.com/SridayaTM)
