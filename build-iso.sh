#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run as root (sudo -E ./build-iso.sh)"
   exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="/var/tmp/ftsnos-iso-build"
OUT_DIR="${REPO_DIR}/out"

pacman -S --noconfirm --needed archiso

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/work" "$OUT_DIR"
cp -r /usr/share/archiso/configs/releng "$BUILD_DIR/profile"

PROFILE="$BUILD_DIR/profile"

sed -i 's/^iso_name=.*/iso_name="ftsnOS"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_label=.*/iso_label="FTSNOS_LIVE"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_publisher=.*/iso_publisher="ftsnOS <https:\/\/bigsexysean.online>"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_application=.*/iso_application="ftsnOS Live and Installer"/' "$PROFILE/profiledef.sh"

find "$PROFILE/efiboot" "$PROFILE/syslinux" -type f -exec sed -i 's/Arch Linux/ftsnOS/g' {} +

cat <<'PKGEOF' >> "$PROFILE/packages.x86_64"
git
btrfs-progs
networkmanager
pipewire
pipewire-pulse
wireplumber
sway
swaybg
swaylock
waybar
fuzzel
alacritty
wl-clipboard
grim
slurp
mako
libnotify
polkit-gnome
xdg-desktop-portal-wlr
xorg-xwayland
ttf-jetbrains-mono-nerd
noto-fonts
noto-fonts-emoji
kate
btop
fastfetch
eza
bat
fzf
ripgrep
openssh
PKGEOF

mkdir -p "$PROFILE/airootfs/opt"
cp -r "$REPO_DIR" "$PROFILE/airootfs/opt/ftsnOS"
rm -rf "$PROFILE/airootfs/opt/ftsnOS/.git" "$PROFILE/airootfs/opt/ftsnOS/out"

mkdir -p "$PROFILE/airootfs/usr/local/bin"
cat <<'INSTEOF' > "$PROFILE/airootfs/usr/local/bin/install-ftsnos"
#!/usr/bin/env bash
set -euo pipefail
echo "=== ftsnOS Disk Installer ==="
H="://githubusercontent.com"
U="jollyassjerk"
R="ftsnOS"
B="main"
if curl -fsSL --connect-timeout 4 "https://${H}/${U}/${R}/${B}/install.sh" -o /tmp/install.sh 2>/dev/null; then
    echo "[*] Pulled latest install.sh from GitHub..."
    sudo bash /tmp/install.sh
else
    echo "[*] Offline or GitHub unreachable; using baked-in /opt/ftsnOS/install.sh..."
    sudo bash /opt/ftsnOS/install.sh
fi
INSTEOF
chmod +x "$PROFILE/airootfs/usr/local/bin/install-ftsnos"

mkdir -p "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d"
cat <<'GETTYEOF' > "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf"
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin live %I $TERM
GETTYEOF

mkdir -p "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"

echo "live:x:1000:1000:ftsnOS Live User:/home/live:/bin/bash" >> "$PROFILE/airootfs/etc/passwd"
echo "live:x:1000:" >> "$PROFILE/airootfs/etc/group"
echo "live::19000:0:99999:7:::" >> "$PROFILE/airootfs/etc/shadow"
mkdir -p "$PROFILE/airootfs/etc/sudoers.d"
echo "live ALL=(ALL:ALL) NOPASSWD: ALL" > "$PROFILE/airootfs/etc/sudoers.d/live"
chmod 440 "$PROFILE/airootfs/etc/sudoers.d/live"

LIVE_HOME="$PROFILE/airootfs/home/live"
mkdir -p "$LIVE_HOME/.local/share" "$LIVE_HOME/.local/bin" "$LIVE_HOME/.config"
cp -r "$REPO_DIR" "$LIVE_HOME/.local/share/ftsnOS"
rm -rf "$LIVE_HOME/.local/share/ftsnOS/.git" "$LIVE_HOME/.local/share/ftsnOS/out"
cp "$LIVE_HOME/.local/share/ftsnOS/bin/"* "$LIVE_HOME/.local/bin/"
cp -r "$LIVE_HOME/.local/share/ftsnOS/config/"* "$LIVE_HOME/.config/"
chmod +x "$LIVE_HOME/.local/bin/"*

sed -i 's/choice=\$(printf "/choice=\$(printf "    Install ftsnOS to Disk\\n/' "$LIVE_HOME/.local/bin/ftsn-menu"
sed -i '/case "\$choice" in/a \  *"Install ftsnOS"*) alacritty -e install-ftsnos ;;' "$LIVE_HOME/.local/bin/ftsn-menu"

cat <<'BASHEOF' > "$LIVE_HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"
PS1='\[\e[1;32m\][live@ftsnOS-ISO \W]\$\[\e[0m\] '
if [[ $- == *i* ]]; then fastfetch; fi
if [[ -z "$WAYLAND_DISPLAY" && "${XDG_VTNR:-0}" -eq 1 ]]; then exec sway; fi
BASHEOF

sed -i '/file_permissions=(/a \  ["/home/live"]="1000:1000:755"\n  ["/usr/local/bin/install-ftsnos"]="0:0:755"' "$PROFILE/profiledef.sh"

mkarchiso -v -w "$BUILD_DIR/work" -o "$OUT_DIR" "$PROFILE"

rm -rf "$BUILD_DIR"
echo "[+] Build complete! ISO saved in: $OUT_DIR"
ls -lh "$OUT_DIR"/*.iso
