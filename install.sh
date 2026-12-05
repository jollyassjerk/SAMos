#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${SAMOS_REPO:-${FTSN_REPO:-https://github.com/jollyassjerk/SAMos.git}}"

# Log everything to the live session AND copy into the installed system on exit,
# so install failures are recoverable after reboot.
LOG=/tmp/samos-install.log
exec > >(tee -a "$LOG") 2>&1
trap 'cp "$LOG" /mnt/var/log/samos-install.log 2>/dev/null || true' EXIT

echo "=========================================="
echo '   ____    _    __  __   ___    ____  '
echo '  / ___|  / \  |  \/  | / _ \  / ___| '
echo '  \___ \ / _ \ | |\/| || | | | \___ \ '
echo '   ___) / ___ \| |  | || |_| |  ___) |'
echo '  |____/_/   \_\_|  |_| \___/  |____/ '
echo "     SAMos v1.3.1 UNIVERSAL NET-BOOTSTRAPPER"
echo "=========================================="

if [[ $EUID -ne 0 ]]; then
   echo "Error: Run this script as root (sudo -i)."
   exit 1
fi

lsblk -d -p -n -l -o NAME,SIZE,MODEL | grep -E "sd|nvme|vd"
echo ""
read -rp "Enter target drive to WIPE (e.g. /dev/nvme0n1 or /dev/sda or /dev/vda): " DISK < /dev/tty
read -rp "ALL DATA ON $DISK WILL BE DESTROYED. Type 'YES' to continue: " CONFIRM < /dev/tty
[[ "${CONFIRM:-}" == "YES" ]] || exit 1

read -rp "Enter your username [default: sean]: " USERNAME < /dev/tty
USERNAME=${USERNAME:-sean}
read -rsp "Enter password for $USERNAME (and root): " PASSWORD < /dev/tty
echo ""
read -rp "Enter hostname [default: samos]: " HOSTNAME < /dev/tty
HOSTNAME=${HOSTNAME:-samos}

if ! command -v pacstrap &>/dev/null; then
    echo "[*] Non-Arch live environment detected. Installing arch-install-scripts..."
    if command -v apt-get &>/dev/null; then
        apt-get update && apt-get install -y arch-install-scripts dosfstools btrfs-progs gdisk
    elif command -v dnf &>/dev/null; then
        dnf install -y arch-install-scripts dosfstools btrfs-progs gdisk
    else
        echo "Unsupported live USB package manager. Boot an Arch, Omarchy, Ubuntu, Mint, or Fedora live ISO."
        exit 1
    fi
fi

umount -R /mnt 2>/dev/null || true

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

# Build clean online pacman config using variables so URLs are never stripped
M1="mirror.rackspace.com/archlinux"
M2="mirrors.edge.kernel.org/archlinux"
cat <<PCEOF > /tmp/samos-pacman.conf
[options]
Architecture = auto
ParallelDownloads = 10
SigLevel = Required DatabaseOptional

[core]
Server = https://${M1}/\$repo/os/\$arch
Server = https://${M2}/\$repo/os/\$arch

[extra]
Server = https://${M1}/\$repo/os/\$arch
Server = https://${M2}/\$repo/os/\$arch
PCEOF

# Refresh the live environment's keyring first to avoid marginal-trust failures mid-install
pacman -Sy --noconfirm archlinux-keyring || true

echo "[*] Bootstrapping base Arch system..."
pacstrap -C /tmp/samos-pacman.conf -K /mnt base linux linux-firmware intel-ucode amd-ucode btrfs-progs networkmanager git sudo archlinux-keyring

genfstab -U /mnt >> /mnt/etc/fstab

echo "[*] Cloning SAMos repo inside target chroot..."
arch-chroot /mnt git clone "$REPO_URL" /root/SAMos

cat <<EOF > /mnt/root/install_vars.env
USERNAME="$USERNAME"
PASSWORD="$PASSWORD"
HOSTNAME="$HOSTNAME"
REPO_URL="$REPO_URL"
EOF

chmod +x /mnt/root/SAMos/configure.sh
arch-chroot /mnt /root/SAMos/configure.sh

rm -f /mnt/root/install_vars.env /tmp/samos-pacman.conf
umount -R /mnt
echo "[+] SAMos v1.3.1 installation complete! Rebooting in 5 seconds..."
sleep 5
reboot
