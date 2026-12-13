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
  htop nvtop pciutils curl ca-certificates zstd dbus-x11 policykit-1-gnome adwaita-icon-theme-full fonts-dejavu \
  librsvg2-common elementary-xfce-icon-theme \
  gnome-software packagekit appstream \
  zenity x11-xserver-utils speedtest-cli iperf3 mtr-tiny ethtool iputils-ping gvfs-backends gvfs-fuse smbclient \
  dmidecode lm-sensors iw plank gamemode mangohud vulkan-tools mesa-vulkan-drivers libvulkan1 \
  python3-gi python3-gi-cairo python3-cairo gir1.2-gtk-3.0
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
icon web "Internet" "firefox" web-browser
icon chatgpt "ChatGPT" "firefox https://chatgpt.com" internet-chat
icon claude "Claude" "firefox https://claude.ai" internet-chat
icon google "Google Search" "firefox https://www.google.com" system-search
icon term "Terminal" "xfce4-terminal" utilities-terminal
icon cpu "CPU and Memory" "xfce4-taskmanager" utilities-system-monitor
icon gpu "GPU Monitor" "xfce4-terminal -x nvtop" video-display
icon store "App Store" "gnome-software" system-software-install
icon themes "RGB Themes" "myai-rgb" preferences-desktop-theme
icon lights "RGB Lights" "sudo -E /opt/openrgb/AppRun" preferences-desktop-color
icon lan "LAN Check" "xfce4-terminal -x myai-lan" network-wired
icon share "LAN File Share" "thunar network:///" folder-remote
icon check "PC Check" "xfce4-terminal -x myai-pccheck" utilities-system-monitor
icon boost "Game Boost" "xfce4-terminal -x myai-boost" applications-games
icon steam "Steam" "xfce4-terminal -x myai-steam" applications-games
icon layout "Desktop Layout" "myai-layout" preferences-desktop
icon live "Live Wallpaper" "myai-live-toggle" preferences-desktop-wallpaper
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
    City) echo '<circle cx="960" cy="640" r="330" fill="url(#g)"/>'
      for y in 560 610 655 695; do echo "<rect x=\"600\" y=\"$y\" width=\"720\" height=\"$(( (y-500)/14 ))\" fill=\"#0b0814\"/>"; done
      i=0; for x in $(seq 0 110 1870); do h=$((120 + (i*137)%260)); i=$((i+1)); echo "<rect x=\"$x\" y=\"$((820-h))\" width=\"96\" height=\"$h\" fill=\"#140d24\" stroke=\"url(#g)\" stroke-width=\"3\"/>"; done
      echo '<rect y="820" width="1920" height="260" fill="#0b0814"/>'
      for y in 830 860 905 965 1040; do echo "<rect y=\"$y\" width=\"1920\" height=\"5\" fill=\"url(#g)\" opacity=\".7\"/>"; done ;;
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

setwall() {
  local p props
  props=$(xfconf-query -c xfce4-desktop -l | grep last-image)
  [[ -n $props ]] || props=$(xrandr | awk '/ connected/{print "/backdrop/screen0/monitor"$1"/workspace0/last-image"}')
  for p in $props; do xfconf-query -c xfce4-desktop -p "$p" -n -t string -s "$1"; done
}
theme=$(zenity --list --title="RGB Themes" --text="Pick your colors" --column="Theme" --height=340 \
  Rainbow Cyberpunk Toxic Lava 'Neon Sunset' Ice Custom 'My Picture') || exit 0
if [[ $theme == 'My Picture' ]]; then
  f=$(zenity --file-selection --title="Choose a picture") && setwall "$f"
  exit 0
