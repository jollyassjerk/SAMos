#!/usr/bin/env bash
# SAMos ISO flasher — download the latest successful build ISO from GitHub
# Actions, verify its checksum, and write it to a USB drive.
#
# GitHub Releases has a 2 GiB asset limit, so the ISO is published as a
# workflow artifact instead. This script fetches the latest successful
# Actions build's artifact using the public GitHub API (no auth required).
#
# Requires: curl, sha256sum, lsblk, wipefs, dd, python3 (all in base)
#
# Usage:
#   ./flash-iso.sh                # interactive: pick device from a list
#   sudo ./flash-iso.sh /dev/sdb  # non-interactive: flash this device
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo (needs raw disk access): sudo $0 [/dev/sdX]" >&2
    exit 1
fi

# Note: prompts read from /dev/tty so the script works when piped from curl
# (curl ... | sudo bash); fd 0 stays the pipe for the script body itself.

REPO="jollyassjerk/SAMos"
API="https://api.github.com/repos/${REPO}"
DEST_DIR="${PWD}"
DEST="${1:-}"

echo "[+] Finding latest successful SAMos ISO build..."

# Get the latest completed build run for the default branch (public API, no auth).
RUN_DATA="$(curl -fsSL "${API}/actions/runs?status=completed&per_page=10" 2>/dev/null || true)"

RUN_ID="$(printf '%s' "$RUN_DATA" | python3 -c "
import json,sys
d=json.load(sys.stdin)
for r in d.get('workflow_runs',[]):
    if r['name'] == 'Build ISO':
        print(r['id'])
        break
" 2>/dev/null || true)"

if [[ -z "$RUN_ID" ]]; then
    echo "Could not find a completed build run." >&2
    exit 1
fi

echo "    Build run: $RUN_ID"

# List artifacts for this run.
ARTIFACT_DATA="$(curl -fsSL "${API}/actions/runs/${RUN_ID}/artifacts" 2>/dev/null || true)"

ARTIFACT_ID="$(printf '%s' "$ARTIFACT_DATA" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['artifacts'][0]['id'])" 2>/dev/null || true)"

if [[ -z "$ARTIFACT_ID" ]]; then
    echo "Could not find ISO artifact in run $RUN_ID" >&2
    exit 1
fi

echo "    Artifact ID: $ARTIFACT_ID"

cd "$DEST_DIR"
echo "[+] Downloading ISO artifact (this is ~2 GB)..."
curl -fsSL -o samos-iso.zip -L \
    "${API}/actions/artifacts/${ARTIFACT_ID}/zip" || {
    echo "Download failed." >&2
    exit 1
}

python3 -c "import zipfile; zipfile.ZipFile('samos-iso.zip').extractall('samos-iso.extract')"
ISO_FILE="$(find samos-iso.extract -name '*.iso' | head -1)"
if [[ -z "$ISO_FILE" ]]; then
    echo "No ISO found in artifact" >&2
    exit 1
fi
mv "$ISO_FILE" samos-latest.iso
sha256sum samos-latest.iso > samos-latest.iso.sha256
rm -rf samos-iso.extract samos-iso.zip

ISO_NAME="samos-latest.iso"

echo "[+] Verifying checksum..."
sha256sum -c "$ISO_NAME.sha256"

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
is_removable "$DEST" || { echo "$DEST doesn't look like a removable USB disk (empty reader or fixed disk). Refusing to flash." >&2; exit 1; }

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
