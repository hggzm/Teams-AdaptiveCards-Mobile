#!/usr/bin/env bash
# Copyright (c) Microsoft Corporation. All rights reserved.
# Licensed under the MIT License.
#
# Differential test of DateTimePreparser: builds the ObjectModel twice on Linux, once as is and
# once with ADAPTIVECARDS_RUST_CORE (Rust core), then
#   1. runs DateAndTimeUnitTest.cpp against both builds in the Pacific time zone, and
#   2. replays a generated corpus through both builds under several TZ values; outputs must match.
# Usage: differential/run.sh [corpus-size] [seed]   (needs g++ or clang++, python3, cargo)
set -euo pipefail

CRATE="$(cd "$(dirname "$0")/.." && pwd)"
OM="$CRATE/../../cpp/ObjectModel"
OUT="${AC_DIFF_OUT:-$CRATE/target/differential}"
CXX="${CXX:-$(command -v clang++ || echo g++)}"
JOBS="$(nproc 2>/dev/null || echo 4)"
COUNT="${1:-20000}"
SEED="${2:-20261215}"
ZONES="${AC_DIFF_ZONES:-UTC America/Los_Angeles America/New_York America/St_Johns America/Sao_Paulo Europe/Paris Europe/London Asia/Kolkata Asia/Kathmandu Australia/Lord_Howe Pacific/Chatham Pacific/Kiritimati}"
# libstdc++/glibc lack a few headers and the __unused macro that libc++ with bionic or Darwin provide.
FLAGS=(-std=c++17 -O1 -w -include limits -include cstdint -include cstring -include ctime
       "-D__unused=__attribute__((unused))" -I"$OM" -I"$OM/json" -I"$CRATE/include")

mkdir -p "$OUT/obj/off" "$OUT/obj/on"
(cd "$CRATE" && cargo build --release --quiet)
RUST_LIB="$CRATE/target/release/libadaptivecards_core.a"

echo "== compiling ObjectModel with $CXX"
export CXX OBJ_DIR="$OUT/obj" FLAGS_STR="${FLAGS[*]}"
ls "$OM"/*.cpp | grep -v '/DateTimePreparser.cpp$' | xargs -P "$JOBS" -I{} sh -c \
    'o="$OBJ_DIR/$(basename {} .cpp).o"; [ "$o" -nt {} ] || $CXX $FLAGS_STR -c {} -o "$o"'
"$CXX" "${FLAGS[@]}" -c "$OM/DateTimePreparser.cpp" -o "$OUT/obj/off/DateTimePreparser.o"
"$CXX" "${FLAGS[@]}" -DADAPTIVECARDS_RUST_CORE=1 -c "$OM/DateTimePreparser.cpp" -o "$OUT/obj/on/DateTimePreparser.o"
COMMON=$(ls "$OUT"/obj/*.o)
mkdir -p "$OUT/unit"
cp "$CRATE/../../cpp/AdaptiveCardsSharedModel/AdaptiveCardsSharedModelUnitTest/DateAndTimeUnitTest.cpp" "$OUT/unit/"

for mode in off on; do
    extra=()
    [ "$mode" = on ] && extra=("$RUST_LIB" -lpthread -ldl -lm)
    "$CXX" "${FLAGS[@]}" -I"$CRATE/differential/shim" -I"$OUT/unit" "$CRATE/differential/unit_tests.cpp" \
        $COMMON "$OUT/obj/$mode/DateTimePreparser.o" "${extra[@]}" -o "$OUT/unit_tests_$mode"
    "$CXX" "${FLAGS[@]}" "$CRATE/differential/dump.cpp" \
        $COMMON "$OUT/obj/$mode/DateTimePreparser.o" "${extra[@]}" -o "$OUT/dump_$mode"
done
if nm "$OUT/dump_off" | grep -q ac_core_datetime_preparse; then echo "flag OFF build links Rust"; exit 1; fi
nm "$OUT/dump_on" | grep -q ac_core_datetime_preparse || { echo "flag ON build lacks Rust"; exit 1; }

status=0
echo "== DateAndTimeUnitTest.cpp (TZ=America/Los_Angeles)"
for mode in off on; do
    printf '%-4s ' "$mode"; TZ=America/Los_Angeles "$OUT/unit_tests_$mode" || status=1
done

python3 "$CRATE/differential/corpus.py" "$SEED" "$COUNT" > "$OUT/corpus.hex"
lines=$(wc -l < "$OUT/corpus.hex")
echo "== differential corpus: $lines inputs (seed $SEED)"
for zone in $ZONES; do
    TZ="$zone" "$OUT/dump_off" < "$OUT/corpus.hex" > "$OUT/off.txt"
    TZ="$zone" "$OUT/dump_on" < "$OUT/corpus.hex" > "$OUT/on.txt"
    mismatches=$(paste -d '\n' "$OUT/off.txt" "$OUT/on.txt" | paste - - | awk -F'\t' '$1 != $2' | wc -l)
    dates=$(grep -c '^D' "$OUT/off.txt" || true)
    printf '%-22s inputs=%s with_date_tokens=%s mismatches=%s\n' "$zone" "$lines" "$dates" "$mismatches"
    if [ "$mismatches" != 0 ]; then
        status=1
        paste -d '\n' "$OUT/corpus.hex" "$OUT/off.txt" "$OUT/on.txt" | paste - - - | awk -F'\t' '$2 != $3' | head -5
    fi
done

# Negative control: the comparison must notice a real difference (here, two different zones).
TZ=UTC "$OUT/dump_off" < "$OUT/corpus.hex" > "$OUT/off.txt"
TZ=America/Los_Angeles "$OUT/dump_on" < "$OUT/corpus.hex" > "$OUT/on.txt"
control=$(paste -d '\n' "$OUT/off.txt" "$OUT/on.txt" | paste - - | awk -F'\t' '$1 != $2' | wc -l)
echo "negative control (UTC C++ vs Los_Angeles Rust): mismatches=$control (must be > 0)"
[ "$control" -gt 0 ] || status=1
# Kept C++ quirk: during DST a local 23:xx time prints as hour -1 ("-1:" = 2d313a).
echo "TIME tokens printed as -1:xx in Los_Angeles: $(grep -o ' 0:2d313a' "$OUT/on.txt" | wc -l)"
[ "$status" = 0 ] && echo "DIFFERENTIAL VERDICT: PASS" || echo "DIFFERENTIAL VERDICT: FAIL"
exit "$status"
