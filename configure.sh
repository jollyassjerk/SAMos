#!/usr/bin/env bash
set -euo pipefail
exec > >(tee -a /var/log/samos-configure.log) 2>&1
source /root/install_vars.env

EXTRA_PACKAGES=( )
EXTRA_AUR=( )
if [[ -f /root/SAMos/profile/default.conf ]]; then
    # shellcheck source=/dev/null
    source /root/SAMos/profile/default.conf
fi

ln -sf /usr/share/zoneinfo/America/Los_Angeles /etc/localtime
hwclock --systohc
grep -q "^en_US.UTF-8 UTF-8" /etc/locale.gen || echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "$HOSTNAME" > /etc/hostname

# Prevent pacman slow-connection timeouts on large packages
sed -i '/^\[options\]/a DisableDownloadTimeout' /etc/pacman.conf

# Users & sudo (idempotent)
echo "root:$PASSWORD" | chpasswd
id -u "$USERNAME" &>/dev/null || useradd -m -G wheel,audio,video,storage,lp -s /bin/bash "$USERNAME"
echo "$USERNAME:$PASSWORD" | chpasswd
echo "%wheel ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/99-samos

# --- Apple T2 detection & support -------------------------------------------
# The T2 chip routes the keyboard, trackpad, Touch Bar, audio and internal
# storage through apple-bce, which only the linux-t2 kernel provides. Detect
# the chip and enable the arch-mact2 package repository so T2 packages can be
# installed. lspci may not exist yet in the chroot, so fall back to DMI.
T2=0
if command -v lspci >/dev/null 2>&1 && lspci -nn -d 106b: 2>/dev/null | grep -qE '106b:(1801|1802)'; then
    T2=1
elif [[ -r /sys/class/dmi/id/product_name ]] && \
     grep -qiE 'MacBookAir(8|9),|MacBookPro(15|16),' /sys/class/dmi/id/product_name 2>/dev/null; then
    T2=1
fi

if [[ $T2 -eq 1 ]]; then
    echo "[+] Apple T2 chip detected — enabling T2 support"
    if ! grep -q '^\[arch-mact2\]' /etc/pacman.conf 2>/dev/null; then
        cat >> /etc/pacman.conf <<'EOF'

[arch-mact2]
SigLevel = Never
Server = https://mirror.funami.tech/arch-mact2/os/x86_64
EOF
    fi
fi

# Install official packages
mapfile -t BASE_PKGS < /root/SAMos/packages.txt
mapfile -t PROFILE_PKGS < <(printf '%s\n' "${EXTRA_PACKAGES[@]}" | sed '/^$/d')
pacman -Syu --noconfirm --needed "${BASE_PKGS[@]}" "${PROFILE_PKGS[@]}"

if [[ $T2 -eq 1 ]]; then
    echo "[+] Installing T2 kernel, audio config, Wi-Fi firmware and fan daemon"
    pacman -Sy --noconfirm --needed linux-t2 linux-t2-headers apple-t2-audio-config apple-bcm-firmware-fetcher t2fanrd || {
        echo "WARNING: T2 packages unavailable from arch-mact2; T2 hardware may not work fully" >&2
    }
    # Boot the T2 kernel by default: drop the stock kernel so grub-mkconfig
    # only offers linux-t2, which has apple-bce for the built-in keyboard.
    pacman -Rdd --noconfirm linux 2>/dev/null || true
fi

# --- DisplayLink detection (installed system) -------------------------------
# If a DisplayLink USB graphics adapter is present, install evdi-dkms +
# DisplayLink Manager from the AUR so the dock drives extra displays.
# Not forced on every install — only when the hardware is actually attached.
DL=0
if lsusb -d 17e9:* >/dev/null 2>&1 || lsusb 2>/dev/null | grep -qi 'displaylink'; then
    DL=1
fi

if [[ $DL -eq 1 ]]; then
    echo "[+] DisplayLink hardware detected — installing DisplayLink support"
    if ! grep -q '^\[arch-mact2\]' /etc/pacman.conf 2>/dev/null; then
        cat >> /etc/pacman.conf <<'EOF'

