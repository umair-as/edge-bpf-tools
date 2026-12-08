# AGENTS.md

Notes for coding agents working in this repository.

- Binary names, CLI options, output formats and exit codes are an interface:
  the platform recipe, the demo/validator scripts and the READMEs under `docs/`
  depend on them. Change them only on purpose, and update the docs with them.
- Build and check: `make -j`, `make check`. For an AArch64 cross build, source
  a Yocto SDK environment and pass `BPFTOOL=<host bpftool>`. Variables are listed in
  `README.md`. Never make the build depend on a Yocto checkout or an SDK path.
- Never run `edge-netguard-demo`, `edge-schedwait-validate` or the tools
  themselves as root on a development host. They load and attach BPF programs,
  create systemd units and load the CPU. Board runs are done by the operator.
- Host tests exercise behavior (exit codes, build/install contract). Do not
  add tests that only repeat source text.
- The project is MIT (`LICENSE`). `*.bpf.c` stay `GPL-2.0-only OR MIT` with
  the kernel tag `"Dual MIT/GPL"`: the kernel refuses GPL-only helpers to a
  program whose tag is not GPL-compatible, so never change it to `"MIT"`.
- Do not put gitignored or local-only paths, board addresses or bench logs in
  tracked files or commit messages.
- Commits: Conventional Commits, imperative subject of at most 72 characters,
  no AI attribution trailers or generated-with footers.
