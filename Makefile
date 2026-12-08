# SPDX-License-Identifier: MIT
# edge-bpf-tools: BPF objects and skeletons are built with a host clang and a
# host bpftool; the userspace tools with $(CC), which may be a cross compiler.
# Variables are described in README.md ("Building").

SRCDIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# Out-of-tree build directory.
O ?= build
OUT := $(abspath $(O))

# Installation.
PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
DATADIR ?= $(PREFIX)/share
DOCDIR ?= $(DATADIR)/edge-bpf-tools
INSTALL ?= install

# Userspace (target). CC, CPPFLAGS, CFLAGS and LDFLAGS come from the caller.
CFLAGS ?= -O2 -g
WARNFLAGS ?= -Wall
PKG_CONFIG ?= pkg-config
ifeq ($(origin LIBBPF_CFLAGS),undefined)
LIBBPF_CFLAGS := $(shell $(PKG_CONFIG) --cflags libbpf 2>/dev/null)
endif
ifeq ($(origin LIBBPF_LIBS),undefined)
LIBBPF_LIBS := $(or $(shell $(PKG_CONFIG) --libs libbpf 2>/dev/null),-lbpf)
endif

# BPF (host tools, target headers).
BPF_CLANG ?= clang
BPFTOOL ?= bpftool
SYSROOT ?= $(SDKTARGETSYSROOT)
ifeq ($(origin BPF_ARCH),undefined)
BPF_ARCH := $(firstword $(subst -, ,$(shell $(CC) -dumpmachine 2>/dev/null)))
endif
BPF_INCLUDEDIR ?= $(SYSROOT)/usr/include
ifeq ($(origin BPF_MULTIARCH),undefined)
BPF_MULTIARCH := $(if $(SYSROOT),,$(shell $(CC) -print-multiarch 2>/dev/null))
endif
BPF_INCLUDES ?= -nostdinc -isystem $(BPF_INCLUDEDIR) \
	$(if $(BPF_MULTIARCH),$(addprefix -isystem ,$(wildcard $(BPF_INCLUDEDIR)/$(BPF_MULTIARCH))))
BPF_CFLAGS ?= -g -O2
BPF_DEBUG_PREFIX_MAP ?= -ffile-prefix-map=$(SRCDIR)=. \
	$(if $(SYSROOT),-ffile-prefix-map=$(SYSROOT)=)

# -D__<arch>__: glibc's bits/wordsize.h needs it under -target bpf, or a
# 64-bit sysroot's asm/types.h asks for the absent asm/types-32.h.
# clang does not accept gcc's -fcanon-prefix-map.
bpf_all_cflags = $(BPF_CFLAGS) -target bpf -D__$(BPF_ARCH)__ $(BPF_INCLUDES) \
	$(filter-out -fcanon-prefix-map,$(BPF_DEBUG_PREFIX_MAP))

BPF_OBJS := netguard observe schedwait
LIBBPF_BINS := edge-netguard-ctl edge-netguard-probe edge-observe edge-schedwait
BINS := $(LIBBPF_BINS) edge-schedwait-load
SCRIPTS := edge-netguard-demo edge-schedwait-validate
DOCS := README-netguard.md README-observe.md README-schedwait.md

vpath %.c $(addprefix $(SRCDIR)/src/,$(BPF_OBJS))
vpath %.h $(addprefix $(SRCDIR)/src/,$(BPF_OBJS))

.DELETE_ON_ERROR:
# Keep the BPF objects: they are inputs to the skeletons, not throwaway files.
.SECONDARY: $(foreach o,$(BPF_OBJS),$(OUT)/$(o).bpf.o)
.PHONY: all clean install check lint test container-image container-check

all: $(addprefix $(OUT)/,$(BINS))

$(OUT):
	mkdir -p $@

