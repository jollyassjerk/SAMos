#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${FTSN_REPO:-https://github.com/jollyassjerk/ftsnOS.git}"

echo "=========================================="
echo "   __ _                 ___  ____  "
echo "  / _| |_ ___ _ __     / _ \/ ___| "
echo " | |_| __/ __| '_ \   | | | \___ \ "
echo " |  _| |_\__ \ | | |  | |_| |___) |"
echo " |_|  \__|___/_| |_|   \___/|____/ "
echo "      v1.2 LIVE USB BOOTSTRAPPER   "
echo "=========================================="

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run this script as root (sudo -i)."
   exit 1
fi

lsblk -d -p -n -l -o NAME,SIZE,MODEL | grep -E "sd|nvme|vd"
echo ""
read -rp "Enter target drive to WIPE (e.g. /dev/nvme0n1 or /dev/sda or /dev/vda): " DISK
read -rp "ALL DATA ON $DISK WILL BE DESTROYED. Type 'YES' to continue: " CONFIRM
[[ "$CONFIRM" == "YES" ]] || exit 1

read -rp "Enter your username [default: sean]: " USERNAME
USERNAME=${USERNAME:-sean}
read -rsp "Enter password for $USERNAME (and root): " PASSWORD
echo ""
read -rp "Enter hostname [default: ftsnos]: " HOSTNAME
HOSTNAME=${HOSTNAME:-ftsnos}

if ! command -v pacstrap &>/dev/null; then
    echo "[*] Non-Arch live environment detected. Installing arch-install-scripts..."
    if command -v apt-get &>/dev/null; then
        apt-get update && apt-get install -y arch-install-scripts dosfstools btrfs-progs
    elif command -v dnf &>/dev/null; then
        dnf install -y arch-install-scripts dosfstools btrfs-progs
    else
        echo "Unsupported live USB package manager. Boot an Arch or Debian/Ubuntu/Fedora live ISO."
        exit 1
    fi
fi

echo "[*] Partitioning $DISK (EFI + Btrfs root)..."
wipefs -af "$DISK"
sgdisk -Z "$DISK"
sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI" "$DISK"
sgdisk -n 2:0:0     -t 2:8300 -c 2:"ROOT" "$DISK"
partprobe "$DISK"
sleep 2

if [[ "$DISK" == *"nvme"* || "$DISK" == *"mmcblk"* ]]; then
    PART_EFI="${DISK}p1"
    PART_ROOT="${DISK}p2"
else
    PART_EFI="${DISK}1"
    PART_ROOT="${DISK}2"
fi

mkfs.fat -F32 "$PART_EFI"
mkfs.btrfs -f "$PART_ROOT"

mount "$PART_ROOT" /mnt
btrfs subvolume create /mnt/@
btrfs subvolume create /mnt/@home
btrfs subvolume create /mnt/@snapshots
umount /mnt

mount -o noatime,compress=zstd,subvol=@ "$PART_ROOT" /mnt
mkdir -p /mnt/{boot/efi,home,.snapshots}
mount -o noatime,compress=zstd,subvol=@home "$PART_ROOT" /mnt/home
mount -o noatime,compress=zstd,subvol=@snapshots "$PART_ROOT" /mnt/.snapshots
mount "$PART_EFI" /mnt/boot/efi

echo "[*] Bootstrapping base Arch system..."
pacstrap -K /mnt base linux linux-firmware btrfs-progs networkmanager git sudo

genfstab -U /mnt >> /mnt/etc/fstab

echo "[*] Cloning ftsnOS repo inside target chroot..."
arch-chroot /mnt git clone "$REPO_URL" /root/ftsnOS

cat <<EOF > /mnt/root/install_vars.env
USERNAME="$USERNAME"
PASSWORD="$PASSWORD"
HOSTNAME="$HOSTNAME"
REPO_URL="$REPO_URL"
EOF

chmod +x /mnt/root/ftsnOS/configure.sh
arch-chroot /mnt /root/ftsnOS/configure.sh

rm -f /mnt/root/install_vars.env
umount -R /mnt
echo "[+] ftsnOS v1.2 installation complete! Rebooting in 5 seconds..."
sleep 5
reboot
