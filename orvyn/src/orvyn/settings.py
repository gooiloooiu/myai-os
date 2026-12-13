"""Orvyn Settings: appearance, network (incl. Wi-Fi), sound, display, about."""
import glob
import os
import platform
import re
import sys

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

from . import common  # noqa: E402
from .common import Gdk, GLib, Gtk  # noqa: E402


def page():
    return Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12, margin=20)


def split_nmcli(row):
    """Split one line of `nmcli -t` output, honouring backslash escapes."""
    return [part.replace("\\:", ":").replace("\\\\", "\\")
            for part in re.split(r"(?<!\\):", row)]


class Settings(common.AppWindow):
    def __init__(self, start=None):
        super().__init__("Settings", "orvyn-settings", 760, 540)
        box = Gtk.Box()
        stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.SLIDE_UP_DOWN,
                          transition_duration=220)
        box.add(Gtk.StackSidebar(stack=stack))
        box.pack_start(stack, True, True, 0)
        self.add(box)
        for name, builder in (("Appearance", self.appearance), ("Network", self.network),
                              ("Sound", self.sound), ("Display", self.display),
                              ("Updates", self.updates),
                              ("About", self.about)):
            scroll = Gtk.ScrolledWindow()
            scroll.add(builder())
            stack.add_titled(scroll, name, name)
        self.show_all()
        if start:
            stack.set_visible_child_name(start)

    def change(self, key, value):
        config = common.load_config()
        config[key] = value
        common.save_config(config)
        common.apply_theme(config["accent"])

    def appearance(self):
        box = page()
        box.add(common.label("Accent color", "title"))
        row = Gtk.Box(spacing=8)
        for name in common.ACCENTS:
            button = Gtk.Button(label=name)
            button.connect("clicked", lambda _b, n=name: self.change("accent", n))
            row.add(button)
        box.add(row)
        box.add(common.label("Wallpaper", "title"))
        grid = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, max_children_per_line=2)
        for path in sorted(glob.glob(os.path.join(common.SHARE, "wallpapers", "*.svg"))):
            button = Gtk.Button(tooltip_text=os.path.basename(path)[:-4])
            button.add(Gtk.Image.new_from_pixbuf(
                GdkPixbuf.Pixbuf.new_from_file_at_scale(path, 220, 124, True)))
            button.connect("clicked", lambda _b, p=path: self.change("wallpaper", p))
            grid.add(button)
        box.add(grid)
        own = Gtk.FileChooserButton(title="Choose a picture", action=Gtk.FileChooserAction.OPEN)
        images = Gtk.FileFilter()
        images.set_name("Pictures")
        images.add_pixbuf_formats()
        own.add_filter(images)
        own.connect("file-set", lambda w: self.change("wallpaper", w.get_filename()))
        box.add(common.label("Or use your own picture:"))
        box.add(own)
        return box

    def network(self):
        box = page()
        box.add(common.label("Network", "title"))
        self.net_status = common.label("")
        box.add(self.net_status)
        self.wifi = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        row = Gtk.Box(spacing=8)
        for text, action in (("Scan for Wi-Fi", lambda *_: self.scan()),
                             ("Advanced…", lambda *_: common.spawn(["nm-connection-editor"]))):
            button = Gtk.Button(label=text)
            button.connect("clicked", action)
            row.add(button)
        box.add(row)
        box.add(self.wifi)
        self.scan()
        return box

    def scan(self):
        def status(code, text):
            rows = [split_nmcli(line) for line in text.splitlines()]
            active = [f"{r[1]}: {r[0]} ({r[2]})" for r in rows
                      if len(r) == 3 and r[2] != "loopback"]
            self.net_status.set_text("\n".join(active) if code == 0 and active
                                     else "Not connected.")

        def networks(code, text):
            for child in self.wifi.get_children():
                child.destroy()
            seen = set()
            for line in text.splitlines() if code == 0 else []:
                parts = split_nmcli(line)
                if len(parts) == 3 and parts[0] and parts[0] not in seen:
                    seen.add(parts[0])
                    button = Gtk.Button(label=f"{parts[0]}   {parts[1]}%   {parts[2] or 'open'}")
                    button.connect("clicked", self.connect_wifi, parts[0], bool(parts[2]))
                    self.wifi.add(button)
            if not seen:
                self.wifi.add(common.label("No Wi-Fi networks found (or no Wi-Fi adapter).", "dim"))
            self.wifi.show_all()

        common.run_async(["nmcli", "-t", "-f", "NAME,DEVICE,TYPE", "connection", "show",
                          "--active"], status)
        common.run_async(["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi",
                          "list", "--rescan", "yes"], networks)

    def connect_wifi(self, _button, ssid, secured):
        argv = ["nmcli", "device", "wifi", "connect", ssid]
        if secured:
            dialog = Gtk.Dialog(title=f"Password for {ssid}", transient_for=self, modal=True)
            dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Connect", Gtk.ResponseType.OK)
            dialog.set_default_response(Gtk.ResponseType.OK)
            entry = Gtk.Entry(visibility=False, activates_default=True, margin=14)
            dialog.get_content_area().add(entry)
            dialog.show_all()
            accepted = dialog.run() == Gtk.ResponseType.OK
            password = entry.get_text()
            dialog.destroy()
            if not accepted:
                return
            argv += ["password", password]

        def done(code, text):
            common.message(self, "Connected." if code == 0 else f"Could not connect.\n{text}")
            self.scan()

        common.run_async(argv, done)

    def sound(self):
        box = page()
        box.add(common.label("Volume", "title"))
        code, text = common.output(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
        found = re.search(r"Volume: ([\d.]+)", text)
        if code or not found:
            box.add(common.label("No audio output was found.", "dim"))
            return box
        scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 100, 5)
        scale.set_value(float(found.group(1)) * 100)
        scale.connect("value-changed", lambda s: common.spawn(
            ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{s.get_value() / 100:.2f}"]))
        box.add(scale)
        mute = Gtk.Button(label="Mute / unmute", halign=Gtk.Align.START)
        mute.connect("clicked", lambda *_: common.spawn(
            ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]))
        box.add(mute)
        return box

    def display(self):
        box = page()
        box.add(common.label("Screen resolution", "title"))
        _, text = common.output(["xrandr", "--query"])
        output_name, modes = None, []
        for line in text.splitlines():
            if " connected" in line:
                if output_name:
                    break
                output_name = line.split()[0]
            elif output_name and re.match(r"\s+\d+x\d+", line):
                modes.append(line.split()[0])
        if not modes:
            box.add(common.label("No resolutions reported.", "dim"))
            return box
        combo = Gtk.ComboBoxText(halign=Gtk.Align.START)
        for mode in modes:
            combo.append_text(mode)
        current = Gdk.Screen.get_default()
        size = f"{current.get_width()}x{current.get_height()}"
        if size in modes:
            combo.set_active(modes.index(size))
        combo.connect("changed", lambda c: common.spawn(
            ["xrandr", "--output", output_name, "--mode", c.get_active_text()]))
        box.add(combo)
        return box

    def updates(self):
        box = page()
        box.add(common.label("Updates", "title"))
        status = common.label("Press Check to look for a new Orvyn version.")
        box.add(status)

        def check(*_):
            status.set_text("Checking…")
            common.run_async(["orvyn-update", "check"], lambda _c, text: status.set_text(text.strip()))

        def run(action):
            common.spawn([sys.executable, "-m", "orvyn.terminal", "--", "bash", "-c",
                          f"sudo orvyn-update {action}; read -rp 'Press Enter to close.'"])

        for text, action in (("Check", check),
                             ("Update Orvyn apps", lambda *_: run("desktop")),
                             ("Update system (kernel, drivers, Firefox)", lambda *_: run("system"))):
            button = Gtk.Button(label=text, halign=Gtk.Align.START)
            button.connect("clicked", action)
            box.add(button)
        if common.LIVE:
            box.add(common.label("You are running from the USB stick: app updates are lost at "
                                 "restart, and system updates need an installed system.", "dim"))
        return box

    def about(self):
        box = page()
        box.add(common.icon("orvyn-logo", 96))
        box.add(common.label(f"Orvyn OS {common.VERSION}", "title", xalign=0.5))
        cpu = "Unknown CPU"
        with open("/proc/cpuinfo", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("model name"):
                    cpu = line.split(":", 1)[1].strip()
                    break
        ram = os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") / 2**30
        for text in (f"Kernel {platform.release()}", cpu, f"{ram:.1f} GB memory",
                     "Built on the Linux kernel and Ubuntu 24.04 packages."):
            box.add(common.label(text, "dim", xalign=0.5))
        return box


if __name__ == "__main__":
    Settings(sys.argv[1] if len(sys.argv) > 1 else None).run()
