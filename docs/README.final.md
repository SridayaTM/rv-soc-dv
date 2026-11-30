<p align="center">
  <img src="docs/img/banner.svg" alt="rv-soc-dv: verification flow for a RISC-V SoC" width="100%">
</p>

<p align="center">
  <a href="https://github.com/SridayaTM/rv-soc-dv/actions"><img alt="CI" src="https://github.com/SridayaTM/rv-soc-dv/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="mutation score" src="https://img.shields.io/badge/mutation%20score-{{MUT_SCORE}}%25-3fb950">
  <img alt="functional coverage" src="https://img.shields.io/badge/functional%20coverage-{{COV_FUNC}}%25-3fb950">
  <img alt="formal" src="https://img.shields.io/badge/formal%20properties%20proved-{{PROPS_PROVED}}-3fb950">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-lightgrey">
</p>

<p align="center">
  A UART and a small RISC-V SoC, verified by an automated Linux flow:<br>
  constrained-random tests, formal proofs, parallel regression, failure triage and mutation testing.
</p>

---

## Summary

**rv-soc-dv** is a verification project. I designed a UART controller and integrated it with a PicoRV32 RISC-V core, then built the infrastructure to answer three questions about it:

1. **Does it work?** Directed, constrained-random and formal verification, plus firmware and ISA tests at the SoC level.
2. **How good is that proof?** Functional and code coverage, and a **mutation score** that measures how many injected bugs the tests catch.
3. **Did a change break it?** A parallel regression runner with a results database, automatic failure grouping, and exact replay of any failure.

Everything runs on Linux from one command, in a pinned Docker image, using open-source tools.

## Results

| Metric | Value | How it was measured |
|---|---|---|
| Requirements in the verification plan | **{{N_REQS}}** | `docs/vplan.csv`, one row per requirement |
| Requirements closed (test or proof passing) | **{{N_REQS_CLOSED}} / {{N_REQS}}** | Traceability report, joined with the results database |
| Tests executed in the full regression | **{{N_JOBS}}** | {{N_TESTS}} tests across {{N_SEEDS}} random seeds |
| Regression speedup | **{{SPEEDUP}}x** | {{WORKERS}} parallel workers vs serial, same job list |
| Functional coverage | **{{COV_FUNC}}%** | Hand-built cover points and crosses, merged across seeds |
| Line coverage (own RTL) | **{{COV_LINE}}%** | Verilator coverage, merged across seeds |
| Formal properties proved | **{{PROPS_PROVED}}** | SymbiYosys, k-induction where it converges |
| Bugs found by the flow | **{{N_BUGS}}** | See the bug log below |
| Mutation score | **{{MUT_SCORE}}%** | {{N_KILLED}} killed of {{N_MUTANTS}} valid, non-equivalent mutants |
| Failure grouping | **{{N_FAILS}} failures into {{N_SIGS}} root causes** | Normalized-message signatures |

## Why the mutation score matters

Coverage says which lines ran. It does not say whether the tests would notice if those lines were wrong. To measure that, the mutation engine injects one small fault at a time into the RTL (a flipped comparison, an off-by-one constant, a stuck condition), reruns the regression, and counts how many faults the tests catch.

<p align="center">
  <img src="docs/img/smoke-pass-vs-fail.svg" alt="The same smoke test on clean RTL and after one injected bug" width="100%">
</p>

My first run scored **{{MUT_SCORE_FIRST}}%**. I reviewed every surviving mutant, wrote tests to kill the real gaps, and documented {{N_EQUIV}} equivalent mutants that cannot change behavior. The final score is **{{MUT_SCORE}}%**.

| Survivor | Why it survived | Resolution |
|---|---|---|
| {{SURVIVOR_1}} | {{SURVIVOR_1_WHY}} | {{SURVIVOR_1_FIX}} |
| {{SURVIVOR_2}} | {{SURVIVOR_2_WHY}} | {{SURVIVOR_2_FIX}} |
| {{SURVIVOR_3}} | {{SURVIVOR_3_WHY}} | {{SURVIVOR_3_FIX}} |

