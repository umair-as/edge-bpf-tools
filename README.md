<div align="center">

# 🐝 edge-bpf-tools

[![check](https://github.com/umair-as/edge-bpf-tools/actions/workflows/check.yml/badge.svg)](https://github.com/umair-as/edge-bpf-tools/actions/workflows/check.yml)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![eBPF](https://img.shields.io/badge/eBPF-CO--RE%20%2B%20libbpf-orange.svg)](https://ebpf.io/)
[![Raspberry Pi 5](https://img.shields.io/badge/tested%20on-Raspberry%20Pi%205-c51a4a.svg)](https://www.raspberrypi.com/products/raspberry-pi-5/)
[![Arch](https://img.shields.io/badge/arch-AArch64-informational.svg)](#-scope-and-evidence)
[![Kernel](https://img.shields.io/badge/kernel-6.18-yellow.svg)](#-scope-and-evidence)

**Small eBPF tools for embedded Linux boards: built for the bench, run on real hardware.**

</div>

---

## 🧰 The tools

| | Tool | Executables | What it does |
|---|---|---|---|
| 🛡️ | [**netguard**](docs/README-netguard.md) | `edge-netguard-ctl`, `edge-netguard-probe`, `edge-netguard-demo` | Pins a `cgroup/connect4` program holding an exact IPv4 TCP `address:port` allowlist, for a systemd unit to attach with `BPFProgram=`. Includes a probe that checks the policy is in effect, and a demo. |
| 🔭 | [**observe**](docs/README-observe.md) | `edge-observe` | Bounded, read-only capture of process exec/exit, `openat()` paths and TCP state changes for a chosen process set, with systemd unit attribution. Has `ssh` and `rauc` profiles. |
| ⏱️ | [**schedwait**](docs/README-schedwait.md) | `edge-schedwait`, `edge-schedwait-load`, `edge-schedwait-validate` | Per-thread run-queue wait (runnable to running) as log2 histograms, for chosen PIDs, command names or a child command. Includes a sleeper/hog validator and an optional `dxm1` profile. |

✨ The tools say when an answer is incomplete. observe and schedwait count
dropped events, full maps and cut-short runs, and exit with status 4. The demo
and the validator check that nothing is left loaded afterwards.

📦 These sources come from the `edge-bpf-bench` recipe of
[edge-ai-yocto](https://github.com/umair-as/edge-ai-yocto), which builds them
into its images. You don't need that project or its SDK: the tools build with
stock distribution packages, natively or cross (see [Building](#-building)).

---

## 🔬 Scope and evidence

- ✅ Runtime evidence exists only for AArch64 on a Raspberry Pi 5 (kernel 6.18,
  systemd 259). The Makefile can target other architectures, but that does not
  mean they have been tested.
- 🏗️ Builds and host checks pass on Ubuntu 26.04 (clang 21, libbpf 1.6, x86_64
  native and AArch64 cross, `make container-check`) and with a Yocto SDK for
  the Raspberry Pi 5 (clang 18 on the host, libbpf 1.7). A build that passes on
  a new host or target is not runtime evidence.
- 🔑 Loading BPF needs root: `edge-netguard-ctl`, `edge-observe`,
  `edge-schedwait` and the demo and validator scripts. `edge-netguard-probe`
  and `edge-schedwait-load` run as any user. `edge-observe` and `edge-schedwait` need kernel BTF
  (`/sys/kernel/btf/vmlinux`). They declare the few kernel structures they read
  and let libbpf relocate them (CO-RE), so no `vmlinux.h` is generated.
- ⚠️ netguard covers IPv4 TCP `connect()` only: not IPv6 (IPv4-mapped addresses
  included), not UDP. A `BPFProgram=` pin that does not exist is fail-open:
  systemd starts the unit without it. `edge-netguard-probe --require PIN`
  detects that. Nothing starts at boot.
- 🧩 The `dxm1` profile of `edge-schedwait` only matches command names. Building
  or running the tool does not need any DX-M1 software.

---

## 🔨 Building

You need GNU make, clang (for the BPF target), bpftool and a C compiler, plus
libbpf and the Linux UAPI headers for the machine the tools will run on.
pkg-config is optional. On Ubuntu or Debian:

    sudo apt install make gcc clang llvm libbpf-dev bpftool pkgconf
    make -j                   # tools in ./build

🦾 **Cross-compiling for AArch64 with distribution packages**, on an x86_64
Ubuntu host with the arm64 architecture enabled (`dpkg --add-architecture
arm64`, and arm64 sources from `ports.ubuntu.com`, as
[`container/Containerfile`](container/Containerfile) sets up):

    sudo apt install gcc-aarch64-linux-gnu libc6-dev:arm64 libbpf-dev:arm64
    PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig \
        make -j O=build-arm64 CC=aarch64-linux-gnu-gcc

🐳 **Without installing anything:** `make container-check` builds an Ubuntu
26.04 image from [`container/Containerfile`](container/Containerfile) with
podman (or docker, `CONTAINER=docker`). It then runs `make check` inside it,
natively and as an AArch64 cross build. The repository is mounted read-only.

The BPF objects are compiled with `BPF_CLANG`, and `BPFTOOL` turns them into
skeleton headers (`netguard_bpf`, `observe_bpf`, `schedwait_bpf`). Both run on
the build host. The userspace tools are compiled with `CC`, which can be a
cross compiler. The BPF objects use the target's headers.

    make O=/tmp/out -j        # out-of-tree build directory
    make install DESTDIR=/tmp/stage PREFIX=/usr
    make clean                # removes only generated files from O

| Variable | Default | Meaning |
|---|---|---|
| `O` | `build` | Build directory. |
| `CC`, `CPPFLAGS`, `CFLAGS`, `LDFLAGS` | make/env; `CFLAGS=-O2 -g` | Target userspace compiler and flags, used as given. |
| `WARNFLAGS` | `-Wall` | Added before `CFLAGS`. |
| `PKG_CONFIG` | `pkg-config` | Used for `LIBBPF_CFLAGS`/`LIBBPF_LIBS`. |
| `LIBBPF_CFLAGS`, `LIBBPF_LIBS` | from `pkg-config libbpf`, else `-lbpf` | libbpf flags for the four tools that use it (`edge-schedwait-load` does not). |
| `BPF_CLANG` | `clang` | Host clang for `-target bpf`. |
| `BPFTOOL` | `bpftool` | Host bpftool. Pass an absolute host path in cross builds: a target bpftool in `PATH` could even run under binfmt/qemu. |
| `BPF_ARCH` | first field of `$(CC) -dumpmachine` | Defines `__<arch>__` for the BPF compile. glibc headers need it under `-target bpf`, or a 64-bit sysroot's `asm/types.h` asks for the absent `asm/types-32.h`. |
| `SYSROOT` | `$SDKTARGETSYSROOT` | Target sysroot (set by a Yocto SDK environment). |
| `BPF_INCLUDEDIR` | `$(SYSROOT)/usr/include` | Target include directory for the BPF compile. |
| `BPF_MULTIARCH` | `$(CC) -print-multiarch` if no `SYSROOT` | Adds `$(BPF_INCLUDEDIR)/<multiarch>` for Debian-style native builds. |
| `BPF_INCLUDES` | `-nostdinc -isystem $(BPF_INCLUDEDIR)` (+ multiarch dir) | Overrides the include flags above entirely. |
| `BPF_CFLAGS` | `-g -O2` | BPF optimisation and debug flags. The Makefile adds `-target bpf -D__$(BPF_ARCH)__ $(BPF_INCLUDES)`. |
| `BPF_DEBUG_PREFIX_MAP` | `-ffile-prefix-map=$(SRCDIR)=.` (+ `SYSROOT`) | Debug path maps for the BPF objects, which are embedded in the tools through the skeletons. `-fcanon-prefix-map` is dropped because clang rejects it. |
| `PREFIX` | `/usr/local` | |
| `BINDIR` | `$(PREFIX)/bin` | The seven executables, mode 0755. |
| `DATADIR` | `$(PREFIX)/share` | |
| `DOCDIR` | `$(DATADIR)/edge-bpf-tools` | The three tool READMEs, mode 0644. |
| `DESTDIR` | empty | Staging root. |

Debug paths in the userspace binaries come from your `CFLAGS` (a Yocto build
already passes its own prefix maps there).

🧱 **Cross build with a Yocto SDK**, using the host's clang and bpftool:

    . /path/to/sdk/environment-setup-cortexa76-oe-linux
    make O=/tmp/out BPFTOOL=/usr/sbin/bpftool -j


### 🏗️ From the edge-bpf-bench recipe

The recipe's commands correspond to:

    oe_runmake -C ${S} O=${B} \
        BPF_CLANG=${STAGING_BINDIR_NATIVE}/clang \
        BPFTOOL=${STAGING_SBINDIR_NATIVE}/bpftool \
        BPF_ARCH=aarch64 SYSROOT= BPF_INCLUDEDIR=${STAGING_INCDIR} \
        BPF_DEBUG_PREFIX_MAP="${DEBUG_PREFIX_MAP}"
    oe_runmake -C ${S} O=${B} PREFIX=${prefix} BINDIR=${bindir} \
        DATADIR=${datadir} DOCDIR=${datadir}/${BPN} DESTDIR=${D} install

`CC`, `CFLAGS` and `LDFLAGS` come from the recipe's environment. `DOCDIR`
keeps the package's existing README path, `/usr/share/edge-bpf-bench`.

---

## 📋 Runtime dependencies

- All tools: libbpf (except `edge-schedwait-load`), root, a kernel with BPF syscall support.
- `edge-netguard-demo`: bash, bpftool, systemd with cgroup v2 and
  `BPFProgram=` support, `systemd-run`, `systemctl`, `journalctl`.
- `edge-schedwait-validate`: bash, bpftool, `nproc`.

## 🧪 Checks

    make check                # lint + test
    make lint                 # bash -n and shellcheck (if installed) on all shell scripts
    make test                 # tests/cli-usage.sh and tests/build-install.sh
    make container-check      # all of the above in an Ubuntu 26.04 container

🤖 GitHub Actions runs `make container-check` on every push and pull request.
It runs on an x86_64 runner (native and AArch64 cross) and on an arm64 runner
(native AArch64). CI never loads BPF programs: runtime testing stays on a
bench board.

- `tests/cli-usage.sh` runs the built tools with bad arguments only. Each case
  must exit 2 before anything is loaded, connected or spun. It refuses to run
  as root. For cross-built binaries, give a runner, or the test is skipped:
  `make check TEST_RUNNER="qemu-aarch64 -L $SDKTARGETSYSROOT"`.
- `tests/build-install.sh` checks the build graph and install contract in
  `$(O)/tests`. It covers a parallel build from scratch, skeleton names,
  rebuild scope, a failing bpftool, the installed files and their modes,
  `DOCDIR`, libbpf linkage, debug paths and `clean`.

> 🚫 The checks never run `edge-netguard-demo` or `edge-schedwait-validate`. Those
> scripts create units, load and attach programs and load the CPU, so run them
> on a bench board, as root.

---

## 📄 License

MIT, see [LICENSE](LICENSE).

The kernel lets a BPF program use some helpers only if its license tag is
GPL-compatible. The three BPF programs (`*.bpf.c`) are therefore dual-licensed
`GPL-2.0-only OR MIT`, with the kernel tag `"Dual MIT/GPL"`. You may use them
under MIT like the rest of the project. The GPL text is in
[LICENSES/GPL-2.0-only.txt](LICENSES/GPL-2.0-only.txt).
