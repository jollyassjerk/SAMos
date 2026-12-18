#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run as root (sudo -E ./build-iso.sh)"
   exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="/var/tmp/samos-iso-build"
OUT_DIR="${REPO_DIR}/out"

# --- Apple T2 package source -----------------------------------------------
# The linux-t2 kernel (apple-bce: T2 keyboard/trackpad/Touch Bar/audio) and
# T2 firmware/fan packages live in the community arch-mact2 repo. To build the
# ISO reproducibly without depending on that external mirror at package-install
# time, download the T2 packages once on the build host, build a local repo,
# and point mkarchiso at it (mkarchiso copies /etc/pacman.conf into the build
# workdir, so a file:// repo is resolved offline at airootfs install time).
T2_REPO="/var/tmp/samos-t2-repo"
rm -rf "$T2_REPO"
mkdir -p "$T2_REPO"
if ! grep -q '^\[arch-mact2\]' /etc/pacman.conf 2>/dev/null; then
    cat >> /etc/pacman.conf <<'EOF'

[arch-mact2]
SigLevel = Never
Server = https://mirror.funami.tech/arch-mact2/os/x86_64
EOF
    pacman -Sy --noconfirm
fi
# Download the T2 packages into the local repo (works on the build host).
pacman -Sw --noconfirm --cachedir "$T2_REPO" \
    linux-t2 linux-t2-headers apple-t2-audio-config apple-bcm-firmware-fetcher t2fanrd \
    || true
