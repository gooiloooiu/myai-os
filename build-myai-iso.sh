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
  gnome-software packagekit appstream \
  zenity x11-xserver-utils speedtest-cli iperf3 mtr-tiny ethtool iputils-ping gvfs-backends gvfs-fuse smbclient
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
icon themes "RGB Themes" "myai-rgb" preferences-desktop-theme
icon lights "RGB Lights" "/opt/openrgb/AppRun" preferences-desktop-color
icon lan "LAN Check" "xfce4-terminal -x myai-lan" network-wired
icon share "LAN File Share" "thunar network:///" folder-remote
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
# RGB Themes app and extra wallpapers
cat > $R/usr/local/bin/myai-rgb <<'MYAIRGB'
#!/usr/bin/env bash
# MyAI RGB Themes: pick colors and a wallpaper style.
# myai-rgb --svg STYLE C1 C2 C3   prints a wallpaper

svg() {
  local style=$1 a=$2 b=$3 c=$4 i x y
  echo '<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">'
  echo "<defs><linearGradient id=\"g\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"0\" x2=\"1920\" y2=\"1080\"><stop offset=\"0\" stop-color=\"$a\"/><stop offset=\".5\" stop-color=\"$b\"/><stop offset=\"1\" stop-color=\"$c\"/></linearGradient></defs>"
  echo '<rect width="1920" height="1080" fill="#0b0814"/>'
  case $style in
    Waves) for i in $(seq 0 11); do y=$((120 + i*76)); echo "<path d=\"M0 $y C480 $((y-220)) 1440 $((y+220)) 1920 $y\" fill=\"none\" stroke=\"url(#g)\" stroke-width=\"$((3 + i%3*5))\"/>"; done ;;
    Grid) echo '<circle cx="960" cy="520" r="260" fill="url(#g)"/><rect y="640" width="1920" height="440" fill="#0b0814"/>'
      for y in 640 668 706 756 820 900 1000; do echo "<rect y=\"$y\" width=\"1920\" height=\"4\" fill=\"url(#g)\"/>"; done
      for i in $(seq -10 10); do echo "<line x1=\"$((960 + i*60))\" y1=\"640\" x2=\"$((960 + i*360))\" y2=\"1080\" stroke=\"url(#g)\" stroke-width=\"4\"/>"; done ;;
    Hexagons) for y in $(seq 0 156 1092); do for x in $(seq 0 180 1980); do
        echo "<path d=\"M$x $((y-52))l45 26v52l-45 26l-45-26v-52z\" fill=\"none\" stroke=\"url(#g)\" stroke-width=\"4\"/>"
        echo "<path d=\"M$((x+90)) $((y+26))l45 26v52l-45 26l-45-26v-52z\" fill=\"none\" stroke=\"url(#g)\" stroke-width=\"4\"/>"; done; done ;;
    Rings) for i in $(seq 1 14); do echo "<circle cx=\"960\" cy=\"540\" r=\"$((i*80))\" fill=\"none\" stroke=\"url(#g)\" stroke-width=\"$((2 + i%4*6))\"/>"; done ;;
    *) echo '<circle cx="960" cy="500" r="330" fill="none" stroke="url(#g)" stroke-width="30"/><circle cx="960" cy="500" r="290" fill="#ffd23f"/>
<path d="M760 355q70-75 150-35M1160 355q-70-75-150-35" fill="none" stroke="#17122b" stroke-width="22" stroke-linecap="round"/>
<circle cx="855" cy="440" r="66" fill="#fff"/><circle cx="1065" cy="440" r="66" fill="#fff"/><circle cx="855" cy="440" r="20" fill="#17122b"/><circle cx="1065" cy="440" r="20" fill="#17122b"/>
<ellipse cx="960" cy="640" rx="92" ry="112" fill="#17122b"/><ellipse cx="960" cy="705" rx="56" ry="34" fill="#ff5d73"/>
<text x="960" y="930" font-family="DejaVu Sans" font-weight="bold" font-size="96" fill="url(#g)" text-anchor="middle">MyAI OS</text>' ;;
  esac
  echo '</svg>'
}
[[ ${1:-} == --svg ]] && { svg "$2" "$3" "$4" "$5"; exit; }

theme=$(zenity --list --title="RGB Themes" --text="Pick your colors" --column="Theme" --height=340 \
  Rainbow Cyberpunk Toxic Lava Ice Custom) || exit 0
