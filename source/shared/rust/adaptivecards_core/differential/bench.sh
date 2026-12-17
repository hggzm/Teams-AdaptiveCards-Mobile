#!/usr/bin/env bash
# DIAGNOSTIC ONLY (proxy/diag-rust-core-bench, never upstream): C++ vs Rust DateTimePreparser throughput.
# Run after differential/run.sh (reuses its ObjectModel objects and corpus).
set -euo pipefail
CRATE="$(cd "$(dirname "$0")/.." && pwd)"
OM="$CRATE/../../cpp/ObjectModel"
OUT="${AC_DIFF_OUT:-$CRATE/target/differential}"
CXX="${CXX:-$(command -v clang++ || echo g++)}"
B="$OUT/bench"; mkdir -p "$B"
(cd "$CRATE" && cargo build --release --quiet)
FLAGS=(-std=c++17 -O2 -w -include "$CRATE/differential/shim/prelude.h" -I"$OM" -I"$OM/json" -I"$CRATE/include")
"$CXX" "${FLAGS[@]}" -c "$OM/DateTimePreparser.cpp" -o "$B/off.o"
"$CXX" "${FLAGS[@]}" -DADAPTIVECARDS_RUST_CORE=1 -c "$OM/DateTimePreparser.cpp" -o "$B/on.o"
COMMON=$(ls "$OUT"/obj/*.o)
LIBS=(-lpthread -lm); [ "$(uname)" = Linux ] && LIBS+=(-ldl)
"$CXX" "${FLAGS[@]}" "$CRATE/differential/bench.cpp" $COMMON "$B/off.o" -o "$B/bench_off"
"$CXX" "${FLAGS[@]}" "$CRATE/differential/bench.cpp" $COMMON "$B/on.o" "$CRATE/target/release/libadaptivecards_core.a" "${LIBS[@]}" -o "$B/bench_on"
echo "ACBENCH host=$(uname -s)-$(uname -m) cxx=$("$CXX" --version | head -1 | tr ' ' '_') corpus=$(wc -l < "$OUT/corpus.hex" | tr -d ' ')"
for zone in UTC America/Los_Angeles; do
  for mode in off on; do
    printf 'ACBENCH zone=%s mode=%s ' "$zone" "$mode"; TZ=$zone "$B/bench_$mode" 20 < "$OUT/corpus.hex"
  done
done
