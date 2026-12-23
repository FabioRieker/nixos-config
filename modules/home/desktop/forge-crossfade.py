"""forge-crossfade: one smooth fade when the desktop changes colour.

Started by forge-crossfade (the shell side) with a picture of each screen
taken a moment before. It covers every screen with that picture, so the bar,
the dock, the popovers and the window borders can all change colour
underneath at their own pace; on SIGUSR1 (or after HOLD_MAX seconds at the
latest) the picture fades out and the new colours appear as a single
cross-fade. It never takes keyboard or pointer input.

    forge-crossfade.py READY_FILE CONNECTOR=PICTURE [CONNECTOR=PICTURE ...]
"""

import os
import signal
import sys

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
gi.require_foreign("cairo")
import cairo  # noqa: E402
from gi.repository import Gdk, GLib, Gtk  # noqa: E402
from gi.repository import Gtk4LayerShell as Layer  # noqa: E402

FADE = 0.42  # seconds of fade
HOLD_MAX = 3.0  # seconds before it fades anyway
GIVE_UP = 5.0  # seconds before it quits whatever happens

ready_file = sys.argv[1]
pictures = dict(a.split("=", 1) for a in sys.argv[2:] if "=" in a)

loop = GLib.MainLoop()
windows = []
state = {"fading": False, "start": None, "ready": False}


def ease(t):
    # ease-out (cubic): most of the change early, a soft landing at the end
    return 1 - (1 - t) ** 3


def tick(widget, clock):
    now = clock.get_frame_time() / 1e6
    if state["start"] is None:
        state["start"] = now
    t = min(1.0, (now - state["start"]) / FADE)
    for w in windows:
        w.get_child().set_opacity(1 - ease(t))
    if t >= 1.0:
        GLib.idle_add(loop.quit)
        return GLib.SOURCE_REMOVE
    return GLib.SOURCE_CONTINUE


def fade(*_):
    if not state["fading"] and windows:
        state["fading"] = True
        windows[0].add_tick_callback(tick)
    return GLib.SOURCE_REMOVE


def painted(clock, window):
    # The picture is on screen: tell the shell side it can go on.
    if not state["ready"]:
        state["ready"] = True
        try:
            open(ready_file, "w").close()
        except OSError:
            pass
    clock.disconnect_by_func(painted)


def mapped(window):
    surface = window.get_surface()
    surface.set_input_region(cairo.Region())  # clicks go straight through
    clock = window.get_frame_clock()
    clock.connect("after-paint", painted, window)


def main():
    Gtk.init()
    css = Gtk.CssProvider()
    css.load_from_string("window { background: transparent; }")
    Gtk.StyleContext.add_provider_for_display(
        Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
    )
    monitors = Gdk.Display.get_default().get_monitors()
    for i in range(monitors.get_n_items()):
        mon = monitors.get_item(i)
        path = pictures.get(mon.get_connector())
        if not path or not os.path.exists(path):
            continue
        w = Gtk.Window()
        Layer.init_for_window(w)
        Layer.set_namespace(w, "forge-crossfade")
        Layer.set_layer(w, Layer.Layer.OVERLAY)
        Layer.set_monitor(w, mon)
        for edge in (Layer.Edge.TOP, Layer.Edge.BOTTOM, Layer.Edge.LEFT, Layer.Edge.RIGHT):
            Layer.set_anchor(w, edge, True)
        Layer.set_exclusive_zone(w, -1)
        Layer.set_keyboard_mode(w, Layer.KeyboardMode.NONE)
        pic = Gtk.Picture.new_for_filename(path)
        pic.set_content_fit(Gtk.ContentFit.FILL)
        pic.set_can_shrink(True)
        w.set_child(pic)
        w.connect("map", mapped)
        w.present()
        windows.append(w)
    if not windows:
        return
    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGUSR1, fade)
    GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGTERM, fade)
    GLib.timeout_add(int(HOLD_MAX * 1000), fade)
    GLib.timeout_add(int(GIVE_UP * 1000), loop.quit)
    loop.run()


main()