$(OUT)/%.bpf.o: %.bpf.c | $(OUT)
	$(if $(BPF_ARCH),,$(error BPF_ARCH is empty: set it, e.g. BPF_ARCH=aarch64))
	$(BPF_CLANG) $(bpf_all_cflags) -c $< -o $@

$(OUT)/%.skel.h: $(OUT)/%.bpf.o
	$(BPFTOOL) gen skeleton $< name $*_bpf > $@.tmp
	mv -f $@.tmp $@

$(OUT)/edge-%: edge-%.c | $(OUT)
	$(CC) $(WARNFLAGS) $(CPPFLAGS) $(CFLAGS) $(bin_cflags) $< -o $@ $(LDFLAGS) $(bin_libs)

$(addprefix $(OUT)/,$(LIBBPF_BINS)): private bin_cflags = $(LIBBPF_CFLAGS) -I$(OUT)
$(addprefix $(OUT)/,$(LIBBPF_BINS)): private bin_libs = $(LIBBPF_LIBS)

$(OUT)/observe.bpf.o: observe.h
$(OUT)/schedwait.bpf.o: schedwait.h
$(OUT)/edge-netguard-ctl: $(OUT)/netguard.skel.h
$(OUT)/edge-observe: observe.h $(OUT)/observe.skel.h
$(OUT)/edge-schedwait: schedwait.h $(OUT)/schedwait.skel.h

install: all
	$(INSTALL) -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(DOCDIR)
	$(INSTALL) -m 0755 $(addprefix $(OUT)/,$(BINS)) \
		$(addprefix $(SRCDIR)/scripts/,$(SCRIPTS)) $(DESTDIR)$(BINDIR)/
	$(INSTALL) -m 0644 $(addprefix $(SRCDIR)/docs/,$(DOCS)) $(DESTDIR)$(DOCDIR)/

# Removes only what this Makefile generates, so O= may name any directory.
clean:
	rm -f $(addprefix $(OUT)/,$(BINS) $(foreach o,$(BPF_OBJS),$(o).bpf.o $(o).skel.h $(o).skel.h.tmp))
	rm -rf $(OUT)/test-build-install.tmp
	rmdir $(OUT) 2>/dev/null || true

# Host checks: never runs the privileged demo or validator.
SHELL_FILES := $(addprefix $(SRCDIR)/scripts/,$(SCRIPTS)) $(wildcard $(SRCDIR)/tests/*.sh) \
	$(SRCDIR)/container/check.sh

lint:
	for f in $(SHELL_FILES); do bash -n $$f || exit 1; done
	@if command -v shellcheck >/dev/null; then \
		echo "shellcheck $(notdir $(SHELL_FILES))"; shellcheck $(SHELL_FILES); \
	else echo "lint: shellcheck not found, skipped"; fi

test: all
	OUT=$(OUT) TEST_RUNNER="$(TEST_RUNNER)" bash $(SRCDIR)/tests/cli-usage.sh
	MAKE="$(MAKE)" SRCDIR=$(SRCDIR) OUT=$(OUT) bash $(SRCDIR)/tests/build-install.sh

check: lint test

# The same checks with stock distribution packages (container/Containerfile):
# native, plus an AArch64 cross build on x86_64. Needs podman or docker.
CONTAINER ?= $(firstword $(notdir $(shell command -v podman docker 2>/dev/null)))
CONTAINER_IMAGE ?= edge-bpf-tools-check
CONTAINER_BASE ?= docker.io/library/ubuntu:26.04
CONTAINER_RUN_FLAGS ?=

container-image:
	$(if $(CONTAINER),,$(error no podman or docker found; set CONTAINER=))
	$(CONTAINER) build --build-arg BASE=$(CONTAINER_BASE) -t $(CONTAINER_IMAGE) \
		-f $(SRCDIR)/container/Containerfile $(SRCDIR)/container

container-check: container-image
	$(CONTAINER) run --rm $(CONTAINER_RUN_FLAGS) -v $(SRCDIR):/src:ro $(CONTAINER_IMAGE)
