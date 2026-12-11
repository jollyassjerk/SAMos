#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${SAMOS_REPO:-${FTSN_REPO:-https://github.com/jollyassjerk/SAMos.git}}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# When run from the ISO-baked copy (or a git clone), use those sources and never
# depend on GitHub. Fall back to cloning only for piped/curl installs.
SOURCE_REPO=""
if [[ -f "$SCRIPT_DIR/packages.txt" && -f "$SCRIPT_DIR/configure.sh" ]]; then
    SOURCE_REPO="$SCRIPT_DIR"
fi

# Log everything to the live session AND copy into the installed system on exit,
# so install failures are recoverable after reboot.
LOG=/tmp/samos-install.log
exec > >(tee -a "$LOG") 2>&1
cleanup() {
    # Never leave the temporary root password behind on the target.
    rm -f /mnt/root/install_vars.env /tmp/samos-pacman.conf
    cp "$LOG" /mnt/var/log/samos-install.log 2>/dev/null || true
}
trap cleanup EXIT

echo "=========================================="
echo '   ____    _    __  __   ___    ____  '
echo '  / ___|  / \  |  \/  | / _ \  / ___| '
echo '  \___ \ / _ \ | |\/| || | | | \___ \ '
echo '   ___) / ___ \| |  | || |_| |  ___) |'
echo '  |____/_/   \_\_|  |_| \___/  |____/ '
echo "     SAMos v1.5.0 UNIVERSAL NET-BOOTSTRAPPER"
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

[[ -b "$DISK" ]] || { echo "Error: $DISK is not a block device." >&2; exit 1; }
if [[ "$(lsblk -dn -o TYPE "$DISK" 2>/dev/null | head -n1)" != "disk" ]]; then
    echo "Error: $DISK is a partition, not a whole disk. Choose the disk (e.g. /dev/sda), not a partition." >&2
    exit 1
fi

# Never wipe the disk that is hosting the live environment, and refuse to
# continue while the target has mounted partitions.
LIVE_ROOT_SRC="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
if [[ -n "$LIVE_ROOT_SRC" ]]; then
    LIVE_DISK="$(lsblk -no PKNAME "$LIVE_ROOT_SRC" 2>/dev/null | head -n1 || true)"
    if [[ -n "$LIVE_DISK" && "/dev/$LIVE_DISK" == "$DISK" ]]; then
        echo "Refusing to wipe $DISK: it hosts the running live environment." >&2
        exit 1
    fi
fi
if lsblk -nr -o MOUNTPOINT "$DISK" 2>/dev/null | grep -q '[^[:space:]]'; then
    echo "Error: $DISK has mounted partitions. Unmount them first." >&2
    exit 1
fi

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

echo "[*] Partitioning $DISK (BIOS boot + EFI + Btrfs root)..."
wipefs -af "$DISK"
sgdisk -Z "$DISK"
# 1 MiB BIOS boot partition for GRUB legacy/ BIOS boot; 512M EFI; rest root.
sgdisk -n 1:0:+1M -t 1:216 -c 1:"BIOS" "$DISK"
sgdisk -n 2:0:+512M -t 2:ef00 -c 2:"EFI" "$DISK"
sgdisk -n 3:0:0     -t 3:8300 -c 3:"ROOT" "$DISK"
partprobe "$DISK"
sleep 2

if [[ "$DISK" == *"nvme"* || "$DISK" == *"mmcblk"* ]]; then
    PART_EFI="${DISK}p2"
    PART_ROOT="${DISK}p3"
else
    PART_EFI="${DISK}2"
    PART_ROOT="${DISK}3"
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

if [[ -n "$SOURCE_REPO" ]]; then
    echo "[*] Using SAMos sources baked into this ISO (offline): $SOURCE_REPO"
    rm -rf /mnt/root/SAMos
    cp -a "$SOURCE_REPO" /mnt/root/SAMos
    rm -rf /mnt/root/SAMos/out
else
    echo "[*] Cloning SAMos repo inside target chroot..."
    arch-chroot /mnt git clone "$REPO_URL" /root/SAMos
fi

# The installed system's ~/.local/share/SAMos is its update source. Make sure it
# is a git repo even when the ISO-baked copy was stripped of .git.
if [[ ! -d /mnt/root/SAMos/.git ]]; then
    arch-chroot /mnt git -C /root/SAMos init -b main
    arch-chroot /mnt git -C /root/SAMos remote add origin "$REPO_URL"
    arch-chroot /mnt git -C /root/SAMos config user.name "SAMos installer"
    arch-chroot /mnt git -C /root/SAMos config user.email "samos@localhost"
    arch-chroot /mnt git -C /root/SAMos add .
    arch-chroot /mnt git -C /root/SAMos commit -m "SAMos install snapshot"
fi

cat <<EOF > /mnt/root/install_vars.env
USERNAME="$USERNAME"
PASSWORD="$PASSWORD"
HOSTNAME="$HOSTNAME"
REPO_URL="$REPO_URL"
DISK="$DISK"
EOF
chmod 600 /mnt/root/install_vars.env

chmod +x /mnt/root/SAMos/configure.sh
arch-chroot /mnt /root/SAMos/configure.sh

rm -f /mnt/root/install_vars.env /tmp/samos-pacman.conf
umount -R /mnt
echo "[+] SAMos v1.5.0 installation complete! Rebooting in 5 seconds..."
sleep 5
reboot
