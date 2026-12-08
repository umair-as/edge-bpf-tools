# AGENTS.md

Orientation for AI coding agents working in this repository. Agent-agnostic:
Claude Code, Codex and others. Claude-specific extras live in `CLAUDE.md`.

## What this repo is

Small eBPF tools for embedded Linux boards: bench diagnostics and demos that
run on real hardware. It holds the source of the tools only. A Yocto image
project fetches a pinned commit and packages them (one package per tool). The
tools are also the worked examples for learning eBPF, so the code and docs
should explain themselves to someone who is new to eBPF.

The project is agent-driven: agents write the code and docs under the
maintainer's direction and review. The maintainer is the commit author and
answers for every change, so commits carry no AI attribution trailer.

## Layout

```text
src/<tool>/        <tool>.bpf.c (kernel side), userspace (C, Go or Rust), shared <tool>.h
scripts/           installed shell tools (demos, validators)
docs/              README-<tool>.md, installed with the tools
tests/             host tests, run by `make check`
LICENSE            MIT; LICENSES/ holds the GPL text for the BPF dual license
```

## Build and check

```sh
make -j                     # build into ./build (O= for another directory)
make check                  # shellcheck + host tests
make container-check        # the same in Ubuntu 26.04 (podman/docker), native + AArch64 cross
make install DESTDIR=/tmp/stage PREFIX=/usr
```

Cross builds: the distribution's cross compiler with arm64 libbpf (see
`README.md` and `container/Containerfile`), or a Yocto SDK environment with
`BPFTOOL=<host bpftool>`. BPF objects and skeletons are built with the host's
clang and bpftool, userspace with `CC`. All variables are listed in
`README.md`. The build must not depend on a Yocto checkout, an SDK path or
any hardware-specific software.

## Interfaces that others depend on

- Binary names, options, output lines and exit codes are used by the image
  project, the scripts and the docs. Change them only on purpose, update the
  tool's README in the same commit, and say so in the commit body.
- So are the Makefile variables and the install layout (`BINDIR`, `DOCDIR`).
- Exit codes follow one scheme: 0 ok/complete, 1 runtime failure, 2 bad usage,
  3 load/attach or setup failure, 4 incomplete (data was lost or cut short).
  Tool-specific codes come after these and are documented in the tool's
  README (`edge-netguard-probe` 13 = EPERM, `edge-schedwait` 5 = the command
  failed; the demo and validator use 2 for setup failure). A new tool uses the
  same meanings.
- The demo and validator start status lines with emoji markers (`✅ PASS`,
  `❌ FAIL`, `🎉 RESULT:`). The words after the marker stay stable for grep;
  `NO_EMOJI=1` prints the plain form.

## Adding a tool

1. `src/<tool>/<tool>.bpf.c` with `// SPDX-License-Identifier: GPL-2.0-only OR MIT`
   and `char LICENSE[] SEC("license") = "Dual MIT/GPL";`. Userspace files and
   scripts are MIT. Never change the kernel tag to `"MIT"`: the kernel then
   refuses the GPL-only helpers and the program fails to load.
2. Kernel side in C, for every tool. Userspace may be C (libbpf and a bpftool
   skeleton named `<tool>_bpf`), Go (cilium/ebpf with `bpf2go`) or Rust
   (libbpf-rs). Binaries are named `edge-<tool>[-<role>]`, and the top-level
   `make` builds and installs every tool, calling `go build` or `cargo build`
   where needed. A Go or Rust tool means the image recipe needs Go or Rust
   build support before that tool can be packaged: tell the maintainer.
   Kernel-side Rust (aya) needs nightly Rust and `bpf-linker`, which the image
   build does not provide: agree on it with the maintainer first.
3. Read kernel structures through CO-RE (`preserve_access_index` declarations
   or `BPF_CORE_READ`), as the existing tools do. No hard-coded offsets.
4. Add it to the Makefile lists (`BPF_OBJS`, `LIBBPF_BINS`/`BINS`, `SCRIPTS`,
   `DOCS`) with its header dependencies, a row in the `README.md` table, and
   `docs/README-<tool>.md`.
5. Add its bad-usage cases to `tests/cli-usage.sh`, and update the expected
   install listing in `tests/build-install.sh`.
6. Tell the maintainer that the image recipe needs a new package for it.

## Getting eBPF right

- Say what a hook sees, what it misses and when it fires. A successful attach
  does not show that the hook answers the question.
- Count losses: full maps, ring-buffer reservation failures, truncated output.
  A tool that lost data reports it and exits 4; it never looks complete.
- A policy ("enforced") states its scope and what it does not cover, and is
  tested with the program absent too (netguard's `--require`).
- Anything pinned or attached beyond the process says who owns it and how it is
  removed. Demos clean up and check that nothing is left loaded.
- Building and loading on one kernel shows nothing about other kernels.
  Portability is claimed only for kernels where the tool actually ran.

## Targets and evidence

- Runtime evidence so far: Raspberry Pi 5, AArch64, kernel 6.18, systemd 259.
  Docs name only targets where a tool has run.
- The bench boards are shared. Agents do not run anything on a board, change
  its image or install packages unless the maintainer asks for that run.
- Never run the tools or the privileged scripts as root on a development host:
  they load programs, create systemd units and load the CPU. `make check`
  never runs them.
- Host tests check behavior (exit codes, build and install contract), not
  source text. A build or a test under qemu-user is not runtime evidence.
- Raw logs and captures are not committed. Report what ran, where, and what
  remains unverified.

## Repo conventions

- Branch `main`. Commit or push only when asked.
- Conventional Commits, imperative subject of at most 72 characters, no AI
  attribution trailers or generated-with footers.
- Nothing local in tracked files: no home paths, usernames, IP or MAC
  addresses, host names, ignored or local-only files, or internal planning.
  Docs use documentation addresses (192.0.2.0/24, 198.51.100.0/24). Scan the
  diff before each commit.
- Write everything as public material.