repo-add "$T2_REPO/samos-t2.db.tar.gz" "$T2_REPO"/*.pkg.tar.zst 2>/dev/null || true
# pacman resolves <repo>.db for file:// repos; ship a real copy (not a
# symlink) so the airootfs install can sync it offline.
rm -f "$T2_REPO/samos-t2.db"
cp "$T2_REPO/samos-t2.db.tar.gz" "$T2_REPO/samos-t2.db"
# mkarchiso copies /etc/pacman.conf into the build workdir, so give it a
# dedicated pacman.conf with only core/extra plus the local file:// samos-t2
# repo (the external arch-mact2 mirror is unreliable at airootfs install time,
# but is still used on the build host above to fetch the T2 packages).
cat > /var/tmp/samos-mkarchiso-pacman.conf <<'EOF'
[options]
SigLevel = Never
Architecture = auto

[core]
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
Server = https://mirrors.edge.kernel.org/archlinux/$repo/os/$arch

[extra]
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
Server = https://mirrors.edge.kernel.org/archlinux/$repo/os/$arch

[samos-t2]
SigLevel = Never
Server = file:///var/tmp/samos-t2-repo
EOF
pacman -S --noconfirm --needed archiso git linux-t2 base-devel curl unzip libdrm pacman-contrib <<< $'1'
# Build host kernel matches the ISO kernel so any host-side tooling is consistent.
pacman -Syu --noconfirm linux-t2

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
# Copy the PNG and add MENU BACKGROUND so syslinux actually displays it.
SPLASH_HIT=""
while IFS= read -r -d '' f; do
    cp "$REPO_DIR/assets/boot-splash.png" "$f"
    SPLASH_HIT="$SPLASH_HIT $f"
done < <(find "$PROFILE/syslinux" -type f \( -iname 'splash*.png' -o -iname '*splash*.png' \) -print0)
# Add MENU BACKGROUND + TITLE to every syslinux menu config so the splash shows.
for cfg in "$PROFILE/syslinux"/*.cfg; do
    [[ -f "$cfg" ]] || continue
    grep -q '^MENU BACKGROUND' "$cfg" || sed -i '1i MENU BACKGROUND boot-splash.png' "$cfg"
    grep -q '^MENU TITLE' "$cfg" || sed -i '1i MENU TITLE SAMos Live' "$cfg"
done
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
# Replace releng's bloated package list with SAMos's curated set.
# releng's packages.x86_64 includes hundreds of packages (clonezilla,
# testdisk, memtest86+, VM tools, etc.) that SAMos doesn't need.
: > "$PROFILE/packages.x86_64"
cat <<'PKGEOF' >> "$PROFILE/packages.x86_64"
# Base system (required for bootable Arch ISO)
linux-t2
base
base-devel
pacman
git
mkinitcpio
mkinitcpio-archiso
arch-install-scripts

# Bootloaders
grub
efibootmgr
syslinux
dosfstools
gptfdisk

# Filesystems & encryption
btrfs-progs
cryptsetup

# Network
networkmanager
pipewire
pipewire-pulse
wireplumber
iw
wpa_supplicant
dhcpcd
openssh

# Hardware & firmware
linux-firmware
apple-t2-audio-config
apple-bcm-firmware-fetcher
t2fanrd

# Desktop & utilities (lean)
sway
swaybg
swaylock
swayidle
waybar
fuzzel
kanshi
alacritty
wl-clipboard
cliphist
grim
slurp
mako
libnotify
polkit-gnome
xdg-desktop-portal-wlr
xorg-xwayland
ttf-jetbrains-mono-nerd
noto-fonts
cava
mpv
btop
ncdu
fastfetch
eza
bat
fzf
ripgrep
fd
jq
tmux
sudo
which
less
man-db
unzip
7zip
iproute2
iputils
net-tools
lsof
strace
pciutils
usbutils
libusb
thunar
pavucontrol
wtype
exiftool
feh
ffmpegthumbnailer
cronie
PKGEOF

# Apply the base profile's extra packages and /etc files to the live image.
# shellcheck source=/dev/null
source "$REPO_DIR/profile/default.conf"
if (( ${#EXTRA_PACKAGES[@]} )); then
    printf '%s\n' "${EXTRA_PACKAGES[@]}" >> "$PROFILE/packages.x86_64"
fi
if (( ${#EXTRA_AUR[@]} )); then
    echo "[!] EXTRA_AUR entries are not baked into the live ISO; they are installed by configure.sh on install." >&2
fi
bash "$REPO_DIR/bin/samos-install-files" --repo "$REPO_DIR" --root "$PROFILE/airootfs"

mkdir -p "$PROFILE/airootfs/opt"
cp -r "$REPO_DIR" "$PROFILE/airootfs/opt/SAMos"
# Ensure all bin scripts are executable (cp -r can strip +x in build containers)
chmod +x "$PROFILE/airootfs/opt/SAMos/bin/"*

# Polkit: let the live user manage NetworkManager without admin auth
mkdir -p "$PROFILE/airootfs/etc/polkit-1/rules.d"
cp "$REPO_DIR/system/etc/polkit-1/rules.d/49-samos-networkmanager.rules" \
   "$PROFILE/airootfs/etc/polkit-1/rules.d/49-samos-networkmanager.rules"
chmod 644 "$PROFILE/airootfs/etc/polkit-1/rules.d/49-samos-networkmanager.rules"
rm -rf "$PROFILE/airootfs/opt/SAMos/.git" "$PROFILE/airootfs/out"
# Never ship ISO images (or their checksums) inside the live ISO itself.
find "$PROFILE/airootfs/opt/SAMos" -name '*.iso' -delete 2>/dev/null || true
find "$PROFILE/airootfs/opt/SAMos" -name '*.iso.sha256' -delete 2>/dev/null || true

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

# --- T2 Broadcom Wi-Fi firmware ---------------------------------------------
# Apple's Broadcom firmware is proprietary and cannot be redistributed, but for
# personal use you can copy it from a macOS machine into system/etc/firmware/
# and it will be baked into the ISO. Files go into /lib/firmware/brcm/ on the
# live system so brcmfmac loads at boot.
if [[ -d "$REPO_DIR/system/etc/firmware" ]]; then
    cp -r "$REPO_DIR/system/etc/firmware" "$PROFILE/airootfs/lib/firmware/"
    echo "[+] T2 firmware baked into ISO from system/etc/firmware/"
fi

# Force-load brcmfmac at boot so T2 Wi-Fi comes up automatically.
mkdir -p "$PROFILE/airootfs/etc/modules-load.d"
cat > "$PROFILE/airootfs/etc/modules-load.d/t2-wifi.conf" <<'EOF'
# T2 Mac Broadcom Wi-Fi
brcmfmac
EOF

mkdir -p "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sf /etc/systemd/system/samos-displaylink-detect.service "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/samos-displaylink-detect.service"
ln -sf /etc/systemd/system/samos-kbd-backlight.service "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/samos-kbd-backlight.service"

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

# --- DisplayLink (evdi + DisplayLink manager) --------------------------------
# NOT baked into the live ISO. DisplayLink hardware is detected at boot by
# samos-displaylink-detect; if found, the user is offered to connect to the
# network and run samos-displaylink-setup to fetch and install evdi-dkms +
# DisplayLink Manager on demand. This keeps the ISO small enough for GitHub
# Releases (< 2 GiB) while still supporting DisplayLink docks when present.
# ─────────────────────────────────────────────────────────────────────────────

# --- T2 Mac support: linux-t2 kernel + T2 modules in the ISO initramfs -------
# The T2 chip routes the keyboard, trackpad, Touch Bar and audio through
# apple-bce (t2bce_*), which only the linux-t2 kernel provides. Ship that
# kernel, force its modules into the initramfs, and tell the boot entries to
# use it plus T2-tuned kernel parameters so the live ISO boots with no network.
mkdir -p "$PROFILE/airootfs/etc/mkinitcpio.conf.d"
cat > "$PROFILE/airootfs/etc/mkinitcpio.conf.d/t2.conf" <<'EOF'
# T2 Mac support: apple-bce provides keyboard/trackpad/Touch Bar/audio.
# The t2linux kernel ships these as t2bce_* modules. force_drivers ensures
# they are included in the initramfs even if modprobe can't resolve them at
# build time (needed for keyboard at the LUKS passphrase prompt).
MODULES=(t2bce_dma t2bce_core t2bce_vhci hid_appletb_kbd nvme apple_bl)
force_drivers=(t2bce_dma t2bce_core t2bce_vhci hid_appletb_kbd)
EOF

for f in "$PROFILE/syslinux/archiso_sys-linux.cfg" \
         "$PROFILE/efiboot/loader/entries/01-archiso-linux.conf" \
         "$PROFILE/efiboot/loader/entries/02-archiso-speech-linux.conf"; do
    [[ -f "$f" ]] || continue
    sed -i -E 's#vmlinuz-linux(-t2)?#vmlinuz-linux-t2#g' "$f"
    sed -i -E 's#initramfs-linux(-t2)?\.img#initramfs-linux-t2.img#g' "$f"
    if grep -qE '^(APPEND|options )' "$f"; then
        sed -i -E "s/^(APPEND|options )(.*)/\1 \2 intel_iommu=on iommu=pt pm_async=off/" "$f"
    fi
done

# --- T2 Auto Wi-Fi Firmware Injection (live ISO) ---------------------------
# Install samos-t2-wifi-auto into the live ISO airoootfs and enable it as a
# systemd service. On first boot it scans internal storage for the user's
# personal Broadcom firmware blob (extracted from macOS), copies it into
# /lib/firmware/brcm/ in RAM, and loads brcmfmac. No network required.
mkdir -p "$PROFILE/airootfs/usr/local/bin" "$PROFILE/airootfs/etc/systemd/system" \
         "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants"
cp "$REPO_DIR/bin/samos-t2-wifi-auto" "$PROFILE/airootfs/usr/local/bin/samos-t2-wifi-auto"
chmod 755 "$PROFILE/airootfs/usr/local/bin/samos-t2-wifi-auto"
cp "$REPO_DIR/system/etc/systemd/system/samos-t2-wifi-auto.service" \
   "$PROFILE/airootfs/etc/systemd/system/samos-t2-wifi-auto.service"
chmod 644 "$PROFILE/airootfs/etc/systemd/system/samos-t2-wifi-auto.service"
ln -sf "../samos-t2-wifi-auto.service" \
   "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/samos-t2-wifi-auto.service"

cat <<'BASHEOF' > "$LIVE_HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"
export XCURSOR_THEME=samos
export XCURSOR_SIZE=32
PS1='\[\e[1;32m\][live@SAMos-ISO \W]\$\[\e[0m\] '
if [[ $- == *i* ]]; then fastfetch; fi
if [[ -z "$WAYLAND_DISPLAY" && "${XDG_VTNR:-0}" -eq 1 ]]; then exec sway; fi
BASHEOF

# --- Personal T2 Broadcom Wi-Fi firmware ------------------------------------
# Copy the user's own Broadcom firmware blob (extracted from their macOS)
# into the ISO's airootfs so the live environment has it. Personal use only
# — Apple does not allow redistribution, so this file must be placed by the
# user at assets/firmware/ before building.
FW_SRC="$REPO_DIR/assets/firmware/brcmfmac4377b3-pcie.apple,tahiti.bin"
FW_DST="$PROFILE/airootfs/lib/firmware/brcm"
if [[ -f "$FW_SRC" ]]; then
    mkdir -p "$FW_DST"
    cp "$FW_SRC" "$FW_DST/"
    echo "[+] Baked personal Broadcom Wi-Fi firmware into ISO airootfs"
else
    echo "[i] No personal Wi-Fi firmware at $FW_SRC — skipping (offline T2 Wi-Fi will need manual setup)"
fi

# --- Final chmod pass: ensure all scripts are executable --------------------
# cp -r and repo archives can strip +x in build containers. Do this AFTER
# all copies are complete, right before mkarchiso.
find "$PROFILE/airootfs/opt/SAMos/bin" -type f -exec chmod +x {} + 2>/dev/null || true
find "$PROFILE/airootfs/usr/local/bin" -type f -exec chmod +x {} + 2>/dev/null || true
find "$LIVE_HOME/.local/bin" -type f -exec chmod +x {} + 2>/dev/null || true
chmod +x "$PROFILE/airootfs/usr/local/bin/samos-kbd-backlight" 2>/dev/null || true

mkarchiso -v -C /var/tmp/samos-mkarchiso-pacman.conf -w "$BUILD_DIR/work" -o "$OUT_DIR" "$PROFILE"

rm -rf "$BUILD_DIR"
echo "[+] Build complete! ISO saved in: $OUT_DIR"
ls -lh "$OUT_DIR"/*.iso
