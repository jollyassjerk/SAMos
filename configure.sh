#!/usr/bin/env bash
set -euo pipefail
source /root/install_vars.env

ln -sf /usr/share/zoneinfo/America/Los_Angeles /etc/localtime
hwclock --systohc
echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf
echo "$HOSTNAME" > /etc/hostname

echo "root:$PASSWORD" | chpasswd
useradd -m -G wheel,audio,video,storage,lp -s /bin/bash "$USERNAME"
echo "$USERNAME:$PASSWORD" | chpasswd
echo "%wheel ALL=(ALL:ALL) NOPASSWD: ALL" > /etc/sudoers.d/99-ftsnos

pacman -Syu --noconfirm --needed - < /root/ftsnOS/packages.txt

grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ftsnOS
grub-mkconfig -o /boot/grub/grub.cfg

umount /.snapshots || true
rm -rf /.snapshots
snapper --no-dbus -c root create-config /
btrfs subvolume delete /.snapshots || true
mkdir /.snapshots
mount -a
chmod 750 /.snapshots

cat <<EOF > /etc/systemd/zram-generator.conf
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF

systemctl enable NetworkManager
systemctl enable ly.service
systemctl enable cups.service
systemctl enable avahi-daemon.service
systemctl enable grub-btrfsd.service
systemctl enable "syncthing@${USERNAME}.service"
ufw default deny incoming
ufw default allow outgoing
ufw --force enable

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

sudo -u "$USERNAME" bash <<'USEREOF'
set -euo pipefail
cd /tmp
git clone https://aur.archlinux.org/yay-bin.git
cd yay-bin && makepkg -si --noconfirm
cd /tmp && rm -rf yay-bin

yay -S --noconfirm --needed - < /root/ftsnOS/aur.txt

mkdir -p ~/.local/share ~/.local/bin ~/.config
cp -r /root/ftsnOS ~/.local/share/ftsnOS
cp ~/.local/share/ftsnOS/bin/* ~/.local/bin/
chmod +x ~/.local/bin/*

cp -r ~/.local/share/ftsnOS/config/* ~/.config/

cat <<'BASHEOF' >> ~/.bashrc
export PATH="$HOME/.local/bin:$PATH"
PS1='\[\e[1;32m\][\u@ftsnOS \W]\$\[\e[0m\] '
if [[ -z "$DISPLAY" && "$XDG_VTNR" -eq 1 ]]; then
  exec sway
fi
BASHEOF
USEREOF

echo "%wheel ALL=(ALL:ALL) ALL" > /etc/sudoers.d/99-ftsnos
rm -rf /root/ftsnOS
