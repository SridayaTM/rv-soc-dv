#!/usr/bin/env bash
# flow/smoke.sh - fast sanity regression. Each step emits one RESULT line.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/results/smoke"
SEED=${SEED:-1}
mkdir -p "$OUT"
: > "$OUT/summary.log"

run() {
    name=$1; shift
    start=$(date +%s)
    if "$@" > "$OUT/$name.log" 2>&1; then st=PASS; else st=FAIL; fi
    end=$(date +%s)
    echo "RESULT: $st $name seed=$SEED time=$((end - start))s" | tee -a "$OUT/summary.log"
}

run lint_fifo   verilator --lint-only -Wall "$ROOT/rtl/uart/sync_fifo.v"

run sim_fifo    bash -c "iverilog -g2012 -o '$OUT/fifo.vvp' '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/tb/block/fifo_tb.v' \
                         && vvp '$OUT/fifo.vvp' | grep -q 'RESULT: PASS'"

run formal_fifo bash -c "cd '$ROOT/tb/formal' && sby -f fifo.sby"

run cocotb_fifo bash -c "cd '$ROOT/tb/block/cocotb_fifo' && rm -rf sim_build results.xml \
                         && SEED=$SEED ICARUS_BIN_DIR=/usr/bin make 2>&1 | tee '$OUT/cocotb_raw.log' \
                         | grep -q 'FAIL=0'"

awk '/^RESULT:/ { n++; if ($2 == "PASS") p++; else f++ }
     END { printf "SMOKE: %d/%d passed\n", p, n; exit (f > 0) }' "$OUT/summary.log"
