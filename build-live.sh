#!/usr/bin/env bash
# SAMos minimal live ISO builder.
#
# Builds a ~4GB live USB that runs entirely in RAM (copytoram), with just
# enough to get networking connected on a MacBook Air and then run the
# SAMos installer via `curl -fsSL ... | bash`.
#
# Intended contents:
#   - Linux kernel + initramfs (linux-t2 on T2 Macs, linux otherwise)
#   - Networking: iw, wpa_supplicant, dhcpcd, iwd, NetworkManager, nmcli, nmtui
#   - MacBook Air Wi-Fi: brcmfmac module + samos-wifi-setup script + tutorial
#   - curl, bash, lsblk, cryptsetup, arch-install-scripts
#   - No desktop environment — just a shell and a README
#
# Usage: sudo ./build-live.sh

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run as root (sudo -E ./build-live.sh)"
   exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="/var/tmp/samos-live-build"
OUT_DIR="${REPO_DIR}/out"
ISO_NAME="SAMos-live-x86_64.iso"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/work" "$OUT_DIR"

# Start from archiso releng profile (minimal, no desktop bloat).
cp -r /usr/share/archiso/configs/releng "$BUILD_DIR/profile"
PROFILE="$BUILD_DIR/profile"

sed -i 's|^iso_name=.*|iso_name="SAMos"|' "$PROFILE/profiledef.sh"
sed -i 's|^iso_label=.*|iso_label="SAMOS_LIVE"|' "$PROFILE/profiledef.sh"
sed -i 's|^iso_publisher=.*|iso_publisher="SAMos <https://bigsexysean.online>"|' "$PROFILE/profiledef.sh"
sed -i 's|^iso_application=.*|iso_application="SAMos Live Installer"|' "$PROFILE/profiledef.sh"

find "$PROFILE/efiboot" "$PROFILE/syslinux" -type f -exec sed -i 's|Arch Linux|SAMos|g' {} +

# --- SAMos branding: copy assets and configure limine bootloader --------------
REPO_DIR="${GITHUB_WORKSPACE:-$(pwd)}"

# Write a clean profiledef.sh with limine bootloader
cat > "$PROFILE/profiledef.sh" <<'PROFILEEOF'
iso_name="SAMos"
iso_label="SAMOS_LIVE"
iso_publisher="SAMos <https://bigsexysean.online>"
iso_application="SAMos Live Installer"
iso_version="1.8.7"
install_dir="arch"
arch="x86_64"
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito' 'uefi-x64.limine.esp' 'uefi-x64.limine.eltorito')
uefi_bootloader="limine"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15' '-b' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
)
PROFILEEOF

# Install limine bootloader
sed -i '/^syslinux$/d' "$PROFILE/packages.x86_64"
echo "limine" >> "$PROFILE/packages.x86_64"

# Copy boot splash and logo to airootfs for limine
mkdir -p "$PROFILE/airootfs/boot"
cp "$REPO_DIR/assets/boot-splash.bmp" "$PROFILE/airootfs/boot/boot-splash.bmp"
cp "$REPO_DIR/assets/boot-splash.png" "$PROFILE/airootfs/boot/boot-splash.png"
cp "$REPO_DIR/assets/samos-logo.png" "$PROFILE/airootfs/boot/samos-logo.png"

# Create limine.conf with SAMos branding and version
ISO_VERSION="1.8.7"
cat > "$PROFILE/airootfs/boot/limine.conf" <<LIMINEOF
timeout: 5
default_entry: SAMos Live

:SAMos Live
    protocol: linux
    kernel_path: /boot/vmlinuz-linux
    cmdline: quiet loglevel=3 rd.systemd.show_status=auto rd.udev.log_level=3
    module_path: /boot/initramfs-linux.img

:SAMos Live (fallback)
    protocol: linux
    kernel_path: /boot/vmlinuz-linux
    cmdline: quiet loglevel=3 rd.systemd.show_status=auto rd.udev.log_level=3
    module_path: /boot/initramfs-linux-fallback.img

:UEFI Shell v2
    protocol: efi
    path: /EFI/shellx64_v2.efi

:UEFI Shell v1
    protocol: efi
    path: /EFI/shellx64_v1.efi

:Reboot
    protocol: reboot

