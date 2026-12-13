#!/usr/bin/env bash
# Build the Orvyn OS live ISO. Run on Ubuntu 24.04:  sudo bash orvyn/build.sh [workdir]
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
SRC=$(cd "$(dirname "$0")" && pwd)
WORK=$(realpath -m "${1:-$PWD/orvyn-work}")
[[ ! -e $WORK/root ]] || { echo "$WORK/root exists; choose an empty work folder." >&2; exit 1; }
mkdir -p "$WORK" && cd "$WORK"
R=$WORK/root ISO=$WORK/iso OUT=$WORK/orvyn-os-1.0-amd64.iso
MIRROR=http://archive.ubuntu.com/ubuntu
export DEBIAN_FRONTEND=noninteractive

echo "==> Build tools"
apt-get update -q
apt-get install -y -q debootstrap squashfs-tools xorriso mtools dosfstools librsvg2-bin \
  grub-common grub-pc-bin grub-efi-amd64-signed shim-signed

echo "==> Base system"
debootstrap --variant=minbase noble "$R" "$MIRROR"
for s in noble noble-updates noble-security; do
  echo "deb $MIRROR $s main universe restricted multiverse"
done > "$R/etc/apt/sources.list"
cp -L /etc/resolv.conf "$R/etc/resolv.conf"
unmount_all() { for m in dev/pts dev proc sys; do mountpoint -q "$R/$m" && umount -l "$R/$m" || true; done; }
trap unmount_all EXIT
mount --bind /dev "$R/dev"; mount --bind /dev/pts "$R/dev/pts"
mount -t proc proc "$R/proc"; mount -t sysfs sys "$R/sys"
printf '#!/bin/sh\nexit 101\n' > "$R/usr/sbin/policy-rc.d"; chmod +x "$R/usr/sbin/policy-rc.d"

echo "==> Packages"
in_root() { chroot "$R" "$@"; }
in_root apt-get update -q
in_root apt-get install -y -q --no-install-recommends \
  linux-generic linux-firmware intel-microcode amd64-microcode firmware-sof-signed casper \
  systemd-sysv systemd-resolved systemd-timesyncd libpam-systemd dbus-user-session sudo \
  plymouth plymouth-themes xserver-xorg xinit x11-xserver-utils libgl1-mesa-dri \
  lightdm lightdm-gtk-greeter openbox picom wmctrl \
  network-manager network-manager-gnome wpasupplicant wireless-regdb \
  pipewire pipewire-pulse wireplumber alsa-utils polkitd pkexec policykit-1-gnome \
  udisks2 udiskie gvfs gvfs-backends spice-vdagent qemu-guest-agent open-vm-tools-desktop \
  python3 python3-gi python3-gi-cairo python3-cairo gir1.2-gtk-3.0 gir1.2-vte-2.91 \
  gir1.2-wnck-3.0 gir1.2-gdkpixbuf-2.0 librsvg2-common adwaita-icon-theme fonts-inter \
  fonts-dejavu-core curl ca-certificates zstd pciutils usbutils xdg-utils xdg-user-dirs

# Firefox from Mozilla's official package source (Ubuntu's own is a snap).
install -d "$R/etc/apt/keyrings"
curl -fsSL --retry 3 https://packages.mozilla.org/apt/repo-signing-key.gpg \
  -o "$R/etc/apt/keyrings/packages.mozilla.org.asc"
echo 'deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main' \
  > "$R/etc/apt/sources.list.d/mozilla.list"
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > "$R/etc/apt/preferences.d/mozilla"
in_root apt-get update -q
in_root apt-get install -y -q --no-install-recommends firefox

