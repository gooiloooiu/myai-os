#!/usr/bin/env python3
"""Orvyn updater.

  orvyn-update check     look for a newer Orvyn desktop package
  orvyn-update desktop   download, verify and install it (needs root)
  orvyn-update system    update Ubuntu packages, kernel and Firefox (needs root)
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request

API = os.environ.get("ORVYN_API",
                     "https://api.github.com/repos/gooiloooiu/myai-os/releases?per_page=100")
NAME = re.compile(r"^orvyn-desktop_([0-9.]+)_all\.deb$")


def installed_version():
    done = subprocess.run(["dpkg-query", "-W", "-f=${Version}", "orvyn-desktop"],
                          capture_output=True, text=True)
    return done.stdout.strip() or "0"


def fetch(url, path):
    with urllib.request.urlopen(url, timeout=60) as reply, open(path, "wb") as out:
        while block := reply.read(1 << 16):
            out.write(block)


def newer(a, b):
    return subprocess.run(["dpkg", "--compare-versions", a, "gt", b]).returncode == 0


def latest():
    """Return (version, deb_url, checksum_url) of the newest release, or None."""
    with urllib.request.urlopen(API, timeout=30) as reply:
        releases = json.load(reply)
    best = None
    for release in releases:
        if release.get("draft") or release.get("prerelease"):
            continue
        if not release.get("tag_name", "").startswith("orvyn-v"):
            continue
        assets = {a["name"]: a["browser_download_url"] for a in release.get("assets", [])}
        for name, url in assets.items():
            match = NAME.match(name)
            if match and name + ".sha256" in assets and (not best or newer(match[1], best[0])):
                best = (match[1], url, assets[name + ".sha256"])
    return best


def check():
    current, found = installed_version(), latest()
    if found and newer(found[0], current):
        print(f"Update available: {found[0]} (you have {current})")
        return found
    print(f"Orvyn desktop is up to date ({current}).")
    return None


def desktop():
    found = check()
    if not found:
        return
    version, url, sum_url = found
    with tempfile.TemporaryDirectory() as folder:
        os.chmod(folder, 0o755)
        path = os.path.join(folder, f"orvyn-desktop_{version}_all.deb")
        fetch(url, path)
        fetch(sum_url, path + ".sha256")
        with open(path + ".sha256", encoding="ascii") as fh:
            expected = fh.read().split()[0]
        with open(path, "rb") as fh:
            actual = hashlib.sha256(fh.read()).hexdigest()
        if actual != expected:
            sys.exit("The download is damaged (checksum mismatch). Nothing was changed.")
        subprocess.run(["apt-get", "install", "-y", path], check=True)
    print("Updated. Log out or restart to load the new version.")


def system():
    if os.path.isdir("/cdrom/casper"):
        sys.exit("You are running from the USB stick. System updates need an installed Orvyn OS.")
    subprocess.run(["apt-get", "update"], check=True)
    subprocess.run(["apt-get", "upgrade", "--with-new-pkgs"], check=True)


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "check"
    if action not in ("check", "desktop", "system"):
        sys.exit(__doc__)
    if action != "check" and os.geteuid() != 0:
        sys.exit("Run with sudo.")
    try:
        {"check": check, "desktop": desktop, "system": system}[action]()
    except (OSError, ValueError, subprocess.CalledProcessError) as err:
        sys.exit(f"Update failed: {err}")


if __name__ == "__main__":
    main()
