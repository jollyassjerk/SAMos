# SAMos

SAMos is a minimal Arch Linux desktop built on [Omarchy](https://github.com/omacom/omarchy),
branded with your own wallpapers, boot splash, and login screen.

## What this is

- **Desktop:** Hyprland + Quickshell (Omarchy's desktop stack)
- **Bootloader:** Limine (GRUB also available on install)
- **Login:** greetd + Quickshell greeter
- **Terminal:** foot | Editor: plain/nvim | Files: folio | Browser: Google Chrome
- **Package manager:** pacman + yay (AUR)
- **Commands:** `samos update`, `samos theme set`, `samos agent` (Hermes), etc.

SAMos is Omarchy under the hood, renamed and rebranded:
- `omarchy` → `samos` everywhere
- `omarchy upgrade` → `samos update`
- Omarchy's multi-agent framework removed; **Hermes** is the default agent (`samos agent`)
- Custom SAMos tools: `samocalc`, `samowrite`

## Live USB (4GB, RAM-only, minimal)

The live image is deliberately tiny — just enough to get online and install:

- Linux kernel + initramfs
- Networking: NetworkManager, iwd, iw, wpa_supplicant, dhcpcd
- `curl` to fetch the installer
- No desktop environment — boots to a shell

### MacBook Air Wi-Fi

Broadcom's BCM4377 firmware is proprietary and cannot be redistributed, so it's **not on the ISO**.
To get Wi-Fi on a MacBook Air:

1. Boot macOS and copy the firmware blob from:
   `/System/Library/Extensions/IO80211Family.kext/Contents/PlugIns/AirPortBrcmNIC.kext/Contents/MacOS/`
   (look for `brcmfmac4377*` files)
2. Copy it to a FAT32 USB stick
3. Boot the SAMos live USB, plug in the stick, run:
   ```
   sudo samos-wifi-setup
   ```
4. Then connect:
   ```
   nmcli device wifi connect <SSID> password <PASS>
   ```
5. Install SAMos:
   ```
   curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install-samos | sudo bash
   ```

**Ethernet works out of the box** — use a USB-C to Ethernet adapter if you don't have the firmware blob.

### Flashing the live USB

```bash
# Download latest release ISO and flash to USB
sudo ./flash-samos.sh

# Or build locally first
sudo ./build-live.sh
sudo ./flash-samos.sh /dev/sdb
```

## Installing SAMos

From the live USB, run:

```bash
curl -fsSL https://raw.githubusercontent.com/jollyassjerk/SAMos/main/install-samos | sudo bash
```

The installer will:
1. Wipe and partition your target drive (EFI + /boot + Btrfs root, optional LUKS2 encryption)
2. Bootstrap a base Arch system
3. Install the SAMos config (Omarchy-based, branded)
4. Apply SAMos wallpapers, boot splash, and login screen
5. Install Hermes, samocalc, samowrite
6. Enable NetworkManager, SSH, and greetd

After first boot:
```bash
samos update        # Pull latest SAMos config + packages
samos theme set     # Pick a theme
samos agent         # Launch Hermes
```

## Branding

| Element | Asset |
|---------|-------|
| Wallpaper | `assets/wallpaper-retro.png` (default) |
| Boot splash | `assets/boot-splash.png` (Plymouth) |
| Limine menu | `assets/boot-splash.bmp` |
| Login logo | `assets/samos-logo.png` |

Replace any file in `assets/` with your own to rebrand.

## Pruned from Omarchy

Dropped from the base package list:
- LibreOffice, Docker/Podman, local-AI, pi-coding-agent, playwright-cli
- Omarchy "other" apps: aether, cliamp, fantasi, flowtunes, gpu-screen-recorder,
  hype, monologue, omacut, owe, papers, qemu-user-static-binfmt, tobi-try, tesseract*

Kept: google-chrome, kdenlive, hyprland desktop, quickshell, foot/plain/nvim/folio/omaview,
dictation/voice packages, Hermes agent.

## Building

```bash
# Build the minimal live ISO (~4GB)
sudo ./build-live.sh

# Output: out/SAMos-live-x86_64.iso
```

GitHub Actions builds the ISO on every push to `main` and on version tags (`v*`).

## License

MIT
