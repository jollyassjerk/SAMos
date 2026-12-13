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
SigLevel = PackageRequired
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
pacman -S --noconfirm --needed archiso git linux-t2 linux-t2-headers base-devel curl unzip libdrm pacman-contrib
# Build the DisplayLink module against the same linux package the ISO will ship.
pacman -Syu --noconfirm linux-t2 linux-t2-headers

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
linux-t2
git
btrfs-progs
cryptsetup
networkmanager
pipewire
pipewire-pulse
wireplumber
sway
swaybg
swaylock
waybar
fuzzel
kanshi
libusb
alacritty
wl-clipboard
cliphist
jq
wtype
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
# Apple T2 support: audio config, Broadcom Wi-Fi/Bluetooth firmware fetcher
# and the T2 fan daemon so a T2 MacBook Air works out of the box.
apple-t2-audio-config
apple-bcm-firmware-fetcher
t2fanrd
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

# Polkit: let the live user manage NetworkManager without admin auth
mkdir -p "$PROFILE/airootfs/etc/polkit-1/rules.d"
cp "$REPO_DIR/system/etc/polkit-1/rules.d/49-samos-networkmanager.rules" \
   "$PROFILE/airootfs/etc/polkit-1/rules.d/49-samos-networkmanager.rules"
chmod 644 "$PROFILE/airootfs/etc/polkit-1/rules.d/49-samos-networkmanager.rules"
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

# --- DisplayLink (evdi + DisplayLink manager) --------------------------------
# Builds the evdi module against the same kernel the ISO boots, and ships the
# DisplayLink Manager so USB docks drive displays out of the box.
EVDI_VER=1.15.1
EVDI_SHA256=b120df303d14be09062157aab17a8598746c0caf2e076ff3388b4091186cf2d9
DL_URL="https://www.synaptics.com/sites/default/files/exe_files/2026-10/DisplayLink%20USB%20Graphics%20Software%20for%20Ubuntu6.4-EXE.zip"
DL_SHA256=7e1a81d2194a40b20de704cb3846d66cbfb1e7837e30de23455729ba14f0296d
KVER="$(ls /usr/lib/modules | grep -E '^[0-9]' | head -n1)"
if [[ -z "$KVER" || ! -d "/usr/lib/modules/$KVER/build" ]]; then
    echo "Could not find a matching kernel build directory in /usr/lib/modules" >&2
    exit 1
fi
echo "[+] Building evdi $EVDI_VER against kernel $KVER"
curl -sL -o /tmp/evdi.tar.gz "https://github.com/DisplayLink/evdi/archive/refs/tags/v${EVDI_VER}.tar.gz"
echo "$EVDI_SHA256  /tmp/evdi.tar.gz" | sha256sum -c -
rm -rf "/tmp/evdi-${EVDI_VER}"
tar -xzf "/tmp/evdi.tar.gz" -C /tmp
make -C "/tmp/evdi-${EVDI_VER}/module" KDIR="/usr/lib/modules/$KVER/build"
mkdir -p "$PROFILE/airootfs/usr/lib/modules/$KVER/extra"
install -Dm644 "/tmp/evdi-${EVDI_VER}/module/evdi.ko" "$PROFILE/airootfs/usr/lib/modules/$KVER/extra/evdi.ko"
depmod -b "$PROFILE/airootfs/usr" "$KVER" || depmod -b "$PROFILE/airootfs" "$KVER"
make -C "/tmp/evdi-${EVDI_VER}/library"
install -Dm644 "/tmp/evdi-${EVDI_VER}/library/libevdi.so.1.15.1" "$PROFILE/airootfs/usr/lib/libevdi.so.1.15.1"
ln -sf libevdi.so.1.15.1 "$PROFILE/airootfs/usr/lib/libevdi.so.1"
ln -sf libevdi.so.1.15.1 "$PROFILE/airootfs/usr/lib/libevdi.so"
ldconfig -r "$PROFILE/airootfs" || true

