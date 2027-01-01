"""Render all views using the real Qt engine and a test recording."""

import os
import sys
from pathlib import Path

from bridge import Bridge
from PySide6.QtCore import QPoint, Qt, QUrl, qInstallMessageHandler
from PySide6.QtGui import QIcon
from PySide6.QtQuick import QQuickItem
from PySide6.QtWidgets import QApplication
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtTest import QSignalSpy, QTest

warnings = []


def capture(level, context, msg):
    if ".qml" in msg:
        warnings.append(msg)
    print(msg, file=sys.stderr)


qInstallMessageHandler(capture)
QQuickStyle.setStyle("Basic")
app = QApplication([])
QIcon.setFallbackThemeName("breeze")
if not QIcon.themeName():
    QIcon.setThemeName("breeze")
engine = QQmlApplicationEngine()
backend = Bridge()
engine.rootContext().setContextProperty("backend", backend)
engine.setInitialProperties(dict(overlay="--overlay" in sys.argv))
engine.load(QUrl.fromLocalFile(str(Path("app/Main.qml").absolute())))
w = engine.rootObjects()[0]
QTest.qWait(200)


def render(section):
    QTest.qWait(220)
    shot = w.grabWindow()
    assert not shot.isNull()
    if where := os.getenv("SHOTS"):
        assert shot.save(str(Path(where) / (section + ".png")))


if "--demo" in sys.argv:
    from diagnosis import diagnose

    w.seek(w.property("info")["last"] - 236)
    render("replay")
    # Supply a demo journal before navigating so we never query the host.
    w.setProperty("journal", "No matching messages visible for the previous boot.")
    w.navigate("incidents")
    render("incidents")
    w.navigate("diagnose")
    report = diagnose("What was slowing down my desktop?", w.property("selected"))
    assert "Evidence only" in report
    w.setProperty("diagnosis", report)
    render("diagnose")
elif "--overlay" in sys.argv:
    render("overlay")
else:
    for i, page in enumerate(
        ("timeline", "incidents", "updates", "diagnose", "settings")
    ):
        QTest.mouseClick(w, Qt.LeftButton, Qt.NoModifier, QPoint(90, 121 + 48 * i))
        assert w.property("section") == page
        render(page)
    if os.getenv("AFTERTRACE_DIR") and w.property("info")["last"]:
        w.seek(w.property("info")["last"] - 4)
        assert w.property("point")["items"]
        w.setProperty("exited", True)
        w.inspect()
        render("exits")
    from main import create_tray

    tray, menu = create_tray(w)
    actions = {a.text(): a for a in menu.actions()}
    w.showMinimized()
    actions["Settings"].trigger()
    QTest.qWait(100)
    assert w.property("section") == "settings"
    assert w.windowState() != Qt.WindowState.WindowMinimized
    from unittest.mock import Mock

    from PySide6.QtCore import QSettings, QTemporaryDir

    config = QTemporaryDir()
    backend.config = QSettings(config.filePath("test.ini"), QSettings.IniFormat)
    backend.tray = Mock()
    toggle = w.findChild(QQuickItem, "closeToTrayCheck")
    toggle.setProperty("checked", False)
    center = toggle.mapToScene(toggle.boundingRect().center()).toPoint()
    QTest.mouseClick(w, Qt.LeftButton, Qt.NoModifier, center)
    saved = QSettings(config.filePath("test.ini"), QSettings.IniFormat)
    assert saved.value("closeToTray", type=bool)
    assert not w.close() and not w.isVisible()
    actions["Open Aftertrace"].trigger()
    assert w.isVisible()
    QTest.mouseClick(w, Qt.LeftButton, Qt.NoModifier, center)
    assert not saved.value("closeToTray", type=bool)
    assert w.close()
    w.show()
    QTest.qWait(100)
    QTest.mouseClick(w, Qt.LeftButton, Qt.NoModifier, center)
    assert backend.closeToTray()
    backend.tray.isSystemTrayAvailable.return_value = False
    assert w.close()
    w.show()
    QTest.qWait(100)
    backend.tray.isSystemTrayAvailable.return_value = True
    quit_requests = QSignalSpy(engine.quit)
    assert w.findChild(QQuickItem, "settingsExitButton") is None
    button = w.findChild(QQuickItem, "exitButton")
    assert button and button.isVisible()
    center = button.mapToScene(button.boundingRect().center()).toPoint()
    QTest.mouseClick(w, Qt.LeftButton, Qt.NoModifier, center)
    assert quit_requests.count() == 1 and w.property("exiting")
    w.setProperty("exiting", False)
    actions["Exit"].trigger()
    assert quit_requests.count() == 2 and w.property("exiting")
assert not warnings, warnings[:4]
