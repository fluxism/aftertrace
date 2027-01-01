"""Read-only queries for the timeline, postmortems and update comparisons."""

import json
import os
import re
import sqlite3
import subprocess
import time
from contextlib import contextmanager
from datetime import datetime
from functools import lru_cache
from pathlib import Path

try:
    from compression import zstd
except ImportError:  # Python < 3.14 (including Debian 13)
    import zstandard as zstd


def directory():
    base = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state")
    return Path(os.getenv("AFTERTRACE_DIR", base / "aftertrace"))


@contextmanager
def connect():
    path = directory() / "history.sqlite"
    db = sqlite3.connect(path.absolute().as_uri() + "?mode=ro", uri=True, timeout=1)
    db.row_factory = sqlite3.Row
    try:
        if db.execute("PRAGMA user_version").fetchone()[0] not in (1, 2):
            raise ValueError("Unknown recording format. Check the recorder version.")
        yield db
    finally:
        db.close()


def active(db, t):
    return (
        abs(time.time() - t) < 12
        and db.execute("SELECT 1 FROM state WHERE k='active'").fetchone() is not None
    )


def latest(db):
    row = db.execute("SELECT * FROM metrics ORDER BY t DESC LIMIT 1").fetchone()
    return dict(row) if row else {}


def nearest(db, t):
    # Two index seeks avoid sorting an entire day on every cursor move.
    rows = [
        db.execute(
            f"SELECT * FROM metrics WHERE t {op} ? ORDER BY t {order} LIMIT 1", (t,)
        ).fetchone()
        for op, order in [("<=", "DESC"), (">=", "ASC")]
    ]
    row = dict(min(filter(None, rows), key=lambda r: abs(r["t"] - t), default={}))
    if row:
        frame = db.execute("SELECT ms FROM frames WHERE t=?", (row["t"],)).fetchone()
        row["frame"] = frame[0] if frame else None
    return row


def processes(db, t):
    row = db.execute("SELECT data FROM snapshots WHERE t=?", (t,)).fetchone()
    return json.loads(zstd.decompress(row[0])) if row else []


