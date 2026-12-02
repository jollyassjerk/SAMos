# ftsnOS v1.1 (Bebop)

A super-fast, retro 90s hacker-inspired Arch Linux personal OS modeled after the Omarchy workflow—engineered to fly on both modern and older hardware.

## What's Inside
- **System-Level Branding:** Custom `/etc/os-release` (`ftsnOS 1.1 (Bebop)`), green/black `GRUB_DISTRIBUTOR="ftsnOS"`, custom `/etc/issue` TTY hacker banner, `fastfetch` terminal dashboard, and native `ftsnos-core` Arch `PKGBUILD`.
- **File Protection & Rollbacks:** Btrfs subvolumes (`@`, `@home`, `@snapshots`) with `snapper` automatic snapshots, `grub-btrfs` recovery boot entries, and `ftsn-rollback`.
- **Hardened Networking:** `ufw` firewall, `systemd-resolved` DNS-over-TLS (`Cloudflare` + `Quad9`), and NetworkManager Wi-Fi/Ethernet MAC address randomization.
- **Signature CLI & Agentic Suite:**
  - `ftsn-menu` (`Super + Alt + Space`): Quick command palette
  - `ftsn-agent` (`Super + A`): Instant AI coding agent workspace inside `~/.local/share/ftsnOS`
  - `ftsn-doctor` (alias `sys`): Color-coded security, snapshot, zram, and service health check
  - `ftsn-rollback` (alias `rollback`): Interactive Btrfs snapshot creator & system rollback
  - `ftsn-chrome-init`: Interactive Chrome profile launcher generator
  - `ftsn-update`: Git pull, package sync, and live Sway reload
