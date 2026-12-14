"""Shared settings, theme and helpers for the Orvyn desktop."""
import json
import os
import shutil
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402

VERSION = "1.1"
SHARE = os.environ.get("ORVYN_SHARE", "/usr/share/orvyn")
CONFIG_DIR = os.path.join(GLib.get_user_config_dir(), "orvyn")
CONFIG = os.path.join(CONFIG_DIR, "config.json")
ACCENTS = {"Teal": "#35e0c2", "Ember": "#ff7a45", "Azure": "#4d9bff",
           "Violet": "#a678ff", "Rose": "#ff5c93"}

APPS = [  # (module, name, icon, description)
    ("files", "Files", "orvyn-files", "Browse folders and drives"),
    ("web", "Web", "orvyn-web", "Browse the internet"),
    ("terminal", "Terminal", "orvyn-terminal", "Command line"),
    ("notes", "Notes", "orvyn-notes", "Write and save text"),
    ("assistant", "Assistant", "orvyn-assistant", "Local AI chat"),
    ("monitor", "Monitor", "orvyn-monitor", "CPU, memory and processes"),
    ("settings", "Settings", "orvyn-settings", "Look, network, sound, display"),
    ("welcome", "Welcome", "orvyn-welcome", "A quick tour"),
]
LIVE = os.path.isdir("/cdrom/casper")  # running from the USB stick, not installed
if LIVE:
    APPS.append(("installer", "Install Orvyn", "orvyn-installer", "Put Orvyn on a drive"))


def load_config():
    cfg = {"accent": "Teal", "wallpaper": os.path.join(SHARE, "wallpapers", "Orbit.svg")}
    try:
        with open(CONFIG, encoding="utf-8") as fh:
            cfg.update(json.load(fh))
    except (OSError, ValueError):
        pass
    if cfg["accent"] not in ACCENTS:
        cfg["accent"] = "Teal"
    return cfg


def save_config(cfg):
    os.makedirs(CONFIG_DIR, exist_ok=True)
    tmp = CONFIG + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(cfg, fh)
    os.replace(tmp, CONFIG)


def css(accent):
    color = ACCENTS[accent]
    return f"""
@define-color accent {color};
window, dialog {{ background-color: #111830; color: #eef1fb; }}
headerbar {{ background: #171f38; color: #eef1fb; border: none; box-shadow: none; }}
button {{ background: #202a49; color: #eef1fb; border: 1px solid #2d3960; border-radius: 9px;
          box-shadow: none; text-shadow: none; padding: 5px 11px; transition: all 180ms ease; }}
button:hover {{ background: #2b375e; border-color: @accent; }}
button:active, button:checked {{ background: @accent; color: #0b1020; }}
entry, textview text, treeview.view, iconview {{ background-color: #0d1326; color: #eef1fb; }}
entry {{ border: 1px solid #2d3960; border-radius: 9px; padding: 6px 10px; }}
entry:focus {{ border-color: @accent; }}
treeview.view:selected, iconview:selected, textview text selection {{ background-color: @accent; color: #0b1020; }}
treeview header button {{ border-radius: 0; }}
notebook header {{ background: #171f38; border: none; }}
notebook tab:checked {{ box-shadow: inset 0 -3px @accent; }}
progressbar trough, scale trough {{ background: #0d1326; min-height: 8px; border-radius: 4px; }}
progressbar progress, scale highlight {{ background: @accent; min-height: 8px; border-radius: 4px; }}
list, list row, stacksidebar list, placessidebar list {{ background-color: #0d1326; color: #eef1fb; }}
list row label, stacksidebar row label, placessidebar row label {{ color: #eef1fb; }}
list row:hover {{ background-color: #202a49; }}
list row:selected {{ background-color: @accent; }}
list row:selected label {{ color: #0b1020; }}
menu, popover {{ background-color: #171f38; color: #eef1fb; border: 1px solid #34416d; padding: 4px; }}
menuitem {{ color: #eef1fb; padding: 6px 14px; }}
menuitem label {{ color: #eef1fb; }}
menuitem:hover {{ background-color: #2b375e; }}
.title {{ font-size: 24px; font-weight: bold; }}
.dim {{ color: #9aa5cc; }}
.bar {{ background-color: rgba(13,19,38,.92); }}
.bar button {{ background: transparent; border-color: transparent; padding: 3px 10px; }}
.bar button:hover {{ background: #252f52; }}
.dock {{ background-color: rgba(23,31,56,.94); border: 1px solid #34416d; border-radius: 20px; }}
.dock button {{ background: transparent; border-color: transparent; border-radius: 14px; padding: 5px; }}
.dock button:hover {{ background: #2b375e; }}
.dock button.running {{ box-shadow: inset 0 -3px @accent; }}
.launcher {{ background-color: rgba(8,12,26,.95); }}
.launcher button {{ background: transparent; border-color: transparent; border-radius: 18px; padding: 16px; }}
.launcher button:hover {{ background: #202a49; border-color: @accent; }}
.clock {{ font-size: 64px; font-weight: 200; color: #ffffff; text-shadow: 0 2px 8px rgba(0,0,0,.7); }}
.date {{ font-size: 17px; color: #dfe4f7; text-shadow: 0 1px 4px rgba(0,0,0,.8); }}
"""


