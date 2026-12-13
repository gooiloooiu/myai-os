#!/usr/bin/env bash
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with: sudo bash build-myai-iso.sh"; exit 1; }
[[ ! -e root && ! -e iso ]] || { echo "Run this in a new, empty folder."; exit 1; }
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-common mtools dosfstools
M=http://archive.ubuntu.com/ubuntu
debootstrap --variant=minbase noble root $M
R=$PWD/root
: > $R/etc/apt/sources.list
for s in noble noble-updates noble-security; do echo "deb $M $s main universe restricted multiverse"; done > $R/etc/apt/sources.list
cp -L /etc/resolv.conf $R/etc/resolv.conf
mount --bind /dev $R/dev; mount --bind /dev/pts $R/dev/pts; mount -t proc proc $R/proc; mount -t sysfs sys $R/sys
trap 'for m in dev/pts dev proc sys; do umount -l $R/$m || true; done' EXIT
printf '#!/bin/sh\nexit 101\n' > $R/usr/sbin/policy-rc.d; chmod +x $R/usr/sbin/policy-rc.d
chroot $R apt-get update -q
chroot $R apt-get install -y -q --no-install-recommends linux-generic linux-firmware casper systemd-sysv sudo \
  xorg xfce4 xfce4-terminal xfce4-taskmanager lightdm lightdm-gtk-greeter network-manager network-manager-gnome \
  epiphany-browser htop nvtop pciutils curl ca-certificates zstd dbus-x11 policykit-1-gnome adwaita-icon-theme-full fonts-dejavu \
  librsvg2-common elementary-xfce-icon-theme \
  gnome-software packagekit appstream
echo -e 'export USERNAME="myai"\nexport USERFULLNAME="MyAI"\nexport HOST="myai-os"\nexport BUILD_SYSTEM="Ubuntu"\nexport FLAVOUR="MyAI"' > $R/etc/casper.conf
printf 'network:\n  version: 2\n  renderer: NetworkManager\n' > $R/etc/netplan/01-nm.yaml; chmod 600 $R/etc/netplan/01-nm.yaml
cat > $R/usr/local/bin/myai-chat <<'EOF'
#!/usr/bin/env bash
# First run installs Ollama and a model (needs internet). Later runs just chat.
RAM=$(awk '/MemTotal/{print int($2/1048576)}' /proc/meminfo)
MODEL=llama3.2:1b; (( RAM >= 7 )) && MODEL=llama3.2:3b
fail() { echo; echo "Something went wrong: $1"; read -rp "Press Enter to close."; exit 1; }
if ! command -v ollama >/dev/null; then
  FREE=$(df --output=avail -BG / | tail -1 | tr -dc 0-9)
  echo "First-time setup: downloads several GB. Free space: ${FREE} GB."
  (( FREE >= 12 )) || echo "WARNING: low space. Set up Ventoy persistence (20 GB or more) first."
  read -rp "Continue? [y/N] " a; [[ $a == [yY]* ]] || exit 0
  sudo apt-get update -qq || true
  curl -fsSL https://ollama.com/install.sh -o /tmp/ollama.sh || fail "no internet connection?"
  sh /tmp/ollama.sh || fail "Ollama install"
