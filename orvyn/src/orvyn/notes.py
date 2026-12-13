"""Orvyn Notes: plain text editor with unsaved-change protection."""
import os
import sys

from . import common
from .common import Gdk, GLib, Gtk


class Notes(common.AppWindow):
    def __init__(self, path=None):
        super().__init__("Notes", "orvyn-notes", 720, 520)
        self.path = None
        bar = Gtk.HeaderBar()
        for text, action in (("New", self.new), ("Open", self.choose), ("Save", self.save)):
            button = Gtk.Button(label=text)
            button.connect("clicked", action)
            bar.pack_start(button)
        self.name = common.label("Untitled", "dim")
        bar.pack_end(self.name)
        bar.set_custom_title(Gtk.Label())
        self.view = Gtk.TextView(wrap_mode=Gtk.WrapMode.WORD_CHAR, left_margin=18,
                                 right_margin=18, top_margin=14, bottom_margin=14)
        self.buffer = self.view.get_buffer()
        self.buffer.connect("modified-changed", lambda *_: self.retitle())
        scroll = Gtk.ScrolledWindow()
        scroll.add(self.view)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.add(bar)
        box.pack_start(scroll, True, True, 0)
        self.add(box)
        self.connect("delete-event", lambda *_: not self.may_discard())
        self.connect("key-press-event", self.on_key)
        if path:
            self.load(path)

    def retitle(self):
        name = os.path.basename(self.path) if self.path else "Untitled"
        self.name.set_text(("● " if self.buffer.get_modified() else "") + name)

    def may_discard(self):
        return not self.buffer.get_modified() or common.message(
            self, "Discard unsaved changes?", question=True)

    def set_text(self, text):
        self.buffer.set_text(text)
        self.buffer.set_modified(False)
        self.retitle()

    def new(self, *_):
        if self.may_discard():
            self.path = None
            self.set_text("")

    def load(self, path):
        try:
            if os.path.getsize(path) > 5_000_000:
                raise OSError("the file is larger than 5 MB")
            with open(path, encoding="utf-8") as fh:
                text = fh.read()
        except FileNotFoundError:
            text = ""
        except (OSError, UnicodeDecodeError) as err:
            common.message(self, f"Cannot open this file: {err}")
            return
        self.path = path
        self.set_text(text)

    def dialog(self, title, action, button):
        chooser = Gtk.FileChooserDialog(title=title, transient_for=self, action=action)
        chooser.add_buttons("Cancel", Gtk.ResponseType.CANCEL, button, Gtk.ResponseType.OK)
        chooser.set_current_folder(GLib.get_home_dir())
        chooser.set_do_overwrite_confirmation(True)
        path = chooser.get_filename() if chooser.run() == Gtk.ResponseType.OK else None
        chooser.destroy()
        return path

    def choose(self, *_):
        if self.may_discard():
            path = self.dialog("Open", Gtk.FileChooserAction.OPEN, "Open")
            if path:
                self.load(path)

    def save(self, *_):
        path = self.path or self.dialog("Save", Gtk.FileChooserAction.SAVE, "Save")
        if not path:
            return
        start, end = self.buffer.get_bounds()
        try:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(self.buffer.get_text(start, end, True))
        except OSError as err:
            common.message(self, f"Could not save: {err.strerror}")
            return
        self.path = path
        self.buffer.set_modified(False)
        self.retitle()

    def on_key(self, _window, event):
        if event.state & Gdk.ModifierType.CONTROL_MASK:
            action = {"s": self.save, "o": self.choose, "n": self.new}.get(
                Gdk.keyval_name(event.keyval))
            if action:
                action()
                return True
        return False


if __name__ == "__main__":
    Notes(sys.argv[1] if len(sys.argv) > 1 else None).run()
