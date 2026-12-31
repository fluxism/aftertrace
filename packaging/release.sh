#!/usr/bin/env bash
# Build native Linux packages from a clean checkout in the release container.
set -euo pipefail
cd "$(dirname "$0")/.."
export VERSION=${1#v}
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || {
    echo 'Use a release tag like v1.2.3 or v1.2.3-rc.1' >&2
    exit 1
}
machine=$(uname -m)
case "$machine" in
    x86_64) export ARCH=amd64 ;;
    aarch64) export ARCH=arm64 ;;
    *) echo "Unsupported host: $machine" >&2; exit 1 ;;
esac

# clang -target bpf needs the host's architecture-specific Linux headers.
export C_INCLUDE_PATH
C_INCLUDE_PATH="/usr/include/$(gcc -print-multiarch)"
cargo test --locked --release
PYTHONPATH=app python3 -m unittest discover -s tests
mkdir -p build dist
work=$(mktemp -d "$PWD/build/packages.XXXXXXXX")
STAGE="$work/root"
make install PREFIX=/usr DESTDIR="$STAGE"
install -Dm644 LICENSE "$STAGE/usr/share/licenses/aftertrace/LICENSE"
strip --strip-unneeded "$STAGE/usr/bin/aftertraced" "$STAGE/usr/bin/aftertrace-exits"

out="$work/out"
mkdir "$out"
for format in deb rpm archlinux; do
    (cd "$work" && nfpm package -f "$OLDPWD/packaging/nfpm.yaml" -p "$format" -t "$out/")
done
tar --owner=0 --group=0 --numeric-owner -C "$STAGE" -czf "$out/aftertrace-$VERSION-linux-$ARCH.tar.gz" usr

# Check the package metadata and compare each extracted payload with the install tree.
[[ $(dpkg-deb -f "$out"/*.deb Architecture) == "$ARCH" ]]
[[ $(rpm -qp --qf '%{ARCH}' "$out"/*.rpm) == "$machine" ]]
bsdtar -xOf "$out"/*.pkg.tar.zst .PKGINFO | grep -Fx "arch = $machine"
for package in "$out"/*; do
    root=$(mktemp -d "$work/check.XXXXXXXX")
    case "$package" in
        *.deb) dpkg-deb -x "$package" "$root" ;;
        *) bsdtar -xf "$package" -C "$root" ;;
    esac
    diff -r --no-dereference "$STAGE/usr" "$root/usr"
    for file in aftertrace aftertraced aftertrace-exits; do
        test -x "$root/usr/bin/$file"
    done
done

# Exercise the native recorder and the viewer's Python snapshot decoder together.
export AFTERTRACE_DIR="$work/history" XDG_RUNTIME_DIR="$work"
"$root/usr/bin/aftertraced" --samples 1
"$root/usr/bin/aftertrace" --status
PYTHONPATH="$root/usr/lib/aftertrace" python3 - <<'PY'
import history
with history.connect() as db:
    assert history.processes(db, history.latest(db)["t"])
PY
mv "$out"/* dist/
