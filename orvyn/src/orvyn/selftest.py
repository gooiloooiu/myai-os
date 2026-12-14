"""Automated in-system test. Does nothing unless a virtual machine asks for it.

The test harness passes `-fw_cfg name=opt/orvyn/selftest,string=1` to QEMU.
Results are written to the serial port, then the machine powers off.
"""
import os
import subprocess
import time

from . import common

FLAG = "/sys/firmware/qemu_fw_cfg/by_name/opt/orvyn/selftest/raw"


def requested():
    subprocess.run(["sudo", "-n", "modprobe", "qemu_fw_cfg"], capture_output=True)
    value = common.output(["sudo", "-n", "cat", FLAG])[1].strip()
    return value if value in ("1", "install") else None


def report(text):
    subprocess.run(["sudo", "-n", "tee", "/dev/ttyS0"], input=f"ORVYN-{text}\n",
                   text=True, capture_output=True)


def windows():
    return common.output(["wmctrl", "-lx"])[1].lower()


def wait_for(check, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return True
        time.sleep(1)
    return False


def shot(name):
    time.sleep(4)
    report(f"SHOT {name}")
    time.sleep(8)


def secure_boot():
    path = "/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
    try:
        with open(path, "rb") as fh:
            return "on" if fh.read()[-1] == 1 else "off"
    except OSError:
        return "off"


def geometry(title):
    """Position and size of a visible window's contents, as the mouse sees it."""
    ids = common.output(["xdotool", "search", "--onlyvisible", "--name", f"^{title}$"])[1].split()
    if not ids:
        return None
    info = dict(row.strip().split(":", 1) for row in
                common.output(["xwininfo", "-id", ids[0]])[1].splitlines() if ":" in row)
    try:
        return tuple(int(info[k]) for k in
                     ("Absolute upper-left X", "Absolute upper-left Y", "Width", "Height"))
    except (KeyError, ValueError):
        return None


def click(x, y):
    common.output(["xdotool", "mousemove", str(x), str(y)])
    time.sleep(0.4)
    common.output(["xdotool", "click", "1"])
    time.sleep(2)


def click_tests(check, shot):
    """Use the desktop with real mouse clicks, the way a person does."""
    screen = common.Gdk.Screen.get_default()
    width, height = screen.get_width(), screen.get_height()

    def gone(name):
        return wait_for(lambda: name not in windows(), 20)

    def opened(name):
        return wait_for(lambda: name in windows(), 60)

    box = geometry("Welcome")
    if box:
        click(box[0] + box[2] // 2, box[1] + box[3] - 42)
    check("click-welcome-button", bool(box) and gone("orvyn-welcome"))

    box = geometry("Orvyn Dock")
    if box:
        click(box[0] + 85, box[1] + box[3] // 2)
    check("click-dock", bool(box) and opened("orvyn-files"))
    subprocess.run(["pkill", "-f", "orvyn.files"])
    gone("orvyn-files")

    click(35, 17)
    shot("click-launcher")
    # The live system has a third row (Install Orvyn), which moves the Settings tile up.
    click(width // 2 + 64, height // 2 + (-3 if common.LIVE else 73))
    check("click-launcher", opened("orvyn-settings"))
    time.sleep(3)

    box = geometry("Settings")
    if box:
        click(box[0] + 208, box[1] + 80)  # the "Ember" accent button
    check("click-in-app", wait_for(lambda: common.load_config()["accent"] == "Ember", 15))
    shot("click-in-app")
    if box:
        click(box[0] + 143, box[1] + 80)  # back to "Teal"
        click(box[0] + box[2] - 16, box[1] - 15)  # the close button in the title bar
    check("click-close", bool(box) and gone("orvyn-settings"))

    click(width - 21, 17)  # power menu
    shot("click-power-menu")
    common.output(["xdotool", "key", "Escape"])


def main():
    mode = requested()
    if not mode:
        return
    failures = []

    def check(name, passed, detail=""):
        report(f"TEST {name} {'PASS' if passed else 'FAIL'} {detail}".rstrip())
        if not passed:
            failures.append(name)

    report(f"BOOT firmware={'uefi' if os.path.isdir('/sys/firmware/efi') else 'bios'} "
           f"secureboot={secure_boot()}")
    check("shell", wait_for(lambda: all(n in windows() for n in
                                        ("orvyn desktop", "orvyn bar", "orvyn dock")), 90))
    check("welcome", wait_for(lambda: "orvyn-welcome" in windows(), 60))
    shot("welcome")
    if mode == "install":
        subprocess.run(["pkill", "-f", "orvyn.welcome"])
        common.launch("installer")
        check("installer-window", wait_for(lambda: "orvyn-installer" in windows(), 60))
        shot("installer")
        done = subprocess.run(["sudo", "-n", "/usr/lib/orvyn/install.sh", "install", "/dev/vda",
                               "tester", "UTC", "yes", "--selftest"], input="test-password\n",
                              capture_output=True, text=True, timeout=1500)
        for row in (done.stdout + done.stderr).splitlines()[-40:]:
            report(f"LOG {row}")
        check("install", done.returncode == 0)
        report(f"DONE failures={len(failures)} {' '.join(failures)}".rstrip())
        time.sleep(2)
        subprocess.run(["systemctl", "poweroff"])
        return
    pidfile = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "orvyn-shell.pid")
    with open(pidfile, encoding="ascii") as fh:
        first_pid = fh.read()
    click_tests(check, shot)
    subprocess.run(["pkill", "-f", "orvyn.welcome"])
    time.sleep(2)
    shot("desktop")

    pidfile = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "orvyn-shell.pid")
    with open(pidfile, encoding="ascii") as fh:
        shell_pid = int(fh.read())
    os.kill(shell_pid, 10)  # SIGUSR1 opens the launcher
    check("launcher", wait_for(lambda: "orvyn launcher" in windows(), 30))
    shot("launcher")
    os.kill(shell_pid, 10)
    time.sleep(2)

    for module in ("files", "terminal", "notes", "assistant", "monitor", "settings", "web"):
        wanted = "firefox" if module == "web" else f"orvyn-{module}"
        common.launch(module)
        opened = wait_for(lambda: wanted in windows(), 120)
        time.sleep(3)
        check(f"app-{module}", opened and wanted in windows())
        if opened:
            shot(module)
        subprocess.run(["pkill", "-f", "firefox" if module == "web" else f"orvyn.{module}"])
        wait_for(lambda: wanted not in windows(), 30)

    check("network", wait_for(lambda: common.output(
        ["nmcli", "-t", "-f", "STATE", "general"])[1].startswith("connected"), 60))
    check("audio", wait_for(lambda: common.output(
        ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])[0] == 0, 30))
    failed = common.output(["systemctl", "--failed", "--no-legend", "--plain"])[1].strip()
    check("services", not failed, " | ".join(failed.splitlines()))
    if not common.LIVE:
        check("installed", common.output(["findmnt", "-no", "FSTYPE", "/"])[1].strip() == "ext4")
        check("apt-update", common.output(["sudo", "-n", "apt-get", "update"], 300)[0] == 0)
    check("updater-present", common.output(["dpkg-query", "-W", "orvyn-desktop"])[0] == 0)
    with open(pidfile, encoding="ascii") as fh:
        check("desktop-never-crashed", fh.read() == first_pid)
    memory = {}
    with open("/proc/meminfo", encoding="ascii") as fh:
        for row in fh:
            memory[row.split(":")[0]] = int(row.split()[1])
    report(f"INFO memory-used-mb={(memory['MemTotal'] - memory['MemAvailable']) // 1024}")
    report(f"DONE failures={len(failures)} {' '.join(failures)}".rstrip())
    time.sleep(2)
    subprocess.run(["systemctl", "poweroff"])


if __name__ == "__main__":
    main()
