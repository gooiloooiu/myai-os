#!/usr/bin/env bash
# Install Orvyn OS onto a whole disk. ERASES the disk. Run from the live system only.
#   install.sh list
#   install.sh install DISK USERNAME TIMEZONE AUTOLOGIN(yes|no) [--selftest]   (password on stdin)
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Must run as root." >&2; exit 1; }
MEDIUM=${ORVYN_MEDIUM:-/cdrom}
SQUASH=$MEDIUM/casper/filesystem.squashfs
die() { echo "ERROR: $*" >&2; exit 1; }

# Disks that hold the running live system (USB stick, Ventoy drive, DVD).
live_disks() {
  local src
  for src in $(findmnt -rn -o SOURCE "$MEDIUM" 2>/dev/null) /dev/disk/by-label/Ventoy; do
    [[ -b $src ]] && lsblk -srnpo NAME,TYPE "$(readlink -f "$src")" | awk '$2=="disk"{print $1}'
  done
}

# A disk is usable if it is big enough, writable, not the live disk and not in use.
usable() {
  local d=$1
  [[ $(lsblk -dnro TYPE "$d") == disk ]] || return 1
  [[ $(lsblk -dnro RO "$d") == 0 ]] || return 1
  (( $(lsblk -dnbro SIZE "$d") >= 16 * 1024 * 1024 * 1024 )) || return 1
  live_disks | grep -qxF "$d" && return 1
  lsblk -rno MOUNTPOINT "$d" | grep -q . && return 1
  return 0
}

if [[ ${1:-} == list ]]; then
  for d in $(lsblk -dnpo NAME); do
    if usable "$d"; then
      printf '%s\t%s\t%s\n' "$d" "$(lsblk -dnro SIZE "$d")" "$(lsblk -dno MODEL,TRAN "$d" | xargs)"
    fi
  done
  exit 0
fi

