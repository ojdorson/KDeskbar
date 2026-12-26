#!/usr/bin/python3 -I
"""Collect the progress apps report through the Unity LauncherEntry D-Bus API
(Firefox downloads, Discover, Dolphin's copies and others) into
$XDG_RUNTIME_DIR/kdeskbar/progress.json, for the Tab Rail to show on its tabs.
{"firefox.desktop": {"progress": 0.42, "visible": true, "t": 1735000000.0}, ...}
Entries that stop updating for 10 minutes are dropped."""
import json, os, time
from gi.repository import Gio, GLib

OUT_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()), "kdeskbar")
OUT = os.path.join(OUT_DIR, "progress.json")
state = {}

def write():
    now = time.time()
    for k in [k for k, v in state.items() if now - v["t"] > 600 or not v["visible"]]:
        del state[k]
    tmp = OUT + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, OUT)

def on_update(conn, sender, path, iface, member, params):
    uri, props = params.unpack()
    app = uri.split("://", 1)[-1]
    entry = state.get(app, {"progress": 0.0, "visible": False})
    if "progress" in props:
        entry["progress"] = max(0.0, min(1.0, float(props["progress"])))
    if "progress-visible" in props:
        entry["visible"] = bool(props["progress-visible"])
    entry["t"] = time.time()
    state[app] = entry
    write()

os.makedirs(OUT_DIR, exist_ok=True)
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.signal_subscribe(None, "com.canonical.Unity.LauncherEntry", "Update", None, None,
                     Gio.DBusSignalFlags.NONE, on_update)
write()
GLib.timeout_add_seconds(60, lambda: (write(), True)[1])
GLib.MainLoop().run()
