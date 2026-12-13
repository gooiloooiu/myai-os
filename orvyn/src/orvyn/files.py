"""Orvyn Files: a small, safe file manager (deleting moves to Trash)."""
import os
import sys

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

from . import common  # noqa: E402
from .common import Gdk, Gio, GLib, Gtk  # noqa: E402


class Files(common.AppWindow):
    def __init__(self, start):
        super().__init__("Files", "orvyn-files")
        self.path, self.history, self.hidden = None, [], False
        bar = Gtk.HeaderBar(show_close_button=False)
        for text, tip, action in (("←", "Back", self.back), ("↑", "Up", self.up),
                                  ("⌂", "Home", lambda *_: self.open_folder(GLib.get_home_dir()))):
            button = Gtk.Button(label=text, tooltip_text=tip)
            button.connect("clicked", action)
            bar.pack_start(button)
        self.location = Gtk.Entry(width_chars=34)
        self.location.connect("activate", lambda e: self.open_folder(os.path.expanduser(e.get_text())))
        bar.set_custom_title(self.location)
        new = Gtk.Button(label="New folder")
        new.connect("clicked", self.new_folder)
        bar.pack_end(new)
        hidden = Gtk.ToggleButton(label="Hidden")
        hidden.connect("toggled", self.toggle_hidden)
        bar.pack_end(hidden)

        self.store = Gtk.ListStore(str, GdkPixbuf.Pixbuf, str)
        self.view = Gtk.IconView(model=self.store, text_column=0, pixbuf_column=1,
                                 item_width=104, activate_on_single_click=False)
        self.view.connect("item-activated", self.activated)
        self.view.connect("button-press-event", self.clicked)
        scroll = Gtk.ScrolledWindow()
        scroll.add(self.view)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.add(bar)
        box.pack_start(scroll, True, True, 0)
        self.status = common.label("", "dim")
        self.status.set_margin_start(10)
        box.add(self.status)
        self.add(box)
        theme = Gtk.IconTheme.get_default()
        self.icons = {kind: theme.load_icon(f"orvyn-{kind}", 56, Gtk.IconLookupFlags.FORCE_SIZE)
                      for kind in ("folder", "document")}
        self.open_folder(start)

    def open_folder(self, path, remember=True):
        path = os.path.abspath(path)
        try:
            entries = sorted(os.scandir(path), key=lambda e: (not e.is_dir(), e.name.lower()))
        except OSError as err:
            common.message(self, f"Cannot open {path}: {err.strerror}")
            return
        if remember and self.path and self.path != path:
            self.history.append(self.path)
        self.path = path
        self.location.set_text(path)
        self.store.clear()
        for entry in entries:
            if self.hidden or not entry.name.startswith("."):
                is_dir = entry.is_dir()
                name = entry.name.encode("utf-8", "replace").decode("utf-8")
                self.store.append([name, self.icons["folder" if is_dir else "document"], entry.path])
        self.status.set_text(f"{len(self.store)} items")

    def back(self, *_):
        if self.history:
            self.open_folder(self.history.pop(), remember=False)

    def up(self, *_):
        self.open_folder(os.path.dirname(self.path))

    def toggle_hidden(self, button):
        self.hidden = button.get_active()
        self.open_folder(self.path, remember=False)

    def activated(self, _view, tree_path):
        target = self.store[tree_path][2]
        if os.path.isdir(target):
            self.open_folder(target)
            return
        gfile = Gio.File.new_for_path(target)
        kind = Gio.content_type_guess(target, None)[0]
        if kind.startswith("text/") or os.path.getsize(target) == 0:
            common.spawn([sys.executable, "-m", "orvyn.notes", target])
            return
        try:
            Gio.AppInfo.launch_default_for_uri(gfile.get_uri(), None)
        except GLib.Error:
            common.message(self, "No application can open this file.")

    def new_folder(self, *_):
        name = common.ask_text(self, "New folder")
        if name:
            try:
                os.mkdir(os.path.join(self.path, name))
            except OSError as err:
                common.message(self, f"Could not create the folder: {err.strerror}")
            self.open_folder(self.path, remember=False)

    def clicked(self, view, event):
        tree_path = view.get_path_at_pos(int(event.x), int(event.y))
        if event.button != Gdk.BUTTON_SECONDARY or tree_path is None:
            return False
        view.unselect_all()
        view.select_path(tree_path)
        target = self.store[tree_path][2]
        menu = Gtk.Menu()
        for text, action in (("Rename", self.rename), ("Move to Trash", self.trash)):
            item = Gtk.MenuItem(label=text)
            item.connect("activate", lambda _i, a=action: a(target))
            menu.append(item)
        menu.show_all()
        menu.popup_at_pointer(event)
        self.menu = menu
        return True

    def rename(self, target):
        name = common.ask_text(self, "Rename", os.path.basename(target))
        if not name:
            return
        new = os.path.join(os.path.dirname(target), name)
        if os.path.exists(new) or os.sep in name:
            common.message(self, "That name is already used or not allowed.")
            return
        try:
            os.rename(target, new)
        except OSError as err:
            common.message(self, f"Could not rename: {err.strerror}")
        self.open_folder(self.path, remember=False)

    def trash(self, target):
        try:
            Gio.File.new_for_path(target).trash(None)
        except GLib.Error as err:
            common.message(self, f"Could not move to Trash: {err.message}")
        self.open_folder(self.path, remember=False)


if __name__ == "__main__":
    Files(sys.argv[1] if len(sys.argv) > 1 else GLib.get_home_dir()).run()
