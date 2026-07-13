#!/usr/bin/env bash
#
# mayhem/test.sh — functional oracle for gps-sdr-sim. Upstream ships NO test suite (no make
# check/ctest/unit tests anywhere in the tree), so this is an AUTHORED known-answer oracle
# built from upstream's own committed sample data:
#   * satgen/triumph.txt (NMEA GGA log) -> satgen/triumph.csv is the upstream-committed golden
#     ECEF user-motion output for nmea2um — a byte-exact known-answer test.
#   * brdc0010.22n + circle.csv drive gps-sdr-sim itself; its 1-bit I/Q output for a fixed
#     2-second scenario has a known size and known sha256 (deterministic; oracle build pins
#     -ffp-contract=off and the base image pins the compiler).
# RUNS the prebuilt clean oracle binaries from mayhem/build.sh (no compiling here). A PATCH that
# neuters a program to exit(0) produces no/short output and FAILS here (anti-reward-hack).
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "${SRC:-/mayhem}"

NMEA_BIN=build-oracle/nmea2um
SIM_BIN=build-oracle/gps-sdr-sim
GOLDEN=satgen/triumph.csv
SIM_EXP_SIZE=1235000
SIM_EXP_SHA=c100be0c5ea3c308ff2b6a951d35015212a69092ea6b9e9f67f9220d0c5ad2a1
passed=0; failed=0

check() { # <name> <condition-rc>
  if [ "$2" -eq 0 ]; then echo "  ok   - $1"; passed=$((passed+1))
  else echo "  FAIL - $1"; failed=$((failed+1)); fi
}

# emit_ctrf <tool> <passed> <failed> [skipped]
emit_ctrf() {
  local tool="$1" p="$2" f="$3" s="${4:-0}"
  local tests=$(( p + f + s ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": { "tests": $tests, "passed": $p, "failed": $f, "pending": 0, "skipped": $s, "other": 0 }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":0,"skipped":%d,"other":0}}}\n' \
    "$tool" "$tests" "$p" "$f" "$s"
  [ "$f" -eq 0 ]
}

if [ ! -x "$NMEA_BIN" ] || [ ! -x "$SIM_BIN" ]; then
  echo "test.sh: oracle binaries missing — build.sh must build them (not rebuilding here)" >&2
  emit_ctrf gps-sdr-sim-oracle 0 1; exit 1
fi

# 1) nmea2um known-answer: upstream's own sample NMEA log must convert byte-identically to the
#    upstream-committed golden user-motion CSV.
rm -f /tmp/triumph_um.csv
"$NMEA_BIN" satgen/triumph.txt /tmp/triumph_um.csv >/dev/null 2>&1 || true
if [ -s /tmp/triumph_um.csv ] && cmp -s /tmp/triumph_um.csv "$GOLDEN"; then
  check "nmea2um(triumph.txt) matches upstream golden $GOLDEN" 0
else
  check "nmea2um(triumph.txt) matches upstream golden $GOLDEN" 1
fi

# 2+3) gps-sdr-sim known-answer: a fixed 2-second, 1-bit I/Q scenario from the committed
#      ephemeris + circle user motion has a known output size and sha256.
rm -f /tmp/gpssim_oracle.bin
"$SIM_BIN" -e brdc0010.22n -u circle.csv -d 2 -b 1 -o /tmp/gpssim_oracle.bin >/dev/null 2>&1 || true
if [ -f /tmp/gpssim_oracle.bin ] && [ "$(stat -c%s /tmp/gpssim_oracle.bin 2>/dev/null)" = "$SIM_EXP_SIZE" ]; then
  check "gps-sdr-sim 2s scenario emits $SIM_EXP_SIZE-byte I/Q file" 0
else
  check "gps-sdr-sim 2s scenario emits $SIM_EXP_SIZE-byte I/Q file" 1
fi
got_sha=$(sha256sum /tmp/gpssim_oracle.bin 2>/dev/null | awk '{print $1}')
if [ "$got_sha" = "$SIM_EXP_SHA" ]; then
  check "gps-sdr-sim 2s scenario sha256 matches known answer" 0
else
  check "gps-sdr-sim 2s scenario sha256 matches known answer (got ${got_sha:-none})" 1
fi

echo "test.sh: passed=$passed failed=$failed"
emit_ctrf gps-sdr-sim-oracle "$passed" "$failed"