fi
case $theme in
  Rainbow) a='#ff0040' b='#00c853' c='#b400ff' ;;
  Cyberpunk) a='#ff00aa' b='#7a00ff' c='#00e5ff' ;;
  Toxic) a='#39ff14' b='#00c2a8' c='#d4ff00' ;;
  Lava) a='#ff1a00' b='#ff7a00' c='#ffd000' ;;
  'Neon Sunset') a='#ff2e88' b='#ff8a00' c='#6a00ff' ;;
  Ice) a='#00f0ff' b='#2979ff' c='#b3e5ff' ;;
  Custom)
    pick() { local v; v=$(zenity --color-selection --title="$1") || return 1
      if [[ $v == rgb* ]]; then IFS=', ' read -ra n <<<"${v//[^0-9,]/}"; printf '#%02x%02x%02x' "${n[@]:0:3}"; else echo "#${v:1:2}${v: -10:2}${v: -6:2}"; fi; }
    a=$(pick "First color") && b=$(pick "Second color") && c=$(pick "Third color") || exit 0 ;;
  *) exit 0 ;;
esac
style=$(zenity --list --title="RGB Themes" --text="Pick a wallpaper" --column="Style" --height=320 \
  Face Waves Grid Hexagons Rings City) || exit 0

dir=$HOME/.local/share/myai; mkdir -p "$dir" "$HOME/.config/gtk-3.0"
rm -f "$dir"/wall-*.svg
wall=$dir/wall-$(date +%s).svg
svg "$style" "$a" "$b" "$c" > "$wall"
setwall "$wall"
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
for style in Face Waves Grid Hexagons Rings City; do
  $R/usr/local/bin/myai-rgb --svg $style '#ff0040' '#00c853' '#b400ff' > $R/usr/share/backgrounds/myai/$style.svg
done
# OpenRGB (official release) for PC lighting
curl -fsSL --retry 3 -o $R/tmp/openrgb.AppImage https://codeberg.org/OpenRGB/OpenRGB/releases/download/release_1.1/OpenRGB_1.1_x86_64_8e16de2.AppImage
chmod 755 $R/tmp/openrgb.AppImage
chroot $R sh -c 'cd /opt && /tmp/openrgb.AppImage --appimage-extract >/dev/null && mv squashfs-root openrgb && chmod -R a+rX openrgb'
rm $R/tmp/openrgb.AppImage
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
# Gaming tools and desktop layouts
cat > $R/usr/local/bin/myai-pccheck <<'TOOL_EOF'
#!/usr/bin/env bash
# MyAI PC Check: finds common hardware and BIOS bottlenecks. Changes nothing.
[[ $EUID -eq 0 ]] || exec sudo "$0" "$@"
ok() { echo -e "\e[32m OK \e[0m $*"; }
fix() { echo -e "\e[33mFIX \e[0m $*"; }
info() { echo -e "\e[36mINFO\e[0m $*"; }

echo "=== CPU"
info "$(lscpu | sed -n 's/^Model name: *//p'), $(nproc) threads"
t=$(sensors 2>/dev/null | awk '/^(Tctl|Package id 0):/{print $(NF>2 && $1=="Package"?4:2); exit}')
[[ -n $t ]] && info "CPU temperature now: $t"

echo "=== Memory"
info "$(free -g | awk '/^Mem:/{print $2}') GB usable"
m=$(dmidecode -t memory)
n=$(grep -cE '^\s+Size: [0-9]+ [GM]B' <<<"$m")
(( n == 1 )) && fix "Only one RAM stick: add a matching one, in the slots your motherboard manual says (often A2 and B2)."
(( n >= 2 )) && ok "$n RAM sticks. Check the manual that they are in the dual-channel slots."
rated=$(sed -n 's/^\s*Speed: \([0-9]*\) .*/\1/p' <<<"$m" | head -1)
now=$(sed -n 's/^\s*Configured Memory Speed: \([0-9]*\) .*/\1/p' <<<"$m" | head -1)
if [[ -n $now ]]; then
  info "RAM runs at $now MT/s (module reports ${rated:-unknown})"
  if (( now < 3200 )); then fix "BIOS: turn on XMP (also called DOCP or A-XMP). Ryzen 5000 usually does best around 3600."
  else ok "RAM speed looks good"; fi
fi

