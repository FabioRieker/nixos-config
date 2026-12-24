"""forge-spotlight: one search bar for apps, files, sums and the web (SUPER+Space).

A wide bar in the top third of the screen, empty until you type. Results
come grouped by kind (Calculator, Applications, Files and folders, Web):

  Enter          open the selected result (a sum: copy the answer)
  Shift+Enter    open the folder that holds the selected file
  Up / Down      move; Escape closes; pressing SUPER+Space again closes too

Sums and conversions (2*37, 20 cm to in, 10 eur to usd) go through qalc.
Files come from an index of your home folder refreshed every 10 minutes.
"""
import os
import subprocess
import sys
import time
import urllib.parse

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gtk4LayerShell", "1.0")
from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402
from gi.repository import Gtk4LayerShell as Layer  # noqa: E402

# What this process needed only to start (the layer-shell preload, the
# typelib path, Python's settings) must not reach the apps it opens: a GTK3
# app or Firefox with gtk4-layer-shell preloaded aborts at once (Zen, Lutris).
for _v in ("LD_PRELOAD", "GI_TYPELIB_PATH", "PYTHONNOUSERSITE", "PYTHONPATH", "PYTHONHASHSEED", "GDK_DEBUG"):
    os.environ.pop(_v, None)
# the renderer this panel uses (cairo, set by its service) is read when the
# window first shows, so it stays set here and is only left out for apps
CHILD_ENV = {k: v for k, v in os.environ.items() if k != "GSK_RENDERER"}

HOME = os.path.expanduser("~")


