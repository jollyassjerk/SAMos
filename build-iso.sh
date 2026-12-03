#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run as root (sudo -E ./build-iso.sh)"
   exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="/var/tmp/samos-iso-build"
OUT_DIR="${REPO_DIR}/out"

pacman -S --noconfirm --needed archiso

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/work" "$OUT_DIR"
cp -r /usr/share/archiso/configs/releng "$BUILD_DIR/profile"

PROFILE="$BUILD_DIR/profile"

sed -i 's/^iso_name=.*/iso_name="SAMos"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_label=.*/iso_label="SAMOS_LIVE"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_publisher=.*/iso_publisher="SAMos <https:\/\/bigsexysean.online>"/' "$PROFILE/profiledef.sh"
sed -i 's/^iso_application=.*/iso_application="SAMos Live and Installer"/' "$PROFILE/profiledef.sh"

find "$PROFILE/efiboot" "$PROFILE/syslinux" -type f -exec sed -i 's/Arch Linux/SAMos/g' {} +

# --- SAMos boot branding -----------------------------------------------------
# BIOS boot (syslinux): replace the stock arch splash with the SAMos logo.
SPLASH_HIT=""
while IFS= read -r -d '' f; do
    cp "$REPO_DIR/assets/boot-splash.png" "$f"
    SPLASH_HIT="$SPLASH_HIT $f"
done < <(find "$PROFILE/syslinux" -type f \( -iname 'splash*.png' -o -iname '*splash*.png' \) -print0)
if [[ -z "$SPLASH_HIT" ]]; then
    echo "[!] No syslinux splash image found; syslinux menu will keep its stock background." >&2
    echo "    Files under syslinux/: $(find "$PROFILE/syslinux" -type f | tr '\n' ' ')" >&2
else
    echo "[+] syslinux splash replaced:$SPLASH_HIT"
fi

# UEFI boot (systemd-boot): install a BMP splash and reference it from loader.conf.
# (systemd-boot only supports BMP splashes; older systemd ignores the option.)
if [[ -d "$PROFILE/efiboot" ]]; then
    mkdir -p "$PROFILE/efiboot/loader"
    cp "$REPO_DIR/assets/boot-splash.bmp" "$PROFILE/efiboot/loader/splash.bmp"
    if [[ -f "$PROFILE/efiboot/loader/loader.conf" ]]; then
        grep -q '^splash' "$PROFILE/efiboot/loader/loader.conf" || echo 'splash /loader/splash.bmp' >> "$PROFILE/efiboot/loader/loader.conf"
    else
        printf 'splash /loader/splash.bmp\n' > "$PROFILE/efiboot/loader/loader.conf"
    fi
fi
# -----------------------------------------------------------------------------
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
cp -r "$REPO_DIR" "$PROFILE/airootfs/opt/SAMos"
rm -rf "$PROFILE/airootfs/opt/SAMos/.git" "$PROFILE/airootfs/opt/SAMos/out"

mkdir -p "$PROFILE/airootfs/usr/local/bin"
# Installer always runs the copy baked into the ISO — never fetches code from the network.
cat <<'INSTEOF' > "$PROFILE/airootfs/usr/local/bin/install-samos"
#!/usr/bin/env bash
set -euo pipefail
echo "=== SAMos Disk Installer ==="
sudo bash /opt/SAMos/install.sh
INSTEOF
chmod +x "$PROFILE/airootfs/usr/local/bin/install-samos"

mkdir -p "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d"
cat <<'GETTYEOF' > "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf"
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin live %I $TERM
GETTYEOF

mkdir -p "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"

echo "live:x:1000:1000:SAMos Live User:/home/live:/bin/bash" >> "$PROFILE/airootfs/etc/passwd"
echo "live:x:1000:" >> "$PROFILE/airootfs/etc/group"
echo "live:!:19000:0:99999:7:::" >> "$PROFILE/airootfs/etc/shadow"
mkdir -p "$PROFILE/airootfs/etc/sudoers.d"
echo "live ALL=(ALL:ALL) NOPASSWD: ALL" > "$PROFILE/airootfs/etc/sudoers.d/live"
chmod 440 "$PROFILE/airootfs/etc/sudoers.d/live"

LIVE_HOME="$PROFILE/airootfs/home/live"
mkdir -p "$LIVE_HOME/.local/share" "$LIVE_HOME/.local/bin" "$LIVE_HOME/.config"
cp -r "$REPO_DIR" "$LIVE_HOME/.local/share/SAMos"
rm -rf "$LIVE_HOME/.local/share/SAMos/.git" "$LIVE_HOME/.local/share/SAMos/out"
cp "$LIVE_HOME/.local/share/SAMos/bin/"* "$LIVE_HOME/.local/bin/"
cp -r "$LIVE_HOME/.local/share/SAMos/config/"* "$LIVE_HOME/.config/"
mkdir -p "$LIVE_HOME/.local/share/icons"
cp -r "$LIVE_HOME/.local/share/SAMos/assets/cursor/samos" "$LIVE_HOME/.local/share/icons/samos"
chmod +x "$LIVE_HOME/.local/bin/"*
# samos-menu in the repo already shows "Install SAMos to Disk" when
# /usr/local/bin/install-samos exists (live ISO only) — no patching needed.

cat <<'BASHEOF' > "$LIVE_HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"
export XCURSOR_THEME=samos
export XCURSOR_SIZE=32
PS1='\[\e[1;32m\][live@SAMos-ISO \W]\$\[\e[0m\] '
if [[ $- == *i* ]]; then fastfetch; fi
if [[ -z "$WAYLAND_DISPLAY" && "${XDG_VTNR:-0}" -eq 1 ]]; then exec sway; fi
BASHEOF

sed -i '/file_permissions=(/a \  ["/home/live"]="1000:1000:755"\n  ["/usr/local/bin/install-samos"]="0:0:755"' "$PROFILE/profiledef.sh"

mkarchiso -v -w "$BUILD_DIR/work" -o "$OUT_DIR" "$PROFILE"

rm -rf "$BUILD_DIR"
echo "[+] Build complete! ISO saved in: $OUT_DIR"
ls -lh "$OUT_DIR"/*.iso
