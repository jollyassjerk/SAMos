# SAMos 1.4.0 (Bebop)

A fast, minimal, retro 90s hacker-inspired Arch Linux desktop environment built on **Sway + Waybar + fuzzel + ly**, hardened with **Btrfs Snapper automatic rollbacks**, **UFW**, **DNS-over-TLS**, and **MAC address randomization**.

## Quick Install (From Any Live USB)
```bash
curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install.sh | bash
```

## Keybindings
- `Super + Return` — Open translucent Alacritty terminal
- `Super + Space` — App launcher (`fuzzel`)
- `Super + Alt + Space` — `SAMos` Quick-Command Menu (`samos-menu`)
- `Super + A` — Launch AI coding agent in `SAMos` repo (`samos-agent`)
- `Super + Escape` — Lock screen (`swaylock`)
- `Super + B` — Google Chrome
- `Super + E` — Kate text editor
- `Super + N` — Obsidian
- `Super + W` — Close window
- `Super + F` — Toggle fullscreen
- `Super + 1..9` — Switch workspaces
- `Super + Tab` / `Super + Shift + Tab` — Cycle to next/previous workspace
- `Super + Shift + 1..9` — Move window to workspace

## Get the ISO (Arch Linux)

Prebuilt bootable ISOs are attached to GitHub Releases.

Quick way — the included flasher downloads the latest release, verifies the checksum, and writes it to a USB drive:

```bash
git clone https://github.com/jollyassjerk/SAMos.git
cd SAMos
sudo ./flash-iso.sh            # or: sudo ./flash-iso.sh /dev/sdb
```

Or without cloning — pipe the flasher straight from GitHub (reads prompts from your terminal, not the pipe):

```bash
curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/flash-iso.sh | sudo bash
# or non-interactively:  curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/flash-iso.sh | sudo bash -s -- /dev/sdb
```

Or manually:

```bash
TAG=$(curl -fsSL https://api.github.com/repos/jollyassjerk/SAMos/releases/latest | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')
curl -fLO "https://github.com/jollyassjerk/SAMos/releases/download/${TAG}/SAMos-${TAG}-x86_64.iso"
curl -fLO "https://github.com/jollyassjerk/SAMos/releases/download/${TAG}/SAMos-${TAG}-x86_64.iso.sha256"
sha256sum -c "SAMos-${TAG}-x86_64.iso.sha256"
sudo dd if="SAMos-${TAG}-x86_64.iso" of=/dev/sdX bs=4M oflag=sync status=progress conv=fsync
```

The ISO boots to Sway with a **live user** (auto-login, no password). The SAMos menu (`Super + Alt + Space` → "Install SAMos to Disk") starts the installer. DisplayLink docks are supported out of the box; displays default to mirror mode (change with the "Displays" menu entry).

## Remote Desktop

`wayvnc` is included (wlroots-native; the closest thing to RDP on Sway — true RDP servers need GNOME/KDE). From the Sway session:

```bash
wayvnc 0.0.0.0 5900            # VNC on all interfaces, no auth (LAN use)
# or with a password file:  wayvnc -p ~/.config/wayvnc/password 0.0.0.0 5900
```

Connect from another machine with any VNC client (e.g. `vncviewer`, Remmina). For encrypted sessions run wayvnc over SSH port-forwarding: `ssh -L 5900:localhost:5900 user@samos`. If you specifically need Microsoft RDP semantics, install `rustdesk` instead and use its own protocol.

## Cutting a release

- Tag and push: `git tag vX.Y.Z && git push origin vX.Y.Z`. A GitHub Action (`.github/workflows/iso.yml`) builds the ISO on an Arch container and attaches `SAMos-vX.Y.Z-x86_64.iso` plus a `.sha256` to the release.
- Manual build: Actions tab -> "Build ISO" -> Run workflow (optionally against an existing tag); artifacts kept 14 days.
- Build locally with `sudo ./build-iso.sh` (needs archiso; output in `out/`).

