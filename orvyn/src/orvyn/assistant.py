"""Orvyn Assistant: chat with a model that runs on this computer (via Ollama)."""
import json
import shutil
import sys
import threading
import urllib.error
import urllib.request

from . import common
from .common import GLib, Gtk

API = "http://127.0.0.1:11434"
SETUP = r"""
set -e
ram=$(awk '/MemTotal/{print int($2/1048576)}' /proc/meminfo)
model=llama3.2:1b; [ "$ram" -ge 7 ] && model=llama3.2:3b
echo "This downloads Ollama and the model $model (several GB)."
echo "On a live USB without persistence it is lost at shutdown."
read -rp "Continue? [y/N] " a; [[ $a == [yY]* ]] || exit 0
curl -fsSL https://ollama.com/install.sh -o /tmp/ollama.sh
sh /tmp/ollama.sh
sudo systemctl start ollama
sleep 3
ollama pull "$model"
echo "Done. Close this window and press Refresh in Assistant."
"""


def api(path, payload=None, timeout=10):
    data = json.dumps(payload).encode() if payload is not None else None
    request = urllib.request.Request(API + path, data, {"Content-Type": "application/json"})
    return urllib.request.urlopen(request, timeout=timeout)


class Assistant(common.AppWindow):
    def __init__(self):
        super().__init__("Assistant", "orvyn-assistant", 680, 560)
        self.history, self.busy = [], False
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin=12)
        top = Gtk.Box(spacing=8)
        self.models = Gtk.ComboBoxText()
        top.add(self.models)
        for text, action in (("Refresh", self.refresh), ("Set up AI", self.setup)):
            button = Gtk.Button(label=text)
            button.connect("clicked", action)
            top.add(button)
        box.add(top)
        self.view = Gtk.TextView(editable=False, wrap_mode=Gtk.WrapMode.WORD_CHAR,
                                 left_margin=12, right_margin=12, top_margin=10)
        self.scroll = Gtk.ScrolledWindow()
        self.scroll.add(self.view)
        box.pack_start(self.scroll, True, True, 0)
        self.entry = Gtk.Entry(placeholder_text="Ask something and press Enter")
        self.entry.connect("activate", self.send)
        box.add(self.entry)
        self.add(box)
        self.refresh()

    def write(self, text):
        buffer = self.view.get_buffer()
        buffer.insert(buffer.get_end_iter(), text)
        adjustment = self.scroll.get_vadjustment()
        GLib.idle_add(lambda: adjustment.set_value(adjustment.get_upper()) and False)
        return False

    def refresh(self, *_):
        self.models.remove_all()
        try:
            with api("/api/tags", timeout=2) as reply:
                names = [m["name"] for m in json.load(reply).get("models", [])]
        except (OSError, ValueError):
            names = []
        for name in names:
            self.models.append_text(name)
        if names:
            self.models.set_active(0)
        else:
            self.write("No local AI model is ready yet. Press “Set up AI” while online.\n")

    def setup(self, *_):
        if not shutil.which("curl"):
            common.message(self, "curl is missing.")
            return
        common.spawn([sys.executable, "-m", "orvyn.terminal", "--", "bash", "-c",
                      SETUP + '\nread -rp "Press Enter to close."'])

    def send(self, entry):
        prompt, model = entry.get_text().strip(), self.models.get_active_text()
        if not prompt or self.busy:
            return
        if not model:
            self.write("Set up a model first.\n")
            return
        entry.set_text("")
        self.busy = True
        self.history.append({"role": "user", "content": prompt})
        self.write(f"\nYou: {prompt}\n\nAssistant: ")
        threading.Thread(target=self.stream, args=(model, list(self.history)), daemon=True).start()

    def stream(self, model, messages):
        answer = ""
        try:
            with api("/api/chat", {"model": model, "messages": messages}, timeout=600) as reply:
                for line in reply:
                    piece = json.loads(line).get("message", {}).get("content", "")
                    answer += piece
                    GLib.idle_add(self.write, piece)
        except (OSError, ValueError, urllib.error.URLError) as err:
            GLib.idle_add(self.write, f"[error: {err}]")
        GLib.idle_add(self.finished, answer)

    def finished(self, answer):
        self.history.append({"role": "assistant", "content": answer})
        self.busy = False
        self.write("\n")
        return False


if __name__ == "__main__":
    Assistant().run()
