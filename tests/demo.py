"""Build a synthetic replay for screenshots. Never open the user's history."""

import json
import math
import os
import random
import sqlite3
import subprocess
import tempfile
from pathlib import Path

from compression import zstd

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
    }
    subprocess.run(
        ["target/release/aftertraced", "--samples", "0"], env=env, check=True
    )
    rand = random.Random(114)
    end = 1796653800
    with sqlite3.connect(base / "history.sqlite") as db:
        db.execute("delete from events")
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
            ram = 37 + math.sin(i / 22) * 7 + busy * 50 + rand.random() * 2
            io = (
                rand.random() * 6
                + busy * rand.random() * 88
                + math.exp(-(((i - 47) / 7) ** 2)) * 22
            )
            db.execute(
                "insert into metrics values(?,?,?,?,?,?,?,?,?,?)",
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
                db.execute("insert into events values(?,'incident','CPU at 99%')", (t,))
    subprocess.run(
        ["python", "tests/desktop.py", "--demo"],
        env={**env, "SHOTS": "docs"},
        check=True,
    )
