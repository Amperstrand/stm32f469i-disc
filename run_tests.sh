#!/bin/bash
# BSP Test Runner - Flash, capture RTT, parse results
#
# Usage: ./run_tests.sh [test_name|all|--list] [--no-flash]
#   test_name:  an example the crate declares; `all` runs every example that is a
#               suite — not a display_ (a person must look), not usb (st-flash, not
#               probe-rs: make usb-test), not explicit-only (test_soak)
#   --list:     print the suites and exit
#   --no-flash: skip flashing (useful for re-running with already-flashed firmware)
#   PROBE_SERIAL=<serial> when the host has more than one debug probe: without it the runner
#               refuses rather than guesses which board to flash. The serial is the one
#               `probe-rs list` shows (066FFF505567494867224125 is the F469 on
#               ai-legion-small); the runner looks it up there and passes probe-rs the
#               selector it documents, VID:PID:Serial.
#
# Requirements: probe-rs, cargo, an ARM target installed

set -euo pipefail

# A run stopped by hand must not leave its probe-rs child holding the probe. Bash starts a
# background command with SIGINT ignored, so the child outlives a Ctrl-C unless it is
# killed here on the way out (the review of PR #35, on the no-time-limit path).
CHILD_PID=""
cleanup() {
    if [ -n "${CHILD_PID}" ]; then
        kill "${CHILD_PID}" 2>/dev/null
        wait "${CHILD_PID}" 2>/dev/null
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# Which examples are suites is read from cargo, never listed here. Until 2026-12-20
# this script, the Makefile, ci.yml and AGENTS.md each kept a list, and each named
# examples that had been removed (the LED, GPIO, UART, timer, DMA and LCD suites, and
# test_all, test_sdram_full, defmt_hse_test): `all` could not run past its first suite.
EXPLICIT_ONLY="test_soak" # hours; run it by name

example_names() {
    cargo metadata --format-version 1 --no-deps | python3 -c '
import json, sys
for t in json.load(sys.stdin)["packages"][0]["targets"]:
    if "example" in t["kind"]:
        print(t["name"])'
}

# The features an example declares it needs (comma-joined; empty for none).
example_features() {
    cargo metadata --format-version 1 --no-deps | python3 -c '
import json, sys
for t in json.load(sys.stdin)["packages"][0]["targets"]:
    if "example" in t["kind"] and t["name"] == sys.argv[1]:
        print(",".join(t.get("required-features") or []))' "$1"
}

# The file cargo built for a target of this crate (empty if none), read from cargo's own
# message: a target-dir set in any config would hide it from a guess under ./target, and
# on the bench host one is set. The third argument, when there is one, is the features the
# target requires: without them cargo builds nothing for it, and says nothing.
artifact_path() {
    cargo build --release --target thumbv7em-none-eabihf --"$1" "$2" ${3:+--features "$3"} --message-format=json-render-diagnostics 2>/dev/null |
        python3 -c '
import json, sys
for line in sys.stdin:
    m = json.loads(line)
    if m.get("reason") == "compiler-artifact" and m.get("target", {}).get("name") == sys.argv[1] and m.get("executable"):
        print(m["executable"])
        break' "$2"
}

# Exactly one probe must be in view, or the one to use must be named. Never a guess:
# two probes on a host are two boards, and one of them is somebody else's. A named
# probe is looked up in the list — the list is where its VID:PID comes from — and
# `--probe` gets the selector probe-rs documents, VID:PID:Serial (what the embassy
# BSP's bench wrapper builds too, and what ran on this board).
check_probe() {
    local listed
    listed=$(probe-rs list 2>/dev/null)
    if ! grep -qi "stm32\|probe" <<<"$listed"; then
        echo -e "${RED}ERROR: No debug probe detected${NC}"
        echo "Connect an ST-Link or J-Link probe and try again." >> "$REPORT_FILE"
        exit 2
    fi
    if [ -z "$PROBE_SERIAL" ]; then
        if [ "$(grep -c '^\[[0-9]*\]:' <<<"$listed")" -gt 1 ]; then
            echo -e "${RED}ERROR: more than one debug probe on this host, and PROBE_SERIAL is not set${NC}"
            sed 's/^/  /' <<<"$listed"
            echo "Set PROBE_SERIAL=<serial> to the probe of the board under test. Nothing was flashed."
            echo "ERROR: probe not named" >> "$REPORT_FILE"
            exit 2
        fi
        return
    fi
    local line vidpid
    # `|| true`: a grep that finds nothing is a non-zero pipeline, and under pipefail and
    # set -e that would end the run here, before it says why.
    line=$(grep -F -- "$PROBE_SERIAL" <<<"$listed" | head -1 || true)
    if [ -z "$line" ]; then
        echo -e "${RED}ERROR: PROBE_SERIAL=${PROBE_SERIAL} matches no probe on this host${NC}"
        sed 's/^/  /' <<<"$listed"
        echo "Nothing was flashed."
        echo "ERROR: probe not found" >> "$REPORT_FILE"
        exit 2
    fi
    vidpid=$(grep -oE '[0-9a-fA-F]{4}:[0-9a-fA-F]{4}' <<<"$line" | head -1 || true)
    if [ -z "$vidpid" ]; then
        echo -e "${RED}ERROR: could not read the probe's VID:PID from its line in the list${NC}"
        echo "  ${line}"
        echo "Nothing was flashed."
        echo "ERROR: probe selector" >> "$REPORT_FILE"
        exit 2
    fi
    probe_args=(--probe "${vidpid}:${PROBE_SERIAL}")
    export PROBE_RS_PROBE="${vidpid}:${PROBE_SERIAL}"
}

# A display example is not run by this runner: whether the panel showed the picture is for
# eyes on the panel, or a camera on it. What the runner can do is build it as it builds a
# suite — release, with the features the example requires — and print the command it uses
# to flash a suite: the file cargo says it built, the chip, the protocol, and the probe from
# the list. A command to copy, not one to guess. Until 2026-12-21 this printed
# `probe-rs run --chip … --target … --example … --features …`, which is the syntax of
# cargo-probe-rs without its `cargo`: plain `probe-rs run` refuses `--target`, so the one
# command this runner printed for a display example could not run (seen on the board's host).
display_hint() {
    local example=$1 features elf_path
    features=$(example_features "$example")
    if ! cargo build --release --example "$example" --target thumbv7em-none-eabihf ${features:+--features "$features"} > "${LOG_DIR}/${example}_build.log" 2>&1; then
        echo -e "${RED}BUILD FAILED: ${example}${NC}"
        sed 's/^/  /' "${LOG_DIR}/${example}_build.log" | tail -n 25
        return 1
    fi
    elf_path=$(artifact_path example "$example" "$features")
    if [ -z "$elf_path" ] || [ ! -f "$elf_path" ]; then
        echo -e "${RED}ELF not found for ${example}: cargo did not say where it put it${NC}"
        return 1
    fi
    echo "Built ${example} (release${features:+, features: ${features}}). To flash it and read its log:"
    local cmd=(probe-rs run "${probe_args[@]}" --chip "$CHIP" --protocol "$PROBE_PROTOCOL" "$elf_path")
    printf '  '
    printf '%q ' "${cmd[@]}"
    echo
}

is_suite() {
    case "$1" in
        display_*) return 1 ;; # a person must look at the panel
        *usb*) return 1 ;;     # st-flash, not probe-rs: make usb-test
    esac
    [[ " $EXPLICIT_ONLY " != *" $1 "* ]]
}