echo "=== Graphics"
found=0
for d in /sys/bus/pci/devices/*; do
  [[ $(cat $d/vendor) == 0x1002 && $(cat $d/class) == 0x03* ]] || continue
  found=1
  info "$(lspci -s "${d##*/}" | cut -d: -f3-)"
  # Cards have their own internal bridges; the motherboard slot link is at the top AMD device
  top=$(readlink -f $d)
  while [[ -f $(dirname $top)/vendor && $(cat $(dirname $top)/vendor) == 0x1002 ]]; do top=$(dirname $top); done
  w=$(cat $top/current_link_width 2>/dev/null); mw=$(cat $top/max_link_width 2>/dev/null)
  info "Slot link: $(cat $top/current_link_speed 2>/dev/null), x$w (speed can drop when idle)"
  if [[ -n $w ]] && (( w < 16 && w < mw )); then fix "Card is running at x$w. Move it to the top long slot, the one closest to the CPU, and reseat it."
  else ok "Slot width"; fi
  big=0
  while read -r s e _; do (( e > s && e - s + 1 > big )) && big=$((e - s + 1)); done < $d/resource
  if (( big > 268435456 )); then ok "Resizable BAR (Smart Access Memory) is on"
  else fix "BIOS: turn on Above 4G Decoding and Re-Size BAR, and turn CSM off."; fi
  for h in $d/hwmon/*/temp1_input; do [[ -f $h ]] && info "GPU temperature now: $(( $(cat $h) / 1000 )) C"; done
done
(( found )) || info "No AMD graphics card found"

echo "=== Network"
for i in /sys/class/net/en*; do
  [[ -e $i ]] || continue
  s=$(cat $i/speed 2>/dev/null)
  if [[ -z $s || $s == -1 ]]; then info "${i##*/}: no cable connected"
  elif (( s < 1000 )); then fix "${i##*/}: only $s Mb/s. Try a Cat5e or Cat6 cable and another router port."
  else ok "${i##*/}: $s Mb/s"; fi
done

echo
echo "BIOS changes: change one thing at a time. If the PC will not boot, reset the BIOS to defaults."
echo "To see if CPU or GPU is the limit in a game, show MangoHud: GPU near 100% means the GPU is the limit;"
echo "GPU well below that with no frame cap usually points to the CPU."
read -rp "Press Enter to close."
TOOL_EOF
chmod 755 $R/usr/local/bin/myai-pccheck
cat > $R/usr/local/bin/myai-boost <<'TOOL_EOF'
#!/usr/bin/env bash
# MyAI Game Boost: performance settings until the next restart.
[[ $EUID -eq 0 ]] || exec sudo "$0" "$@"
for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do [[ -w $g ]] && echo performance > $g; done
for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do [[ -w $f ]] && echo high > $f; done
for i in /sys/class/net/en*; do [[ -e $i ]] && ethtool --set-eee "${i##*/}" eee off 2>/dev/null; done
for i in /sys/class/net/wl*; do [[ -e $i ]] && iw dev "${i##*/}" set power_save off 2>/dev/null; done
echo "Game Boost is on: CPU and GPU set to high performance, network power saving off."
echo "The PC will use more power and may be louder. Restart to undo."
read -rp "Press Enter to close."
TOOL_EOF
chmod 755 $R/usr/local/bin/myai-boost
cat > $R/usr/local/bin/myai-layout <<'TOOL_EOF'
#!/usr/bin/env bash
c=$(zenity --list --title="Desktop Layout" --column="Layout" --height=220 "Dock" "Classic") || exit 0
auto=$HOME/.config/autostart/plank.desktop; mkdir -p "${auto%/*}"
if [[ $c == Dock ]]; then
  xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -n -t uint -s 2
  printf '[Desktop Entry]\nType=Application\nName=Dock\nExec=plank\n' > "$auto"
  pgrep -x plank >/dev/null || setsid plank >/dev/null 2>&1 &
else
  xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -n -t uint -s 0
  rm -f "$auto"; pkill -x plank
fi
TOOL_EOF
cat > $R/usr/local/bin/myai-steam <<'TOOL_EOF'
#!/usr/bin/env bash
if ! command -v steam >/dev/null; then
  echo "Downloading Steam. Use persistence with plenty of free space."
  sudo dpkg --add-architecture i386 && sudo apt-get update && sudo apt-get install -y steam-installer mesa-vulkan-drivers:i386 || { read -rp "Install failed. Press Enter."; exit 1; }
