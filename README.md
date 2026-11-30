<p align="center">
  <img src="docs/img/banner.svg" alt="rv-soc-dv: verification flow for a RISC-V SoC" width="100%">
</p>

<p align="center">
  <img alt="status" src="https://img.shields.io/badge/status-in%20development-orange">
  <img alt="progress" src="https://img.shields.io/badge/phase-1%20of%207%20done-3fb950">
  <img alt="smoke" src="https://img.shields.io/badge/make%20smoke-4%2F4%20passing-3fb950">
  <img alt="platform" src="https://img.shields.io/badge/platform-Ubuntu%2024.04%20%2F%20WSL2-blue">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-lightgrey">
</p>

<p align="center">
  A UART and a small RISC-V SoC, plus the Linux flow I'm building to verify them:<br>
  constrained-random tests, formal proofs, parallel regression and mutation testing.
</p>

---

## Why this exists

I'm a VLSI and electronic systems student. I wanted to learn verification the way a real team does it: write a plan first, check everything automatically, measure coverage, and find out whether the tests would actually catch a bug.

The CPU is not the point. **The flow around it is.**

## At a glance

| | |
|---|---|
| **4** independent checks on every block | lint, directed sim, formal proof, constrained-random |
| **29** requirements in the verification plan | each with an ID, a method and a status |
| **8 / 8** functional coverage bins hit | on the FIFO, with a Python reference model |
| **1 proof** by k-induction | holds for all reachable states, not a bounded run |

## The part worth looking at

A passing test means little if it can't fail. I injected a one-line bug into the RTL (the FIFO `empty` flag off by one) and reran the same command:

<p align="center">
  <img src="docs/img/smoke-pass-vs-fail.svg" alt="make smoke: 4 of 4 passing on clean RTL, 1 of 4 passing after a bug is injected" width="100%">
</p>

Lint is blind to this bug because the code is syntactically fine. The directed test, the formal proof and the random test each caught it independently. That is the reason for layering the checks, and doing this by hand is what led to the mutation engine on the roadmap, which automates the same experiment across the whole design.

## Where the project stands

<p align="center">
  <img src="docs/img/flow.svg" alt="Pipeline: plan, RTL, verify, regression, mutation, gates, with current status" width="100%">
</p>

| Phase | Scope | Status |
|---|---|---|
| 1 | Repo, toolchain, verification plan, ADRs, FIFO through the full flow, smoke test | Done |
| 2 | UART RTL: baud generator, TX, RX, register block | Next |
| 3 | UART block tests: random stimulus, error injection, coverage, formal on the FSMs | Planned |
| 4 | SoC: PicoRV32, APB bridge, GPIO, timer, interrupts, C firmware, riscv-tests | Planned |
| 5 | Regression runner (Bash, awk, SQLite), failure triage, seed replay | Planned |
| 6 | Mutation engine in sed/awk with a reported mutation score | Planned |
| 7 | Lockstep co-simulation, Yosys/OpenSTA area and timing tracking in CI | Stretch |

Phases 1 to 6 are the project. Phase 7 only happens if time allows.

## What the finished design looks like

```mermaid
flowchart LR
    CORE[PicoRV32] --> BR[Mem-to-APB bridge]
    CORE --- RAM[SRAM]
    BR --> UART[UART + FIFOs]
    BR --> GPIO
    BR --> TMR[Timer]
    BR --> INTC[Interrupt ctrl]
```

The UART, bus bridge, peripherals, testbenches and the whole flow are my own work. The CPU will be [PicoRV32](https://github.com/YosysHQ/picorv32) (YosysHQ, ISC license), used unmodified.

## What the FIFO check covers

| Check | Tool | What it shows |
|---|---|---|
| Lint | Verilator `-Wall` | Clean RTL, no warnings |
| Directed test | Icarus Verilog | Fill, overfill, drain, order check |
| Formal proof | SymbiYosys (k-induction) | Count never exceeds depth, flags always match count, write-when-full and read-when-empty are ignored |
| Random test | cocotb + Python model | 1,500 random cycles per seed, scoreboard against the model, 8/8 coverage bins |

Runs are reproducible: the same `SEED` gives identical output every time.

## A problem I hit

<details>
<summary>cocotb crashed on startup with a Python codec error</summary>

The error was `failed to get the Python codec of the filesystem encoding`. The OSS CAD Suite's `vvp` wrapper sets `PYTHONHOME` to its own bundled Python, which clashes with cocotb installed in a venv. Unsetting the variable in my shell didn't help, because the wrapper sets it again on every launch.

The fix was to run cocotb against the system Icarus Verilog and keep the Suite for everything else. The decision and its reasoning are recorded in `docs/adr/0003-testbench-framework.md`.
</details>

## Run it

<details>
<summary>Setup and commands</summary>

Tested on Ubuntu 24.04 under WSL2. You need the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) (Verilator, Yosys, SymbiYosys, Icarus), GNU awk, and a Python venv with cocotb.

```bash
git clone git@github.com:SridayaTM/rv-soc-dv.git
cd rv-soc-dv
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
make smoke
```

Tool versions are in `docs/TOOLCHAIN.md`. A Dockerfile is in `ci/`, not yet built or tested.
</details>

## Repository layout

```
docs/    verification plan (vplan.csv), decision records (adr/), images
rtl/     synthesizable Verilog
tb/      block tests (Verilog, cocotb) and formal properties (.sby)
flow/    regression scripts (smoke.sh today; parsers, mutation, PPA later)
ci/      Dockerfile
```

Every requirement in `docs/vplan.csv` has an ID, a verification method and a status. Nothing is marked PASS unless a test or proof backs it.

## Limits worth knowing

- Verilator's SystemVerilog and coverage support is partial, so block tests use cocotb and a hand-written coverage model instead of SystemVerilog covergroups.
- Planned PPA numbers will use an open library with fixed constraints. They are for tracking trends between commits, not signoff.
- The mutation engine will be single-point and operator-based, and equivalent mutants will need manual review.

## Author

**Sridaya TM**, B.S. Electronic Systems, VLSI and embedded focus.
[GitHub](https://github.com/SridayaTM) | [LinkedIn](https://www.linkedin.com/in/sridaya-t-m-013566370) | [Email](mailto:sridayamk@gmail.com)