suite_examples() {
    example_names | while read -r name; do
        if is_suite "$name"; then echo "$name"; fi
    done
}

# Seconds a suite may run; 0 means no time limit (the soak: stop it by hand).
suite_timeout() {
    case "$1" in
        test_soak) echo 0 ;;
        test_sdram) echo 60 ;;
        test_touch) echo 30 ;;
        hw_diag) echo 180 ;;
        *) echo "$TIMEOUT_DEFAULT" ;;
    esac
}

CHIP="STM32F469NIHx"
PROBE_PROTOCOL="Swd"
PROBE_SERIAL="${PROBE_SERIAL:-}" # the serial `probe-rs list` shows; the selector is built from the list
probe_args=()
TIMEOUT_DEFAULT=120
RTT_TIMEOUT=90

RESULTS_DIR="test-results"
mkdir -p "$RESULTS_DIR"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
REPORT_FILE="${RESULTS_DIR}/report_${TIMESTAMP}.txt"
LOG_DIR="${RESULTS_DIR}/logs_${TIMESTAMP}"
mkdir -p "$LOG_DIR"

TOTAL_SUITES=0
TOTAL_PASSED=0
TOTAL_FAILED=0
SUITE_RESULTS=()

flash_and_run() {
    local example=$1
    local timeout=${2:-$TIMEOUT_DEFAULT}
    local unlimited=false
    [ "$timeout" -eq 0 ] && unlimited=true
    local log_file="${LOG_DIR}/${example}.log"

    echo -e "${CYAN}==========================================${NC}"
    echo -e "${CYAN}  Running: ${example}${NC}"
    echo -e "${CYAN}==========================================${NC}"

    # Build
    echo -e "${YELLOW}Building ${example}...${NC}"
    if ! cargo build --release --example "$example" --target thumbv7em-none-eabihf 2>&1 | tee "${LOG_DIR}/${example}_build.log"; then
        echo -e "${RED}BUILD FAILED: ${example}${NC}"
        echo "BUILD FAILED: ${example}" >> "$REPORT_FILE"
        SUITE_RESULTS+=("BUILD_FAILED:${example}")
        TOTAL_SUITES=$((TOTAL_SUITES + 1))
        TOTAL_FAILED=$((TOTAL_FAILED + 1))
        return 1
    fi
    echo -e "${GREEN}Build OK${NC}"

    # Flash and capture RTT output
    if $unlimited; then
        echo -e "${YELLOW}Flashing and running ${example} with no time limit — stop it by hand...${NC}"
    else
        echo -e "${YELLOW}Flashing and running ${example} (timeout: ${timeout}s)...${NC}"
    fi

    local elf_path
    elf_path=$(artifact_path example "$example")
    if [ -z "$elf_path" ] || [ ! -f "$elf_path" ]; then
        echo -e "${RED}ELF not found for ${example}: cargo did not say where it put it${NC}"
        echo "ELF NOT FOUND: ${elf_path}" >> "$REPORT_FILE"
        SUITE_RESULTS+=("FAIL:${example}")
        TOTAL_SUITES=$((TOTAL_SUITES + 1))
        TOTAL_FAILED=$((TOTAL_FAILED + 1))
        return 1
    fi

    local rtt_output
    local exit_code=0

    if $unlimited; then
        probe-rs run "${probe_args[@]}" --chip "$CHIP" --protocol "$PROBE_PROTOCOL" "$elf_path" > "$log_file" 2>&1 &
    else
        timeout "${timeout}" probe-rs run "${probe_args[@]}" \
            --chip "$CHIP" \
            --protocol "$PROBE_PROTOCOL" \
            "$elf_path" \
            > "$log_file" 2>&1 &
    fi
    local pid=$!
    CHILD_PID=$pid

    # Wait for test to complete or timeout
    local waited=0
    local poll_interval=1
    while kill -0 "$pid" 2>/dev/null; do
        sleep $poll_interval
        waited=$((waited + poll_interval))
        if ! $unlimited && [ "$waited" -ge "$timeout" ]; then
            break
        fi
        # Check if tests finished (look for SUMMARY or ALL TESTS line)
        if grep -q "SUMMARY:\|ALL TESTS PASSED\|FAILED:" "$log_file" 2>/dev/null; then
            # Give it a moment for final output; a suite that has ended by itself
            # makes `kill` fail and `wait` return its status — not an error of the run.
            sleep 1
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            break
        fi
    done

    # Ensure the process is dead. A suite that ended by itself makes `kill` fail and
    # `wait` return its status; neither is an error of the run (under `set -e` both
    # ended a single-suite run silently, with no result and no report).
    kill "$pid" 2>/dev/null || true
    exit_code=0
    wait "$pid" 2>/dev/null || exit_code=$?
    CHILD_PID=""
    parse_results "$example" "$log_file" "$exit_code"

    # Brief delay to release USB interface before next test
    sleep 3
    return 0
}

