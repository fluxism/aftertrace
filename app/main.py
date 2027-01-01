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


def restore_window(window):
    from PySide6.QtCore import Qt

    window.refresh()
    if window.windowState() == Qt.WindowState.WindowMinimized:
        window.showNormal()
    else:
        window.show()
    window.raise_()
    window.requestActivate()


def create_tray(window):
    from PySide6.QtWidgets import QMenu, QSystemTrayIcon

    tray = QSystemTrayIcon(window.icon(), window)
    tray.setToolTip("Aftertrace")
    menu = QMenu()

    def restore():
        restore_window(window)

    def settings():
        window.navigate("settings")
        restore()

    def activate(reason):
        if reason == QSystemTrayIcon.ActivationReason.Trigger:
            restore()

    menu.addAction("Open Aftertrace", restore)
    menu.addAction("Settings", settings)
    menu.addSeparator()
    menu.addAction("Exit", window.exitApp)
    tray.setContextMenu(menu)
    tray.activated.connect(activate)
    # The tray icon does not own the menu.
    return tray, menu


def register_viewer(app, args):
    """Route launcher requests to the existing viewer, including when hidden."""
    from PySide6.QtCore import ClassInfo, QObject, Slot
    from PySide6.QtDBus import QDBusConnection, QDBusMessage

    name = "io.github.fluxism.Aftertrace.Viewer"
    bus = QDBusConnection.sessionBus()
    if not bus.isConnected():
        return True
    if not bus.registerService(name):
        request = QDBusMessage.createMethodCall(name, "/Viewer", name, "Open")
        request.setArguments([args.page, args.at])
        reply = bus.call(request, timeout=3000)
        return reply.type() != QDBusMessage.MessageType.ReplyMessage

    @ClassInfo(**{"D-Bus Interface": name})
    class Viewer(QObject):
        @Slot(str, int)
        def Open(self, page, timestamp):
            window = self.parent().viewer
            if page not in ("timeline", "incidents", "updates", "diagnose", "settings"):
                return
            if timestamp:
                window.seek(timestamp)
            window.navigate(page)
            restore_window(window)

    app.endpoint = Viewer(app)
    bus.registerObject(
        "/Viewer", app.endpoint, QDBusConnection.RegisterOption.ExportAllSlots
    )
    return True


def gui(args):
    from bridge import Bridge
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QIcon
    from PySide6.QtWidgets import QApplication, QSystemTrayIcon
    from PySide6.QtQml import QQmlApplicationEngine
    from PySide6.QtQuickControls2 import QQuickStyle

    QQuickStyle.setStyle("Basic")
    app = QApplication([sys.argv[0]])
    QIcon.setFallbackThemeName("breeze")
    if not QIcon.themeName():
        QIcon.setThemeName("breeze")
    app.lastWindowClosed.connect(app.quit)
    app.setApplicationName("Aftertrace")
    app.setOrganizationName("fluxism")
    app.setDesktopFileName("io.github.fluxism.aftertrace")
    if not args.overlay and not args.standalone and not register_viewer(app, args):
        return 0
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
    window = engine.rootObjects()[0]
    app.viewer = window
    if QSystemTrayIcon.isSystemTrayAvailable():
        tray, menu = create_tray(window)
        bridge.tray = tray

        def update_tray():
            tray.setVisible(not window.property("overlay"))

        window.overlayChanged.connect(update_tray)
        app.aboutToQuit.connect(tray.hide)
        update_tray()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
