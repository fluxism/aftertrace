import os
import shutil
import sqlite3
import subprocess
import threading
from pathlib import Path

import history
from diagnosis import diagnose
from PySide6.QtCore import QObject, QSettings, QUrl, Signal, Slot
from PySide6.QtGui import QGuiApplication


class Bridge(QObject):
    finished = Signal(str, str)
    error = Signal(str)

    def __init__(self):
        super().__init__()
        self.tray = None
        self.owned = None
        self.standalone = False
        self.config = QSettings("fluxism", "Aftertrace")

    def launch(self):
        self.standalone = True
        if self.owned and self.owned.poll() is None:
            return
        binary = Path(__file__).resolve().parents[1] / "target/release/aftertraced"
        self.owned = subprocess.Popen(
            [
                str(binary)
                if binary.is_file()
                else (shutil.which("aftertraced") or "aftertraced"),
                "--parent",
                str(os.getpid()),
            ]
        )

    @Slot()
    def shutdown(self):
        if self.owned and self.owned.poll() is None:
            self.owned.terminate()
            self.owned.wait(timeout=8)

    @Slot(result=bool)
    def trayAvailable(self):
        return bool(self.tray and self.tray.isVisible() and self.tray.isSystemTrayAvailable())

    @Slot(result=bool)
    def closeToTray(self):
        return self.config.value("closeToTray", False, type=bool)

    @Slot(bool)
    def setCloseToTray(self, enabled):
        self.config.setValue("closeToTray", enabled)
        self.config.sync()

    @Slot(str, result=str)
    def setting(self, key):
        if key == "directory":
            return str(history.directory())
        return self.config.value(key, "")

    @Slot(str, str, result=str)
    def save(self, key, url):
        p = QUrl(url).toLocalFile() if url else ""
        if key in ("model", "cli"):
            self.config.setValue(key, p)
        return p

    @Slot(str)
    def copy(self, text):
        QGuiApplication.clipboard().setText(text)

    @Slot(int, int, result="QVariantMap")
    def overview(self, selected, span):
        try:
            with history.connect() as db:
                last = history.latest(db).get("t", 0)
                end = last if not selected else min(last, selected + span // 2)
                return dict(
                    last=last,
                    end=end,
                    active=history.active(db, last),
                    series=history.timeline(db, end, span),
                    events=history.events(db),
                )
        except (OSError, sqlite3.Error, ValueError) as e:
            if (history.directory() / "history.sqlite").exists():
                self.error.emit(str(e))
            return dict(last=0, end=0, active=False, series=[], events=[])

    @Slot(int, bool, str, str, bool, result="QVariantMap")
    def inspect(self, t, exited, query, sort, desc):
        if not t:
            return {}
        try:
            with history.connect() as db:
                row = history.nearest(db, t)
                if not row or abs(row["t"] - t) > 5:
                    return {}
                t = row["t"]
                items = history.ghosts(db, t) if exited else history.processes(db, t)
                if not exited:
                    row["started"] = sum(p["state"] == "new" for p in items)
                    row["ended"] = sum(p["state"] == "exited" for p in items)
                    items = [p for p in items if p["state"] != "exited"]
                row["total"] = len(items)
                if query:
                    items = [
                        p
                        for p in items
                        if query.casefold() in p["name"].casefold()
                        or query in str(p["pid"])
                    ]

                def key(p):
                    if sort == "name":
                        return p["name"].casefold()
                    if sort == "io":
                        return (p["read"] or 0) + (p["write"] or 0)
                    return p.get(sort) or 0

                items.sort(key=key, reverse=desc)
                row["items"] = items
                return row
        except Exception as e:
            self.error.emit(f"Could not read snapshot · {e}")
            return {}

    @Slot(result="QVariantList")
    def revisions(self):
        try:
            with history.connect() as db:
                return history.updates(db)
        except (sqlite3.Error, ValueError, OSError) as e:
            self.error.emit(str(e))
            return []

    @Slot(str, str, int)
    def action(self, name, text="", t=0):
        model, cli = self.setting("model"), self.setting("cli")

        def run():
            try:
                if name == "ask":
                    result = diagnose(text, t, model, cli)
                elif name == "journal":
                    result = history.previous_boot()
                elif self.standalone and name in ("start", "stop"):
                    if name == "start":
                        self.launch()
                        result = "Waiting for recorder…"
                    elif self.owned and self.owned.poll() is None:
                        self.shutdown()
                        result = "Recording stopped."
                    else:
                        result = "Another recorder owns this history."
                elif name in ("start", "stop"):
                    done = subprocess.run(
                        ["systemctl", "--user", name, "aftertrace.service"],
                        capture_output=True,
                        timeout=15,
                        text=True,
                    )
                    result = (
                        done.stderr.strip()
                        if done.returncode
                        else (
                            "Recorder started. Waiting for the first sample…"
                            if name == "start"
                            else "Recording stopped."
                        )
                    )
                else:
                    return
            except Exception as e:
                result = str(e)
            self.finished.emit(name, result)

        threading.Thread(target=run, daemon=True).start()