parse_results() {
    local example=$1
    local log_file=$2
    local exit_code=$3

    # Detect probe errors (USB busy, not found, etc.)
    if grep -qi "interface is busy\|Failed to open probe\|no probe found" "$log_file" 2>/dev/null; then
        echo -e "${RED}PROBE ERROR for ${example} - skipping${NC}"
        echo "PROBE_ERROR: ${example}" >> "$REPORT_FILE"
        SUITE_RESULTS+=("SKIP:${example}")
        TOTAL_SUITES=$((TOTAL_SUITES + 1))
        return 1
    fi

    # Show the log
    echo "--- RTT Output ---"
    cat "$log_file"
    echo "--- End RTT Output ---"
    echo ""

    local passed=0
    local failed=0
    local total=0
    local test_failures=""

    # Parse TEST <name>: PASS/FAIL from defmt output lines like:
    # [INFO ] TEST foo: PASS (file:line)
    # [ERROR] TEST foo: FAIL reason (file:line)
    while IFS= read -r line; do
        if echo "$line" | grep -qP 'TEST\s+\S+:\s+PASS'; then
            passed=$((passed + 1))
        elif echo "$line" | grep -qP 'TEST\s+\S+:\s+FAIL'; then
            failed=$((failed + 1))
            test_name=$(echo "$line" | grep -oP 'TEST\s+\K\S+')
            reason=$(echo "$line" | grep -oP 'FAIL\s+\K[^ (]+' || echo "unknown")
            test_failures="${test_failures}  - ${test_name}: ${reason}\n"
        fi
    done < "$log_file"

    total=$((passed + failed))

    # Also check for SUMMARY line like: SUMMARY: 16/16 passed
    summary_match=$(grep -oP 'SUMMARY:\s+\K(\d+)/(\d+)' "$log_file" 2>/dev/null || echo "")
    if [ -n "$summary_match" ]; then
        passed=$(echo "$summary_match" | cut -d'/' -f1)
        total=$(echo "$summary_match" | cut -d'/' -f2)
        failed=$((total - passed))
    fi

    # Check for ALL TESTS PASSED
    if grep -q "ALL TESTS PASSED" "$log_file" 2>/dev/null; then
        failed=0
    fi

    # Check for HardFault or panic
    if grep -qi "HardFault\|panicked\|panic\|exception" "$log_file" 2>/dev/null; then
        if [ $failed -eq 0 ]; then
            failed=1
            test_failures="${test_failures}  - CRASH: HardFault or panic detected\n"
        fi
    fi

    # A suite passes only if it ran, and only if it finished: every suite ends with its
    # SUMMARY (or ALL TESTS PASSED). Without it, probe-rs never got to the tests — no
    # target, a probe that could not open, a run that said nothing — or lost them on the
    # way, after some passes. Neither is a pass, whatever a count of zero failures says
    # (the reviews of #36). The exit code travels with the reason.
    if ! grep -q 'SUMMARY:\|ALL TESTS PASSED' "$log_file" 2>/dev/null; then
        if [ "$total" -eq 0 ]; then
            test_failures="${test_failures}  - NO RESULT: no test line and no SUMMARY in the output (exit code ${exit_code})\n"
        else
            test_failures="${test_failures}  - INCOMPLETE: the run ended before its summary — ${passed} passed, ${failed} failed seen (exit code ${exit_code})\n"
        fi
        if [ "$failed" -eq 0 ]; then
            failed=1
        fi
    fi

    TOTAL_SUITES=$((TOTAL_SUITES + 1))

    echo ""
    echo -e "${CYAN}--- Results: ${example} ---${NC}"
    echo "  Passed: $passed"
    echo "  Failed: $failed"
    echo "  Total:  $total"

    if [ $failed -gt 0 ]; then
        echo -e "${RED}  Failures:${NC}"
        echo -e "$test_failures"
    fi

    # Write to report
    {
        echo ""
        echo "=========================================="
        echo "  Test Suite: ${example}"
        echo "=========================================="
        echo "  Passed: ${passed}/${total}"
        echo "  Exit code: ${exit_code}"
        if [ $failed -gt 0 ]; then
            echo "  STATUS: FAIL"
            echo -e "$test_failures"
        else
            echo "  STATUS: PASS"
        fi
    } >> "$REPORT_FILE"

    if [ $failed -eq 0 ]; then
        TOTAL_PASSED=$((TOTAL_PASSED + 1))
        SUITE_RESULTS+=("PASS:${example}")
        echo -e "${GREEN}  >>> ${example}: PASSED <<<${NC}"
    else
        TOTAL_FAILED=$((TOTAL_FAILED + 1))
        SUITE_RESULTS+=("FAIL:${example}")
        echo -e "${RED}  >>> ${example}: FAILED <<<${NC}"
    fi
}

