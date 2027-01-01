#!/usr/bin/env bash
set -euo pipefail
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
export XDG_RUNTIME_DIR="$temp" AFTERTRACE_DIR="$temp/data" PYTHONPATH=app
export XDG_CONFIG_HOME="$temp/config" QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
export QT_SCALE_FACTOR=1 QT_FONT_DPI=96
target/release/aftertraced --samples 2 &
rec=$!
sleep 1
# Refuse a second writer without modifying the first recording.
if target/release/aftertraced --samples 0 2>/dev/null; then exit 1; fi
python - <<'PY'
import os, socket
s=socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM)
s.sendto(b"141",os.environ["XDG_RUNTIME_DIR"]+"/aftertrace-frames")
PY
wait "$rec"
python - <<'PY'
import history
with history.connect() as db:
    assert db.execute("pragma integrity_check").fetchone()[0]=="ok"
    assert db.execute("select count(*) from metrics").fetchone()[0]==2
    assert db.execute("select ms from frames").fetchone()[0]==141
    assert any("141 ms" in r["title"] for r in history.events(db))
    assert history.processes(db,history.latest(db)["t"])
PY
python tests/desktop.py
python tests/desktop.py --overlay
dbus-run-session -- bash -euc '
    app/runner.py &
    pid=$!
    trap "kill $pid" EXIT
    sleep 0.5
    python - <<"PY"
import dbus,json
bus=dbus.SessionBus()
obj=bus.get_object("io.github.fluxism.Aftertrace","/runner")
api=dbus.Interface(obj,"org.kde.krunner1")
assert api.Match("trace 10m")[0][0]=="10m"
assert api.Match("trace incidents")[0][0]=="incidents"
assert not api.Match("trace 200h")
assert not api.Match("unrelated")
assert json.loads(dbus.Interface(obj,"io.github.fluxism.Aftertrace").Status())["t"]>0
PY
'
# Crash a disposable test writer, then verify that the last committed sample was pinned.
target/release/aftertraced &
rec=$!
sleep 1
kill -KILL "$rec"
wait "$rec" 2>/dev/null || true
target/release/aftertraced --samples 0
python - <<'PY'
import history
with history.connect() as db:
    assert any("interrupted" in r["title"] for r in history.events(db))
    assert db.execute("pragma integrity_check").fetchone()[0]=="ok"
PY

# Preserve older recordings without fabricating VRAM values.
export AFTERTRACE_DIR="$temp/legacy"
mkdir "$AFTERTRACE_DIR"
python - <<'PY'
import history, sqlite3
with sqlite3.connect(history.directory() / "history.sqlite") as db:
    db.executescript("""
    PRAGMA user_version=1;
    CREATE TABLE metrics(t INTEGER PRIMARY KEY,cpu,ram,used,gpu,rd,wr,mempsi,iopsi,lag);
    INSERT INTO metrics VALUES(100,94,55,500,12,10,20,0,2,0);
    CREATE TABLE minutes(t INTEGER PRIMARY KEY,n,cpu,ram,io,mempsi,iopsi);
    INSERT INTO minutes VALUES(60,1,94,55,30,0,2);
    """)
with history.connect() as db:
    assert history.timeline(db,100,60)[0]["vram"] is None
PY
target/release/aftertraced --samples 0
python - <<'PY'
import history
with history.connect() as db:
    assert tuple(db.execute("SELECT gpu,vram,vram_used,vram_total FROM metrics").fetchone()) == (12,None,None,None)
    assert tuple(db.execute("SELECT cpu,vram_peak FROM minutes").fetchone()) == (94,None)
PY