fi
exec steam
TOOL_EOF
chmod 755 $R/usr/local/bin/myai-layout $R/usr/local/bin/myai-steam
printf '[connection]\nwifi.powersave=2\n' > $R/etc/NetworkManager/conf.d/90-myai-wifi.conf
# Firefox from Mozilla's official package source (Ubuntu's own is a snap)
install -d $R/etc/apt/keyrings
curl -fsSL --retry 3 https://packages.mozilla.org/apt/repo-signing-key.gpg -o $R/etc/apt/keyrings/packages.mozilla.org.asc
echo 'deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main' > $R/etc/apt/sources.list.d/mozilla.list
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > $R/etc/apt/preferences.d/mozilla
chroot $R apt-get update -q
chroot $R apt-get install -y -q --no-install-recommends firefox
# Live wallpaper
cat > $R/usr/local/bin/myai-live <<'LIVE_EOF'
#!/usr/bin/env python3
"""MyAI live wallpaper: flaming skulls, explosions and cartoon $100 bills in space."""
import math, random, sys, time
import cairo

TAU = 2 * math.pi
rnd = random.Random(7)
STARS = [(rnd.random(), rnd.random(), rnd.uniform(.6, 2.4), rnd.random() * TAU) for _ in range(260)]
BILLS = [(rnd.random(), rnd.random(), rnd.uniform(.7, 1.3), rnd.uniform(.02, .06), rnd.random() * TAU) for _ in range(60)]
SKULLS = [(rnd.uniform(.08, .92), rnd.uniform(.15, .85), s, rnd.random() * TAU) for s in (.45, .5, .4, .55, .6, .45, .5, .4, .7, .65, .8, .75, 1.0, .9, 1.1, .8, 1.5, 1.25)]

def glow(c, x, y, r, rgb, a):
    g = cairo.RadialGradient(x, y, 0, x, y, r)
    g.add_color_stop_rgba(0, *rgb, a)
    g.add_color_stop_rgba(.4, *rgb, a * .45)
    g.add_color_stop_rgba(1, *rgb, 0)
    c.set_source(g); c.arc(x, y, r, 0, TAU); c.fill()

def sprite(w, h, paint):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(surf); c.translate(w / 2, h / 2); paint(c)
    return surf

def stamp(c, surf, x, y, scale=1, angle=0, alpha=1):
    c.save(); c.translate(x, y); c.rotate(angle); c.scale(scale, scale)
    w, h = surf.get_width(), surf.get_height()
    c.set_source_surface(surf, -w / 2, -h / 2)
    c.get_source().set_filter(cairo.FILTER_FAST)  # speed matters more than smooth edges
    c.rectangle(-w / 2, -h / 2, w, h); c.clip()
    c.paint_with_alpha(alpha); c.restore()

def puff(rgb):
    return sprite(128, 128, lambda c: glow(c, 0, 0, 64, rgb, .9))