run_all() {
    local no_flash=${1:-false}

    echo "=========================================="
    echo "  STM32F469I-DISCO BSP Test Runner"
    echo "  $(date)"
    echo "=========================================="
    echo ""
    echo "Report: ${REPORT_FILE}"
    echo "Logs:   ${LOG_DIR}/"
    echo ""

    {
        echo "STM32F469I-DISCO BSP Test Report"
        echo "Date: $(date)"
        echo "Probe: $(probe-rs list 2>/dev/null | head -5 || echo 'not detected')"
        echo ""
    } > "$REPORT_FILE"

    # Check probe
    check_probe

    local tests=()
    mapfile -t tests < <(suite_examples)
    if [ "${#tests[@]}" -eq 0 ]; then
        echo -e "${RED}ERROR: no suite found among the crate's examples${NC}"
        echo "ERROR: no suite found" >> "$REPORT_FILE"
        exit 2
    fi

    for test in "${tests[@]}"; do
        flash_and_run "$test" "$(suite_timeout "$test")" || true
        echo ""
    done

    # Final report
    echo ""
    echo "=========================================="
    echo "  FINAL REPORT"
    echo "=========================================="
    echo ""

    {
        echo ""
        echo "=========================================="
        echo "  FINAL REPORT"
        echo "=========================================="
        echo ""
        echo "  Suites run:  ${TOTAL_SUITES}"
        echo "  Suites passed: ${TOTAL_PASSED}"
        echo "  Suites failed: ${TOTAL_FAILED}"
        echo ""
    } >> "$REPORT_FILE"

    for result in "${SUITE_RESULTS[@]}"; do
        status="${result%%:*}"
        name="${result#*:}"
        if [ "$status" = "PASS" ]; then
            echo -e "  ${GREEN}[PASS]${NC} ${name}"
            echo "  [PASS] ${name}" >> "$REPORT_FILE"
        else
            echo -e "  ${RED}[FAIL]${NC} ${name}"
            echo "  [FAIL] ${name}" >> "$REPORT_FILE"
        fi
    done

    echo ""
    echo "  Report saved to: ${REPORT_FILE}"
    echo "  Logs saved to:   ${LOG_DIR}/"
    echo "  Report saved to: ${REPORT_FILE}" >> "$REPORT_FILE"
    echo "  Logs saved to:   ${LOG_DIR}/" >> "$REPORT_FILE"

    if [ $TOTAL_FAILED -eq 0 ]; then
        echo -e "${GREEN}  ALL TEST SUITES PASSED${NC}"
        echo "  ALL TEST SUITES PASSED" >> "$REPORT_FILE"
        exit 0
    else
        echo -e "${RED}  ${TOTAL_FAILED} TEST SUITE(S) FAILED${NC}"
        echo "  ${TOTAL_FAILED} TEST SUITE(S) FAILED" >> "$REPORT_FILE"
        exit 1
    fi
}

