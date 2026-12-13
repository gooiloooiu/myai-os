# Orvyn OS

A small live desktop system built on the Linux kernel and Ubuntu 24.04 packages.
Its desktop shell, apps, icons, wallpapers and boot screen are in this folder.
Window management (Openbox), effects (picom), the browser (Firefox) and the base
system are third-party open source software.

Build (Ubuntu 24.04): `sudo bash orvyn/build.sh /some/empty/folder`

Test: `python3 orvyn/test/boot_test.py ISO bios-cd|uefi-usb|secureboot-usb results`

Run "Install Orvyn" from the live system to install (erases the chosen drive; no dual boot).
Updates: Settings > Updates, or `orvyn-update`. Desktop updates come from this repository's releases.