echo "[+] Installing DisplayLink Manager 6.4"
DL_DIR=/tmp/displaylink-build
rm -rf "$DL_DIR" && mkdir -p "$DL_DIR"
curl -sL -o "$DL_DIR/dl.zip" "$DL_URL"
echo "$DL_SHA256  $DL_DIR/dl.zip" | sha256sum -c -
( cd "$DL_DIR" && unzip -q dl.zip && chmod +x ./run/*.run && ./run/*.run --noexec --target dl --nox11 --noprogress )
AIROOTFS="$PROFILE/airootfs"
install -Dm755 "$DL_DIR/dl/x64-ubuntu-1604/DisplayLinkManager" "$AIROOTFS/usr/lib/displaylink/DisplayLinkManager"
install -Dm644 "$DL_DIR"/dl/*.spkg "$AIROOTFS/usr/lib/displaylink/"
install -Dm755 "$DL_DIR/dl/DLSupportTool.sh" "$AIROOTFS/usr/bin/DLSupportTool.sh"
for f in 99-displaylink.rules udev.sh displaylink.service displaylink-sleep.sh; do
    curl -fsSL -o "$DL_DIR/$f" "https://aur.archlinux.org/cgit/aur.git/plain/$f?h=displaylink"
done
install -Dm644 "$DL_DIR/99-displaylink.rules" "$AIROOTFS/usr/lib/udev/rules.d/99-displaylink.rules"
install -Dm755 "$DL_DIR/udev.sh"               "$AIROOTFS/opt/displaylink/udev.sh"
install -Dm644 "$DL_DIR/displaylink.service"   "$AIROOTFS/usr/lib/systemd/system/displaylink.service"
install -Dm755 "$DL_DIR/displaylink-sleep.sh"  "$AIROOTFS/usr/lib/systemd/system-sleep/displaylink.sh"
mkdir -p "$AIROOTFS/usr/lib/systemd/system/multi-user.target.wants"
ln -sf ../displaylink.service "$AIROOTFS/usr/lib/systemd/system/multi-user.target.wants/displaylink.service"
mkdir -p "$AIROOTFS/var/log/displaylink"
echo "[+] DisplayLink stack staged (evdi $EVDI_VER for kernel $KVER)"
# ─────────────────────────────────────────────────────────────────────────────

# --- T2 Mac support: linux-t2 kernel + T2 modules in the ISO initramfs -------
# The T2 chip routes the keyboard, trackpad, Touch Bar and audio through
# apple-bce (t2bce_*), which only the linux-t2 kernel provides. Ship that
# kernel, force its modules into the initramfs, and tell the boot entries to
# use it plus T2-tuned kernel parameters so the live ISO boots with no network.
mkdir -p "$PROFILE/airootfs/etc/mkinitcpio.conf.d"
cat > "$PROFILE/airootfs/etc/mkinitcpio.conf.d/t2.conf" <<'EOF'
# T2 Mac support: apple-bce provides keyboard/trackpad/Touch Bar/audio.
MODULES=(t2bce_dma t2bce_core t2bce_vhci hid-appletb-kbd nvme apple_bl)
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

cat <<'BASHEOF' > "$LIVE_HOME/.bashrc"
export PATH="$HOME/.local/bin:$PATH"
export XCURSOR_THEME=samos
export XCURSOR_SIZE=32
PS1='\[\e[1;32m\][live@SAMos-ISO \W]\$\[\e[0m\] '
if [[ $- == *i* ]]; then fastfetch; fi
if [[ -z "$WAYLAND_DISPLAY" && "${XDG_VTNR:-0}" -eq 1 ]]; then exec sway; fi
BASHEOF

sed -i '/file_permissions=(/a \  ["/home/live"]="1000:1000:755"\n  ["/home/live/"]="1000:1000:755"\n  ["/usr/local/bin/install-samos"]="0:0:755"' "$PROFILE/profiledef.sh"

mkarchiso -v -C /var/tmp/samos-mkarchiso-pacman.conf -w "$BUILD_DIR/work" -o "$OUT_DIR" "$PROFILE"

rm -rf "$BUILD_DIR"
echo "[+] Build complete! ISO saved in: $OUT_DIR"
ls -lh "$OUT_DIR"/*.iso