fi
sudo systemctl start ollama || fail "could not start Ollama"
for i in $(seq 30); do ollama list >/dev/null 2>&1 && break; sleep 1; done
ollama run "$MODEL" || fail "could not run $MODEL"
EOF
chmod 755 $R/usr/local/bin/myai-chat
mkdir -p $R/etc/skel/Desktop
icon() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\nTerminal=false\n' "$2" "$3" "$4" > $R/etc/skel/Desktop/$1.desktop; chmod 755 $R/etc/skel/Desktop/$1.desktop; }
icon ai "AI Chat" "xfce4-terminal --title=AI -x myai-chat" utilities-terminal
icon web "Internet" "epiphany-browser" web-browser
icon google "Google Search" "epiphany-browser https://www.google.com" system-search
icon term "Terminal" "xfce4-terminal" utilities-terminal
icon cpu "CPU and Memory" "xfce4-taskmanager" utilities-system-monitor
icon gpu "GPU Monitor" "xfce4-terminal -x nvtop" video-display
icon store "App Store" "gnome-software" system-software-install
icon net "Network" "nm-connection-editor" network-workgroup
mkdir -p $R/etc/lightdm/lightdm.conf.d $R/etc/xdg/xfce4/xfconf/xfce-perchannel-xml
printf '[Seat:*]\nautologin-user=myai\nautologin-user-timeout=0\nautologin-session=xfce\nuser-session=xfce\n' > $R/etc/lightdm/lightdm.conf.d/50-myai.conf
cat > $R/etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0"><property name="Net" type="empty"><property name="IconThemeName" type="string" value="elementary-xfce"/></property></channel>
EOF
# Logo and wallpaper
mkdir -p $R/usr/share/backgrounds/xfce
cat > $R/usr/share/pixmaps/myai-logo.svg <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">
<defs><linearGradient id="rgb" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff0040"/><stop offset=".2" stop-color="#ff9a00"/><stop offset=".4" stop-color="#f5ff00"/><stop offset=".6" stop-color="#00ff85"/><stop offset=".8" stop-color="#00b3ff"/><stop offset="1" stop-color="#b400ff"/></linearGradient></defs>
<rect width="1920" height="1080" fill="#0b0814"/>
<path d="M0 120C480 -40 1440 280 1920 120" fill="none" stroke="url(#rgb)" stroke-width="10" opacity="0.9"/>
<path d="M0 180C480 20 1440 340 1920 180" fill="none" stroke="url(#rgb)" stroke-width="4" opacity="0.5"/>
<path d="M0 930C480 770 1440 1090 1920 930" fill="none" stroke="url(#rgb)" stroke-width="4" opacity="0.5"/>
<path d="M0 1000C480 840 1440 1160 1920 1000" fill="none" stroke="url(#rgb)" stroke-width="14" opacity="0.9"/>
<circle cx="960" cy="500" r="330" fill="none" stroke="url(#rgb)" stroke-width="30"/>
<circle cx="960" cy="500" r="290" fill="#ffd23f"/>
<path d="M760 355q70-75 150-35M1160 355q-70-75-150-35" fill="none" stroke="#17122b" stroke-width="22" stroke-linecap="round"/>
<circle cx="855" cy="440" r="66" fill="#fff"/><circle cx="1065" cy="440" r="66" fill="#fff"/>
<circle cx="855" cy="440" r="20" fill="#17122b"/><circle cx="1065" cy="440" r="20" fill="#17122b"/>
<ellipse cx="960" cy="640" rx="92" ry="112" fill="#17122b"/>
<ellipse cx="960" cy="705" rx="56" ry="34" fill="#ff5d73"/>
<text x="960" y="920" font-family="DejaVu Sans" font-weight="bold" font-size="96" fill="url(#rgb)" text-anchor="middle">MyAI OS</text>
</svg>
SVG
for f in $R/usr/share/backgrounds/xfce/*; do ln -sf /usr/share/pixmaps/myai-logo.svg "$f"; done
sed -i 's/^Icon=utilities-terminal$/Icon=\/usr\/share\/pixmaps\/myai-logo.svg/' $R/etc/skel/Desktop/ai.desktop
# RGB styling: panels, title bars, menus, terminal and boot menu
mkdir -p $R/etc/skel/.config/gtk-3.0 $R/etc/skel/.config/xfce4/terminal
cat > $R/etc/skel/.config/gtk-3.0/gtk.css <<'CSS'
.xfce4-panel { background-color: #0b0814; background-image: linear-gradient(90deg,#ff0040,#ff9a00,#00c853,#00a6ff,#b400ff); color: #fff; }
.xfce4-panel button, .xfce4-panel label { color: #fff; text-shadow: 0 1px 2px #000; }
headerbar, menubar { border-bottom: 3px solid; border-image: linear-gradient(90deg,#ff0040,#ff9a00,#f5ff00,#00ff85,#00b3ff,#b400ff) 1; }
menu { border: 2px solid #b400ff; }
menuitem:hover { background-image: linear-gradient(90deg,#ff0040,#b400ff,#00a6ff); color: #fff; }
CSS
cat > $R/etc/skel/.config/xfce4/terminal/terminalrc <<'CONF'
[Configuration]
ColorBackground=#0b0814
ColorForeground=#00ffd5
ColorCursor=#ff00aa
ColorPalette=#1a1a2e;#ff0040;#00ff85;#f5ff00;#00a6ff;#b400ff;#00ffd5;#dddddd;#555577;#ff5c8a;#7dffc0;#fbff80;#6fcbff;#d580ff;#80ffee;#ffffff
CONF
echo "PS1='\[\e[1;31m\]\u\[\e[33m\]@\[\e[32m\]\h \[\e[36m\]\w \[\e[35m\]\$ \[\e[0m\]'" >> $R/etc/skel/.bashrc
# App Store may install software without a password, as sudo already can
mkdir -p $R/etc/polkit-1/rules.d
cat > $R/etc/polkit-1/rules.d/49-myai-store.rules <<'RULES'
polkit.addRule(function(action, subject) {
  if (action.id.indexOf("org.freedesktop.packagekit.") == 0 && subject.isInGroup("sudo")) return polkit.Result.YES;
});
RULES
# Make it smaller
rm -rf $R/usr/share/doc/* $R/usr/share/man/*
find $R/usr/share/locale -mindepth 1 -maxdepth 1 ! -name 'en*' ! -name locale.alias -exec rm -rf {} +
chroot $R update-initramfs -u
chroot $R apt-get update -q
chroot $R apt-get clean
rm $R/usr/sbin/policy-rc.d
ln -sf ../run/systemd/resolve/stub-resolv.conf $R/etc/resolv.conf
: > $R/etc/machine-id
for m in dev/pts dev proc sys; do umount -l $R/$m; done; trap - EXIT
mkdir -p iso/casper iso/boot/grub iso/.disk
cp $(ls $R/boot/vmlinuz-* | sort -V | tail -1) iso/casper/vmlinuz
cp $(ls $R/boot/initrd.img-* | sort -V | tail -1) iso/casper/initrd
mksquashfs $R iso/casper/filesystem.squashfs -comp xz -b 1M -noappend -no-progress
du -sx --block-size=1 $R | cut -f1 > iso/casper/filesystem.size
echo "MyAI OS 1.0 amd64" > iso/.disk/info
cat > iso/boot/grub/grub.cfg <<'EOF'
set timeout=5
set color_normal=light-cyan/black
set menu_color_normal=light-magenta/black
set menu_color_highlight=black/light-green
menuentry "MyAI OS" {
  linux /casper/vmlinuz boot=casper ignore_uuid quiet splash ---
  initrd /casper/initrd
}
menuentry "MyAI OS (with persistence)" {
  linux /casper/vmlinuz boot=casper ignore_uuid persistent quiet splash ---
  initrd /casper/initrd
}
menuentry "MyAI OS (safe graphics)" {
  linux /casper/vmlinuz boot=casper ignore_uuid nomodeset ---
  initrd /casper/initrd
}
EOF
grub-mkrescue -o myai-os.iso iso -- -volid MYAIOS
echo BUILD-DONE
