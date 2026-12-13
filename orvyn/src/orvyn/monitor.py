"""Orvyn Monitor: live CPU and memory graphs plus a process list (reads /proc)."""
import collections
import os
import signal

from . import common
from .common import GLib, Gtk

PAGE = os.sysconf("SC_PAGE_SIZE")
TICKS = os.sysconf("SC_CLK_TCK")


def cpu_times():
    with open("/proc/stat", encoding="ascii") as fh:
        values = [int(v) for v in fh.readline().split()[1:9]]
    return sum(values), values[3] + values[4]


def memory():
    info = {}
    with open("/proc/meminfo", encoding="ascii") as fh:
        for row in fh:
            key, value = row.split(":")
            info[key] = int(value.split()[0]) * 1024
    return info["MemTotal"] - info["MemAvailable"], info["MemTotal"]


def processes():
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open(f"/proc/{pid}/stat", encoding="utf-8", errors="replace") as fh:
                data = fh.read()
            if os.stat(f"/proc/{pid}").st_uid != os.getuid():
                continue
        except OSError:
            continue
        name = data[data.index("(") + 1:data.rindex(")")]
        fields = data[data.rindex(")") + 2:].split()
        yield int(pid), name, (int(fields[11]) + int(fields[12])) / TICKS, int(fields[21]) * PAGE


class Graph(Gtk.DrawingArea):
    def __init__(self, color):
        super().__init__(height_request=120)
        self.color = color
        self.values = collections.deque([0.0] * 60, maxlen=60)
        self.connect("draw", self.paint)

    def push(self, value):
        self.values.append(value)
        self.queue_draw()

    def paint(self, _area, c):
        w, h = self.get_allocated_width(), self.get_allocated_height()
        c.set_source_rgb(0.05, 0.075, 0.15)
        c.paint()
        c.move_to(0, h)
        for i, value in enumerate(self.values):
            c.line_to(i * w / 59, h - value * (h - 4))
        c.line_to(w, h)
        c.set_source_rgba(*self.color, 0.3)
        c.fill_preserve()
        c.set_source_rgb(*self.color)
        c.set_line_width(2)
        c.stroke()


class Monitor(common.AppWindow):
    def __init__(self):
        super().__init__("Monitor", "orvyn-monitor", 720, 580)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin=14)
        self.cpu_label, self.mem_label = common.label("CPU"), common.label("Memory")
        self.cpu, self.mem = Graph((0.21, 0.88, 0.76)), Graph((1.0, 0.48, 0.27))
        for widget in (self.cpu_label, self.cpu, self.mem_label, self.mem):
            box.add(widget)
        self.store = Gtk.ListStore(int, str, float, float)
        self.store.set_sort_column_id(3, Gtk.SortType.DESCENDING)
        self.tree = Gtk.TreeView(model=self.store)
        for index, title, fmt in ((0, "PID", "{}"), (1, "Process", "{}"),
                                  (2, "CPU %", "{:.0f}"), (3, "Memory MB", "{:.0f}")):
            cell = Gtk.CellRendererText()
            column = Gtk.TreeViewColumn(title, cell, text=index)
            column.set_cell_data_func(cell, lambda _c, r, m, i, d: r.set_property(
                "text", d[1].format(m[i][d[0]])), (index, fmt))
            column.set_sort_column_id(index)
            column.set_expand(index == 1)
            self.tree.append_column(column)
        scroll = Gtk.ScrolledWindow()
        scroll.add(self.tree)
        box.pack_start(scroll, True, True, 0)
        end = Gtk.Button(label="End selected process", halign=Gtk.Align.END)
        end.connect("clicked", self.end_process)
        box.add(end)
        self.add(box)
        self.last, self.seen = cpu_times(), {}
        self.update()
        GLib.timeout_add_seconds(2, self.update)

    def update(self):
        total, idle = cpu_times()
        span = max(1, total - self.last[0])
        usage = max(0.0, min(1.0, 1 - (idle - self.last[1]) / span))
        self.last = (total, idle)
        used, size = memory()
        self.cpu.push(usage)
        self.mem.push(used / size)
        self.cpu_label.set_text(f"CPU  {usage * 100:.0f}%  ({os.cpu_count()} threads)")
        self.mem_label.set_text(f"Memory  {used / 2**30:.1f} of {size / 2**30:.1f} GB")
        rows = {row[0]: row.iter for row in self.store}
        now = {}
        for pid, name, seconds, rss in processes():
            share = max(0.0, (seconds - self.seen.get(pid, seconds)) / 2 * 100)
            now[pid] = seconds
            values = [pid, name, share, rss / 2**20]
            if pid in rows:
                self.store.set(rows.pop(pid), [0, 1, 2, 3], values)
            else:
                self.store.append(values)
        for iterator in rows.values():
            self.store.remove(iterator)
        self.seen = now
        return True

    def end_process(self, *_):
        model, iterator = self.tree.get_selection().get_selected()
        if iterator is None:
            return
        pid, name = model[iterator][0], model[iterator][1]
        if common.message(self, f"End {name} (PID {pid})? Unsaved work in it is lost.", True):
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError as err:
                common.message(self, f"Could not end it: {err.strerror}")


if __name__ == "__main__":
    Monitor().run()
