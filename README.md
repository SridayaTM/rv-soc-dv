# rv-soc-dv

A UART and a small RISC-V SoC, plus the Linux verification flow I'm building around them: constrained-random tests, formal proofs, a parallel regression runner, and mutation testing to check whether the tests are any good.

I'm a VLSI and electronic systems student. I wanted to learn verification the way it's done on a real team: write a plan first, check everything automatically, measure coverage, and find out whether the tests would actually catch a bug. The CPU is not the point. The flow around it is.

**Status: in active development (Week 1 of 12 done).** The roadmap below says exactly what works and what doesn't yet.

## What works today

The first block, a parameterized synchronous FIFO (it will become the UART's TX and RX buffer), goes through four independent checks from one command:

```
$ make smoke
RESULT: PASS lint_fifo seed=1 time=0s
RESULT: PASS sim_fifo seed=1 time=0s
RESULT: PASS formal_fifo seed=1 time=1s
RESULT: PASS cocotb_fifo seed=1 time=3s
SMOKE: 4/4 passed
```

| Check | Tool | What it shows |
|---|---|---|
| Lint | Verilator `-Wall` | Clean RTL, no warnings |
| Directed test | Icarus Verilog | Fill, overfill, drain, order check |
| Formal proof | SymbiYosys (k-induction) | Count never exceeds depth, flags always match count, write-when-full and read-when-empty are ignored. Proved for all reachable states, not just a bounded run |
| Random test | cocotb + Python reference model | 1,500 random cycles per seed, scoreboard against the model, 8 of 8 functional coverage bins hit |

Results are reproducible: the same `SEED` gives identical output every time.

### Do the tests actually catch bugs?

A passing test means little if it can't fail. I injected a one-line bug into the RTL (the `empty` flag off by one) and reran everything:

```
$ make smoke
RESULT: PASS lint_fifo seed=1 time=0s
RESULT: FAIL sim_fifo seed=1 time=0s
RESULT: FAIL formal_fifo seed=1 time=1s
RESULT: FAIL cocotb_fifo seed=1 time=3s
SMOKE: 1/4 passed
```

The cocotb test reported 1,572 mismatches, and the formal proof failed on the exact assertion that covers that signal. Lint passed, which is the reason for having the other three layers. Doing this by hand is what led to the mutation engine on the roadmap, which automates the same experiment across the whole design.

## Roadmap

| Phase | Scope | Status |
|---|---|---|
| 1 | Repo, toolchain, verification plan, ADRs, FIFO through the full flow, smoke test | Done |
| 2 | UART RTL: baud generator, TX, RX, register block | Next |
| 3 | UART block tests with random stimulus, error injection and coverage, plus formal on the FSMs | Planned |
| 4 | SoC: PicoRV32, APB bridge, GPIO, timer, interrupt controller, C firmware, riscv-tests | Planned |
| 5 | Regression runner (Bash, awk, SQLite), failure triage, seed replay | Planned |
| 6 | Mutation testing engine in sed/awk, with a reported mutation score | Planned |
| 7 | Lockstep co-simulation against a reference ISS, Yosys/OpenSTA area and timing tracking in CI | Planned |

If I run short on time, phases 1 to 6 are the project. Phase 7 is the stretch.

## Planned architecture

```mermaid
flowchart LR
    CORE[PicoRV32] --> BR[Mem-to-APB bridge]
    CORE --- RAM[SRAM]
    BR --> UART[UART + FIFOs]
    BR --> GPIO
    BR --> TMR[Timer]
    BR --> INTC[Interrupt ctrl]
```

The UART, bridge, peripherals, testbenches and the whole flow are my own work. The CPU will be [PicoRV32](https://github.com/YosysHQ/picorv32) (YosysHQ, ISC license), used unmodified.

## Run it

Tested on Ubuntu 24.04 under WSL2. You need the [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) (Verilator, Yosys, SymbiYosys, Icarus), GNU awk, and a Python venv with `cocotb`.

```bash
git clone git@github.com:SridayaTM/rv-soc-dv.git
cd rv-soc-dv
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
make smoke
```

Exact tool versions are in `docs/TOOLCHAIN.md`. A Dockerfile is in `ci/`, not yet built or tested.

## A problem I hit

cocotb crashed on startup with `failed to get the Python codec of the filesystem encoding`. The OSS CAD Suite's `vvp` wrapper sets `PYTHONHOME` to its own bundled Python, which clashes with cocotb in a venv. Unsetting the variable in my shell didn't help, because the wrapper sets it again on each launch. The fix was to run cocotb against the system Icarus Verilog and keep the Suite for everything else. It is recorded in `docs/adr/0003-testbench-framework.md`.

## How the project is organized

```
docs/    verification plan (29 requirements so far), design decision records
rtl/     synthesizable Verilog
tb/      block tests (Verilog, cocotb) and formal properties (.sby)
flow/    regression scripts (smoke.sh today; parsers, mutation and PPA later)
ci/      Dockerfile
```

Every requirement in `docs/vplan.csv` has an ID, a verification method and a status. Nothing is marked PASS unless a test or proof backs it.

## Limits worth knowing

- Verilator's SystemVerilog and coverage support is partial, so block tests use cocotb and a hand-written coverage model instead of SystemVerilog covergroups.
- Planned PPA numbers will use an open library with fixed constraints. They are for tracking trends between commits, not signoff.
- The mutation engine will be single-point and operator-based, and equivalent mutants will need manual review.

## Author

Sridaya TM, B.S. Electronic Systems, VLSI and embedded focus.
[GitHub](https://github.com/SridayaTM) · add your LinkedIn or email here
