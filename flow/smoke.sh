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

# ---- FIFO ----
run lint_fifo   verilator --lint-only -Wall "$ROOT/rtl/uart/sync_fifo.v"

run sim_fifo    bash -c "iverilog -g2012 -o '$OUT/fifo.vvp' '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/tb/block/fifo_tb.v' \
                         && vvp '$OUT/fifo.vvp' | grep -q 'RESULT: PASS'"

run formal_fifo bash -c "cd '$ROOT/tb/formal' && sby -f fifo.sby"

run cocotb_fifo bash -c "cd '$ROOT/tb/block/cocotb_fifo' && rm -rf sim_build results.xml \
                         && SEED=$SEED ICARUS_BIN_DIR=/usr/bin make 2>&1 | tee '$OUT/cocotb_raw.log' \
                         | grep -q 'FAIL=0'"

# ---- UART: baud generator and transmitter ----
run lint_baud   verilator --lint-only -Wall --top-module baud_gen "$ROOT/rtl/uart/baud_gen.v"
run lint_tx     verilator --lint-only -Wall --top-module uart_tx  "$ROOT/rtl/uart/uart_tx.v"

run sim_baud    bash -c "iverilog -g2012 -o '$OUT/baud.vvp' '$ROOT/rtl/uart/baud_gen.v' '$ROOT/tb/block/baud_gen_tb.v' \
                         && vvp '$OUT/baud.vvp' | tee '$OUT/baud.out' | grep -q 'RESULT: PASS'"

for d in 1 2 3; do
    run sim_tx_div$d bash -c "iverilog -g2012 -Puart_tx_tb.DIV=$d -o '$OUT/tx$d.vvp' \
        '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/rtl/uart/baud_gen.v' '$ROOT/rtl/uart/uart_tx.v' \
        '$ROOT/tb/block/uart_tx_tb.v' \
        && vvp '$OUT/tx$d.vvp' | tee '$OUT/tx$d.out' | grep -q 'RESULT: PASS'"
done

run formal_tx   bash -c "cd '$ROOT/tb/formal' && sby -f uart_tx.sby"

# ---- UART: receiver and loopback ----
run lint_rx     verilator --lint-only -Wall --top-module uart_rx  "$ROOT/rtl/uart/uart_rx.v"

for d in 1 2 3; do
    run sim_rx_div$d bash -c "iverilog -g2012 -Puart_rx_tb.DIV=$d -o '$OUT/rx$d.vvp' \
        '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/rtl/uart/baud_gen.v' '$ROOT/rtl/uart/uart_rx.v' \
        '$ROOT/tb/block/uart_rx_tb.v' \
        && vvp '$OUT/rx$d.vvp' | tee '$OUT/rx$d.out' | grep -q 'RESULT: PASS'"
done

for d in 1 2 3; do
    run sim_loop_div$d bash -c "iverilog -g2012 -Puart_loop_tb.DIV=$d -o '$OUT/loop$d.vvp' \
        '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/rtl/uart/baud_gen.v' '$ROOT/rtl/uart/uart_tx.v' \
        '$ROOT/rtl/uart/uart_rx.v' '$ROOT/tb/block/uart_loop_tb.v' \
        && vvp '$OUT/loop$d.vvp' | tee '$OUT/loop$d.out' | grep -q 'RESULT: PASS'"
done

run formal_rx   bash -c "cd '$ROOT/tb/formal' && sby -f uart_rx.sby"

# ---- UART: APB register block ----
run lint_apb    verilator --lint-only -Wall --top-module uart_apb \
                "$ROOT/rtl/uart/sync_fifo.v" "$ROOT/rtl/uart/baud_gen.v" "$ROOT/rtl/uart/uart_tx.v" \
                "$ROOT/rtl/uart/uart_rx.v" "$ROOT/rtl/uart/uart_apb.v"

run sim_apb     bash -c "iverilog -g2012 -o '$OUT/apb.vvp' \
                '$ROOT/rtl/uart/sync_fifo.v' '$ROOT/rtl/uart/baud_gen.v' '$ROOT/rtl/uart/uart_tx.v' \
                '$ROOT/rtl/uart/uart_rx.v' '$ROOT/rtl/uart/uart_apb.v' '$ROOT/tb/block/uart_apb_tb.v' \
                && vvp '$OUT/apb.vvp' | tee '$OUT/apb.out' | grep -q 'RESULT: PASS'"

run cocotb_uart bash -c "cd '$ROOT/tb/block/cocotb_uart' && rm -rf sim_build results.xml \
                         && SEED=$SEED ICARUS_BIN_DIR=/usr/bin make 2>&1 | tee '$OUT/cocotb_uart_raw.log' \
                         | grep -q 'FAIL=0'"

awk '/^RESULT:/ { n++; if ($2 == "PASS") p++; else f++ }
     END { printf "SMOKE: %d/%d passed\n", p, n; exit (f > 0) }' "$OUT/summary.log"