:Power Off
    protocol: poweroff

# SAMos branding
MENU_TITLE SAMos Live Installer v$ISO_VERSION
MENU_BACKGROUND /boot/boot-splash.bmp
MENU_COLOR_TITLE 1;37;40 #ffffffff #00000000
MENU_COLOR_NORMAL 1;37;40 #ffffffff #00000000
MENU_COLOR_HIGHLIGHT 1;32;40 #ffffffff #00000000
MENU_COLOR_BORDER 30;40 #ffffffff #00000000
MENU_COLOR_TIMEOUT 1;33;40 #ffffffff #00000000
MENU_COLOR_CMDLINE 1;37;40 #ffffffff #00000000
LIMINEOF

# Also update syslinux if present (for BIOS boot)
if [[ -f "$PROFILE/syslinux/syslinux.cfg" ]]; then
    sed -i 's|Arch Linux|SAMos|g' "$PROFILE/syslinux/syslinux.cfg"
    sed -i "s|UI menu.c32|UI menu.c32\nMENU BACKGROUND /boot/boot-splash.png\nMENU TITLE SAMos Live Installer v$ISO_VERSION|" "$PROFILE/syslinux/syslinux.cfg"
fi

# --- Minimal package list: networking + installer tools only -----------------
: > "$PROFILE/packages.x86_64"
cat <<'PKGEOF' >> "$PROFILE/packages.x86_64"
# Base (required for bootable ISO)
linux
base
pacman
git
mkinitcpio
mkinitcpio-archiso
arch-install-scripts

# Bootloaders (for the live USB itself)
grub
efibootmgr
syslinux
dosfstools
gptfdisk

# Networking — Ethernet works out of the box; Wi-Fi needs firmware (see below)
networkmanager
iwd
iw
wpa_supplicant
dhcpcd
openssh
networkmanager-openvpn

# Firmware
linux-firmware
linux-firmware-broadcom

# System tools
bash
util-linux
cryptsetup
curl
wget
which
less
iproute2
iputils
pciutils
usbutils
PKGEOF

# Apply SAMos files to the airootfs
if [[ -f "$REPO_DIR/bin/samos-install-files" ]]; then
    bash "$REPO_DIR/bin/samos-install-files" --repo "$REPO_DIR" --root "$PROFILE/airootfs"
fi

# --- Live user with auto-login to a shell ------------------------------------
mkdir -p "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d"
cat > "$PROFILE/airootfs/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\\\u' --noclear --autologin live %I $TERM
EOF

echo "live:x:1000:1000:SAMos Live User:/home/live:/bin/bash" >> "$PROFILE/airootfs/etc/passwd"
echo "live:x:1000:" >> "$PROFILE/airootfs/etc/group"
echo "live::19000:0:99999:7:::" >> "$PROFILE/airootfs/etc/shadow"
echo "wheel:x:10:root,live" >> "$PROFILE/airootfs/etc/group"
echo "video:x:91:live" >> "$PROFILE/airootfs/etc/group"
echo "audio:x:90:live" >> "$PROFILE/airootfs/etc/group"
echo "storage:x:92:live" >> "$PROFILE/airootfs/etc/group"
echo "network:x:93:live" >> "$PROFILE/airootfs/etc/group"
echo "power:x:94:live" >> "$PROFILE/airootfs/etc/group"
mkdir -p "$PROFILE/airootfs/etc/sudoers.d"
echo "live ALL=(ALL:ALL) NOPASSWD: ALL" > "$PROFILE/airootfs/etc/sudoers.d/live"
chmod 440 "$PROFILE/airootfs/etc/sudoers.d/live"

# Also configure serial console for Hyper-V / VMs
mkdir -p "$PROFILE/airootfs/etc/systemd/system/serial-getty@ttyS0.service.d"
cat > "$PROFILE/airootfs/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\u' --noclear --autologin live %I $TERM
EOF

# --- Live home: README + wifi setup script -----------------------------------
LIVE_HOME="$PROFILE/airootfs/home/live"
mkdir -p "$LIVE_HOME/.config" "$LIVE_HOME/.local/bin" "$LIVE_HOME/Desktop"