[[ ${1:-} == install && $# -ge 5 ]] || die "usage: install.sh install DISK USER TIMEZONE AUTOLOGIN"
DISK=$2 NAME=$3 ZONE=$4 AUTO=$5 TEST=${6:-}
IFS= read -r PASSWORD
[[ -f $SQUASH ]] || die "The live system image was not found. Installing works only from the live USB."
usable "$DISK" || die "$DISK cannot be used (too small, in use, or it is the disk you booted from)."
[[ $NAME =~ ^[a-z][a-z0-9_-]{0,30}$ && $NAME != root ]] || die "Invalid user name."
[[ -f /usr/share/zoneinfo/$ZONE ]] || die "Unknown time zone."
[[ ${#PASSWORD} -ge 4 ]] || die "The password must have at least 4 characters."

T=$(mktemp -d /tmp/orvyn-target.XXXXXX)
cleanup() {
  for m in dev/pts dev proc sys/firmware/efi/efivars sys run boot/efi ""; do
    mountpoint -q "$T/$m" && umount -l "$T/$m" || true
  done
  rmdir "$T" 2>/dev/null || true
}
trap cleanup EXIT

echo "STEP 1/6 Partitioning $DISK"
wipefs -a "$DISK" >/dev/null
parted -s "$DISK" mklabel gpt mkpart bios 1MiB 3MiB set 1 bios_grub on \
  mkpart EFI fat32 3MiB 515MiB set 2 esp on mkpart orvyn ext4 515MiB 100%
partprobe "$DISK"; udevadm settle
P=$DISK; [[ $DISK =~ [0-9]$ ]] && P=${DISK}p
mkfs.vfat -F32 -n ORVYN_EFI "${P}2" >/dev/null
mkfs.ext4 -qF -L orvyn "${P}3"

echo "STEP 2/6 Copying the system (this takes several minutes)"
mount "${P}3" "$T"
unsquashfs -f -n -d "$T" "$SQUASH" >/dev/null
mkdir -p "$T/boot/efi"
mount "${P}2" "$T/boot/efi"

echo "STEP 3/6 Creating your account"
printf 'UUID=%s / ext4 errors=remount-ro 0 1\nUUID=%s /boot/efi vfat umask=0077 0 1\n' \
  "$(blkid -s UUID -o value "${P}3")" "$(blkid -s UUID -o value "${P}2")" > "$T/etc/fstab"
if fallocate -l 4G "$T/swapfile" 2>/dev/null; then
  chmod 600 "$T/swapfile"; mkswap "$T/swapfile" >/dev/null
  echo '/swapfile none swap sw 0 0' >> "$T/etc/fstab"
fi
echo orvyn > "$T/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 orvyn\n::1 localhost ip6-localhost\n' > "$T/etc/hosts"
ln -sf "/usr/share/zoneinfo/$ZONE" "$T/etc/localtime"
echo "$ZONE" > "$T/etc/timezone"
mount --bind /dev "$T/dev"; mount --bind /dev/pts "$T/dev/pts"
mount -t proc proc "$T/proc"; mount -t sysfs sys "$T/sys"; mount -t tmpfs run "$T/run"
[[ -d /sys/firmware/efi/efivars ]] && mount -t efivarfs efivars "$T/sys/firmware/efi/efivars" 2>/dev/null || true
chroot "$T" useradd -m -s /bin/bash -G sudo,adm,cdrom,dip,plugdev,audio,video "$NAME"
printf '%s:%s\n' "$NAME" "$PASSWORD" | chroot "$T" chpasswd
rm -f "$T/etc/lightdm/lightdm.conf.d/50-orvyn.conf"
{ printf '[Seat:*]\nuser-session=orvyn\n'
  [[ $AUTO == yes ]] && printf 'autologin-user=%s\nautologin-user-timeout=0\nautologin-session=orvyn\n' "$NAME"
} > "$T/etc/lightdm/lightdm.conf.d/50-orvyn.conf"
if [[ $TEST == --selftest ]]; then  # automated tests in virtual machines only
  echo "$NAME ALL=(ALL) NOPASSWD:ALL" > "$T/etc/sudoers.d/orvyn-selftest"
  chmod 440 "$T/etc/sudoers.d/orvyn-selftest"
fi

echo "STEP 4/6 Removing live-USB parts"
chroot "$T" dpkg --purge casper >/dev/null
rm -f "$T/etc/casper.conf"

echo "STEP 5/6 Preparing startup files"
cat > "$T/etc/default/grub" <<'GRUB'
GRUB_DEFAULT=0
GRUB_TIMEOUT=3
GRUB_DISTRIBUTOR="Orvyn OS"
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
GRUB_CMDLINE_LINUX=""
GRUB
if [[ ! -e $T/etc/kernel/postinst.d/zz-update-grub ]]; then  # new kernels must appear in the menu
  mkdir -p "$T/etc/kernel/postinst.d" "$T/etc/kernel/postrm.d"
  printf '#!/bin/sh\nexec update-grub\n' > "$T/etc/kernel/postinst.d/zz-update-grub"
  chmod 755 "$T/etc/kernel/postinst.d/zz-update-grub"
  cp "$T/etc/kernel/postinst.d/zz-update-grub" "$T/etc/kernel/postrm.d/"
fi
chroot "$T" update-initramfs -u -k all >/dev/null

echo "STEP 6/6 Installing the boot loader"
chroot "$T" grub-install --target=i386-pc "$DISK"
chroot "$T" grub-install --target=x86_64-efi --efi-directory=/boot/efi \
  --bootloader-id=ubuntu --uefi-secure-boot --no-nvram
mkdir -p "$T/boot/efi/EFI/BOOT"   # fallback path that every UEFI PC tries
cp "$T/boot/efi/EFI/ubuntu/shimx64.efi" "$T/boot/efi/EFI/BOOT/BOOTX64.EFI"
cp "$T/boot/efi/EFI/ubuntu/grubx64.efi" "$T/boot/efi/EFI/ubuntu/mmx64.efi" "$T/boot/efi/EFI/BOOT/"
chroot "$T" update-grub
if [[ -d /sys/firmware/efi/efivars ]]; then
  chroot "$T" efibootmgr -c -d "$DISK" -p 2 -L "Orvyn OS" -l '\EFI\ubuntu\shimx64.efi' >/dev/null ||
    echo "Note: could not add a boot menu entry; choose the drive in the PC's boot menu."
fi
sync
echo "DONE Orvyn OS is installed. Shut down, remove the USB stick and start the computer."
