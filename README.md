# SAMos 1.5.1 (Docking)

A fast, minimal, retro 90s hacker-inspired Arch Linux desktop environment built on **Sway + Waybar + fuzzel + ly**, hardened with **Btrfs Snapper automatic rollbacks**, **UFW**, **DNS-over-TLS**, and **MAC address randomization**.

## Quick Install (From Any Live USB)
```bash
curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install.sh | bash
```

When run from the baked-in ISO, the installer uses the repo inside the ISO and does not need GitHub. A piped `curl | bash` install is the one case that still needs network access to clone the repo.

## Install to USB or Internal Disk

The installer can target any disk. For a portable persistent OS, choose a dedicated USB 3.0 drive (32GB+) and install to it; for a fixed machine, choose the internal disk. The default layout is GPT with a 1 MiB BIOS boot partition, a 512 MiB EFI partition, a 1 GiB unencrypted /boot, and the rest as a LUKS2 container holding a Btrfs root with separate `@home` and `@snapshots` subvolumes. Choose `n` at the "Encrypt disk?" prompt for an unencrypted install. GRUB is installed for both UEFI and legacy BIOS where possible.

This is the persistent portable mode: a real installed system with snapshots and updates, not a hidden live overlay. It wipes the target, so back up first and double-check the device name. The installer asks for a Linux password and, when encryption is enabled, a separate LUKS passphrase; the LUKS passphrase is what unlocks the disk at boot.

## Disk Encryption

SAMos 1.5.1 encrypts the root volume by default. The installer creates a LUKS2 container (AES-XTS, Argon2id) on the final partition, opens it, and puts Btrfs inside it. `/boot` stays unencrypted so GRUB can read the kernel and initramfs without decrypting the root volume; your user data, `/home`, snapshots, and system files inside the root are encrypted. At boot, LUKS prompts for the passphrase before the system finishes mounting the root.

This protects data when the laptop is powered off or the disk is removed. It does not protect a running/unlocked session or suspend-to-RAM, and a strong passphrase matters because an attacker with the disk can attack the LUKS header offline. Keep a recovery copy of the passphrase and be aware that losing it can mean losing the data. Use encrypted swap or avoid hibernation; the current setup uses zram swap and does not configure hibernation. For a stolen-laptop threat model, also use screen lock/suspend sensibly and consider Secure Boot/verified boot to reduce bootloader tampering.

The live ISO includes `cryptsetup`, and the installed system gets it from `packages.txt`. Existing unencrypted installs are not converted automatically; back up and reinstall with the 1.5.1+ installer if you want encryption.

## What's New in 1.5.1

- Disk encryption by default: the installer creates a LUKS2 container (AES-XTS/Argon2id) around the Btrfs root, with a separate unencrypted 1 GiB `/boot` so GRUB does not need to decrypt the root volume.
- The installer asks for a separate LUKS passphrase and passes `cryptdevice=UUID=...:samosroot root=/dev/mapper/samosroot` to GRUB; the `encrypt` mkinitcpio hook and a fresh initramfs are installed automatically.
- The partition layout is now BIOS boot + EFI + `/boot` + root (encrypted or unencrypted), and the regression suite covers the new layout and encryption wiring: 71 checks.

## What's New in 1.5.0

- Base profiles and file manifests: `profile/default.conf`, `profile/default/files.tsv`, and `profile/default/features.tsv` decide what the live ISO and installed system get. Changes live in the repo and are applied by the installer and `samos-update`.
- Docking display: default profile auto-layouts the first `DVI*` output at `0 0` and extends the laptop panel to the right, with a manual override and a display doctor.
- DisplayLink: the live ISO builds `evdi` against the same `linux` package it ships and includes DisplayLink Manager; installs get `evdi-dkms`/`displaylink` from the AUR.
- Hybrid GPT install: 1 MiB BIOS boot + 512 MiB EFI + Btrfs root, with GRUB for both UEFI and legacy BIOS, plus install safety checks (no live disk, no mounted targets, no partition targets).
- Regression suite: 71 checks for manifests, display layouts, Wi-Fi secret quoting, installer safety strings, encryption wiring, and partition layout.