# Networking tutorial for MacBook Air
cat > "$LIVE_HOME/Desktop/NETWORKING-README.txt" <<'EOF'
======================================================================
 SAMos Live — Getting Online (MacBook Air / Broadcom Wi-Fi)
======================================================================

This live image runs entirely in RAM. Nothing you do here persists after
reboot — that's by design. Use it to get online, then run the installer.

ETHERNET (recommended on MacBook Air)
-------------------------------------
Plug in a USB-C to Ethernet adapter. Networking comes up automatically.
Run `ip addr` to confirm, then skip to "Install SAMos".

Wi-Fi — MacBook Air with Broadcom BCM4377 (T2 and many Intel models)
---------------------------------------------------------------------
Apple does not allow redistribution of the Broadcom Wi-Fi firmware, so it
is NOT on this ISO. You must extract it from your macOS installation:

  1. Boot macOS and locate the firmware blob:
     /System/Library/Extensions/IO80211Family.kext/Contents/PlugIns/
     AirPortBrcmNIC.kext/Contents/MacOS/brcmfmac4377-pcie.bin
     (filename may vary by model — look for brcmfmac4377*)

  2. Copy it to this USB stick (or any FAT32 drive).

  3. Boot this live USB, plug in the drive with the firmware, and run:
     sudo samos-wifi-setup

     It will detect your Mac, copy the firmware into /lib/firmware/brcm/,
     load the brcmfmac driver, and bring up wlan0.

  4. Connect to Wi-Fi:
     nmcli device wifi list
     nmcli device wifi connect <SSID> password <PASS>

  5. Test: curl -I https://github.com

  6. Install SAMos:
     curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install-samos | sudo bash

If you don't have the firmware blob, use Ethernet instead — it needs nothing.

Alternative Wi-Fi tool: nmtui (text UI) or `wifi-menu` if available.

======================================================================
EOF

chmod 644 "$LIVE_HOME/Desktop/NETWORKING-README.txt"

# Copy the MacBook Air Wi-Fi setup script
if [[ -f "$REPO_DIR/bin/samos-wifi-setup" ]]; then
    cp "$REPO_DIR/bin/samos-wifi-setup" "$LIVE_HOME/.local/bin/samos-wifi-setup"
    chmod 755 "$LIVE_HOME/.local/bin/samos-wifi-setup"
    # Also install into /usr/local/bin for the live session
    mkdir -p "$PROFILE/airootfs/usr/local/bin"
    cp "$REPO_DIR/bin/samos-wifi-setup" "$PROFILE/airootfs/usr/local/bin/samos-wifi-setup"
    chmod 755 "$PROFILE/airootfs/usr/local/bin/samos-wifi-setup"
fi

# Autologin runs the README cat + prompt
cat > "$LIVE_HOME/.bashrc" <<'EOF'
export PATH="$HOME/.local/bin:$PATH"
PS1='\[\e[1;32m\][live@SAMos \W]\[\e[0m\]\$ '
echo ""
echo "================================================================"
echo "  SAMos Live — minimal installer environment"
echo "  Read /home/live/Desktop/NETWORKING-README.txt first"
echo "  Run: curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install-samos | sudo bash"
echo "================================================================"
echo ""
EOF

# Enable NetworkManager for Ethernet auto-connect
mkdir -p "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service \
    "$PROFILE/airootfs/etc/systemd/system/multi-user.target.wants/NetworkManager.service"

# --- T2 kernel modules for MacBook Air ---------------------------------------
mkdir -p "$PROFILE/airootfs/etc/modules-load.d"
cat > "$PROFILE/airootfs/etc/modules-load.d/samos-wifi.conf" <<'EOF'
# Broadcom Wi-Fi (MacBook Air BCM4377)
brcmfmac
EOF

# --- Build with copytoram (runs entirely in RAM) -----------------------------
mkarchiso -v -w "$BUILD_DIR/work" -o "$OUT_DIR" "$PROFILE"

rm -rf "$BUILD_DIR"
echo ""
echo "[+] Live ISO built: $OUT_DIR/$ISO_NAME"
echo "[+] Size target: under 4GB"
echo "[+] Flash with: sudo dd if=$OUT_DIR/$ISO_NAME of=/dev/sdX bs=4M oflag=sync status=progress"
ls -lh "$OUT_DIR"/*.iso
