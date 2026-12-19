#!/usr/bin/env bash
# Exercise Plasma on a separate bus, display and profile. Never inject a shortcut
# into a running desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'sleep 1; rm -rf --one-file-system -- "$work"' EXIT
make install install-frames PREFIX="$work/prefix"
export XDG_RUNTIME_DIR="$work" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/share"
export XDG_CACHE_HOME="$work/cache" HOME="$work" AFTERTRACE_DIR="$work/history"
export XDG_DATA_DIRS="$work/prefix/share:/usr/local/share:/usr/share"
export QT_PLUGIN_PATH="$work/prefix/lib/qt6/plugins" QT_FORCE_STDERR_LOGGING=1
export PATH="$work/prefix/bin:$PATH"
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
ulimit -c 0
export WAYLAND_DISPLAY=replay-test QT_QPA_PLATFORM=wayland
timeout 40 dbus-run-session -- bash -euo pipefail <<'INNER'
cd "$HOME"
unset WAYLAND_DISPLAY QT_QPA_PLATFORM
mkdir -p "$XDG_CONFIG_HOME"
printf '[Plugins]\naftertraceEnabled=true\n' >"$XDG_CONFIG_HOME/kwinrc"
kwin_wayland --virtual --socket replay-test --width 1400 --height 900 >kwin.log 2>&1 &
wm=$!
trap 'kill "$wm" 2>/dev/null || true' EXIT
for i in {1..50}; do
    if qdbus6 org.kde.KWin /Plugins org.kde.KWin.Plugins.AvailablePlugins 2>/dev/null | grep -q aftertraceframes; then break; fi
    sleep .2
done
qdbus6 org.kde.KWin /Plugins org.kde.KWin.Plugins.LoadPlugin aftertraceframes | grep -x true
for i in {1..50}; do
    if qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames 2>/dev/null |grep -q AftertraceReplay; then break; fi
    sleep .2
done
tail -8 kwin.log
qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.shortcutNames |grep AftertraceReplay
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded aftertrace |grep -x true
export WAYLAND_DISPLAY=replay-test QT_QPA_PLATFORM=wayland
dbus-update-activation-environment WAYLAND_DISPLAY QT_QPA_PLATFORM
aftertraced --samples 3 &
rec=$!
stdbuf -oL dbus-monitor --session "interface='io.github.fluxism.Aftertrace'" >monitor.log &
mon=$!
timeout 11 plasmawindowed io.github.fluxism.aftertrace >widget.log 2>&1 &
widget=$!
sleep 5
qdbus6 io.github.fluxism.Aftertrace /runner org.kde.krunner1.Run 1m ""
qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut AftertraceReplay
wait "$rec"
tail -5 kwin.log
kill "$mon" || true
grep 'member=Open' monitor.log
grep 'member=Status' monitor.log
if grep -E "ReferenceError|TypeError|.qml:.*Error" widget.log; then exit 1; fi
test "$(sqlite3 "$AFTERTRACE_DIR/history.sqlite" 'select count(*) from frames')" -gt 0
sqlite3 "$AFTERTRACE_DIR/history.sqlite" 'select t,ms from frames'
INNER
