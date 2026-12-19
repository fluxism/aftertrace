#!/usr/bin/python3
"""Aftertrace application and machine-readable status interface."""

import argparse
import json
import sqlite3
import sys
import time
from pathlib import Path

import history
from diagnosis import diagnose


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--status", action="store_true")
    parser.add_argument("--events", action="store_true")
    parser.add_argument("--ask", metavar="QUESTION")
    parser.add_argument(
        "--standalone", action="store_true", help="Record while this window is open"
    )
    parser.add_argument("--overlay", action="store_true")
    parser.add_argument(
        "--page",
        choices=["timeline", "incidents", "updates", "diagnose", "settings"],
        default="timeline",
    )
    parser.add_argument("--at", type=int, default=0, help="Select a Unix timestamp")
    args = parser.parse_args()
    if args.status or args.events or args.ask:
        try:
            if args.ask:
                from PySide6.QtCore import QSettings

                config = QSettings("fluxism", "Aftertrace")
                print(
                    diagnose(
                        args.ask,
                        args.at or int(time.time()),
                        config.value("model", ""),
                        config.value("cli", ""),
                    )
                )
                return 0
            with history.connect() as db:
                data = history.latest(db)
                if args.events:
                    data = history.events(db)
                else:
                    data["active"] = history.active(db, data.get("t", 0))
                print(json.dumps(data))
                return 0
        except (ValueError, sqlite3.Error, OSError) as e:
            print(json.dumps(dict(active=False, error=str(e))))
            return 1
    return gui(args)


def gui(args):
    from bridge import Bridge
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QGuiApplication, QIcon
    from PySide6.QtQml import QQmlApplicationEngine
    from PySide6.QtQuickControls2 import QQuickStyle

    QQuickStyle.setStyle("Basic")
    app = QGuiApplication([sys.argv[0]])
    QIcon.setFallbackThemeName("breeze")
    if not QIcon.themeName():
        QIcon.setThemeName("breeze")
    app.setApplicationName("Aftertrace")
    app.setOrganizationName("fluxism")
    app.setDesktopFileName("io.github.fluxism.aftertrace")
    root = Path(__file__).resolve().parent
    app.setWindowIcon(QIcon(str(root / "aftertrace.svg")))
    engine = QQmlApplicationEngine()
    bridge = Bridge()
    if args.standalone:
        bridge.launch()
        app.aboutToQuit.connect(bridge.shutdown)
    engine.rootContext().setContextProperty("backend", bridge)
    engine.setInitialProperties(
        dict(overlay=args.overlay, section=args.page, selected=args.at)
    )
    engine.load(QUrl.fromLocalFile(str(root / "Main.qml")))
    if not engine.rootObjects():
        bridge.shutdown()
        return 1
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