[arch-mact2]
SigLevel = Never
Server = https://mirror.funami.tech/arch-mact2/os/x86_64
EOF
    fi
    pacman -Sy --noconfirm --needed base-devel git linux-t2-headers || true
    # Build evdi-dkms from AUR against the running kernel.
    DL_TMP="$(mktemp -d)"
    trap 'rm -rf "$DL_TMP"' EXIT
    if git clone https://aur.archlinux.org/evdi-dkms.git "$DL_TMP/evdi-dkms" 2>/dev/null; then
        ( cd "$DL_TMP/evdi-dkms" && makepkg -si --noconfirm --needed ) || \
            echo "WARNING: evdi-dkms AUR build failed; DisplayLink may not work" >&2
    else
        echo "WARNING: could not clone evdi-dkms from AUR" >&2
    fi
    # Enable the displaylink service if the unit file exists.
    [[ -f /usr/lib/systemd/system/displaylink.service ]] && \
        systemctl enable displaylink.service 2>/dev/null || true
fi

# Bake the base profile's /etc files into the installed system.
bash /root/SAMos/bin/samos-install-files --repo /root/SAMos --root /

# System-level SAMos Branding
cat <<'EOF' > /etc/os-release
NAME="SAMos"
PRETTY_NAME="SAMos 1.5.1 (Docking)"
ID=samos
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;51;255;51"
HOME_URL="https://bigsexysean.online"
LOGO=samos
EOF

install -Dm644 /root/SAMos/assets/samos-logo.png /usr/share/pixmaps/samos.png

cat <<'EOF' > /etc/issue
\e[1;32m
   ____    _    __  __   ___    ____
  / ___|  / \  |  \/  | / _ \  / ___|
  \\___ \ / _ \ | |\/| || | | | \\___ \
   ___) / ___ \| |  | || |_| |  ___) |
  |____/_/   \_\_|  |_| \___/  |____/  v1.5.1 (Docking)
