"""The Orvyn desktop shell: wallpaper, top bar, dock and launcher."""
import os
import signal
import time

import gi

gi.require_version("Wnck", "3.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf, Wnck  # noqa: E402

from . import common  # noqa: E402
from .common import Gdk, Gio, GLib, Gtk  # noqa: E402

BAR_HEIGHT = 34


def monitor_geometry():
    display = Gdk.Display.get_default()
    monitor = display.get_primary_monitor() or display.get_monitor(0)
    return monitor.get_geometry()


def shell_window(title, hint):
    window = Gtk.Window(title=title)
    window.set_type_hint(hint)
    window.set_decorated(False)
    window.set_skip_taskbar_hint(True)
    window.set_skip_pager_hint(True)
    window.stick()
    visual = window.get_screen().get_rgba_visual()
    if visual:
        window.set_visual(visual)
    window.connect("delete-event", lambda *_: True)
    return window


class Desktop:
    def __init__(self):
        self.window = shell_window("Orvyn Desktop", Gdk.WindowTypeHint.DESKTOP)
        overlay = Gtk.Overlay()
        self.picture = Gtk.Image()
        overlay.add(self.picture)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, halign=Gtk.Align.START,
                      valign=Gtk.Align.START, margin_start=56, margin_top=84)
        self.clock = common.label("", "clock")
        self.date = common.label("", "date")
        box.add(self.clock)
        box.add(self.date)
        overlay.add_overlay(box)
        self.window.add(overlay)

    def refresh(self, wallpaper):
        geo = monitor_geometry()
        self.window.move(geo.x, geo.y)
        self.window.resize(geo.width, geo.height)
        fallback = os.path.join(common.SHARE, "wallpapers", "Orbit.svg")
        for path in (wallpaper, fallback):
            try:
                pix = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                    path, -1 if geo.width / geo.height < 16 / 9 else geo.width,
                    geo.height if geo.width / geo.height < 16 / 9 else -1, True)
            except GLib.Error:
                continue
            x = max(0, (pix.get_width() - geo.width) // 2)
            y = max(0, (pix.get_height() - geo.height) // 2)
            self.picture.set_from_pixbuf(pix.new_subpixbuf(
                x, y, min(geo.width, pix.get_width()), min(geo.height, pix.get_height())))
            return


class Launcher:
    def __init__(self):
        self.window = shell_window("Orvyn Launcher", Gdk.WindowTypeHint.DIALOG)
        self.window.set_keep_above(True)
        common.add_class(self.window, "launcher")
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=26, margin=40,
                        halign=Gtk.Align.CENTER, valign=Gtk.Align.CENTER)
        self.search = Gtk.SearchEntry(placeholder_text="Search apps", width_chars=38,
                                      halign=Gtk.Align.CENTER)
        self.search.connect("search-changed", lambda *_: self.grid.invalidate_filter())
        self.search.connect("activate", self.activate_first)
        self.grid = Gtk.FlowBox(max_children_per_line=4, min_children_per_line=4,
                                selection_mode=Gtk.SelectionMode.NONE,
                                column_spacing=12, row_spacing=12, homogeneous=True)
        self.grid.set_filter_func(self.matches)
        for module, name, icon_name, text in common.APPS:
            button = Gtk.Button()
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            box.add(common.icon(icon_name, 64))
            box.add(Gtk.Label(label=name))
            button.add(box)
            button.set_tooltip_text(text)
            button.connect("clicked", self.start, module)
            child = Gtk.FlowBoxChild()
            child.app = (module, f"{name} {text}".lower())
            child.add(button)
            self.grid.add(child)
        outer.add(self.search)
        outer.add(self.grid)
        self.window.add(outer)
        self.window.connect("key-press-event", self.on_key)

    def matches(self, child):
        return self.search.get_text().strip().lower() in child.app[1]

    def activate_first(self, *_):
        for child in self.grid.get_children():
            if self.matches(child):
                self.start(None, child.app[0])
                return

    def on_key(self, _window, event):
        if event.keyval == Gdk.KEY_Escape:
            self.window.hide()
            return True
        return False

    def start(self, _button, module):
        self.window.hide()
        common.launch(module)

    def toggle(self):
        if self.window.get_visible():
            self.window.hide()
            return
        geo = monitor_geometry()
        self.window.move(geo.x, geo.y)
        self.window.resize(geo.width, geo.height)
        self.search.set_text("")
        self.window.set_opacity(0)
        self.window.show_all()
        self.window.present()
        self.search.grab_focus()
        started = time.monotonic()

        def fade():
            progress = min(1.0, (time.monotonic() - started) / 0.22)
            self.window.set_opacity(1 - (1 - progress) ** 3)
            return progress < 1.0

        GLib.timeout_add(16, fade)


class TopBar:
    def __init__(self, launcher):
        self.window = shell_window("Orvyn Bar", Gdk.WindowTypeHint.DOCK)
        common.add_class(self.window, "bar")
        box = Gtk.Box(spacing=8, margin_start=6, margin_end=6)
        menu = Gtk.Button()
        inner = Gtk.Box(spacing=7)
        inner.add(common.icon("orvyn-logo", 20))
        inner.add(Gtk.Label(label="Orvyn"))
        menu.add(inner)
        menu.connect("clicked", lambda *_: launcher.toggle())
        box.pack_start(menu, False, False, 0)
        self.title = Gtk.Label(ellipsize=3, max_width_chars=48)
        common.add_class(self.title, "dim")
        box.pack_start(self.title, False, False, 8)

        power = Gtk.MenuButton()
        power.add(common.icon("orvyn-power", 16))
        popup = Gtk.Menu()
        for text, argv, confirm in (("Restart", ["systemctl", "reboot"], "Restart the computer?"),
                                    ("Shut down", ["systemctl", "poweroff"], "Shut down the computer?")):
            item = Gtk.MenuItem(label=text)
            item.connect("activate", self.power, argv, confirm)
            popup.append(item)
        popup.show_all()
        power.set_popup(popup)
        box.pack_end(power, False, False, 0)
        self.clock = Gtk.Label()
        box.pack_end(self.clock, False, False, 8)
        self.network = Gtk.Button(label="Network")
        self.network.connect("clicked", lambda *_: common.spawn(
            ["python3", "-m", "orvyn.settings", "Network"]))
        box.pack_end(self.network, False, False, 0)
        self.window.add(box)

    def power(self, _item, argv, question):
        if common.message(None, question, question=True):
            common.spawn(argv)

    def place(self):
        geo = monitor_geometry()
        self.window.move(geo.x, geo.y)
        self.window.set_size_request(geo.width, BAR_HEIGHT)
        self.window.resize(geo.width, BAR_HEIGHT)

    def update_network(self):
        monitor = Gio.NetworkMonitor.get_default()
        self.network.set_label("● Online" if monitor.get_connectivity() ==
                               Gio.NetworkConnectivity.FULL else
                               ("◐ Connected" if monitor.get_network_available() else "○ Offline"))


class Dock:
    def __init__(self, launcher):
        self.window = shell_window("Orvyn Dock", Gdk.WindowTypeHint.DOCK)
        self.window.set_app_paintable(True)
        self.window.connect("draw", self.clear)
        frame = Gtk.Box(spacing=4)
        common.add_class(frame, "dock")
        self.box = Gtk.Box(spacing=4, margin=7)
        frame.add(self.box)
        self.window.add(frame)
        self.buttons = {}
        self.add_button("orvyn-logo", "All apps", lambda *_: launcher.toggle())
        for module, name, icon_name, _ in common.APPS:
            if module not in ("welcome", "installer"):
                self.buttons[icon_name] = self.add_button(
                    icon_name, name, lambda _b, m=module, i=icon_name: self.open(m, i))
        self.others = Gtk.Box(spacing=4)
        self.box.add(self.others)
        self.extra = {}
        self.screen = None

    @staticmethod
    def clear(_window, context):
        context.set_source_rgba(0, 0, 0, 0)
        context.set_operator(1)  # cairo.OPERATOR_SOURCE
        context.paint()
        context.set_operator(2)  # cairo.OPERATOR_OVER
        return False

    def add_button(self, icon_name, tooltip, action):
        button = Gtk.Button(tooltip_text=tooltip)
        button.add(common.icon(icon_name, 44))
        button.connect("clicked", action)
        self.box.add(button)
        return button

    def windows_for(self, icon_name):
        if not self.screen:
            return []
        wanted = {icon_name, "firefox"} if icon_name == "orvyn-web" else {icon_name}
        return [w for w in self.screen.get_windows()
                if (w.get_class_group_name() or "").lower() in wanted
                or (w.get_class_instance_name() or "").lower() in wanted]

    def open(self, module, icon_name):
        running = self.windows_for(icon_name)
        if running:
            running[0].activate(Gtk.get_current_event_time())
        else:
            common.launch(module)

    def update(self):
        """Refresh running markers. Buttons for other windows are only added or removed
        when a window appears or goes, never rebuilt wholesale (that crashed GTK)."""
        for icon_name, button in self.buttons.items():
            context = button.get_style_context()
            (context.add_class if self.windows_for(icon_name) else context.remove_class)("running")
        wanted = {}
        if self.screen:
            known = set()
            for icon_name in self.buttons:
                known.update(w.get_xid() for w in self.windows_for(icon_name))
            wanted = {w.get_xid(): w for w in self.screen.get_windows()
                      if not w.is_skip_tasklist() and w.get_xid() not in known}
        for xid in set(self.extra) - set(wanted):
            self.others.remove(self.extra.pop(xid))
        for xid in set(wanted) - set(self.extra):
            button = Gtk.Button(tooltip_text=wanted[xid].get_name())
            pixbuf = wanted[xid].get_icon()
            image = (Gtk.Image.new_from_pixbuf(pixbuf.scale_simple(44, 44, GdkPixbuf.InterpType.BILINEAR))
                     if pixbuf else common.icon("orvyn-document", 44))
            button.add(image)
            button.connect("clicked", self.raise_window, xid)
            button.show_all()
            self.others.add(button)
            self.extra[xid] = button
        self.place()
        return False

    def raise_window(self, _button, xid):
        for window in self.screen.get_windows() if self.screen else []:
            if window.get_xid() == xid:
                window.activate(Gtk.get_current_event_time())

    def place(self):
        geo = monitor_geometry()
        size = self.window.get_preferred_size()[1]
        self.window.resize(max(1, size.width), max(1, size.height))
        self.window.move(geo.x + (geo.width - size.width) // 2,
                         geo.y + geo.height - size.height - 10)


class Shell:
    def __init__(self):
        GLib.set_prgname("orvyn-shell")
        common.apply_theme()
        self.launcher = Launcher()
        self.desktop = Desktop()
        self.bar = TopBar(self.launcher)
        self.dock = Dock(self.launcher)
        self.config = None
        self.reload()
        self.desktop.window.show_all()
        self.bar.window.show_all()
        self.dock.window.show_all()
        self.dock.place()
        self.tick()
        GLib.timeout_add_seconds(1, self.tick)

        screen = Wnck.Screen.get_default()
        if screen:
            screen.force_update()
            self.dock.screen = screen
            screen.connect("window-opened", lambda *_: GLib.idle_add(self.dock.update))
            screen.connect("window-closed", lambda *_: GLib.idle_add(self.dock.update))
            screen.connect("active-window-changed", self.active_changed)
            self.dock.update()

        gdk_screen = Gdk.Screen.get_default()
        gdk_screen.connect("size-changed", lambda *_: self.relayout())
        gdk_screen.connect("monitors-changed", lambda *_: self.relayout())
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, self.on_toggle)
        os.makedirs(common.CONFIG_DIR, exist_ok=True)
        self.watch = Gio.File.new_for_path(common.CONFIG_DIR).monitor_directory(
            Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.watch.connect("changed", lambda *_: GLib.idle_add(self.reload))

    def on_toggle(self):
        self.launcher.toggle()
        return True

    def active_changed(self, screen, _previous):
        window = screen.get_active_window()
        self.bar.title.set_text("" if not window or window.is_skip_tasklist() else window.get_name())

    def reload(self):
        config = common.load_config()
        if config != self.config:
            self.config = config
            common.apply_theme(config["accent"])
            self.desktop.refresh(config["wallpaper"])
        return False

    def relayout(self):
        self.desktop.refresh(self.config["wallpaper"])
        self.bar.place()
        self.dock.place()

    def tick(self):
        now = time.localtime()
        self.bar.clock.set_text(time.strftime("%a %d %b  %H:%M", now))
        self.desktop.clock.set_text(time.strftime("%H:%M", now))
        self.desktop.date.set_text(time.strftime("%A, %d %B", now))
        self.bar.update_network()
        self.bar.place()
        return True


def main():
    pidfile = os.path.join(GLib.get_user_runtime_dir(), "orvyn-shell.pid")
    with open(pidfile, "w", encoding="ascii") as fh:
        fh.write(str(os.getpid()))
    Shell()
    Gtk.main()


if __name__ == "__main__":
    main()
