#!/bin/bash
# SPDX-License-Identifier: MIT
# Build and install contract: a parallel build from empty, skeleton names,
# incremental rebuild scope, no stale skeleton after a failed bpftool, the
# seven installed executables and three READMEs with their modes, the docdir
# override, libbpf linkage, no source path in BPF debug info, and a clean
# that removes only generated files. Uses the caller's toolchain variables
# (make passes them down). Builds under $OUT/test-build-install.tmp only.
#   SRCDIR=<repo> OUT=<build dir> [MAKE=make] tests/build-install.sh
set -u

: "${SRCDIR:?}" "${OUT:?}"
MAKE=${MAKE:-make}
tmp=$OUT/test-build-install.tmp
o=$tmp/o
fail=0

ok() { echo "PASS  $*"; }
bad() { echo "FAIL  $*"; fail=$((fail + 1)); }
mk() { $MAKE --no-print-directory -C "$SRCDIR" O="$o" "$@"; }

rm -rf "$tmp"
mkdir -p "$tmp"

if mk -j4 all >"$tmp/build.log" 2>&1; then
    ok "parallel build from empty"
else
    bad "parallel build from empty (log: $tmp/build.log)"
    tail -20 "$tmp/build.log"
    exit 1
fi

for s in netguard observe schedwait; do
    if grep -q "^${s}_bpf__open_and_load(" "$o/$s.skel.h" &&
        [ -f "$o/$s.bpf.o" ]; then
        ok "skeleton ${s}_bpf, object kept"
    else
        bad "skeleton ${s}_bpf or $s.bpf.o missing"
    fi
done

if mk -q all; then ok "second make is a no-op"; else bad "second make wants to rebuild"; fi

# -W: what would be rebuilt if this file changed (sources are not touched).
scope() { # file want-regex reject-regex
    local out
    out=$(mk -n -W "$SRCDIR/$1" all 2>&1)
    if grep -Eq -e "$2" <<<"$out" && ! grep -Eq -e "$3" <<<"$out"; then
        ok "rebuild scope of $1"
    else
        bad "rebuild scope of $1"
        printf '%s\n' "$out" | sed 's/^/      /'
    fi
}
scope src/observe/observe.h 'observe\.bpf\.o' 'netguard|schedwait'
scope src/observe/observe.h '-o [^ ]*/edge-observe( |$)' 'edge-netguard'
scope src/netguard/netguard.bpf.c 'name netguard_bpf' 'edge-netguard-probe|observe|schedwait'
scope src/schedwait/edge-schedwait-load.c 'edge-schedwait-load' 'schedwait\.bpf\.o|bpftool'

f=$tmp/fail
if $MAKE --no-print-directory -C "$SRCDIR" O="$f" BPFTOOL=false "$f/netguard.skel.h" \
    >/dev/null 2>&1; then
    bad "skeleton step with a failing bpftool succeeded"
elif [ -e "$f/netguard.skel.h" ]; then
    bad "failing bpftool left $f/netguard.skel.h"
else
    ok "failing bpftool leaves no skeleton"
fi

want_bins="edge-netguard-ctl edge-netguard-demo edge-netguard-probe edge-observe edge-schedwait edge-schedwait-load edge-schedwait-validate"
want_docs="README-netguard.md README-observe.md README-schedwait.md"
listing() { # dir -> "name mode" per regular file, sorted
    (cd "$1" && find . -type f -printf '%P %m\n' | sort)
}
expect_listing() { # mode names...
    local mode=$1 x
    shift
    for x in "$@"; do echo "$x $mode"; done | sort
}

r=$tmp/root
if mk DESTDIR="$r" PREFIX=/usr install >"$tmp/install.log" 2>&1; then
    # shellcheck disable=SC2086
    if [ "$(listing "$r/usr/bin")" = "$(expect_listing 755 $want_bins)" ]; then
        ok "install: seven executables, mode 0755"
    else
        bad "install: bin listing"; listing "$r/usr/bin" | sed 's/^/      /'
    fi
    # shellcheck disable=SC2086
    if [ "$(listing "$r/usr/share/edge-bpf-tools")" = "$(expect_listing 644 $want_docs)" ]; then
        ok "install: READMEs in \$(DATADIR)/edge-bpf-tools, mode 0644"
    else
        bad "install: doc listing"; listing "$r/usr/share" | sed 's/^/      /'
    fi
    if [ "$(find "$r" -type f | wc -l)" = 10 ]; then
        ok "install: nothing else installed"
    else
        bad "install: unexpected files"; find "$r" -type f | sed 's/^/      /'
    fi
else
    bad "install (log: $tmp/install.log)"
fi

r2=$tmp/root-docdir
if mk DESTDIR="$r2" PREFIX=/usr DOCDIR=/usr/share/edge-bpf-bench install >/dev/null 2>&1 &&
    [ -f "$r2/usr/share/edge-bpf-bench/README-observe.md" ] &&
    [ ! -e "$r2/usr/share/edge-bpf-tools" ]; then
    ok "install: DOCDIR override"
else
    bad "install: DOCDIR override"
fi

if command -v readelf >/dev/null; then
    for b in edge-netguard-ctl edge-netguard-probe edge-observe edge-schedwait edge-schedwait-load; do
        if readelf -d "$o/$b" | grep -q 'NEEDED.*\[libbpf\.so'; then has=1; else has=0; fi
        if [ "$b" = edge-schedwait-load ]; then want=0; else want=1; fi
        if [ "$has" = "$want" ]; then
            ok "$b libbpf linkage ($has)"
        else
            bad "$b libbpf linkage (got $has, want $want)"
        fi
    done
else
    echo "SKIP  libbpf linkage: readelf not found"
fi

# A leaked path starts with $SRCDIR; the mapped ones read ./src/... instead.
if strings -a "$o"/*.bpf.o | awk -v d="$SRCDIR" 'index($0, d) == 1 &&
    (length($0) == length(d) || substr($0, length(d) + 1, 1) == "/") { f = 1 }
    END { exit !f }'; then
    bad "BPF objects contain the source path $SRCDIR"
else
    ok "BPF objects carry no absolute source path"
fi

# O= may name a directory with other content, even the source tree.
mkdir -p "$o/tests"
touch "$o/not-generated" "$o/tests/not-generated"
if mk clean >/dev/null 2>&1 && [ -f "$o/not-generated" ] && [ -f "$o/tests/not-generated" ] &&
    [ -z "$(find "$o" -mindepth 1 ! -name not-generated ! -name tests)" ]; then
    ok "clean removes generated files only"
else
    bad "clean"; find "$o" | sed 's/^/      /'
fi

rm -rf "$tmp"
if [ "$fail" -ne 0 ]; then
    echo "build-install: $fail check(s) failed"
    exit 1
fi
echo "build-install: PASS"
