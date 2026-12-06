#!/usr/bin/env bash
# SAMos ISO flasher — download the latest release, verify its checksum,
# and write it to a USB drive. Designed for Arch Linux (needs: curl, sha256sum,
# lsblk, wipefs, dd — all in base/util-linux).
#
# Usage:
#   ./flash-iso.sh                # interactive: pick device from a list
#   sudo ./flash-iso.sh /dev/sdb  # non-interactive: flash this device
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo (needs raw disk access): sudo $0 [/dev/sdX]" >&2
    exit 1
fi

# When piped from curl (curl ... | sudo bash), stdin is the pipe — take prompts
# from the controlling terminal instead so the script still works interactively.
if [[ ! -t 0 ]]; then
    if [[ -r /dev/tty ]]; then exec < /dev/tty; else
        echo "No terminal available for prompts; pass the device as an argument: sudo $0 /dev/sdX" >&2
        exit 1
    fi
fi

REPO="jollyassjerk/SAMos"
API="https://api.github.com/repos/${REPO}/releases/latest"
DEST_DIR="${PWD}"
DEST="${1:-}"

echo "[+] Querying latest SAMos release..."
META="$(curl -fsSL "$API")"
ISO_URL="$(printf '%s' "$META" | grep -o '"browser_download_url": *"[^"]*\.iso"' | head -1 | sed 's/.*": *"//; s/"$//')"
SHA_URL="$(printf '%s' "$META" | grep -o '"browser_download_url": *"[^"]*\.iso\.sha256"' | head -1 | sed 's/.*": *"//; s/"$//')"
TAG="$(printf '%s' "$META" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"

if [[ -z "$ISO_URL" || -z "$SHA_URL" ]]; then
    echo "Could not find an ISO asset in the latest release (${TAG:-unknown})." >&2
    exit 1
fi
ISO_NAME="$(basename "$ISO_URL")"
echo "    Latest: ${TAG:-latest}  ->  $ISO_NAME"

cd "$DEST_DIR"
echo "[+] Downloading ISO (this is ~2 GB)..."
curl -fL --retry 3 -C - -o "$ISO_NAME" "$ISO_URL"
curl -fsSL -o "$ISO_NAME.sha256" "$SHA_URL"

echo "[+] Verifying checksum..."
sha256sum -c "$ISO_NAME.sha256"

if [[ -z "$DEST" ]]; then
    echo
    echo "Removable block devices on this machine:"
    lsblk -d -o NAME,SIZE,RM,MODEL | awk 'NR==1 || $3=="1"'
    read -rp "Target device (e.g. /dev/sdb): " DEST
fi

[[ -b "$DEST" ]] || { echo "Not a block device: $DEST" >&2; exit 1; }
RM="$(lsblk -dn -o RM "$DEST")"
[[ "$RM" == "1" ]] || { echo "$DEST does not look removable (RM=$RM). Refusing to flash." >&2; exit 1; }

# Refuse if any partition of $DEST is mounted
if lsblk -no MOUNTPOINT "$DEST" | grep -qE '\S'; then
    echo "$DEST (or a partition of it) is mounted. Unmount it first:" >&2
    lsblk -f "$DEST" >&2
    exit 1
fi

SIZE="$(lsblk -dn -o SIZE "$DEST")"
echo
echo "About to ERASE EVERYTHING on $DEST (${SIZE}) and write $ISO_NAME to it."
read -rp "Type the device name ($DEST) to continue: " CONFIRM
[[ "$CONFIRM" == "$DEST" ]] || { echo "Aborted."; exit 1; }

echo "[+] Wiping signatures and writing ISO..."
wipefs -a "$DEST"
dd if="$ISO_NAME" of="$DEST" bs=4M oflag=sync status=progress conv=fsync
sync
echo "[+] Done. You can unplug the USB drive and boot from it."
