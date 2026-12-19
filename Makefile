PREFIX ?= /usr/local
BINDIR = $(PREFIX)/bin
DATADIR = $(PREFIX)/share
LIBDIR = $(PREFIX)/lib/aftertrace
SYSTEMD_DIR ?= $(PREFIX)/lib/systemd/user
CARGO_FLAGS ?= --locked
.PHONY: all recorder sensor test
all: recorder sensor

recorder:
	cargo build --release $(CARGO_FLAGS)

sensor: target/release/aftertrace-exits

build/exits.skel.h: sensors/exits.bpf.c
	mkdir -p build
	clang -g -O2 -target bpf -c $< -o build/exits.bpf.o
	bpftool gen skeleton build/exits.bpf.o > $@.tmp
	mv $@.tmp $@

target/release/aftertrace-exits: sensors/reader.c build/exits.skel.h
	mkdir -p target/release
	$(CC) -O2 $(CFLAGS) -Ibuild $< -lbpf $(LDFLAGS) -o $@
