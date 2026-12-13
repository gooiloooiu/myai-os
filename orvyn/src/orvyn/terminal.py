"""Orvyn Terminal: tabbed terminal. `orvyn-terminal -- cmd args` runs a command."""
import os
import sys

import gi

gi.require_version("Vte", "2.91")
from gi.repository import Vte  # noqa: E402

from . import common  # noqa: E402
from .common import Gdk, GLib, Gtk  # noqa: E402

PALETTE = ["#1a2140", "#ff6b6b", "#35e0c2", "#ffc857", "#4d9bff", "#a678ff", "#5ad1ff", "#dfe4f7",
           "#56618c", "#ff8f8f", "#7cf0db", "#ffda85", "#85b9ff", "#c4a5ff", "#96e2ff", "#ffffff"]


def rgba(value):
    color = Gdk.RGBA()
    color.parse(value)
    return color


class Terminal(common.AppWindow):
    def __init__(self, command):
        super().__init__("Terminal", "orvyn-terminal", 820, 500)
        self.book = Gtk.Notebook(scrollable=True, show_border=False)
        self.add(self.book)
        self.connect("key-press-event", self.on_key)
        self.new_tab(command)

    def new_tab(self, command=None):
        term = Vte.Terminal(scrollback_lines=5000)
        term.set_colors(rgba("#eef1fb"), rgba("#0b1020"), [rgba(c) for c in PALETTE])
        shell = os.environ.get("SHELL") or "/bin/bash"
        term.spawn_async(Vte.PtyFlags.DEFAULT, GLib.get_home_dir(), command or [shell], None,
                         GLib.SpawnFlags.SEARCH_PATH, None, None, -1, None, None)
        term.connect("child-exited", self.closed)
        term.show()
        page = self.book.append_page(term, Gtk.Label(label=f"Tab {self.book.get_n_pages() + 1}"))
        self.book.set_show_tabs(self.book.get_n_pages() > 1)
        self.book.set_current_page(page)
        term.grab_focus()

    def closed(self, term, _status):
        self.book.remove_page(self.book.page_num(term))
        if self.book.get_n_pages() == 0:
            self.destroy()
        else:
            self.book.set_show_tabs(self.book.get_n_pages() > 1)

    def on_key(self, _window, event):
        mask = Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK
        if event.state & mask != mask:
            return False
        term = self.book.get_nth_page(self.book.get_current_page())
        key = Gdk.keyval_name(event.keyval).lower()
        if key == "t":
            self.new_tab()
        elif key == "c":
            term.copy_clipboard_format(Vte.Format.TEXT)
        elif key == "v":
            term.paste_clipboard()
        else:
            return False
        return True


if __name__ == "__main__":
    args = sys.argv[1:]
    Terminal(args[1:] if args[:1] == ["--"] else None).run()
