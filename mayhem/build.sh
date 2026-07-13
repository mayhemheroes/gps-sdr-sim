#!/usr/bin/env bash
#
# mayhem/build.sh — build the gps-sdr-sim fuzz target and the functional oracle.
#
# The project is two small C tools: gpssim.c (the GPS baseband signal simulator, built as
# `gps-sdr-sim` by the top-level Makefile) and satgen/nmea2um.c (converts NMEA GGA logs into
# the ECEF user-motion CSV that gps-sdr-sim consumes). The archived original integration fuzzed
# the nmea2um CLI (`nmea2um @@ /dev/null`), so that stays the Mayhem target:
#   build/nmea2um            sanitized + DWARF-3  -> the Mayhem target (NMEA parser)
#   build-oracle/nmea2um     normal flags         -> mayhem/test.sh known-answer oracle
#   build-oracle/gps-sdr-sim normal flags         -> mayhem/test.sh known-answer oracle
# Everything comes from the upstream sources; no network, no upstream edits.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs from the environment (base image exports the defaults); fall back for a bare run.
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC MAYHEM_JOBS COVERAGE_FLAGS

cd "${SRC:-/mayhem}"

# 1) Sanitized fuzz target — the parser itself is instrumented so ASan/UBSan see bugs inside
#    nmea2um.c. -O1 keeps frames readable; $DEBUG_FLAGS after the sanitizer flags so -gdwarf-3
#    wins (DWARF must be < 4 for Mayhem triage).
mkdir -p build
# shellcheck disable=SC2086
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -O1 satgen/nmea2um.c -o build/nmea2um -lm

# 2) Clean oracle builds (NO sanitizers) so mayhem/test.sh is an honest functional oracle.
#    -ffp-contract=off pins FP results so the committed known-answer sha256 stays stable.
mkdir -p build-oracle
# shellcheck disable=SC2086
$CC -O2 -ffp-contract=off $COVERAGE_FLAGS satgen/nmea2um.c -o build-oracle/nmea2um -lm
# shellcheck disable=SC2086
$CC -O2 -ffp-contract=off -D_FILE_OFFSET_BITS=64 $COVERAGE_FLAGS gpssim.c -o build-oracle/gps-sdr-sim -lm

echo "build.sh: built build/nmea2um (sanitized) and build-oracle/{nmea2um,gps-sdr-sim} (oracle)"