_provider = None


def apply_theme(accent=None):
    global _provider
    screen = Gdk.Screen.get_default()
    if _provider:
        Gtk.StyleContext.remove_provider_for_screen(screen, _provider)
    _provider = Gtk.CssProvider()
    _provider.load_from_data(css(accent or load_config()["accent"]).encode())
    Gtk.StyleContext.add_provider_for_screen(screen, _provider,
                                             Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", True)


def add_class(widget, *names):
    for name in names:
        widget.get_style_context().add_class(name)
    return widget


def icon(name, size):
    image = Gtk.Image.new_from_icon_name(name, Gtk.IconSize.DIALOG)
    image.set_pixel_size(size)
    return image


def label(text, *classes, xalign=0.0):
    widget = Gtk.Label(label=text, xalign=xalign)
    widget.set_line_wrap(True)
    return add_class(widget, *classes)


def spawn(argv):
    """Start a program without tying it to the caller."""
    try:
        subprocess.Popen(argv, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True
    except OSError as err:
        print(f"orvyn: cannot start {argv[0]}: {err}", file=sys.stderr)
        return False


def launch(module):
    if module == "web":
        browser = shutil.which("firefox") or shutil.which("x-www-browser")
        return spawn([browser]) if browser else False
    return spawn([sys.executable, "-m", f"orvyn.{module}"])


def output(argv, timeout=15):
    """Return (exit_code, text) and never raise."""
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=timeout)
        return done.returncode, done.stdout + done.stderr
    except (OSError, subprocess.TimeoutExpired) as err:
        return 1, str(err)


def run_async(argv, callback, timeout=60):
    """Run a command off the UI thread; callback(code, text) runs on the UI thread."""
    import threading

    def work():
        result = output(argv, timeout)
        GLib.idle_add(lambda: callback(*result) and False)

    threading.Thread(target=work, daemon=True).start()


def message(parent, text, question=False):
    dialog = Gtk.MessageDialog(transient_for=parent, modal=True, text=text,
                               buttons=Gtk.ButtonsType.YES_NO if question else Gtk.ButtonsType.OK)
    answer = dialog.run()
    dialog.destroy()
    return answer == Gtk.ResponseType.YES


def ask_text(parent, title, initial=""):
    dialog = Gtk.Dialog(title=title, transient_for=parent, modal=True)
    dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "OK", Gtk.ResponseType.OK)
    dialog.set_default_response(Gtk.ResponseType.OK)
    entry = Gtk.Entry(text=initial, activates_default=True, margin=14)
    dialog.get_content_area().add(entry)
    dialog.show_all()
    value = entry.get_text().strip() if dialog.run() == Gtk.ResponseType.OK else None
    dialog.destroy()
    return value or None


class AppWindow(Gtk.Window):
    """Standard top-level window for Orvyn applications."""

    def __init__(self, title, icon_name, width=860, height=560):
        GLib.set_prgname(icon_name)
        super().__init__(title=title)
        apply_theme()
        self.set_icon_name(icon_name)
        screen = Gdk.Screen.get_default()
        self.set_default_size(min(width, screen.get_width() - 40),
                              min(height, screen.get_height() - 160))
        self.set_position(Gtk.WindowPosition.CENTER)
        self.connect("destroy", Gtk.main_quit)

    def run(self):
        self.show_all()
        Gtk.main()


__all__ = ["Gtk", "Gdk", "Gio", "GLib"]
