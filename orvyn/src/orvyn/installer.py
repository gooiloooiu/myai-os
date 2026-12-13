"""Install Orvyn: graphical front end for /usr/lib/orvyn/install.sh."""
import subprocess
import threading

from . import common
from .common import GLib, Gtk

SCRIPT = "/usr/lib/orvyn/install.sh"
ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles",
         "America/Toronto", "America/Sao_Paulo", "Europe/London", "Europe/Berlin",
         "Europe/Moscow", "Asia/Kolkata", "Asia/Shanghai", "Asia/Tokyo", "Australia/Sydney", "UTC"]


class Installer(common.AppWindow):
    def __init__(self):
        super().__init__("Install Orvyn", "orvyn-installer", 620, 560)
        self.busy = False
        grid = Gtk.Grid(row_spacing=9, column_spacing=12, margin=20)
        warning = common.label("Installing ERASES the whole drive you pick, including Windows and "
                               "all files on it. Back up first. Dual boot on one drive is not "
                               "supported.")
        grid.attach(warning, 0, 0, 2, 1)
        self.disk = Gtk.ComboBoxText(hexpand=True)
        self.user = Gtk.Entry(placeholder_text="lowercase, for example alex")
        self.password = Gtk.Entry(visibility=False)
        self.again = Gtk.Entry(visibility=False)
        self.zone = Gtk.ComboBoxText()
        for zone in ZONES:
            self.zone.append_text(zone)
        self.zone.set_active(0)
        self.auto = Gtk.CheckButton(label="Log in automatically")
        self.confirm = Gtk.Entry(placeholder_text="Type ERASE to confirm")
        rows = (("Drive", self.disk), ("User name", self.user), ("Password", self.password),
                ("Password again", self.again), ("Time zone", self.zone), ("", self.auto),
                ("Confirm", self.confirm))
        for index, (text, widget) in enumerate(rows, 1):
            grid.attach(common.label(text), 0, index, 1, 1)
            grid.attach(widget, 1, index, 1, 1)
        buttons = Gtk.Box(spacing=8, halign=Gtk.Align.END)
        self.refresh_button = Gtk.Button(label="Refresh drives")
        self.refresh_button.connect("clicked", self.refresh)
        self.go = Gtk.Button(label="Erase drive and install")
        self.go.connect("clicked", self.start)
        buttons.add(self.refresh_button)
        buttons.add(self.go)
        grid.attach(buttons, 0, 8, 2, 1)
        self.log = Gtk.TextView(editable=False, wrap_mode=Gtk.WrapMode.WORD_CHAR)
        scroll = Gtk.ScrolledWindow(vexpand=True, min_content_height=110)
        scroll.add(self.log)
        grid.attach(scroll, 0, 9, 2, 1)
        self.add(grid)
        self.connect("delete-event", self.closing)
        self.refresh()

    def closing(self, *_):
        if self.busy:
            common.message(self, "Please wait: the installation is still running.")
        return self.busy

    def write(self, text):
        buffer = self.log.get_buffer()
        buffer.insert(buffer.get_end_iter(), text)
        self.log.scroll_to_iter(buffer.get_end_iter(), 0, False, 0, 0)
        return False

    def refresh(self, *_):
        self.disk.remove_all()
        code, text = common.output(["sudo", "-n", SCRIPT, "list"])
        for line in text.splitlines() if code == 0 else []:
            path, size, model = (line.split("\t") + ["", ""])[:3]
            self.disk.append(path, f"{path}   {size}   {model}")
        if code or not text.strip():
            self.write("No usable drive found (16 GB or larger, not the USB you booted from).\n")

    def start(self, *_):
        disk, user = self.disk.get_active_id(), self.user.get_text().strip()
        problem = None
        if not disk:
            problem = "Pick a drive."
        elif not user:
            problem = "Enter a user name."
        elif len(self.password.get_text()) < 4:
            problem = "The password needs at least 4 characters."
        elif self.password.get_text() != self.again.get_text():
            problem = "The passwords do not match."
        elif self.confirm.get_text() != "ERASE":
            problem = "Type ERASE in the Confirm box."
        if problem:
            common.message(self, problem)
            return
        if not common.message(self, f"Erase {self.disk.get_active_text()} now?\n"
                                    "This cannot be undone.", question=True):
            return
        self.busy = True
        self.go.set_sensitive(False)
        self.refresh_button.set_sensitive(False)
        argv = ["sudo", "-n", SCRIPT, "install", disk, user, self.zone.get_active_text(),
                "yes" if self.auto.get_active() else "no"]
        threading.Thread(target=self.run_install, args=(argv, self.password.get_text()),
                         daemon=True).start()

    def run_install(self, argv, password):
        process = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True, errors="replace")
        process.stdin.write(password + "\n")
        process.stdin.close()
        for line in process.stdout:
            GLib.idle_add(self.write, line)
        GLib.idle_add(self.finished, process.wait())

    def finished(self, code):
        self.busy = False
        self.go.set_sensitive(True)
        self.refresh_button.set_sensitive(True)
        common.message(self, "Installed. Shut down, remove the USB stick and start the computer."
                       if code == 0 else "Installation failed. The messages show why.")
        return False


if __name__ == "__main__":
    Installer().run()