\e[0;32m
 [AUTHORIZED ACCESS ONLY // KERNEL \\r // TTY \\l]
\e[0m
EOF

# Bootloader + Retro Green GRUB Theme
# Full-disk encryption: installer creates LUKS2 on the root partition and
# passes cryptdevice/root=/dev/mapper/samosroot on the kernel command line.
# /boot stays unencrypted so GRUB does not need to decrypt the root volume.
if [[ "${ENCRYPTED:-no}" == "yes" ]]; then
    if [[ -z "${LUKS_UUID:-}" || -z "${LUKS_NAME:-}" ]]; then
        echo "ERROR: encrypted install is missing LUKS_UUID/LUKS_NAME" >&2
        exit 1
    fi
    if ! grep -q '^HOOKS=' /etc/mkinitcpio.conf; then
        echo 'HOOKS=(base udev autodetect modconf block encrypt filesystems keyboard fsck)' > /etc/mkinitcpio.conf
    else
        sed -i 's/^HOOKS=.*/HOOKS=(base udev autodetect modconf block encrypt filesystems keyboard fsck)/' /etc/mkinitcpio.conf
    fi
    CMDLINE="cryptdevice=UUID=${LUKS_UUID}:${LUKS_NAME} root=/dev/mapper/${LUKS_NAME} rootfstype=btrfs rootflags=subvol=@"
else
    CMDLINE="rootfstype=btrfs rootflags=subvol=@"
fi
if [[ $T2 -eq 1 ]]; then
    CMDLINE="${CMDLINE} intel_iommu=on iommu=pt pm_async=off"
fi
if grep -q '^GRUB_CMDLINE_LINUX=' /etc/default/grub; then
    sed -i "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${CMDLINE}\"|" /etc/default/grub
else
    printf 'GRUB_CMDLINE_LINUX="%s"\n' "$CMDLINE" >> /etc/default/grub
fi

if [[ $T2 -eq 1 ]]; then
    # Force the T2 modules into the initramfs so the built-in keyboard works
    # at the boot loader and LUKS passphrase prompt on T2 Macs.
    if ! grep -q '^MODULES=' /etc/mkinitcpio.conf; then
        echo 'MODULES=(t2bce_dma t2bce_core t2bce_vhci hid-appletb-kbd nvme apple_bl)' >> /etc/mkinitcpio.conf
    else
        sed -i 's/^MODULES=.*/MODULES=(t2bce_dma t2bce_core t2bce_vhci hid-appletb-kbd nvme apple_bl)/' /etc/mkinitcpio.conf
    fi
fi
if [[ "${ENCRYPTED:-no}" == "yes" || $T2 -eq 1 ]]; then
    mkinitcpio -P
fi

sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="SAMos"/' /etc/default/grub
grep -q "^GRUB_COLOR_NORMAL" /etc/default/grub || echo 'GRUB_COLOR_NORMAL="light-green/black"' >> /etc/default/grub
grep -q "^GRUB_COLOR_HIGHLIGHT" /etc/default/grub || echo 'GRUB_COLOR_HIGHLIGHT="black/light-green"' >> /etc/default/grub
install -Dm644 /root/SAMos/assets/boot-splash.png /boot/grub/samos-splash.png
grep -q '^GRUB_BACKGROUND=' /etc/default/grub || echo 'GRUB_BACKGROUND="/boot/grub/samos-splash.png"' >> /etc/default/grub
# Install GRUB for both UEFI and legacy BIOS. install.sh creates a 1 MiB
# BIOS boot partition for this; if DISK is unset (manual configure) only UEFI.
if [[ -n "${DISK:-}" ]]; then
    if ! grub-install --target=i386-pc "$DISK"; then
        echo "WARNING: BIOS GRUB install failed; UEFI boot will still work." >&2
    fi
fi
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=SAMos
grub-mkconfig -o /boot/grub/grub.cfg

# Configure Snapper automatic snapshots (idempotent)
if ! snapper --no-dbus -c root list &>/dev/null; then
    umount /.snapshots || true
    rm -rf /.snapshots
    snapper --no-dbus -c root create-config /
    btrfs subvolume delete /.snapshots || true
    mkdir /.snapshots
    mount -a
    chmod 750 /.snapshots
fi

# Configure zram swap
cat <<'EOF' > /etc/systemd/zram-generator.conf
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF

# Hardened DNS-over-TLS + MAC Address Randomization + mDNS for CUPS
mkdir -p /etc/systemd/resolved.conf.d /etc/NetworkManager/conf.d
cat <<'EOF' > /etc/systemd/resolved.conf.d/dns-over-tls.conf
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net
FallbackDNS=1.0.0.1#cloudflare-dns.com
DNSOverTLS=opportunistic
EOF

cat <<'EOF' > /etc/NetworkManager/conf.d/mac-rand.conf
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=random
ethernet.cloned-mac-address=random
EOF

# Allow active local sessions to manage NetworkManager (single-user desktop)
mkdir -p /etc/polkit-1/rules.d
install -m 644 /root/SAMos/system/etc/polkit-1/rules.d/49-samos-networkmanager.rules \
    /etc/polkit-1/rules.d/49-samos-networkmanager.rules

sed -i 's/^hosts:.*/hosts: mymachines mdns_minimal [NOTFOUND=return] resolve [!UNAVAIL=return] files myhostname dns/' /etc/nsswitch.conf

# Enable core services
systemctl enable NetworkManager
systemctl enable sshd.service
systemctl enable systemd-resolved.service
systemctl disable getty@tty1.service || true
systemctl enable ly@tty1.service
systemctl enable cups.service
systemctl enable avahi-daemon.service
systemctl enable grub-btrfsd.service
if [[ $T2 -eq 1 ]]; then
    systemctl enable t2fanrd.service 2>/dev/null || true
fi
systemctl enable "syncthing@${USERNAME}.service"
ufw default deny incoming
ufw default allow outgoing
ufw allow ssh
ufw --force enable
systemctl enable ufw.service

# Configure Retro 90s Hacker Login (ly)
mkdir -p /etc/ly
cat <<'EOF' > /etc/ly/config.ini
animate = true
animation = matrix
asterisk = *
bg = 0
fg = 2
border_fg = 2
blank_password = false
hide_borders = false
save = true
session_log = .ly-session.log
EOF

# Copy SAMos repo to user's home as root first so permissions are clean
USER_HOME="/home/${USERNAME}"
mkdir -p "${USER_HOME}/.local/share" "${USER_HOME}/.local/bin" "${USER_HOME}/.config"
rm -rf "${USER_HOME}/.local/share/SAMos"
cp -r /root/SAMos "${USER_HOME}/.local/share/SAMos"
cp "${USER_HOME}/.local/share/SAMos/bin/"* "${USER_HOME}/.local/bin/"
cp -r "${USER_HOME}/.local/share/SAMos/config/"* "${USER_HOME}/.config/"
mkdir -p "${USER_HOME}/.local/share/icons"
rm -rf "${USER_HOME}/.local/share/icons/samos"
cp -r "${USER_HOME}/.local/share/SAMos/assets/cursor/samos" "${USER_HOME}/.local/share/icons/samos"
chown -R "${USERNAME}:${USERNAME}" "${USER_HOME}"
chmod +x "${USER_HOME}/.local/bin/"*

# Ship SAMos chrome extension (YT Music ad skipper) system-wide + wrapper so
# google-chrome always launches with it loaded.
mkdir -p /usr/share/samos/chrome-extensions
rm -rf /usr/share/samos/chrome-extensions/adskipper
cp -r "${USER_HOME}/.local/share/SAMos/assets/chrome-extensions/adskipper" /usr/share/samos/chrome-extensions/adskipper
for b in google-chrome google-chrome-stable; do
    cat > "/usr/local/bin/$b" <<'WRAP'
#!/bin/sh
exec /opt/google/chrome/google-chrome --load-extension=/usr/share/samos/chrome-extensions/adskipper "$@"
WRAP
    chmod 755 "/usr/local/bin/$b"
done

# Install yay & AUR packages + configure shell as user
sudo -u "$USERNAME" bash <<'USEREOF'
set -euo pipefail
if ! command -v yay &>/dev/null; then
    cd /tmp
    rm -rf yay-bin
    git clone https://aur.archlinux.org/yay-bin.git
    cd yay-bin && makepkg -si --noconfirm
    cd /tmp && rm -rf yay-bin
fi

mapfile -t BASE_AUR < ~/.local/share/SAMos/aur.txt
mapfile -t PROFILE_AUR < <(printf '%s\n' "${EXTRA_AUR[@]}" | sed '/^$/d')
yay -S --noconfirm --needed "${BASE_AUR[@]}" "${PROFILE_AUR[@]}"

# Local patched builds (AUR ytui-music is broken on current OpenSSL/rustc)
if [ -d ~/.local/share/SAMos/pkg/ytui-music ]; then
    (cd ~/.local/share/SAMos/pkg/ytui-music && BUILDDIR=/tmp/makepkg-ytui-music makepkg -si --noconfirm --needed) \
        || echo "WARNING: local ytui-music build failed" >&2
fi

cat <<'BASHEOF' > ~/.bashrc
export PATH="$HOME/.local/bin:$PATH"
export XCURSOR_THEME=samos
export XCURSOR_SIZE=32
PS1='\[\e[1;32m\][\u@SAMos \W]\$\[\e[0m\] '

alias sys='samos-doctor'
alias rollback='samos-rollback'
alias ls='eza --icons --group-directories-first'
alias ll='eza -la --icons --group-directories-first'
alias cat='bat --style=plain'

if [[ $- == *i* ]]; then
    fastfetch
fi
BASHEOF
USEREOF

echo "%wheel ALL=(ALL:ALL) ALL" > /etc/sudoers.d/99-samos
rm -rf /root/SAMos