## Bugs the flow found

Real bugs in my own design, found by this infrastructure rather than by inspection.

| # | Bug | Found by | Root cause | Fix |
|---|---|---|---|---|
| 1 | {{BUG_1}} | {{BUG_1_BY}} | {{BUG_1_CAUSE}} | {{BUG_1_FIX}} |
| 2 | {{BUG_2}} | {{BUG_2_BY}} | {{BUG_2_CAUSE}} | {{BUG_2_FIX}} |
| 3 | {{BUG_3}} | {{BUG_3_BY}} | {{BUG_3_CAUSE}} | {{BUG_3_FIX}} |

## Design

```mermaid
flowchart LR
    CORE[PicoRV32] --> BR[Mem-to-APB bridge]
    CORE --- RAM["SRAM 64 KB"]
    BR --> UART["UART<br/>baud gen, TX, RX, FIFOs"]
    BR --> GPIO
    BR --> TMR[Timer]
    BR --> INTC[Interrupt controller]
    INTC --> CORE
```

| Block | Origin | Notes |
|---|---|---|
| PicoRV32 core | Third party ([YosysHQ](https://github.com/YosysHQ/picorv32), ISC) | Used unmodified, with its RVFI trace port |
| UART | **Mine** | 8N1, programmable baud, 16x oversampling, 16-deep TX and RX FIFOs, framing and overrun detection, interrupts |
| FIFO, APB bridge, GPIO, timer, interrupt controller | **Mine** | Documented register maps in `docs/` |
| Testbenches, formal properties, firmware, the entire flow | **Mine** | Everything under `tb/`, `fw/` and `flow/` |

Memory map and UART register map: [`docs/spec.md`](docs/spec.md).

## Verification strategy

Three independent methods cover the same design, so a bug has to slip past all three.

| Layer | Method | What it checks |
|---|---|---|
| Block | cocotb with a Python reference model | Constrained-random traffic, error injection, scoreboard, functional coverage |
| Block | SymbiYosys | FIFO pointer invariants, APB handshake rules, UART state machines, write-1-to-clear behavior |
| SoC | C firmware plus riscv-tests | Console output, interrupts, GPIO, RV32I instruction tests |
| SoC | Lockstep co-simulation | Every retired instruction compared with a reference ISS, halting at the first divergence |

The verification plan was written before the testbenches. Every requirement has an ID, a method and a coverage item, and a generated report flags any requirement without a passing test as **OPEN**.

## The regression platform

```mermaid
flowchart LR
    LIST[Test list] --> RUN["Parallel runner<br/>seeds, timeouts"]
    RUN --> LOGS[Logs and waveforms]
    LOGS --> PARSE["awk/sed parsers"]
    PARSE --> DB[(SQLite)]
    DB --> TRI[Failure triage]
    DB --> COV[Coverage merge]
    DB --> REP[HTML report]
```

- **Deterministic replay.** Every job stores its seed, config and git commit. `make replay JOB=<id>` reproduces a failure exactly, with waveforms.
- **Failure triage.** Error messages are normalized (timestamps, seeds, addresses stripped) and hashed into signatures, so {{N_FAILS}} failures read as {{N_SIGS}} distinct problems.
- **Seed ranking.** Seeds are ranked by the coverage they add. The minimized suite keeps {{COV_KEPT}}% of coverage in {{RUNTIME_KEPT}}% of the runtime.
- **Flaky detection.** Failures are rerun with the same seed to separate real bugs from environment problems.
- **Tested parsers.** The log parsers have their own fixture-based unit tests.

<p align="center">
  <img src="docs/img/dashboard.png" alt="Regression dashboard" width="90%">
</p>

<!-- STRETCH:start -->
## Area and timing tracking

Yosys and OpenSTA run on every commit with fixed constraints. CI fails if area, cell count or worst negative slack degrade past set thresholds.

| Version | Cells | Area (um^2) | WNS (ns) |
|---|---|---|---|
| {{PPA_V1}} | {{CELLS_V1}} | {{AREA_V1}} | {{WNS_V1}} |
| {{PPA_V2}} | {{CELLS_V2}} | {{AREA_V2}} | {{WNS_V2}} |

These numbers use an open library and fixed constraints, so they track trends between commits. They are not signoff figures.
<!-- STRETCH:end -->

## Quick start

```bash
git clone git@github.com:SridayaTM/rv-soc-dv.git
cd rv-soc-dv
docker build -f ci/Dockerfile -t rv-soc-dv .
docker run --rm -v "$PWD":/work rv-soc-dv make smoke      # about 2 minutes
docker run --rm -v "$PWD":/work rv-soc-dv make regress    # full regression
```

| Command | What it does |
|---|---|
| `make smoke` | Lint, directed, formal and cocotb checks on every block |
| `make regress` | Full parallel regression with coverage, results database and HTML report |
| `make replay JOB=<id>` | Re-run one job with its original seed, with waveforms |
| `make mutate` | Run the mutation engine and print the score |
| `make report` | Rebuild the dashboard and the traceability report |

<details>
<summary>Running without Docker</summary>

Tested on Ubuntu 24.04 and WSL2. Install the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) (Verilator, Yosys, SymbiYosys), system Icarus Verilog, the RISC-V GCC toolchain, GNU awk and SQLite, then create a venv and `pip install -r requirements.txt`. Exact versions are in [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md).
</details>

## Repository layout

```
docs/    spec, verification plan (vplan.csv), design decision records (adr/)
rtl/     synthesizable Verilog: uart/, bus/, periph/, soc_top
tb/      block tests (cocotb), SoC tests, formal properties
fw/      C firmware tests, startup code, linker script
flow/    regression runner, parsers, mutation engine, triage, reports
ci/      Dockerfile and GitHub Actions workflows
```

## Decisions and problems

Each major choice has a short decision record in [`docs/adr/`](docs/adr/): why PicoRV32, why APB, why cocotb over SystemVerilog, why SQLite.

<details>
<summary>A problem worth describing: cocotb crashing inside the tool suite</summary>

cocotb failed on startup with `failed to get the Python codec of the filesystem encoding`. The OSS CAD Suite's `vvp` wrapper sets `PYTHONHOME` to its own bundled Python, which clashes with cocotb in a venv, and the wrapper resets it on every launch, so unsetting it in the shell did nothing. I ran cocotb against the system Icarus Verilog and kept the suite for everything else, and recorded the decision in ADR-0003.
</details>

## Limitations

- Verilator's SystemVerilog and coverage support is partial, so block tests use cocotb with a hand-written coverage model rather than SystemVerilog covergroups.
- The mutation engine is single-point and operator-based. Equivalent mutants needed manual review, and the {{N_EQUIV}} I excluded are listed in `docs/equivalent_mutants.md`.
- Formal proofs on the UART state machines may be bounded where induction does not converge. Depths are recorded in the results database.
- The core is PicoRV32, which is already widely tested. My verification effort targets the UART, bus and peripherals, and the flow itself.

## Credits

[PicoRV32](https://github.com/YosysHQ/picorv32), [riscv-tests](https://github.com/riscv-software-src/riscv-tests), [Verilator](https://www.veripool.org/verilator/), [Yosys and SymbiYosys](https://github.com/YosysHQ), [cocotb](https://github.com/cocotb/cocotb), [OpenSTA](https://github.com/The-OpenROAD-Project/OpenSTA).

## Author

**Sridaya TM**, B.S. Electronic Systems, VLSI and embedded systems.
[GitHub](https://github.com/SridayaTM) | [LinkedIn](https://www.linkedin.com/in/sridaya-t-m-013566370) | {{sridayamk@gmail.com}}