## Base Profiles (Live and Installed)

The git repo is the source of truth. `profile/default.conf` sets the default base behavior, and `profile/default/files.tsv` maps repo files into `/etc` (or another absolute destination) for both the live ISO and an installed system. `profile/default/features.tsv` is the core/optional feature manifest: use it when deciding what belongs in the base versus what should stay optional. Add applications via `packages.txt`/`aur.txt` (or `EXTRA_PACKAGES`/`EXTRA_AUR` in the profile), config/scripts via `config/` and `bin/`, and base files via the manifest. The installer and `samos-update` apply the manifest, so a change belongs in the repo rather than only in a hidden live overlay.

Inspect the active profile with:

```bash
samos-profile show
samos-profile files
samos-profile features
```

`EXTRA_PACKAGES` and `EXTRA_AUR` are optional; the main lists are `packages.txt` and `aur.txt`. System-level changes (boot path, kernel, drivers, installer logic) require rebuilding/reflashing the ISO; config-only changes can be applied with `samos-update`.

## Keybindings
- `Super + Return` — Open translucent Alacritty terminal
- `Super + Space` — App launcher (`fuzzel`)
- `Super + Alt + Space` — `SAMos` Quick-Command Menu (`samos-menu`)
- `Super + Ctrl + V` — Clipboard history (`samos-clipboard`)
- `Super + V` — Paste text with `wtype`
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

## Displays and Docking

The default profile auto-layouts the first output matching `DVI*` as the main display at `0 0`, then places other active outputs to its right. This is baked into both the live ISO and an installed system via `profile/default.conf` and `bin/samos-display-apply`. It runs at login and on hotplug.

Choosing a layout in `samos-menu > Displays` saves a manual marker and pauses the auto-layout. Use `Auto Display Layout` to resume.

`samos-menu > Display Doctor` shows outputs, the active pattern/layout, display/kernel modules, USB docks, and recent kernel display messages. That is the first place to look when a docking display is missing.

Important: the profile controls layout, not hardware detection or drivers. If the DVI port is downstream of a DisplayLink dock, the live ISO includes evdi/DisplayLink, while the installed system gets `displaylink`/`evdi-dkms` from `aur.txt`; if the port is native GPU output, the doctor should show it as an active output. A cable/port/driver issue will still need a hardware-specific fix. The profile is a starting point, not a guarantee.

## Development

Run the regression tests before changing installer/profile/display logic:

```bash
bash tests/run-tests.sh
```

They cover syntax, the profile file manifest, DVI auto-layout, manual overrides, Wi-Fi secret quoting/lock icons, and the GPT BIOS/EFI/root layout on a disk image. A full release still needs a QEMU boot under UEFI and legacy BIOS plus a real install/USB test.

## Before You Call It a Release

- Build the ISO in a clean Arch container as root, then boot it in QEMU twice: OVMF for UEFI and SeaBIOS for legacy BIOS.
- Test both installer paths on a virtual disk: encrypted default (LUKS prompt, `/boot` unencrypted, root unlock, snapshots, boot under both firmware modes) and `n` for the unencrypted fallback.
- Test the live DVI/dock output, install-to-virtual-disk, boot the installed system under both firmware modes, and exercise the menu entries, Wi-Fi, clipboard, update/snapshot, and rollback paths.
- Verify the local `ytui-music` build on a clean Arch system with current `rust`/`openssl`; it is not built during this host's checks (`cargo` is not installed here), and `EXTRA_AUR` entries are installed by `configure.sh`/updates, not baked into the live ISO.

## Cutting a release

- Tag and push: `git tag vX.Y.Z && git push origin vX.Y.Z`. A GitHub Action (`.github/workflows/iso.yml`) builds the ISO on an Arch container and attaches `SAMos-vX.Y.Z-x86_64.iso` plus a `.sha256` to the release.
- Manual build: Actions tab -> "Build ISO" -> Run workflow (optionally against an existing tag); artifacts kept 14 days.
- Build locally with `sudo ./build-iso.sh` (needs archiso; output in `out/`).

