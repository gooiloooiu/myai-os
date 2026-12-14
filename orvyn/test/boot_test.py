#!/usr/bin/env python3
"""Boot the ISO in QEMU, collect the in-system self-test results and screenshots.

Usage: boot_test.py ISO MODE OUTDIR
MODE: bios-cd | uefi-usb | secureboot-usb | install | disk-secureboot | disk-bios
      ventoy-uefi | ventoy-bios  (give a Ventoy disk image instead of the ISO)
"install" installs to a virtual drive; the "disk-" modes then boot that drive without the ISO.
Exit code 0 only if every test passed and the machine powered off cleanly.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import time

REQUIRED = ["shell", "welcome", "launcher", "app-files", "app-terminal", "app-notes",
            "app-assistant", "app-monitor", "app-settings", "app-web", "network", "audio",
            "services"]


INSTALL_REQUIRED = ["shell", "welcome", "installer-window", "install"]
DISK = "/tmp/orvyn-disk.qcow2"


class Qmp:
    def __init__(self, path):
        for _ in range(100):
            try:
                self.sock = socket.socket(socket.AF_UNIX)
                self.sock.connect(path)
                break
            except OSError:
                time.sleep(0.2)
        self.file = self.sock.makefile("rw")
        self.file.readline()
        self.command("qmp_capabilities")

    def command(self, name, **args):
        self.file.write(json.dumps({"execute": name, "arguments": args}) + "\n")
        self.file.flush()
        while True:
            reply = json.loads(self.file.readline())
            if "return" in reply or "error" in reply:
                return reply


def main(iso, mode, out):
    os.makedirs(out, exist_ok=True)
    serial, sock = f"{out}/{mode}-serial.log", f"/tmp/qmp-{mode}.sock"
    accel = ["-enable-kvm", "-cpu", "host"] if os.access("/dev/kvm", os.W_OK) else []
    cmd = ["qemu-system-x86_64", *accel, "-m", "4096", "-smp", "2",
           "-display", "none", "-vga", "std", "-no-reboot",
           "-serial", f"file:{serial}", "-qmp", f"unix:{sock},server,nowait",
           "-fw_cfg", f"name=opt/orvyn/selftest,string={'install' if mode == 'install' else '1'}",
           "-nic", "user,model=virtio-net-pci",
           "-audiodev", "none,id=a0", "-device", "intel-hda", "-device", "hda-duplex,audiodev=a0"]
    secure_mode = mode in ("secureboot-usb", "install", "disk-secureboot")
    if mode == "install":
        subprocess.run(["qemu-img", "create", "-f", "qcow2", DISK, "24G"], check=True)
    if mode == "install" or mode.startswith("disk-"):
        cmd += ["-drive", f"if=none,id=hd,format=qcow2,file={DISK}" + (",snapshot=on" if mode.startswith("disk-") else ""),
                "-device", "virtio-blk-pci,drive=hd" + (",bootindex=0" if mode.startswith("disk-") else "")]
    if secure_mode:
        shutil.copy("/usr/share/OVMF/OVMF_VARS_4M.ms.fd", f"/tmp/vars-{mode}.fd")
        cmd += ["-machine", "q35,smm=on", "-global", "driver=cfi.pflash01,property=secure,value=on",
                "-drive", "if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd",
                "-drive", f"if=pflash,format=raw,file=/tmp/vars-{mode}.fd"]
    elif mode in ("uefi-usb", "ventoy-uefi"):
        shutil.copy("/usr/share/OVMF/OVMF_VARS_4M.fd", f"/tmp/vars-{mode}.fd")
        cmd += ["-machine", "q35",
                "-drive", "if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd",
                "-drive", f"if=pflash,format=raw,file=/tmp/vars-{mode}.fd"]
    if mode.startswith("ventoy-"):
        cmd += ["-device", "qemu-xhci", "-drive", f"if=none,id=stick,format=raw,snapshot=on,file={iso}",
                "-device", "usb-storage,drive=stick,bootindex=0,removable=on"]
    elif mode.endswith("usb") or mode == "install":  # same path a USB stick takes on a real PC
        cmd += ["-device", "qemu-xhci", "-drive", f"if=none,id=stick,format=raw,readonly=on,file={iso}",
                "-device", "usb-storage,drive=stick,bootindex=0,removable=on"]
    elif not mode.startswith("disk-"):
        cmd += ["-cdrom", iso, "-boot", "d"]

    vm = subprocess.Popen(cmd)
    qmp = Qmp(sock)
    start, seen, splash = time.monotonic(), 0, 0

    def screenshot(name):
        qmp.command("screendump", filename=os.path.abspath(f"{out}/{mode}-{name}.ppm"))

    lines, done_at = [], None
    while vm.poll() is None and time.monotonic() - start < (2100 if mode == "install" else 1200):
        time.sleep(1)
        elapsed = time.monotonic() - start
        if not lines and splash < 30 and elapsed > 8 + splash * 2:
            screenshot(f"boot{splash:02d}")
            splash += 1
        try:
            with open(serial, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
        except OSError:
            continue
        # UEFI firmware may leave screen codes on the same line, before our text.
        found = [l[l.index("ORVYN-"):].strip() for l in text.split("\n")[:-1] if "ORVYN-" in l]
        for line in found[seen:]:
            print(f"[{mode} {elapsed:4.0f}s] {line}", flush=True)
            if line.startswith("ORVYN-SHOT "):
                screenshot(line.split()[1])
        seen, lines = len(found), found
        if done_at is None and any(l.startswith("ORVYN-DONE") for l in lines):
            done_at = time.monotonic()
        if done_at and time.monotonic() - done_at > 150:
            break  # the machine should have powered off long ago

    clean = vm.poll() is not None
    if not clean:
        screenshot("timeout")
        time.sleep(2)
        vm.kill()
    passed = {l.split()[1] for l in lines if l.startswith("ORVYN-TEST ") and l.split()[2] == "PASS"}
    required = INSTALL_REQUIRED if mode == "install" else REQUIRED + ["updater-present"]
    if mode.startswith("disk-"):
        required = required + ["installed", "apt-update"]
    if mode != "install":
        required = required + ["click-welcome-button", "click-dock", "click-launcher", "click-in-app",
                               "click-close", "desktop-never-crashed"]
    missing = [t for t in required if t not in passed]
    firmware = "firmware=bios" if "bios" in mode else "firmware=uefi"
    secure = "secureboot=on" if secure_mode else "secureboot=off"
    booted = any(l.startswith("ORVYN-BOOT") and firmware in l and secure in l for l in lines)
    ok = clean and booted and not missing and any(l == "ORVYN-DONE failures=0" for l in lines)
    with open(f"{out}/report-{mode}.txt", "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + f"\nRESULT {mode}: {'PASS' if ok else 'FAIL'} "
                 f"(clean_poweroff={clean} firmware_ok={booted} missing={missing})\n")
    print(open(f"{out}/report-{mode}.txt", encoding="utf-8").read().splitlines()[-1])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:4]))