def spawn(argv):
    """Start a program in a scope of its own: outside this service, so it is
    not one of its processes (restarting the search would close it)."""
    subprocess.Popen(["systemd-run", "--user", "--scope", "--collect", "--quiet", "--"] + argv,
                     env=CHILD_ENV, start_new_session=True, stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", HOME + "/.cache"), "forge")
INDEX = os.path.join(CACHE, "spotlight-index")
COLORS = os.path.join(os.environ.get("XDG_CONFIG_HOME", HOME + "/.config"), "swaync/forge-colors.css")
HINT = "Search apps, files, calculate, convert or search the web"
SKIP = [".git", ".cache", "node_modules", ".local/share/Steam", ".local/share/Trash", ".mozilla",
        ".zen", ".var", ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".local/state", "go",
        ".config/*/Cache*", ".nix-defexpr", ".nix-profile", "__pycache__"]

CSS = """
@import url("file://%s");
window.spotlight { background: transparent; }
.bar {
  background-color: alpha(@forge-bg, 0.97);
  border: 1px solid alpha(@forge-fg, 0.14);
  border-radius: 24px;
  box-shadow: 0 20px 44px -13px alpha(black, 0.6);
  padding: 9px;
  /* room for the whole shadow: 20px down + 44px blur - 13px spread */
  margin: 26px 35px 57px 35px;
}
.bar entry, .bar entry > text {
  background: transparent; border: none; box-shadow: none; outline: none;
  color: @forge-fg; font-family: "Cantarell"; font-size: 26px; min-height: 57px;
}
.bar entry > text > placeholder { color: alpha(@forge-fg, 0.38); }
.bar image.lens { color: alpha(@forge-fg, 0.55); margin: 0 4px 0 15px; }
.results { background: transparent; margin-top: 7px; }
.results row { border-radius: 13px; padding: 7px 13px; background: transparent; }
.results row:selected, .results row.selected { background-color: alpha(@forge-accent, 0.22); }
.results row:hover { background-color: alpha(@forge-fg, 0.06); }
.results .header {
  font-size: 12px; font-weight: 700; color: alpha(@forge-fg, 0.45);
  margin: 11px 15px 2px 15px;
}
.results .name { color: @forge-fg; font-size: 16px; }
.results .path { color: alpha(@forge-fg, 0.50); font-size: 13px; }
.results .kind { color: alpha(@forge-fg, 0.40); font-size: 13px; }
.results .answer { color: @forge-accent; font-size: 24px; font-weight: 700; }
.sep { background-color: alpha(@forge-fg, 0.10); min-height: 1px; margin: 0 11px; }
"""


def refresh_index():
    """Rebuild the file index in the background when it is old."""
    try:
        if time.time() - os.path.getmtime(INDEX) < 600:
            return
    except OSError:
        pass
    os.makedirs(CACHE, exist_ok=True)
    fd = "fd --follow --max-depth 6 --max-results 30000 " + " ".join("--exclude '%s'" % x for x in SKIP)
    script = ("{ %s --type d . \"$HOME\" | sed 's/^/d\\t/'; %s --type f . \"$HOME\" | sed 's/^/f\\t/'; } "
              "2>/dev/null > '%s.tmp' && mv '%s.tmp' '%s'") % (fd, fd, INDEX, INDEX, INDEX)
    subprocess.Popen(["sh", "-c", script], start_new_session=True)


def load_index():
    out = []
    try:
        with open(INDEX, encoding="utf-8", errors="replace") as f:
            for line in f:
                kind, _, path = line.rstrip("\n").partition("\t")
                if path:
                    out.append((kind, path))
    except OSError:
        pass
    return out


def score(name, q):
    n = name.lower()
    if n.startswith(q):
        return 0
    if any(w.startswith(q) for w in n.replace("-", " ").replace("_", " ").replace(".", " ").split()):
        return 1
    if q in n:
        return 2
    return None


class Spotlight(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="org.forge.spotlight", flags=Gio.ApplicationFlags.FLAGS_NONE)
        self.win = None
        self.calc_proc = None
        self.calc_answer = None
        self.pending = 0
        self.files = []
        self.items = []
        self.styled = None
        # started at login with --preload: stay loaded, open on the first
        # SUPER+Space (the launcher wakes this instance over D-Bus)
        self.preload = "--preload" in sys.argv

    # ---------------------------------------------------------------- window
    def do_activate(self):
        if self.preload:  # resident from now on; nothing to show yet
            self.preload = False
            self.hold()
            return
        if self.win:  # a second SUPER+Space closes it
            self.dismiss()
            return
        refresh_index()
        self.files = load_index()
        self.apps = [a for a in Gio.AppInfo.get_all() if a.should_show()]

        # re-read the colours on every open: the wallpaper may have changed
        display = Gdk.Display.get_default()
        if self.styled:
            Gtk.StyleContext.remove_provider_for_display(display, self.styled)
        self.styled = Gtk.CssProvider()
        self.styled.load_from_string(CSS % COLORS)
        Gtk.StyleContext.add_provider_for_display(display, self.styled, Gtk.STYLE_PROVIDER_PRIORITY_USER)

        win = Gtk.ApplicationWindow(application=self)
        win.add_css_class("spotlight")
        Layer.init_for_window(win)
        Layer.set_namespace(win, "forge-spotlight")
        Layer.set_layer(win, Layer.Layer.OVERLAY)
        Layer.set_keyboard_mode(win, Layer.KeyboardMode.EXCLUSIVE)
        Layer.set_anchor(win, Layer.Edge.TOP, True)
        mon = self.focused_monitor()
        geo = mon.get_geometry() if mon else None
        width = int(geo.width * 0.40) if geo else 1000
        Layer.set_margin(win, Layer.Edge.TOP, int(geo.height * 0.22) if geo else 300)
        if mon:
            Layer.set_monitor(win, mon)

        bar = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        bar.add_css_class("bar")
        bar.set_size_request(width, -1)
        top = Gtk.Box(spacing=6)
        lens = Gtk.Image.new_from_icon_name("system-search-symbolic")
        lens.set_pixel_size(26)
        lens.add_css_class("lens")
        self.entry = Gtk.Entry(placeholder_text=HINT, hexpand=True)
        top.append(lens)
        top.append(self.entry)
        bar.append(top)

        self.sep = Gtk.Box(visible=False)
        self.sep.add_css_class("sep")
        bar.append(self.sep)
        self.list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.SINGLE, visible=False)
        self.list.add_css_class("results")
        self.list.set_header_func(self.header)
        self.list.connect("row-activated", lambda _l, row: self.activate_row(row, False))
        bar.append(self.list)
        win.set_child(bar)

        self.entry.connect("changed", self.on_changed)
        self.entry.connect("activate", lambda _e: self.activate_row(self.list.get_selected_row(), False))
        keys = Gtk.EventControllerKey()
        keys.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        keys.connect("key-pressed", self.on_key)
        win.add_controller(keys)
        self.win = win
        win.present()
        self.entry.grab_focus()

    def focused_monitor(self):
        try:
            out = subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True, text=True, timeout=1).stdout
            import json
            name = next(m["name"] for m in json.loads(out) if m.get("focused"))
            mons = Gdk.Display.get_default().get_monitors()
            for i in range(mons.get_n_items()):
                if mons.get_item(i).get_connector() == name:
                    return mons.get_item(i)
        except Exception:
            pass
        mons = Gdk.Display.get_default().get_monitors()
        return mons.get_item(0) if mons.get_n_items() else None

    # ---------------------------------------------------------------- search
    def on_changed(self, _entry):
        self.pending += 1
        token = self.pending
        GLib.timeout_add(90, lambda: (self.search(token), False)[1])

    def search(self, token):
        if token != self.pending:
            return
        q = self.entry.get_text().strip()
        self.calc_answer = None
        if self.calc_proc:
            self.calc_proc.force_exit()
            self.calc_proc = None
        if not q:
            self.show([])
            return
        ql = q.lower()
        items = []
        found = []
        for a in self.apps:
            names = [a.get_display_name() or a.get_name() or ""]
            if isinstance(a, Gio.DesktopAppInfo):
                names += a.get_keywords() or []
                names.append(a.get_string("GenericName") or "")
            best = min((s for s in (score(n, ql) for n in names if n) if s is not None), default=None)
            if best is not None:
                found.append((best, len(names[0]), a))
        found.sort(key=lambda t: (t[0], t[1]))
        items += [("Applications", a.get_display_name(), None, a.get_icon(), ("app", a)) for _, _, a in found[:6]]
        hits = []
        if len(ql) >= 2:
            for kind, path in self.files:
                base = os.path.basename(path.rstrip("/"))
                s = score(base, ql)
                if s is not None:
                    hits.append((s, kind != "d", len(base), kind, path, base))
                    if len(hits) > 400:
                        break
            hits.sort(key=lambda t: t[:3])
        for _, _, _, kind, path, base in hits[:7]:
            if kind == "d":
                icon = Gio.ThemedIcon.new("folder")
            else:
                ctype, _ = Gio.content_type_guess(path, None)
                icon = Gio.content_type_get_icon(ctype)
            shown = path.replace(HOME, "~", 1)
            items.append(("Files and folders", base, os.path.dirname(shown), icon, ("file", path)))
        items.append(("Web", "Search the web for “%s”" % q, None, Gio.ThemedIcon.new("web-browser"), ("web", q)))
        self.items = items
        self.show(items)
        if any(c.isdigit() for c in q) or " to " in ql or " in " in ql:
            self.calc(q, token)

    def calc(self, q, token):
        try:
            proc = Gio.Subprocess.new(["qalc", "-t", "-s", "update exchange rates 1", q],
                                      Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE)
        except GLib.Error:
            return
        self.calc_proc = proc

        def done(p, res):
            try:
                _, out, _ = p.communicate_utf8_finish(res)
            except GLib.Error:
                return
            if token != self.pending:
                return
            ans = (out or "").strip().splitlines()
            ans = ans[-1].strip() if ans else ""
            if not ans or ans == q or "error" in ans.lower() or "warning" in ans.lower():
                return
            self.calc_answer = ans
            self.items = [("Calculator", "= " + ans, q, Gio.ThemedIcon.new("accessories-calculator"), ("calc", ans))] + \
                [i for i in self.items if i[0] != "Calculator"]
            self.show(self.items)

        proc.communicate_utf8_async(None, None, done)

    # ---------------------------------------------------------------- rows
    def show(self, items):
        self.list.remove_all()
        for section, name, sub, icon, action in items:
            row = Gtk.ListBoxRow()
            row.section = section
            row.action = action
            box = Gtk.Box(spacing=12)
            img = Gtk.Image.new_from_gicon(icon) if icon else Gtk.Image()
            img.set_pixel_size(32 if section != "Calculator" else 30)
            box.append(img)
            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, valign=Gtk.Align.CENTER, hexpand=True)
            lab = Gtk.Label(label=name, xalign=0, ellipsize=3)
            lab.add_css_class("answer" if section == "Calculator" else "name")
            text.append(lab)
            if sub:
                s = Gtk.Label(label=sub, xalign=0, ellipsize=1)
                s.add_css_class("path")
                text.append(s)
            box.append(text)
            kind = {"Applications": "Application", "Calculator": "Enter copies", "Web": "Web"}.get(section)
            if section == "Files and folders":
                kind = "Folder" if os.path.isdir(action[1]) else "File"
            k = Gtk.Label(label=kind or "", valign=Gtk.Align.CENTER)
            k.add_css_class("kind")
            box.append(k)
            row.set_child(box)
            self.list.append(row)
        visible = bool(items)
        self.list.set_visible(visible)
        self.sep.set_visible(visible)
        first = self.list.get_row_at_index(0)
        if first:
            self.list.select_row(first)

    def dismiss(self):
        if self.calc_proc:
            self.calc_proc.force_exit()
            self.calc_proc = None
        if self.win:
            self.win.destroy()
            self.win = None
        self.pending += 1  # drop results that arrive after closing
        self.items = []

    def header(self, row, before):
        if before is None or before.section != row.section:
            h = Gtk.Label(label=row.section.upper(), xalign=0)
            h.add_css_class("header")
            row.set_header(h)
        else:
            row.set_header(None)

    def on_key(self, _ctl, keyval, _code, state):
        if keyval == Gdk.KEY_Escape:
            self.dismiss()
            return True
        if keyval in (Gdk.KEY_Down, Gdk.KEY_Up, Gdk.KEY_Tab, Gdk.KEY_ISO_Left_Tab):
            cur = self.list.get_selected_row()
            i = cur.get_index() if cur else -1
            i += -1 if keyval in (Gdk.KEY_Up, Gdk.KEY_ISO_Left_Tab) else 1
            row = self.list.get_row_at_index(max(0, i))
            if row:
                self.list.select_row(row)
            return True
        if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self.activate_row(self.list.get_selected_row(), bool(state & Gdk.ModifierType.SHIFT_MASK))
            return True
        return False

    def activate_row(self, row, shift):
        if not row:
            return
        kind, val = row.action
        if kind == "app":
            if val.get_filename():
                spawn(["gio", "launch", val.get_filename()])
            else:
                val.launch([], Gdk.Display.get_default().get_app_launch_context())
        elif kind == "file":
            target = os.path.dirname(val) if shift else val
            spawn(["xdg-open", target])
        elif kind == "calc":
            subprocess.run(["wl-copy", val])
            subprocess.Popen(["notify-send", "-a", "Search", "-i", "accessories-calculator", "Copied", val])
        elif kind == "web":
            spawn(["xdg-open", "https://duckduckgo.com/?q=" + urllib.parse.quote(val)])
        self.dismiss()


if __name__ == "__main__":
    sys.exit(Spotlight().run([a for a in sys.argv if a != "--preload"][:1]))
