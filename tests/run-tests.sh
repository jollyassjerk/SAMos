#!/usr/bin/env bash
# Focused regression tests for SAMos installer/profile/display/wifi logic.
# These do not require booting an ISO; full boot tests belong in QEMU.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; }
check() {
    local desc="$1"
    shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

# --- syntax -----------------------------------------------------------------
while IFS= read -r f; do
    if bash -n "$f" 2>/dev/null; then
        ok "syntax: $f"
    else
        bad "syntax: $f"
    fi
done < <(
    {
        printf '%s\n' "$ROOT"/build-iso.sh "$ROOT"/configure.sh "$ROOT"/flash-iso.sh "$ROOT"/install.sh
        find "$ROOT/bin" -maxdepth 1 -type f
    } | sort -u
)

# --- profile file manifest ---------------------------------------------------
OUT="$TMP/root"
mkdir -p "$OUT"
check "install-files copies profile manifest entry" \
    bash "$ROOT/bin/samos-install-files" --repo "$ROOT" --root "$OUT"
check "install-files writes /etc/samos/profile.conf" test -f "$OUT/etc/samos/profile.conf"
check "samos-profile show includes feature manifest" \
    bash -c 'SAMOS_REPO_DIR="$1" bash "$2" show | grep -q "Features:"' _ "$ROOT" "$ROOT/bin/samos-profile"
check "samos-profile features lists optional entries" \
    bash -c 'SAMOS_REPO_DIR="$1" bash "$2" features | grep -q "optional"' _ "$ROOT" "$ROOT/bin/samos-profile"
check "samos dispatcher resolves repo bin" \
    bash -c 'SAMOS_REPO_DIR="$1" bash "$2" profile show | grep -q "Profile: default"' _ "$ROOT" "$ROOT/bin/samos"

# --- display auto-layout ------------------------------------------------------
MOCKBIN="$TMP/mockbin"
mkdir -p "$MOCKBIN"
cat > "$MOCKBIN/swaymsg" <<'MOCK'
#!/usr/bin/env bash
if [[ "${1:-}" == "-t" && "${2:-}" == "get_outputs" ]]; then
    cat "$FAKE_OUTPUTS_JSON"
    exit 0
fi
if [[ "${1:-}" == "-t" && "${2:-}" == "subscribe" ]]; then
    sleep 30
    exit 0
fi
printf '%s\n' "$*" >> "$FAKE_SWAY_LOG"
MOCK
chmod +x "$MOCKBIN/swaymsg"

cat > "$TMP/outputs.json" <<'JSON'
[
  {"name":"eDP-1","active":true,"enabled":true,"x":0,"y":0,"current_mode":{"width":1366,"height":768,"refresh":60,"name":"1366x768@60"}},
  {"name":"DVI-I-1","active":true,"enabled":true,"x":0,"y":0,"current_mode":{"width":1920,"height":1080,"refresh":60,"name":"1920x1080@60"}},
  {"name":"HDMI-A-1","active":false,"enabled":false,"x":0,"y":0,"current_mode":null}
]
JSON

DISPLAY_HOME="$TMP/display-home"
mkdir -p "$DISPLAY_HOME"
run_display() {
    HOME="$DISPLAY_HOME" \
    XDG_STATE_HOME="$DISPLAY_HOME/.local/state" \
    SAMOS_REPO_DIR="$ROOT" \
    PATH="$MOCKBIN:$PATH" \
    FAKE_OUTPUTS_JSON="$TMP/outputs.json" \
    FAKE_SWAY_LOG="$TMP/sway.log" \
        bash "$ROOT/bin/samos-display-apply"
}

: > "$TMP/sway.log"
run_display
check "display puts DVI first at 0 0" grep -q '^output DVI-I-1 position 0 0$' "$TMP/sway.log"
check "display places eDP to the right of DVI" grep -q '^output eDP-1 position 1920 0$' "$TMP/sway.log"
check "display leaves disabled output alone" bash -c '! grep -q HDMI-A-1 "$1"' _ "$TMP/sway.log"

# Manual override must win.
touch "$DISPLAY_HOME/.local/state/samos/display-manual"
: > "$TMP/sway.log"
run_display
check "display respects manual override" bash -c '! test -s "$1"' _ "$TMP/sway.log"

# --- display switcher menu (fuzzel adds a leading space to each choice) --------
DISPLAYS_HOME="$TMP/displays-home"
mkdir -p "$DISPLAYS_HOME"
cat > "$MOCKBIN/fuzzel" <<'MOCK'
#!/usr/bin/env bash
echo " Mirror all displays"
MOCK
cat > "$MOCKBIN/notify-send" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
cat > "$MOCKBIN/swaymsg" <<'MOCK'
#!/usr/bin/env bash
if [[ "${1:-}" == "-t" && "${2:-}" == "get_outputs" ]]; then
    cat "$FAKE_OUTPUTS_JSON"
    exit 0
fi
printf '%s\n' "$*" >> "$FAKE_SWAY_LOG"
MOCK
chmod +x "$MOCKBIN/fuzzel" "$MOCKBIN/notify-send" "$MOCKBIN/swaymsg"
: > "$TMP/sway.log"
HOME="$DISPLAYS_HOME" XDG_STATE_HOME="$DISPLAYS_HOME/.local/state" \
SAMOS_REPO_DIR="$ROOT" PATH="$MOCKBIN:$PATH" FAKE_OUTPUTS_JSON="$TMP/outputs.json" \
FAKE_SWAY_LOG="$TMP/sway.log" bash "$ROOT/bin/samos-displays" >/dev/null 2>&1 || true
check "display menu normalizes leading space and mirrors" \
    grep -q '^output eDP-1 enable mode preferred position 0 0$' "$TMP/sway.log"
check "display menu marks the choice manual" test -f "$DISPLAYS_HOME/.local/state/samos/display-manual"

cat > "$MOCKBIN/fuzzel" <<'MOCK'
#!/usr/bin/env bash
echo " Only DVI-I-1"
MOCK
chmod +x "$MOCKBIN/fuzzel"
rm -f "$DISPLAYS_HOME/.local/state/samos/display-manual"
: > "$TMP/sway.log"
HOME="$DISPLAYS_HOME" XDG_STATE_HOME="$DISPLAYS_HOME/.local/state" \
SAMOS_REPO_DIR="$ROOT" PATH="$MOCKBIN:$PATH" FAKE_OUTPUTS_JSON="$TMP/outputs.json" \
FAKE_SWAY_LOG="$TMP/sway.log" bash "$ROOT/bin/samos-displays" >/dev/null 2>&1 || true
check "display menu only-mode enables the chosen output" \
    grep -q '^output DVI-I-1 enable position 0 0$' "$TMP/sway.log"
check "display menu only-mode disables the other output" \
    grep -q '^output eDP-1 disable$' "$TMP/sway.log"
check "display menu marks only-mode manual" test -f "$DISPLAYS_HOME/.local/state/samos/display-manual"

# --- wifi secret handling -----------------------------------------------------
WIFIBIN="$TMP/wifi-bin"
mkdir -p "$WIFIBIN"
cat > "$WIFIBIN/nmcli" <<'MOCK'
#!/usr/bin/env bash
printf 'ARG: %s\n' "$*" >> "$NMCLI_LOG"
if [[ "${1:-}" == "connection" && "${2:-}" == "edit" ]]; then
    cat >> "$NMCLI_LOG"
fi
case "$*" in
    *"-f DEVICE,TYPE device"*) echo "wlan0:wifi" ;;
    *"radio wifi"*) echo enabled ;;
    *"-f NAME connection show"*) echo "Home" ;;
    *"-f active,ssid dev wifi"*) echo "yes:Home" ;;
    *"device wifi rescan"*) exit 0 ;;
    *"-f IN-USE,SSID,SIGNAL,SECURITY device wifi list"*)
        printf '%s\n' '*:Home:80:WPA2' ':Open Net:50:--' ':TARGET123:70:WPA3'
        ;;
    *"connection add"*) exit 0 ;;
    *"connection up"*) exit 0 ;;
    *"connection delete"*) exit 0 ;;
    *"device wifi connect"*) exit 0 ;;
    *) exit 0 ;;
