# SAMos 1.2 (Bebop)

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
- `Super + Shift + 1..9` — Move window to workspace

## Releases / ISO builds

Prebuilt bootable ISOs are attached to GitHub Releases.

- Cut a release: `git tag vX.Y.Z && git push origin vX.Y.Z`. A GitHub Action (`.github/workflows/iso.yml`) builds the ISO on an Arch container and attaches `SAMos-vX.Y.Z-x86_64.iso` plus a `.sha256` to the release.
- Manual build: Actions tab -> "Build ISO" -> Run workflow (optionally against an existing tag); artifacts kept 14 days.
- Build locally with `sudo ./build-iso.sh` (needs archiso; output in `out/`).
