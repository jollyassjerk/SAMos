#!/usr/bin/env bash
# SAMos ISO flasher — flash the SAMos live ISO to a USB drive.
#
# Usage:
#   ./flash-samos.sh                # interactive: pick device from a list
#   sudo ./flash-samos.sh /dev/sdb  # non-interactive: flash this device
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo (needs raw disk access): sudo $0 [/dev/sdX]" >&2
    exit 1
fi

REPO="jollyassjerk/SAMos"
API="https://api.github.com/repos/${REPO}"
DEST_DIR="${PWD}"
DEST="${1:-}"

# Build locally if no network, otherwise download latest release
LOCAL_ISO="${DEST_DIR}/out/SAMos-live-x86_64.iso"

if [[ -f "$LOCAL_ISO" ]]; then
    ISO_NAME="SAMos-live-x86_64.iso"
    echo "[+] Using local ISO: $LOCAL_ISO"
else
    echo "[+] Finding latest SAMos release..."
    META="$(curl -fsSL "${API}/releases/latest" 2>/dev/null || true)"
    ISO_URL="$(printf '%s' "$META" | grep -o '"browser_download_url": *"[^"]*live.*\.iso"' | head -1 | sed 's/.*"browser_download_url": *"//;s/"$//')"
    SHA_URL="$(printf '%s' "$META" | grep -o '"browser_download_url": *"[^"]*live.*\.iso\.sha256"' | head -1 | sed 's/.*"browser_download_url": *"//;s/"$//')"
    TAG="$(printf '%s' "$META" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)"

    if [[ -z "$ISO_URL" || -z "$SHA_URL" ]]; then
        echo "Could not find a live ISO asset in the latest release (${TAG:-unknown})." >&2
        echo "  Build locally with: sudo ./build-live.sh" >&2
        exit 1
    fi

    echo "    Latest: ${TAG:-latest}"
    cd "$DEST_DIR"
    ISO_NAME="$(basename "$ISO_URL")"
    echo "[+] Downloading live ISO..."
    curl -fL --retry 3 -C - -o "$ISO_NAME" "$ISO_URL"
    curl -fsSL -o "$ISO_NAME.sha256" "$SHA_URL"
    echo "[+] Verifying checksum..."
    sha256sum -c "$ISO_NAME.sha256"
fi

is_removable() {
    local dev="$1" tran rm size
    tran="$(lsblk -dn -o TRAN "$dev" 2>/dev/null || true)"
    rm="$(lsblk -dn -o RM "$dev" 2>/dev/null || true)"
    size="$(lsblk -dn -b -o SIZE "$dev" 2>/dev/null || echo 0)"
    [[ "$size" =~ ^[0-9]+$ ]] && [[ "$size" -gt 0 ]] || return 1
    [[ "$tran" == "usb" || "$rm" == "1" ]]
}

if [[ -z "$DEST" ]]; then
    echo
    echo "Removable / USB disks on this machine:"
    mapfile -t CANDS < <(lsblk -dn -b -o NAME,SIZE,TRAN,RM | awk '($3=="usb" || $4=="1") && $2 > 0 { print "/dev/"$1 }')
    if [[ ${#CANDS[@]} -eq 0 ]]; then
        echo "None found — plug in the USB drive and try again." >&2
        exit 1
    fi
    i=1
    for d in "${CANDS[@]}"; do
        printf '  %d) %s\n' "$i" "$(lsblk -dn -o SIZE,TRAN,MODEL "$d" | sed 's/^ *//')"
        lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT "$d" | sed 's/^/     /'
        i=$((i + 1))
    done
    read -rp "Number to use, or device path (e.g. /dev/sdb): " PICK < /dev/tty
    if [[ "$PICK" =~ ^[0-9]+$ ]]; then
        DEST="${CANDS[$((PICK - 1))]:-}"
        [[ -n "$DEST" ]] || { echo "Invalid selection." >&2; exit 1; }
    else
        DEST="$PICK"
    fi
fi

[[ -b "$DEST" ]] || { echo "Not a block device: $DEST" >&2; exit 1; }
is_removable "$DEST" || { echo "$DEST doesn't look like a removable USB disk. Refusing to flash." >&2; exit 1; }

# Offer to unmount anything on it
list_mounts() {
    while read -r part; do
        findmnt -rn -o TARGET --source "$part" 2>/dev/null || true
    done < <(lsblk -lnpo NAME "$DEST")
}
MOUNTS="$(list_mounts)"
if [[ -n "$MOUNTS" ]]; then
    echo "These mountpoints are active:"
    echo "$MOUNTS"
    read -rp "Unmount them now and continue? [Y/n] " UN < /dev/tty
    if [[ "${UN,,}" == "n"* ]]; then
        echo "Aborted — drive left as-is." >&2
        exit 1
    fi
    for attempt in 1 2 3 4 5; do
        remaining="$(list_mounts)"
        [[ -z "$remaining" ]] && break
        progress=0
        while IFS= read -r mp; do
            [[ -z "$mp" ]] && continue
            if umount "$mp"; then
                echo "[+] Unmounted $mp"
                progress=1
            fi
        done <<< "$remaining"
        [[ "$progress" == 1 ]] || { echo "Could not unmount: $remaining — aborting." >&2; exit 1; }
    done
fi

SIZE="$(lsblk -dn -o SIZE "$DEST")"
echo
echo "About to ERASE EVERYTHING on $DEST (${SIZE}) and write $ISO_NAME to it."
read -rp "Type the device name ($DEST) to continue: " CONFIRM < /dev/tty
[[ "$CONFIRM" == "$DEST" ]] || { echo "Aborted."; exit 1; }

echo "[+] Wiping signatures and writing ISO..."
wipefs -a "$DEST"
dd if="$ISO_NAME" of="$DEST" bs=4M oflag=sync status=progress conv=fsync
sync
echo "[+] Done. You can unplug the USB drive and boot from it."
echo "[+] On boot: read /home/live/Desktop/NETWORKING-README.txt for MacBook Air Wi-Fi setup."
echo "[+] Then: curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install-samos | sudo bash"
