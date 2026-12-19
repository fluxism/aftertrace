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
	clang -g -fdebug-prefix-map=$(CURDIR)=. -O2 -target bpf -c $< -o build/exits.bpf.o
	bpftool gen skeleton build/exits.bpf.o > $@.tmp
	mv $@.tmp $@

target/release/aftertrace-exits: sensors/reader.c build/exits.skel.h
	mkdir -p target/release
	$(CC) -O2 $(CFLAGS) -Ibuild $< -lbpf $(LDFLAGS) -o $@

PLUGIN_DIR ?= $(PREFIX)/lib/qt6/plugins/kwin/plugins
ID = io.github.fluxism.aftertrace
.PHONY: frames install install-frames check

frames:
	cmake -S desktop/frames -B build/frames -G Ninja -DCMAKE_BUILD_TYPE=Release $(CMAKE_FLAGS)
	cmake --build build/frames

install-frames: frames
	install -Dm755 build/frames/aftertraceframes.so $(DESTDIR)$(PLUGIN_DIR)/aftertraceframes.so

install: all
	install -d $(DESTDIR)$(LIBDIR) $(DESTDIR)$(BINDIR) $(DESTDIR)$(DATADIR)/applications \
	  $(DESTDIR)$(DATADIR)/dbus-1/services $(DESTDIR)$(SYSTEMD_DIR)
	install -m755 target/release/aftertraced target/release/aftertrace-exits $(DESTDIR)$(BINDIR)
	install -m644 app/*.qml app/*.py app/aftertrace.svg $(DESTDIR)$(LIBDIR)
	chmod 755 $(DESTDIR)$(LIBDIR)/main.py $(DESTDIR)$(LIBDIR)/runner.py
	ln -sfn ../lib/aftertrace/main.py $(DESTDIR)$(BINDIR)/aftertrace
	install -Dm644 app/aftertrace.svg $(DESTDIR)$(DATADIR)/icons/hicolor/scalable/apps/$(ID).svg
	sed 's|@BINDIR@|$(BINDIR)|g' desktop/$(ID).desktop.in > $(DESTDIR)$(DATADIR)/applications/$(ID).desktop
	sed 's|@BINDIR@|$(BINDIR)|g' desktop/aftertrace.service.in > $(DESTDIR)$(SYSTEMD_DIR)/aftertrace.service
	sed 's|@LIBDIR@|$(LIBDIR)|g' desktop/io.github.fluxism.Aftertrace.service.in > $(DESTDIR)$(DATADIR)/dbus-1/services/io.github.fluxism.Aftertrace.service
	install -Dm644 desktop/aftertrace-runner.desktop $(DESTDIR)$(DATADIR)/krunner/dbusplugins/aftertrace-runner.desktop
	install -Dm644 desktop/widget/metadata.json $(DESTDIR)$(DATADIR)/plasma/plasmoids/$(ID)/metadata.json
	install -Dm644 desktop/widget/contents/ui/main.qml $(DESTDIR)$(DATADIR)/plasma/plasmoids/$(ID)/contents/ui/main.qml
	install -Dm644 desktop/kwin/metadata.json $(DESTDIR)$(DATADIR)/kwin/scripts/aftertrace/metadata.json
	install -Dm644 desktop/kwin/contents/code/main.js $(DESTDIR)$(DATADIR)/kwin/scripts/aftertrace/contents/code/main.js

test: all
	cargo test --release $(CARGO_FLAGS)
	PYTHONPATH=app python -m unittest discover -s tests -v
	bash tests/integration.sh

check: test
	cargo fmt --check
	cargo clippy --release --all-targets -- -D warnings