def paint_skull(c):
    def outline():
        c.move_to(-58, 62)
        c.curve_to(-70, 40, -108, 40, -108, -18)
        c.curve_to(-108, -92, -58, -132, 0, -132)
        c.curve_to(58, -132, 108, -92, 108, -18)
        c.curve_to(108, 40, 70, 40, 58, 62)
        c.curve_to(56, 96, 54, 128, 30, 140)
        c.curve_to(12, 148, -12, 148, -30, 140)
        c.curve_to(-54, 128, -56, 96, -58, 62)
        c.close_path()
    g = cairo.RadialGradient(-38, -72, 8, 0, 0, 175)
    for stop, col in ((0, (1, .98, .9)), (.45, (.85, .79, .66)), (.8, (.5, .41, .33)), (1, (.24, .15, .13))):
        g.add_color_stop_rgb(stop, *col)
    outline(); c.set_source(g); c.fill_preserve()
    c.set_source_rgba(1, .5, .1, .8); c.set_line_width(3); c.stroke()
    for m in (-1, 1):
        c.save(); c.scale(m, 1)
        c.move_to(12, -14); c.curve_to(30, -36, 76, -34, 80, -6); c.curve_to(82, 22, 56, 40, 34, 32); c.curve_to(16, 26, 8, 4, 12, -14)
        e = cairo.RadialGradient(44, 4, 2, 44, 0, 42)
        e.add_color_stop_rgb(0, .02, 0, .02); e.add_color_stop_rgb(.7, .09, .03, .05); e.add_color_stop_rgb(1, .36, .24, .2)
        c.set_source(e); c.fill()
        c.move_to(8, -30); c.curve_to(35, -52, 74, -48, 90, -20)
        c.set_source_rgba(1, .97, .88, .65); c.set_line_width(7); c.stroke()
        glow(c, 76, 46, 24, (.2, .08, .06), .7)
        c.restore()
    c.move_to(0, 24); c.curve_to(-8, 34, -22, 58, -8, 60); c.line_to(0, 52); c.line_to(8, 60); c.curve_to(22, 58, 8, 34, 0, 24)
    c.set_source_rgb(.1, .03, .05); c.fill()
    c.rectangle(-48, 82, 96, 34); c.set_source_rgb(.14, .06, .06); c.fill()
    for row, top in ((0, 80), (1, 100)):
        for i in range(8):
            x = -46 + i * 11.6
            t = cairo.LinearGradient(x, top, x, top + 19)
            t.add_color_stop_rgb(row, 1, .97, .86); t.add_color_stop_rgb(1 - row, .55, .45, .34)
            c.set_source(t); c.rectangle(x + 1, top, 9.6, 18); c.fill()
    c.set_source_rgba(.2, .1, .08, .7); c.set_line_width(2)
    c.move_to(14, -131); c.line_to(4, -108); c.line_to(20, -92); c.line_to(10, -70); c.move_to(20, -92); c.line_to(34, -84); c.stroke()