esac
MOCK
cat > "$WIFIBIN/fuzzel" <<'MOCK'
#!/usr/bin/env bash
if [[ " $* " == *" --help "* ]]; then echo "  --password"; exit 0; fi
if [[ " $* " == *" --password "* ]]; then printf '%s' "$FAKE_PASS"; exit 0; fi
cat > "$MENU_LOG"
grep -F "$FAKE_SSID" "$MENU_LOG" | head -1
MOCK
cat > "$WIFIBIN/notify-send" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
chmod +x "$WIFIBIN"/*

export PATH="$WIFIBIN:$PATH"
export NMCLI_LOG="$TMP/nmcli.log" MENU_LOG="$TMP/menu.txt"
export FAKE_SSID=TARGET123 FAKE_PASS='p"ss\word$d'
: > "$NMCLI_LOG"
bash "$ROOT/bin/samos-wifi" >/dev/null 2>&1 || true

check "wifi marks secured networks with a lock" grep -q '🔒 TARGET123' "$TMP/menu.txt"
check "wifi leaves open networks unlocked" bash -c '! grep -q "Open Net.*🔒" "$1"' _ "$TMP/menu.txt"
check "wifi stores passphrase through connection edit" grep -q 'connection edit TARGET123' "$NMCLI_LOG"
check "wifi quotes passphrase with spaces" grep -q 'set wifi-sec.psk "p\\"ss\\\\word\$d"' "$NMCLI_LOG"
check "wifi does not use passwd-file for persistent profile" bash -c '! grep -q passwd-file "$1"' _ "$NMCLI_LOG"

export FAKE_SSID='Open Net'
: > "$NMCLI_LOG"
bash "$ROOT/bin/samos-wifi" >/dev/null 2>&1 || true
check "wifi connects open network without a profile" grep -q 'device wifi connect Open Net' "$NMCLI_LOG"
check "wifi does not create a WPA profile for open network" bash -c '! grep -q "connection add" "$1"' _ "$NMCLI_LOG"

check "build-iso includes linux-t2 in the ISO package list" \
    grep -q '^linux-t2$' "$ROOT/build-iso.sh"
check "build-iso does not bake DisplayLink binaries into the ISO" \
    bash -c '! grep -qE "evdi\.tar\.gz|DisplayLinkManager|dl\.zip|evdi\.ko|libevdi\.so" "$1"' _ "$ROOT/build-iso.sh"
check "build-iso ships samos-displaylink-detect script" \
    test -f "$ROOT/bin/samos-displaylink-detect"
check "build-iso ships samos-displaylink-setup script" \
    test -f "$ROOT/bin/samos-displaylink-setup"
check "install.sh refuses partition as install target" \
    grep -q 'not a whole disk' "$ROOT/install.sh"
check "install.sh defaults to disk encryption" \
    grep -q 'Encrypt disk? \[Y/n\]' "$ROOT/install.sh"
check "install.sh creates a LUKS2 root" \
    grep -q 'cryptsetup luksFormat' "$ROOT/install.sh"
check "installer marks the LUKS partition" \
    grep -q '4:8309' "$ROOT/install.sh"
check "install.sh asks for a repeatable LUKS passphrase" \
    grep -q 'Repeat disk encryption passphrase' "$ROOT/install.sh"
check "install.sh installs cryptsetup in target" \
    grep -q 'btrfs-progs cryptsetup networkmanager' "$ROOT/install.sh"
check "install.sh records LUKS variables for configure" \
    grep -q 'LUKS_UUID="$LUKS_UUID"' "$ROOT/install.sh"
check "install.sh removes temp credentials on exit" \
    grep -q 'rm -f /mnt/root/install_vars.env' "$ROOT/install.sh"
check "configure.sh adds encrypt mkinitcpio hook" \
    grep -q 'encrypt filesystems keyboard fsck' "$ROOT/configure.sh"
check "configure.sh passes cryptdevice UUID to GRUB" \
    grep -q 'cryptdevice=UUID=' "$ROOT/configure.sh"
check "configure.sh sets the Btrfs root subvolume" \
    grep -q 'rootflags=subvol=@' "$ROOT/configure.sh"
check "configure.sh builds initramfs for encryption" \
    grep -q 'mkinitcpio -P' "$ROOT/configure.sh"
check "cryptsetup is in target packages" \
    grep -qx 'cryptsetup' "$ROOT/packages.txt"
check "cryptsetup is in the live ISO" \
    grep -qx 'cryptsetup' "$ROOT/build-iso.sh"
check "samos-update refuses a dirty repo" \
    grep -q 'Local changes detected' "$ROOT/bin/samos-update"
check "samos-update installs profile extras" \
    grep -q 'source "$PWD/profile/default.conf"' "$ROOT/bin/samos-update"

# --- partition layout ---------------------------------------------------------
if command -v sgdisk >/dev/null && command -v wipefs >/dev/null; then
    IMG="$TMP/disk.img"
    truncate -s 4G "$IMG"
    wipefs -af "$IMG" >/dev/null 2>&1 || true
    sgdisk -Z "$IMG" >/dev/null
    # Mirror install.sh's GPT layout: BIOS boot, EFI, /boot, root.
    sgdisk -n 1:0:+1M -t 1:216 -c 1:BIOS "$IMG" >/dev/null
    sgdisk -n 2:0:+512M -t 2:ef00 -c 2:EFI "$IMG" >/dev/null
    sgdisk -n 3:0:+1G -t 3:8300 -c 3:BOOT "$IMG" >/dev/null
    sgdisk -n 4:0:0 -t 4:8300 -c 4:ROOT "$IMG" >/dev/null
    sgdisk --print "$IMG" > "$TMP/partitions.txt"
    check "partition layout has BIOS boot partition" grep -q 'BIOS' "$TMP/partitions.txt"
    check "partition layout has EFI partition" grep -q 'EFI' "$TMP/partitions.txt"
    check "partition layout has /boot partition" grep -q 'BOOT' "$TMP/partitions.txt"
    check "partition layout has root partition" grep -q 'ROOT' "$TMP/partitions.txt"
    check "partition layout has four partitions" \
        bash -c '[ "$(grep -cE "^ *[0-9]+ " "$1")" -eq 4 ]' _ "$TMP/partitions.txt"
elif command -v parted >/dev/null; then
    IMG="$TMP/disk.img"
    truncate -s 4G "$IMG"
    parted -s "$IMG" mklabel gpt >/dev/null
    parted -s "$IMG" mkpart BIOS 1MiB 2MiB >/dev/null
    parted -s "$IMG" set 1 bios_grub on >/dev/null
    parted -s "$IMG" mkpart EFI fat32 2MiB 514MiB >/dev/null
    parted -s "$IMG" set 2 esp on >/dev/null
    parted -s "$IMG" mkpart BOOT ext4 514MiB 1536MiB >/dev/null
    parted -s "$IMG" mkpart ROOT ext4 1536MiB 100% >/dev/null
    parted -s "$IMG" unit MiB print > "$TMP/partitions.txt"
    check "partition layout has four partitions" bash -c '[ "$(grep -cE "^ *[0-9]+ " "$1")" -eq 4 ]' _ "$TMP/partitions.txt"
    check "partition layout has BIOS boot flag" grep -q 'bios_grub' "$TMP/partitions.txt"
    check "partition layout has EFI flag" grep -q 'esp' "$TMP/partitions.txt"
    check "partition layout has /boot partition" grep -q 'BOOT' "$TMP/partitions.txt"
    check "partition layout has root partition" grep -q 'ROOT' "$TMP/partitions.txt"
else
    printf 'skip partition layout (sgdisk/parted not available)\n'
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]