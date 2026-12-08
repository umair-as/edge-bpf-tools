#!/bin/bash
# SPDX-License-Identifier: MIT
# Bad usage must exit 2 before a tool touches BPF, the network or the CPU.
# The cases are boundary inputs (port and range limits, map capacities,
# malformed numbers) that were once accepted or wrapped. Refuses to run as
# root, so a regression cannot load or pin anything.
#   OUT=<build dir> [TEST_RUNNER="qemu-aarch64 -L <sysroot>"] tests/cli-usage.sh
set -u

: "${OUT:?set OUT to the build directory}"
read -r -a RUNNER <<< "${TEST_RUNNER:-}"

if [ "$(id -u)" = 0 ]; then
    echo "cli-usage: refusing to run as root" >&2
    exit 1
fi

# ELF e_machine of a built tool against this host, when no runner is given.
if [ ${#RUNNER[@]} -eq 0 ]; then
    case $(od -An -tu2 -j18 -N2 "$OUT/edge-schedwait-load" | tr -d ' ') in
        183) elf=aarch64 ;;
        62) elf=x86_64 ;;
        *) elf=unknown ;;
    esac
    if [ "$elf" != "$(uname -m)" ]; then
        echo "cli-usage: SKIP, $elf binaries on $(uname -m); set TEST_RUNNER to run them"
        exit 0
    fi
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
pins=$tmp/pins          # never created: every load below is rejected first
fail=0
n=0

expect2() { # tool args...
    local tool=$1 rc
    shift
    n=$((n + 1))
    "${RUNNER[@]}" "$OUT/$tool" "$@" >"$tmp/out" 2>&1
    rc=$?
    if [ "$rc" != 2 ]; then
        echo "FAIL  $tool $* -> exit $rc (want 2)"
        sed 's/^/      /' "$tmp/out"
        fail=$((fail + 1))
    fi
}

expect2 edge-netguard-probe
expect2 edge-netguard-probe connect 127.0.0.1 65537
expect2 edge-netguard-probe connect 127.0.0.1 0
expect2 edge-netguard-probe connect 127.0.0.1 12x
expect2 edge-netguard-probe connect 127.0.0.1 ""
expect2 edge-netguard-probe connect 256.0.0.1 80
expect2 edge-netguard-probe connect 127.0.0.1 80 --requir /x
expect2 edge-netguard-probe listen 127.0.0.1 -1
expect2 edge-netguard-probe listen 127.0.0.1 80 --require /x

expect2 edge-netguard-ctl
expect2 edge-netguard-ctl load "$pins"
expect2 edge-netguard-ctl load "$pins" 127.0.0.1:0
expect2 edge-netguard-ctl load "$pins" 127.0.0.1:65536
expect2 edge-netguard-ctl load "$pins" 127.0.0.1:80x
expect2 edge-netguard-ctl load "$pins" 127.0.0.1
expect2 edge-netguard-ctl load "$pins" ::1:80
expect2 edge-netguard-ctl load "$pins" 127.0.0.1:80 127.0.0.1:80
rules=()
for i in $(seq 1 65); do rules+=("10.0.0.$i:80"); done
expect2 edge-netguard-ctl load "$pins" "${rules[@]}"
expect2 edge-netguard-ctl stats

expect2 edge-observe
expect2 edge-observe --duration 5
expect2 edge-observe --duration 0 --port 22
expect2 edge-observe --duration 601 --port 22
expect2 edge-observe --duration 5x --port 22
expect2 edge-observe --duration 5 --port 0
expect2 edge-observe --duration 5 --port 65536
expect2 edge-observe --duration 5 --port 22 --max-events 0
expect2 edge-observe --duration 5 --seed 0123456789abcdef
expect2 edge-observe --duration 5 --seed ""
expect2 edge-observe --duration 5 --profile none
seeds=()
for i in 1 2 3 4 5 6 7 8 9; do seeds+=(--seed "s$i"); done
expect2 edge-observe --duration 5 "${seeds[@]}"
ports=()
for i in 1 2 3 4 5 6 7 8; do ports+=(--port "100$i"); done
expect2 edge-observe --duration 5 --profile ssh "${ports[@]}"

expect2 edge-schedwait
expect2 edge-schedwait --duration 5
expect2 edge-schedwait --duration 0 --pid 1
expect2 edge-schedwait --duration 601 --pid 1
expect2 edge-schedwait --duration 5 --pid 0
expect2 edge-schedwait --duration 5 --pid 2147483648
expect2 edge-schedwait --duration 5 --pid 1x
expect2 edge-schedwait --duration 5 --seed 0123456789abcdef
expect2 edge-schedwait --duration 5 --profile none
expect2 edge-schedwait --duration 5 --
expect2 edge-schedwait --

expect2 edge-schedwait-load
expect2 edge-schedwait-load idle 0 1
expect2 edge-schedwait-load hog -1 1
expect2 edge-schedwait-load hog 0 0
expect2 edge-schedwait-load hog 0 601
expect2 edge-schedwait-load hog 0 1x
expect2 edge-schedwait-load sleeper 0 1 20
expect2 edge-schedwait-load sleeper 0 1 -21
expect2 edge-schedwait-load hog "" 1
expect2 edge-schedwait-load hog 0 ""
expect2 edge-schedwait-load sleeper 0 1 ""

if [ "$fail" -ne 0 ]; then
    echo "cli-usage: $fail of $n cases failed"
    exit 1
fi
echo "cli-usage: PASS $n cases${RUNNER:+ (runner: ${RUNNER[*]})}"
