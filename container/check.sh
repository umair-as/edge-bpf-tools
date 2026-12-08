#!/bin/bash
# SPDX-License-Identifier: MIT
# Runs inside the container from container/Containerfile: `make check` for a
# native build, then, on an x86_64 container, for an AArch64 cross build with
# the distribution's cross compiler and arm64 libbpf, its tools run under
# qemu-user. The repository at /src is only read; output goes to $OUT.
set -eu

SRC=${SRC:-/src}
OUT=${OUT:-/tmp/edge-bpf-tools}
JOBS=$(nproc)

echo "== toolchain"
grep PRETTY_NAME /etc/os-release
clang --version | head -1
bpftool version | head -1
echo "libbpf $(pkg-config --modversion libbpf)"

echo "== native $(uname -m): make check"
make --no-print-directory -C "$SRC" O="$OUT/native" -j"$JOBS" check

if [ "$(uname -m)" = x86_64 ] && command -v aarch64-linux-gnu-gcc >/dev/null; then
    echo "== cross aarch64: make check"
    PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig \
        make --no-print-directory -C "$SRC" O="$OUT/aarch64" -j"$JOBS" check \
        CC=aarch64-linux-gnu-gcc TEST_RUNNER=qemu-aarch64
fi
echo "== container check: PASS"
