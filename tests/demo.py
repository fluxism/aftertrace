"""Build a synthetic replay for screenshots. Never open the user's history."""

import json
import math
import os
import random
import sqlite3
import subprocess
import tempfile
from pathlib import Path

try:
    from compression import zstd
except ImportError:
    import zstandard as zstd

with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    env = {
        **os.environ,
        "AFTERTRACE_DIR": tmp,
        "XDG_RUNTIME_DIR": tmp,
        "XDG_CONFIG_HOME": tmp,
        "PYTHONPATH": "app",
        "QT_QPA_PLATFORM": "offscreen",
        "QT_QUICK_BACKEND": "software",
        "QT_SCALE_FACTOR": "1",
        "QT_FONT_DPI": "96",
        "TZ": "UTC",
        "LC_ALL": "C.UTF-8",
        "AFTERTRACE_MODEL": "",
    }
    subprocess.run(
        ["target/release/aftertraced", "--samples", "0"], env=env, check=True
    )
    rand = random.Random(114)
    end = 1796653800
    with sqlite3.connect(base / "history.sqlite") as db:
        db.execute("delete from events")
        db.executemany(
            "insert into events values(?,?,?)",
            [
                (end - 600, "session", "Recording started"),
                (end - 824, "incident", "Recorder delayed by 740 ms"),
                (end - 1536, "gap", "Clock, sleep or recording gap (416 s)"),
                (end - 2892, "incident", "GPU at 98%"),
            ],
        )
        for i in range(151):
            t = end - 600 + 4 * i
            busy = math.exp(-(((i - 91) / 12) ** 2))
            cpu = min(100, 12 + rand.random() * 15 + busy * 83 + math.sin(i / 3) * 9)
            gpu = min(
                100,
                6
                + rand.random() * 7
                + busy * 50
                + math.exp(-(((i - 44) / 9) ** 2)) * 76,
            )
            vram = 32 + gpu * 0.4 + busy * 28
            ram = 37 + math.sin(i / 22) * 7 + busy * 50 + rand.random() * 2
            io = (
                rand.random() * 6
                + busy * rand.random() * 88
                + math.exp(-(((i - 47) / 7) ** 2)) * 22
            )
            db.execute(
                "insert into metrics values(?,?,?,?,?,?,?,?,?,?,?,?,?)",
                (
                    t,
                    cpu,
                    ram,
                    int(ram * 163),
                    gpu,
                    io * 0.3,
                    io * 0.7,
                    busy * 9,
                    busy * 56,
                    0,
                    vram,
                    round(vram / 100 * 2**33),
                    2**33,
                ),
            )
            procs = [
                dict(
                    name=name,
                    pid=2109 + k * 485,
                    cpu=cpu * 4 / (1 + k) ** 1.5,
                    rss=int(ram * 40960 / (k + 1)),
                    read=io * 0.2 / (k + 1),
                    write=io * 0.3 / (k + 1),
                    state="running",
                )
                for k, name in enumerate(
                    [
                        "blender",
                        "ffmpeg",
                        "kwin_wayland",
                        "firefox",
                        "pipewire",
                        "plasmashell",
                        "dolphin",
                        "konsole",
                        "kded6",
                        "kate",
                    ]
                )
            ]
            db.execute(
                "insert into snapshots values(?,?)",
                (t, zstd.compress(json.dumps(procs).encode())),
            )
            if i == 91:
                db.execute(
                    "insert into events values(?,'incident',?)",
                    (t, f"CPU at {cpu:.0f}% · I/O pressure at {busy * 56:.0f}%"),
                )
                db.execute("insert into frames values(?,148)", (t,))
                db.execute(
                    "insert into events values(?,'incident','KWin presentation delay · 148 ms')",
                    (t,),
                )
    subprocess.run(
        ["python", "tests/desktop.py", "--demo"],
        env={**env, "SHOTS": "docs"},
        check=True,
    )