def timeline(db, end, seconds):
    step = max(1, seconds // 750)
    # Older recordings have no VRAM counters until the recorder upgrades them.
    vram = "max(vram)" if db.execute("PRAGMA user_version").fetchone()[0] >= 2 else "NULL"
    # Preserve spikes even when a pixel spans multiple samples.
    return [
        dict(r)
        for r in db.execute(
            f"""
      SELECT max(t) t,max(cpu) cpu,max(gpu) gpu,{vram} vram,max(ram) ram,max(rd+wr) io,
             max(mempsi) mempsi,max(iopsi) iopsi
        FROM metrics WHERE t BETWEEN ? AND ? GROUP BY t/? ORDER BY t""",
            (end - seconds, end, step),
        )
    ]


def events(db):
    return [
        dict(r) for r in db.execute("SELECT * FROM events ORDER BY t DESC LIMIT 500")
    ]


def ghosts(db, t):
    return [
        dict(r)
        for r in db.execute(
            """SELECT t,pid,name,rss,'exited' state,0 cpu,NULL read,NULL write
        FROM exits WHERE t BETWEEN ? AND ? ORDER BY t DESC LIMIT 2000""",
            (t - 600, t),
        )
    ]


@lru_cache(maxsize=1)
def pacman(path, modified):
    groups = []
    batch = None
    with open(path, errors="replace") as source:
        for line in source:
            if "[ALPM] transaction started" in line:
                batch = None
            m = re.match(
                r"\[(.*?)\] \[ALPM\] (?:upgraded|downgraded) (\S+) \((.+)\)", line
            )
            if not m:
                continue
            try:
                t = int(datetime.fromisoformat(m[1]).timestamp())
            except ValueError:
                continue
            if batch is None or t - batch["t"] > 900:
                batch = dict(t=t, packages=[])
                groups.append(batch)
            batch["packages"].append(f"{m[2]}  {m[3]}")
    return groups


def compare(db, t):
    def side(lo, hi):
        return db.execute(
            """
        SELECT sum(n) n, sum(cpu)/sum(n) cpu, sum(ram)/sum(n) ram,
               sum(mempsi)/sum(n) mempsi, sum(iopsi)/sum(n) iopsi, sum(io)/sum(n) io
        FROM minutes WHERE t>=? AND t<?""",
            (lo, hi),
        ).fetchone()

    t = t // 60 * 60
    a, b = side(t - 21600, t), side(t + 60, t + 21660)
    if min(a["n"] or 0, b["n"] or 0) < 150:
        return False, "Need 10 recorded minutes on both sides within six hours."
    lines, flagged = [], False
    for field, name, threshold in [
        ("cpu", "CPU", 10),
        ("ram", "RAM", 8),
        ("mempsi", "Memory stalls", 4),
        ("iopsi", "I/O stalls", 10),
        ("io", "Disk", None),
    ]:
        if a[field] is None or b[field] is None:
            continue
        alert = threshold is not None and b[field] - a[field] >= threshold
        flagged |= alert
        unit = "%" if threshold else " MiB/s"
        lines.append(
            f"{name}   {a[field]:.1f} → {b[field]:.1f}{unit}"
            + ("   ↑" if alert else "")
        )
    return flagged, "     ".join(lines)


def updates(db, path=Path("/var/log/pacman.log")):
    revisions = []
    try:
        for item in pacman(path, path.stat().st_mtime_ns)[-50:]:
            names = item["packages"]
            title = names[0].split()[0] + (
                f" + {len(names) - 1} packages" if len(names) > 1 else ""
            )
            revisions.append(
                dict(t=item["t"], title=title, details="\n".join(names), kind="Pacman")
            )
    except OSError:
        revisions.append(
            dict(t=0, title="Pacman log unavailable", details=str(path), kind="Pacman")
        )
    kernels = db.execute("SELECT t,title FROM events WHERE kind='kernel' ORDER BY t")
    previous = None
    for t, kernel in kernels:
        if previous and previous != kernel:
            revisions.append(
                dict(
                    t=t,
                    title=f"{previous} → {kernel}",
                    kind="Kernel",
                    details="First recording on the new kernel",
                )
            )
        previous = kernel
    for rev in revisions:
        rev["flagged"], rev["comparison"] = compare(db, rev["t"])
    return sorted(revisions, key=lambda r: -r["t"])


@lru_cache(maxsize=1)
def previous_boot():
    """Journal access is optional. Never retain journal lines in the recording."""
    try:
        result = subprocess.run(
            [
                "journalctl",
                "-b",
                "-1",
                "-k",
                "--no-pager",
                "-q",
                "-g",
                "PM: (suspend|hibernation)|amdgpu.*(error|timeout|failed|reset)|Out of memory|watchdog:.*lockup|kernel panic",
                "-n",
                "16",
                "-o",
                "short-iso",
            ],
            capture_output=True,
            timeout=4,
            errors="replace",
        )
        return (
            result.stdout.strip()
            or "No matching messages visible for the previous boot."
        )
    except (OSError, subprocess.TimeoutExpired):
        return "Previous boot journal unavailable."


def resolve_time(question, selected, now=None):
    now = int(time.time()) if now is None else now
    ago = re.search(
        r"\b(\d+)\s*(seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h)\s+ago\b",
        question,
        re.IGNORECASE,
    )
    if ago:
        return now - int(ago[1]) * dict(s=1, m=60, h=3600)[ago[2][0].lower()]
    return selected


def evidence(db, t):
    row = nearest(db, t)
    if not row or abs(row["t"] - t) > 5:
        return None
    t = row["t"]
    procs = [p for p in processes(db, t) if p["state"] != "exited"]

    def leader(key, scale, unit):
        if not procs:
            return "snapshot expired"
        p = max(procs, key=lambda p: p[key] or 0)
        if not p[key]:
            return "no measured activity"
        return f"{p['name']} (PID {p['pid']}) · {p[key] / scale:.1f} {unit}"

    def percent(v):
        return "unavailable" if v is None else f"{v:.1f}%"

    vram = percent(row.get("vram"))
    if row.get("vram_total"):
        vram += f" ({row['vram_used'] / 2**20:.0f} / {row['vram_total'] / 2**20:.0f} MiB)"

    around = db.execute(
        """SELECT max(cpu),max(rd+wr),max(mempsi),max(iopsi),max(lag),count(*)
        FROM metrics WHERE t BETWEEN ? AND ?""",
        (t - 60, t + 60),
    ).fetchone()
    notes = [
        r[0]
        for r in db.execute(
            "SELECT title FROM events WHERE t BETWEEN ? AND ? ORDER BY t LIMIT 8",
            (t - 60, t + 60),
        )
    ]
    return "\n".join(
        [
            datetime.fromtimestamp(t).strftime("%d %b %Y  ·  %H:%M:%S"),
            f"CPU {percent(row['cpu'])}   GPU {percent(row['gpu'])}   RAM {percent(row['ram'])}",
            f"GPU VRAM   {vram}",
            *(
                [f"KWin presentation delay   {row['frame']} ms"]
                if row.get("frame") is not None
                else []
            ),
            f"Top CPU   {leader('cpu', 1, '% of a core')}",
            f"Top RSS   {leader('rss', 1024, 'MiB')}",
            f"Top writer   {leader('write', 1, 'MiB/s')}",
            f"Within ±60 s ({around[5]} samples)   CPU peak {percent(around[0])} · disk peak {around[1]:.1f} MiB/s",
            f"Peak stalls   memory {percent(around[2])} · I/O {percent(around[3])} · recorder delay {around[4]} ms",
            *notes,
        ]
    )
