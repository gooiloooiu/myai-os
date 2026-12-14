"""Orvyn Welcome: animated introduction shown at first login."""
import math
import time

from . import common
from .common import GLib, Gtk


class Orbit(Gtk.DrawingArea):
    """The Orvyn mark drawing itself, then the spark keeps circling."""

    def __init__(self):
        super().__init__(height_request=150)
        self.start = time.monotonic()
        self.connect("draw", self.paint)
        GLib.timeout_add(33, self.tick)

    def tick(self):
        self.queue_draw()
        return True

    def paint(self, _area, c):
        t = time.monotonic() - self.start
        cx, cy = self.get_allocated_width() / 2, self.get_allocated_height() / 2
        grow = 1 - (1 - min(1.0, t / 1.4)) ** 3
        c.set_line_cap(1)
        c.set_line_width(15)
        c.set_source_rgb(0.21, 0.88, 0.76)
        c.arc(cx, cy, 58, -0.35, -0.35 + grow * 5.4)
        c.stroke()
        angle = -0.8 + max(0.0, t - 1.4) * 1.6
        c.set_source_rgb(1.0, 0.48, 0.27)
        c.arc(cx + 58 * math.cos(angle), cy + 58 * math.sin(angle), 13 * grow, 0, 2 * math.pi)
        c.fill()


class Welcome(common.AppWindow):
    def __init__(self):
        super().__init__("Welcome", "orvyn-welcome", 560, 450)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=24)
        box.add(Orbit())
        box.add(common.label("Welcome to Orvyn OS", "title", xalign=0.5))
        for text in ("Open apps from the dock, or press the Orvyn button (or the Super key).",
                     "Connect to Wi-Fi from “Network” in the top right corner.",
                     "Change colors and wallpaper in Settings.",
                     "You are running from the install media: save files to another drive "
                     "or use persistence."):
            line = common.label(text, "dim", xalign=0.5)
            line.set_justify(Gtk.Justification.CENTER)
            line.set_width_chars(58)
            line.set_max_width_chars(58)
            box.add(line)
        close = Gtk.Button(label="Start using Orvyn", halign=Gtk.Align.CENTER)
        close.connect("clicked", lambda *_: self.destroy())
        box.pack_end(close, False, False, 0)
        self.add(box)


if __name__ == "__main__":
    Welcome().run()