# Main
TARGET="${1:-all}"
NO_FLASH=false

if [[ "$TARGET" == "--no-flash" ]]; then
    NO_FLASH=true
    TARGET="${2:-all}"
fi

if [[ "$TARGET" == "--list" ]]; then
    suite_examples
    exit 0
fi

if [[ "$TARGET" == "--help" || "$TARGET" == "-h" ]]; then
    echo "Usage: $0 [test_name|all|--list] [--no-flash]"
    echo ""
    echo "Suites that \`all\` runs (probe-rs + RTT), read from cargo — every example that is"
    echo "not a display_ (a person must look), not usb (st-flash), not explicit-only:"
    suite_examples | sed 's/^/  /'
    echo ""
    echo "By name only:"
    echo "  test_soak            - SDRAM soak, no time limit (stop it by hand)"
    echo "  display_*            - need a person at the panel; the command is printed when asked for"
    echo "  usb examples         - never through probe-rs: make usb-test"
    echo ""
    echo "USB standalone test (NO probe-rs, no RTT):"
    echo "  ./scripts/usb_test.sh [duration_seconds]"
    echo "  Flashes with st-flash, tests via USB CDC serial only."
    echo "  This is the correct way to test USB timing integrity."
    echo ""
    echo "Options:"
    echo "  --no-flash  Skip flashing (re-run already-flashed firmware)"
    echo "  PROBE_SERIAL=<serial>  when the host has more than one probe (the runner refuses to guess);"
    echo "                          the serial as probe-rs list shows it"
    echo ""
    echo "Results are saved to test-results/"
    exit 0