def paint_bill(c):
    g = cairo.LinearGradient(-150, -65, 150, 65)
    for stop, col in ((0, (.82, .9, .74)), (.5, (.56, .75, .55)), (1, (.74, .85, .68))):
        g.add_color_stop_rgb(stop, *col)
    c.rectangle(-150, -65, 300, 130); c.set_source(g); c.fill()
    c.set_source_rgba(.1, .32, .2, .28); c.set_line_width(.8)
    for i in range(-60, 61, 5):
        c.move_to(-145, i)
        c.curve_to(-70, i - 12, 70, i + 12, 145, i); c.stroke()
    c.set_source_rgb(.07, .28, .16)
    for inset, width in ((5, 4), (13, 1.5)):
        c.set_line_width(width); c.rectangle(-150 + inset, -65 + inset, 300 - 2 * inset, 130 - 2 * inset); c.stroke()
    c.arc(0, 0, 39, 0, TAU); c.set_source_rgb(.85, .91, .78); c.fill_preserve()
    c.set_source_rgb(.07, .28, .16); c.set_line_width(4); c.stroke()
    c.select_font_face("DejaVu Serif", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    for size, text, x, y in ((30, "100", -130, -24), (30, "100", 72, 46), (15, "100", 100, -34), (15, "100", -128, 42), (52, "$", -16, 19)):
        c.set_font_size(size); c.move_to(x, y); c.show_text(text)

CACHE = {}
def assets():
    if "skull" not in CACHE:
        CACHE["skull"] = sprite(260, 320, paint_skull)
        CACHE["bill"] = sprite(310, 140, paint_bill)
        for name, rgb in (("core", (1, .92, .55)), ("fire", (1, .45, .03)), ("ember", (.85, .08, 0)), ("smoke", (.18, .1, .14))):
            CACHE[name] = puff(rgb)
    return CACHE

def bill(c, w, h, t, u, v, s, speed, p):
    k = s * h / 1080 * .7
    c.save()
    c.translate((u + t * speed) % 1.2 * w - .1 * w, (v + t * speed * .6) % 1.2 * h - .1 * h)
    c.rotate(math.sin(t + p) * .6 + p); c.scale(k, k * (.3 + .7 * abs(math.cos(t * 1.3 + p))))
    stamp(c, assets()["bill"], 0, 0)
    c.restore()

def fire(c, t, p):
    a = assets()
    c.save(); c.set_operator(cairo.OPERATOR_ADD)
    for i in range(55):
        r = random.Random(i * 97 + int(p * 100))
        life = (t * r.uniform(.7, 1.5) + r.random()) % 1
        side = r.uniform(-1, 1)
        x = side * 105 * (1 - life * .55) + math.sin(t * 4 + i) * 16 * life
        y = 25 - 75 * (1 - side * side) - life * r.uniform(130, 270)
        kind = "core" if life < .18 else "fire" if life < .6 else "ember"
        size = (1 - life * .75) * r.uniform(.6, 1.1)
        c.save(); c.translate(x, y); c.scale(.7, 1.35)
        stamp(c, a[kind], 0, 0, size, 0, (1 - life) * .7)
        c.restore()
    c.restore()

def frames(n, size, paint):
    out = []
    for i in range(n):
        out.append(sprite(size, size, lambda c: paint(c, i / n)))
    return out

def flames():
    if "flames" not in CACHE:
        def paint(c, phase):
            c.scale(.5, .5); c.translate(0, 150); fire(c, phase, 1.0)
        CACHE["flames"] = frames(20, 300, paint)
    return CACHE["flames"]

def blasts():
    if "blasts" not in CACHE:
        def paint(c, f):
            boom(c, random.Random(5), 0, 0, 120, f)
        CACHE["blasts"] = frames(24, 560, paint)
    return CACHE["blasts"]

def skull(c, w, h, t, u, v, s, p):
    c.save()
    c.translate(u * w + math.sin(t * .4 + p) * w * .07, v * h + math.cos(t * .55 + p) * h * .08)
    c.scale(s * h / 1080, s * h / 1080); c.rotate(math.sin(t * .8 + p) * .25)
    stamp(c, flames()[int((t * .9 + p) * 20) % 20], 0, -150, 2)
    stamp(c, assets()["skull"], 0, 0)
    c.set_operator(cairo.OPERATOR_ADD)
    pulse = .75 + .25 * math.sin(t * 6 + p)
    for x in (-46, 46):
        glow(c, x, 3, 22, (1, .2, 0), pulse)
        glow(c, x, 3, 8, (1, .95, .5), pulse)
    c.restore()

def boom(c, r, x, y, size, f):
    a = (1 - f) ** 1.4
    art = assets()
    for k in range(7):
        ang, d = r.random() * TAU, size * r.uniform(.2, .9) * f ** .5
        stamp(c, art["smoke"], x + math.cos(ang) * d, y + math.sin(ang) * d, size / 90 * (.5 + f), 0, a * .7)
    c.save(); c.set_operator(cairo.OPERATOR_ADD)
    for k in range(24):
        ang, d = r.random() * TAU, size * r.uniform(0, .95) * f ** .45
        stamp(c, art["core" if d < size * .25 else "fire" if d < size * .6 else "ember"], x + math.cos(ang) * d, y + math.sin(ang) * d, size / 170 * (1.2 - f * .6), 0, a * .65)
    glow(c, x, y, size * (.4 + f), (1, .8, .35), a ** 3 * .6)
    c.set_line_width(max(1, 3 * a)); c.set_line_cap(cairo.LINE_CAP_ROUND)
    for k in range(40):
        ang, far = r.random() * TAU, size * r.uniform(.8, 2.2) * f ** .55
        c.move_to(x + math.cos(ang) * far * .8, y + math.sin(ang) * far * .8)
        c.line_to(x + math.cos(ang) * far, y + math.sin(ang) * far)
        c.set_source_rgba(1, r.uniform(.5, .95), .2, a); c.stroke()
    if f < .5:
        c.arc(x, y, size * f * 3, 0, TAU); c.set_source_rgba(1, .7, .4, .5 - f); c.set_line_width(4); c.stroke()
    c.restore()

def explosion(c, w, h, t, i):
    n, f = divmod(t / 2.6 + i / 7, 1)
    r = random.Random(int(n) * 11 + i)
    x, y, size = r.random() * w, r.random() * h, h * r.uniform(.08, .2)
    c.save(); c.set_operator(cairo.OPERATOR_ADD)
    stamp(c, blasts()[int(f * 24)], x, y, size / 120, r.random() * TAU)
    c.restore()

def space(w, h):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    c = cairo.Context(surf); r = random.Random(3)
    c.set_source_rgb(.008, .006, .035); c.paint()
    clouds = ((.45, .08, .75), (0, .35, .85), (.85, .08, .45), (0, .65, .7))
    for i in range(420):
        x = r.random()
        y = .85 - x * .7 + r.gauss(0, .13)
        glow(c, x * w, y * h, h * r.uniform(.03, .2), clouds[min(3, int(x * 4 + r.random() - .5) % 4)], r.uniform(.02, .09))
    for i in range(2600):
        c.set_source_rgba(1, r.uniform(.8, 1), r.uniform(.8, 1), r.uniform(.15, .8))
        c.arc(r.random() * w, r.random() * h, r.random() ** 4 * 1.8 + .25, 0, TAU); c.fill()
    px, py, pr = .84 * w, .86 * h, .2 * h
    glow(c, px, py, pr * 1.5, (.2, .5, 1), .5)
    g = cairo.RadialGradient(px - pr * .5, py - pr * .6, pr * .1, px, py, pr)
    g.add_color_stop_rgb(0, .45, .75, 1); g.add_color_stop_rgb(.55, .12, .18, .5); g.add_color_stop_rgb(1, .02, .02, .1)
    c.arc(px, py, pr, 0, TAU); c.set_source(g); c.fill()
    return surf

def draw(c, w, h, t):
    if CACHE.get("size") != (w, h):
        CACHE["size"], CACHE["space"] = (w, h), space(w, h)
    c.set_operator(cairo.OPERATOR_SOURCE); flames(); blasts()
    c.set_source_surface(CACHE["space"], 0, 0); c.paint(); c.set_operator(cairo.OPERATOR_OVER)
    for u, v, s, p in STARS[:30]:
        a = max(0, math.sin(t * 2 + p))
        glow(c, u * w, v * h, s * 5, (.8, .9, 1), a * .8)
    for i in range(7):
        explosion(c, w, h, t, i)
    for b in BILLS:
        bill(c, w, h, t, *b)
    for sk in SKULLS:
        skull(c, w, h, t, *sk)

def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--png":
        surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, 1920, 1080)
        draw(cairo.Context(surf), 1920, 1080, 3.3)
        surf.write_to_png(sys.argv[2])
        return
    import gi
    gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, GLib, Gtk
    geo = Gdk.Display.get_default().get_monitor(0).get_geometry()
    win = Gtk.Window(title="MyAI Live Wallpaper")
    win.set_type_hint(Gdk.WindowTypeHint.DESKTOP)
    win.move(geo.x, geo.y); win.set_default_size(geo.width, geo.height)
    area = Gtk.DrawingArea(); win.add(area)
    start = time.monotonic()
    area.connect("draw", lambda a, c: draw(c, a.get_allocated_width(), a.get_allocated_height(), time.monotonic() - start))
    GLib.timeout_add(40, lambda: area.queue_draw() or True)
    win.show_all()
    Gtk.main()

main()
LIVE_EOF
cat > $R/usr/local/bin/myai-live-toggle <<'LIVE_EOF'
#!/usr/bin/env bash
if pkill -f '^python3 /usr/local/bin/myai-live$'; then
  setsid xfdesktop >/dev/null 2>&1 &
else
  zenity --question --title="Live Wallpaper" --text="Desktop icons are hidden while it runs.\nTo stop it, open Applications and click Live Wallpaper again.\n\nStart now?" || exit 0
  xfdesktop --quit
  setsid /usr/local/bin/myai-live >/dev/null 2>&1 &
fi
LIVE_EOF
chmod 755 $R/usr/local/bin/myai-live $R/usr/local/bin/myai-live-toggle
printf '[Desktop Entry]\nType=Application\nName=Live Wallpaper\nExec=myai-live-toggle\nIcon=preferences-desktop-wallpaper\nCategories=Settings;\n' > $R/usr/share/applications/myai-live.desktop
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
