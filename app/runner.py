#!/usr/bin/python3
"""DBus-activated KRunner provider and Plasma widget service."""

import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

import history

SERVICE = "io.github.fluxism.Aftertrace"
RUNNER = "org.kde.krunner1"
PAGES = {
    "overlay": "Show replay overlay",
    "timeline": "Open timeline",
    "incidents": "Review incidents",
    "updates": "Compare updates",
    "diagnose": "Diagnose a slowdown",
    "settings": "Configure recording",
}
ICON = "io.github.fluxism.aftertrace"


def rewind(item):
    match = re.fullmatch(r"([1-9][0-9]{0,3})\s*(m|h)", item)
    if match:
        seconds = int(match[1]) * (3600 if match[2] == "h" else 60)
        if seconds <= 86400:
            return seconds
    return 0


def matches(query):
    parts = query.strip().lower().split(maxsplit=1)
    if not parts or parts[0] not in ("trace", "aftertrace"):
        return []
    term = parts[1] if len(parts) == 2 else ""
    if rewind(term):
        return [(term, "Rewind " + term)]
    return [(key, title) for key, title in PAGES.items() if key.startswith(term)]


class Service(dbus.service.Object):
    token = ""
    child = None

    @dbus.service.method(RUNNER, in_signature="s", out_signature="a(sssida{sv})")
    def Match(self, query):
        return [
            (key, "Aftertrace · " + title, ICON, 100, 1.0 - 0.05 * i, {})
            for i, (key, title) in enumerate(matches(query))
        ]

    @dbus.service.method(RUNNER, out_signature="a(sss)")
    def Actions(self):
        return []

    @dbus.service.method(RUNNER, out_signature="a{sv}")
    def Config(self):
        return {}

    @dbus.service.method(RUNNER)
    def Teardown(self):
        self.token = ""

    @dbus.service.method(RUNNER, in_signature="s")
    def SetActivationToken(self, token):
        self.token = str(token)

    @dbus.service.method(RUNNER, in_signature="ss")
    def Run(self, item, action):
        self.Open(item)

    @dbus.service.method(SERVICE, in_signature="s")
    def Open(self, item):
        if item == "overlay":
            args = ["--overlay"]
        elif item in PAGES:
            args = ["--page", str(item)]
        elif secs := rewind(item):
            args = ["--at", str(int(time.time()) - secs)]
        else:
            return
        env = os.environ.copy()
        if self.token:
            env["XDG_ACTIVATION_TOKEN"] = self.token
            self.token = ""
        subprocess.Popen(
            [str(Path(__file__).resolve().with_name("main.py")), *args],
            env=env,
            start_new_session=True,
        )

    @dbus.service.method(SERVICE, out_signature="s")
    def Status(self):
        try:
            with history.connect() as db:
                row = history.latest(db)
                row["active"] = abs(time.time() - row.get("t", 0)) < 12
                return json.dumps(row)
        except (sqlite3.Error, OSError, ValueError):
            return '{"active":false}'


if __name__ == "__main__":
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = dbus.service.BusName(SERVICE, bus=bus, do_not_queue=True)
    service = Service(name, "/runner")
    GLib.MainLoop().run()