fi

if [[ "$TARGET" == "all" ]]; then
    run_all "$NO_FLASH"
else
    # Single test
    mkdir -p "$LOG_DIR"
    {
        echo "STM32F469I-DISCO BSP Test Report"
        echo "Date: $(date)"
        echo ""
    } > "$REPORT_FILE"

    if ! example_names | grep -qx -- "$TARGET"; then
        echo -e "${RED}Unknown example: ${TARGET}${NC}"
        echo "The crate declares:"
        example_names | sed 's/^/  /'
        exit 1
    fi
    # probe-rs breaks USB enumeration on this board, and a display_* example waits for
    # eyes: neither is run by this runner (the review of PR #35). A display example is
    # built, and the command that flashes it is printed.
    case "$TARGET" in
        *usb*)
            echo -e "${RED}${TARGET} is not run through probe-rs: it breaks USB timing.${NC}"
            echo "make usb-test   (st-flash, then the USB CDC cable)"
            exit 1
            ;;
        display_*)
            echo -e "${YELLOW}${TARGET} is not a suite: what the panel showed is for eyes on the panel. Nothing here judges it.${NC}"
            check_probe
            display_hint "$TARGET" || exit 1
            exit 1 # nothing was run by this runner
            ;;
    esac
    check_probe
    flash_and_run "$TARGET" "$(suite_timeout "$TARGET")"
    # The exit code says what the run said: a suite that failed — or produced no result —
    # is a failed run (it exited 0 here, whatever the result).
    if [ "$TOTAL_FAILED" -gt 0 ]; then
        exit 1
    fi
fi
