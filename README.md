# ftsnOS

A super-fast, retro 90s hacker-inspired Arch Linux personal OS build modeled after the Omarchy workflow—engineered to fly on both modern and older hardware.

## Features
- **Boot & File Protection:** Btrfs subvolumes (`@`, `@home`, `@snapshots`) with automatic `snapper` pre/post-update snapshots, `grub-btrfs` boot recovery entries, `zram` swap compression, and `ufw` firewall.
- **Retro 90s Login:** `ly` TUI display manager with matrix animation and phosphor-green styling.
- **Window Manager & Bar:** Sway + Waybar + `fuzzel` pre-wired with Omarchy-style keybindings (`Super + Space` launcher, `Super + Alt + Space` `ftsnOS` command palette, `Super + Return` terminal, `Super + 1-9` workspaces).
- **Pre-installed App Stack:** Google Chrome, VS Code, Kate (native Notepad++ equivalent), Audacity, Kdenlive, Obsidian, Syncthing, and CUPS printing (`system-config-printer`, `avahi`).
- **Chrome Profile Bootstrapper:** Run `ftsn-chrome-init` (or select it from `Super + Alt + Space`) to quickly generate separate profile launchers and sign into multiple accounts.
- **Agentic-Ready Configs:** All configs live in `~/.local/share/ftsnOS` and sync via `ftsn-update`.

## Quick Install (From Any Linux Live USB)
1. Update `REPO_URL` in `install.sh` to point to your GitHub repository.
2. Boot any Linux live USB (Arch, Ubuntu, Debian, Fedora) with internet access, open a root shell (`sudo -i`), and run:
```bash
curl -fsSL https://raw.githubusercontent.com/jollyassjerk/ftsnOS/main/install.sh | bash
```
