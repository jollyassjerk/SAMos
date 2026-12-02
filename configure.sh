#!/usr/bin/env bash
set -euo pipefail
source /root/install_vars.env

ln -sf /usr/share/zoneinfo/America/Los_Angeles /etc/localtime
hwclock --systohc
grep -q "^en_US.UTF-8 UTF-8" /etc/locale.gen || echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "KEYMAP=us" > /etc/vconsole.conf
echo "$HOSTNAME" > /etc/hostname

# OS Branding (/etc/os-release & TTY /etc/issue)
cat <<'EOF' > /etc/os-release
NAME="ftsnOS"
PRETTY_NAME="ftsnOS 1.1 (Bebop)"
ID=ftsnos
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;51;255;51"
HOME_URL="https://bigsexysean.online"
LOGO=ftsnos
EOF

cat <<'EOF' > /etc/issue
\e[1;32m
   __ _                 ___  ____  
  / _| |_ ___ _ __     / _ \/ ___| 
 | |_| __/ __| '_ \   | | | \___ \ 
 |  _| |_\__ \ | | |  | |_| |___) |
 |_|  \__|___/_| |_|   \___/|____/  v1.1 (Bebop)
\e[0;32m
 [ KERNEL: \r | TTY: \l | HOST: \n ]
 [ UNAUTHORIZED ACCESS PROHIBITED — ALL SESSIONS LOGGED ]
\e[0m
EOF

# Idempotent User Creation & Sudo
echo "root:$PASSWORD" | chpasswd
id -u "$USERNAME" &>/dev/null || useradd -m -G wheel,audio,video,storage,lp -s /bin/bash "$USERNAME"
echo "$USERNAME:$PASSWORD" | chpasswd
echo "%wheel ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/99-ftsnos

# Prevent pacman download timeout over slower links/proxies
grep -q "DisableDownloadTimeout" /etc/pacman.conf || sed -i '/\[options\]/a DisableDownloadTimeout' /etc/pacman.conf

# Install official packages
pacman -Syu --noconfirm --needed - < /root/ftsnOS/packages.txt

# Bootloader Branding + Btrfs Snapshot Boot Entries
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="ftsnOS"/' /etc/default/grub
grep -q "^GRUB_COLOR_NORMAL=" /etc/default/grub || echo 'GRUB_COLOR_NORMAL="green/black"' >> /etc/default/grub
grep -q "^GRUB_COLOR_HIGHLIGHT=" /etc/default/grub || echo 'GRUB_COLOR_HIGHLIGHT="black/green"' >> /etc/default/grub
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ftsnOS
grub-mkconfig -o /boot/grub/grub.cfg

# Configure Snapper automatic snapshots (idempotent)
if ! snapper --no-dbus -c root get-config &>/dev/null; then
    umount /.snapshots || true
    rm -rf /.snapshots
    snapper --no-dbus -c root create-config /
    btrfs subvolume delete /.snapshots || true
    mkdir -p /.snapshots
    mount -a
    chmod 750 /.snapshots
fi

# Configure zram swap
cat <<'EOF' > /etc/systemd/zram-generator.conf
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF

# Hardened Networking: DNS-over-TLS & MAC Address Randomization
mkdir -p /etc/systemd/resolved.conf.d /etc/NetworkManager/conf.d
cat <<'EOF' > /etc/systemd/resolved.conf.d/99-ftsnos-dot.conf
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net
FallbackDNS=1.0.0.1#cloudflare-dns.com 149.112.112.112#dns.quad9.net
DNSOverTLS=opportunistic
EOF

cat <<'EOF' > /etc/NetworkManager/conf.d/99-ftsnos-privacy.conf
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=random
ethernet.cloned-mac-address=random
EOF

# Enable core services
systemctl enable NetworkManager
systemctl enable systemd-resolved
systemctl enable ly.service
systemctl enable cups.service
systemctl enable avahi-daemon.service
systemctl enable grub-btrfsd.service
systemctl enable "syncthing@${USERNAME}.service"
ufw default deny incoming
ufw default allow outgoing
ufw --force enable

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

# Install yay, AUR packages, ftsnos-core PKGBUILD, and user dotfiles
sudo -u "$USERNAME" bash <<'USEREOF'
set -euo pipefail
if ! command -v yay &>/dev/null; then
    cd /tmp
    rm -rf yay-bin
    git clone https://aur.archlinux.org/yay-bin.git
    cd yay-bin && makepkg -si --noconfirm
    cd /tmp && rm -rf yay-bin
fi

yay -S --noconfirm --needed - < /root/ftsnOS/aur.txt

mkdir -p ~/.local/share ~/.local/bin ~/.config
rm -rf ~/.local/share/ftsnOS
cp -r /root/ftsnOS ~/.local/share/ftsnOS
cp ~/.local/share/ftsnOS/bin/* ~/.local/bin/
chmod +x ~/.local/bin/*
cp -r ~/.local/share/ftsnOS/config/* ~/.config/

# Build & install native ftsnos-core meta-package
cd ~/.local/share/ftsnOS/pkg/ftsnos-core
makepkg -si --noconfirm

# Retro bashrc with fastfetch banner & modern CLI aliases
if ! grep -q "ftsnOS environment" ~/.bashrc; then
cat <<'BASHEOF' >> ~/.bashrc

# --- ftsnOS environment ---
export PATH="$HOME/.local/bin:$PATH"
PS1='\[\e[1;32m\][\[\e[0;32m\]\u@ftsnOS \[\e[1;32m\]\W]\$\[\e[0m\] '
alias ls='eza --icons --group-directories-first'
alias ll='eza -la --icons --group-directories-first'
alias cat='bat --paging=never'
alias sys='ftsn-doctor'
alias rollback='ftsn-rollback'

if [[ $- == *i* ]] && command -v fastfetch &>/dev/null; then
    fastfetch
fi

if [[ -z "$DISPLAY" && "$XDG_VTNR" -eq 1 ]]; then
  exec sway
fi
BASHEOF
fi
USEREOF

echo "%wheel ALL=(ALL:ALL) ALL" > /etc/sudoers.d/99-ftsnos
rm -rf /root/ftsnOS