echo "==> Orvyn desktop, artwork and identity"
cp -r "$SRC/rootfs/." "$R/"
install -d "$R/usr/lib/python3/dist-packages/orvyn"
install -m 644 "$SRC"/src/orvyn/*.py "$R/usr/lib/python3/dist-packages/orvyn/"
python3 "$SRC/assets/generate.py" "$WORK/art"
install -d "$R/usr/share/orvyn" "$R/usr/share/icons/Orvyn/scalable/apps" "$R/usr/share/plymouth/themes/orvyn"
cp -r "$WORK/art/wallpapers" "$R/usr/share/orvyn/"
cp "$WORK"/art/icons/*.svg "$R/usr/share/icons/Orvyn/scalable/apps/"
printf '[Icon Theme]\nName=Orvyn\nInherits=Adwaita\nDirectories=scalable/apps\n\n[scalable/apps]\nSize=64\nMinSize=8\nMaxSize=512\nType=Scalable\n' \
  > "$R/usr/share/icons/Orvyn/index.theme"
for n in back logo name dot; do
  rsvg-convert "$WORK/art/plymouth/$n.svg" -o "$R/usr/share/plymouth/themes/orvyn/$n.png"
done
cp "$SRC"/plymouth/orvyn.{plymouth,script} "$R/usr/share/plymouth/themes/orvyn/"
in_root update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth \
  /usr/share/plymouth/themes/orvyn/orvyn.plymouth 200
in_root update-alternatives --set default.plymouth /usr/share/plymouth/themes/orvyn/orvyn.plymouth
echo "FRAMEBUFFER=y" > "$R/etc/initramfs-tools/conf.d/splash"

cat > "$R/etc/os-release" <<'OS'
PRETTY_NAME="Orvyn OS 1.0"
NAME="Orvyn OS"
ID=orvyn
ID_LIKE="ubuntu debian"
VERSION="1.0"
VERSION_ID="1.0"
VERSION_CODENAME=noble
UBUNTU_CODENAME=noble
OS
printf 'DISTRIB_ID=Orvyn\nDISTRIB_RELEASE=1.0\nDISTRIB_CODENAME=noble\nDISTRIB_DESCRIPTION="Orvyn OS 1.0"\n' > "$R/etc/lsb-release"
echo 'Orvyn OS 1.0 \n \l' > "$R/etc/issue"
printf 'export USERNAME="orvyn"\nexport USERFULLNAME="Orvyn"\nexport HOST="orvyn"\nexport BUILD_SYSTEM="Ubuntu"\nexport FLAVOUR="Orvyn"\n' > "$R/etc/casper.conf"
install -d "$R/etc/lightdm/lightdm.conf.d"
printf '[Seat:*]\nautologin-user=orvyn\nautologin-user-timeout=0\nautologin-session=orvyn\nuser-session=orvyn\n' \
  > "$R/etc/lightdm/lightdm.conf.d/50-orvyn.conf"
printf 'network:\n  version: 2\n  renderer: NetworkManager\n' > "$R/etc/netplan/01-orvyn.yaml"
chmod 600 "$R/etc/netplan/01-orvyn.yaml"

echo "==> Initramfs and cleanup"
in_root update-initramfs -u
in_root apt-get clean
rm -rf "$R"/usr/share/doc/* "$R"/usr/share/man/* "$R"/var/lib/apt/lists/*
rm "$R/usr/sbin/policy-rc.d"
ln -sf ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
: > "$R/etc/machine-id"
in_root dpkg-query -W -f='${Package} ${Version}\n' > "$WORK/packages.txt"
unmount_all
! grep -q " $R/" /proc/mounts || { echo "Mounts remain under $R" >&2; exit 1; }

echo "==> ISO contents"
mkdir -p "$ISO"/{casper,boot/grub/i386-pc,EFI/boot,.disk}
cp "$(ls "$R"/boot/vmlinuz-* | sort -V | tail -1)" "$ISO/casper/vmlinuz"
cp "$(ls "$R"/boot/initrd.img-* | sort -V | tail -1)" "$ISO/casper/initrd"
mksquashfs "$R" "$ISO/casper/filesystem.squashfs" -comp xz -b 1M -noappend -no-progress
du -sx --block-size=1 "$R" | cut -f1 > "$ISO/casper/filesystem.size"
echo "Orvyn OS 1.0 amd64" > "$ISO/.disk/info"
cat > "$ISO/boot/grub/grub.cfg" <<'GRUB'
set timeout=5
set color_normal=light-gray/black
set menu_color_highlight=black/light-cyan
menuentry "Orvyn OS" {
  linux /casper/vmlinuz boot=casper noprompt quiet splash ---
  initrd /casper/initrd
}
menuentry "Orvyn OS (keep my files - needs persistence)" {
  linux /casper/vmlinuz boot=casper noprompt persistent quiet splash ---
  initrd /casper/initrd
}
menuentry "Orvyn OS (safe graphics)" {
  linux /casper/vmlinuz boot=casper noprompt nomodeset ---
  initrd /casper/initrd
}
GRUB
cp /usr/lib/shim/shimx64.efi.signed.latest "$ISO/EFI/boot/bootx64.efi"
cp /usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed "$ISO/EFI/boot/grubx64.efi"
cp /usr/lib/shim/mmx64.efi "$ISO/EFI/boot/mmx64.efi"
truncate -s 8M efi.img
mkfs.vfat -n ORVYN_EFI efi.img >/dev/null
mmd -i efi.img ::/EFI ::/EFI/boot
mcopy -i efi.img "$ISO"/EFI/boot/* ::/EFI/boot/
cp /usr/lib/grub/i386-pc/*.mod /usr/lib/grub/i386-pc/*.lst "$ISO/boot/grub/i386-pc/"
grub-mkimage -O i386-pc-eltorito -p /boot/grub -o "$ISO/boot/grub/i386-pc/eltorito.img" \
  biosdisk iso9660 normal linux search configfile part_gpt part_msdos all_video
(cd "$ISO" && find . -type f ! -name md5sum.txt ! -name eltorito.img -print0 | sort -z | xargs -0 md5sum > md5sum.txt)

echo "==> Writing the ISO"
xorriso -as mkisofs -r -J -joliet-long -iso-level 3 -V ORVYN_OS -o "$OUT" \
  --grub2-mbr /usr/lib/grub/i386-pc/boot_hybrid.img --protective-msdos-label -partition_offset 16 \
  -append_partition 2 0xef efi.img -appended_part_as_gpt \
  -b boot/grub/i386-pc/eltorito.img -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
  -eltorito-alt-boot -e '--interval:appended_partition_2:all::' -no-emul-boot "$ISO"
(cd "$WORK" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256")
echo "==> Built $OUT"