case $theme in
  Rainbow) a='#ff0040' b='#00c853' c='#b400ff' ;;
  Cyberpunk) a='#ff00aa' b='#7a00ff' c='#00e5ff' ;;
  Toxic) a='#39ff14' b='#00c2a8' c='#d4ff00' ;;
  Lava) a='#ff1a00' b='#ff7a00' c='#ffd000' ;;
  Ice) a='#00f0ff' b='#2979ff' c='#b3e5ff' ;;
  Custom)
    pick() { local v; v=$(zenity --color-selection --title="$1") || return 1
      if [[ $v == rgb* ]]; then IFS=', ' read -ra n <<<"${v//[^0-9,]/}"; printf '#%02x%02x%02x' "${n[@]:0:3}"; else echo "#${v:1:2}${v: -10:2}${v: -6:2}"; fi; }
    a=$(pick "First color") && b=$(pick "Second color") && c=$(pick "Third color") || exit 0 ;;
  *) exit 0 ;;
esac
style=$(zenity --list --title="RGB Themes" --text="Pick a wallpaper" --column="Style" --height=320 \
  Face Waves Grid Hexagons Rings) || exit 0

dir=$HOME/.local/share/myai; mkdir -p "$dir" "$HOME/.config/gtk-3.0"
rm -f "$dir"/wall-*.svg
wall=$dir/wall-$(date +%s).svg
svg "$style" "$a" "$b" "$c" > "$wall"
props=$(xfconf-query -c xfce4-desktop -l | grep last-image)
[[ -n $props ]] || props=$(xrandr | awk '/ connected/{print "/backdrop/screen0/monitor"$1"/workspace0/last-image"}')
for p in $props; do xfconf-query -c xfce4-desktop -p "$p" -n -t string -s "$wall"; done
cat > "$HOME/.config/gtk-3.0/gtk.css" <<CSS
.xfce4-panel { background-color: #0b0814; background-image: linear-gradient(90deg,$a,$b,$c); color: #fff; }
.xfce4-panel button, .xfce4-panel label { color: #fff; text-shadow: 0 1px 2px #000; }
headerbar, menubar { border-bottom: 3px solid; border-image: linear-gradient(90deg,$a,$b,$c) 1; }
menu { border: 2px solid $b; }
menuitem:hover { background-image: linear-gradient(90deg,$a,$b,$c); color: #fff; }
CSS
xfdesktop --reload
xfce4-panel -r
MYAIRGB
chmod 755 $R/usr/local/bin/myai-rgb
mkdir -p $R/usr/share/backgrounds/myai
for style in Face Waves Grid Hexagons Rings; do
  $R/usr/local/bin/myai-rgb --svg $style '#ff0040' '#00c853' '#b400ff' > $R/usr/share/backgrounds/myai/$style.svg
done
# OpenRGB (official release) for PC lighting
curl -fsSL --retry 3 -o $R/tmp/openrgb.AppImage https://codeberg.org/OpenRGB/OpenRGB/releases/download/release_1.1/OpenRGB_1.1_x86_64_8e16de2.AppImage
chmod 755 $R/tmp/openrgb.AppImage
chroot $R sh -c 'cd /opt && /tmp/openrgb.AppImage --appimage-extract >/dev/null && mv squashfs-root openrgb && chmod -R a+rX openrgb'
rm $R/tmp/openrgb.AppImage
rules=$(find $R/opt/openrgb -name '*openrgb*.rules' | head -1)
[[ -n $rules ]] && cp "$rules" $R/etc/udev/rules.d/60-openrgb.rules || echo "WARNING: no OpenRGB device rules found"
printf 'i2c-dev\n' > $R/etc/modules-load.d/myai-rgb.conf
# LAN tuning and tools
printf 'net.core.default_qdisc=fq\nnet.ipv4.tcp_congestion_control=bbr\n' > $R/etc/sysctl.d/90-myai-net.conf
echo tcp_bbr > $R/etc/modules-load.d/myai-net.conf
cat > $R/usr/local/bin/myai-lan <<'LAN'
#!/usr/bin/env bash
echo "== Connections"; nmcli -f DEVICE,TYPE,STATE,CONNECTION device
for d in /sys/class/net/en*; do [[ -e $d ]] && echo "${d##*/} link speed: $(cat $d/speed 2>/dev/null || echo unknown) Mb/s"; done
echo; echo "== Addresses"; ip -br -4 addr
read -rp "Run an internet speed test? [y/N] " a; [[ $a == [yY]* ]] && speedtest-cli --secure
read -rp "Press Enter to close."
LAN
chmod 755 $R/usr/local/bin/myai-lan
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
