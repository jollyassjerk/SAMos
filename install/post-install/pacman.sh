# Configure pacman after package installation completes. Offline target package
# installs use the live ISO's offline pacman.conf until this final restore,
# which copies the platform's channel templates (install/helpers/pacman.sh) plus
# this machine's regional additions (samos-apply-pacman). A Mac's image brings
# its keyrings, as the ISO does on x86; every other aarch64 platform installs
# Arch Linux ARM's before its repositories replace the offline ones, and trust
# every installed keyring before the first signed sync.
source "$SAMOS_PATH/install/helpers/pacman.sh"
source "$SAMOS_PATH/install/helpers/pacman-keyring.sh"
source "$SAMOS_PATH/install/helpers/image-target.sh"
platform=$(samos-hw-platform)
templates=$(samos_pacman_templates "$platform")
alarm_keyring=0
if [[ $platform == aarch64* && $platform != "aarch64-apple" ]]; then
  alarm_keyring=1
fi

if (( alarm_keyring )); then
  samos-pkg-add archlinuxarm-keyring
fi

# An install built for a channel this platform has no templates for (stable or
# rc on aarch64) gets the platform's default channel instead.
channel=${SAMOS_MIRROR:-}
[[ -n $channel && -f $templates/pacman-$channel.conf ]] || channel=$(samos_pacman_default_channel "$platform")
"$SAMOS_PATH/bin/samos-apply-pacman" "$channel"

# An image build leaves the keyring to each machine's first boot, so no two
# share a master key (install/helpers/image-target.sh). An install's keyring
# was started at the beginning of system setup (config/pacman-keyring.sh) and
# lands here, or is made here when it wasn't. Cloud images always defer keyring
# creation on both x86 and aarch64 and strip any build-time gnupg directory.
if samos_image_init && samos_image_manifest_present; then
  samos_image_read_manifest
  if (( alarm_keyring )) || [[ $samos_image_profile == "cloud" ]]; then
    install -m 0644 /dev/null "$samos_image_keyring_request"
    if [[ $samos_image_profile == "cloud" ]]; then
      rm -rf "$samos_image_root/etc/pacman.d/gnupg"
    fi
  fi
elif (( alarm_keyring )); then
  samos_pacman_keyring_finish
fi

# Wait for CUPS to own the file, the way samos-settings does, so pacman does
# not turn the override into a .pacnew during ISO package installation.
if [[ -f $SAMOS_PATH/etc-overrides/cups-cups-files.conf && -f /etc/cups/cups-files.conf ]]; then
  install -m 0640 -o root -g cups "$SAMOS_PATH/etc-overrides/cups-cups-files.conf" /etc/cups/cups-files.conf
  rm -f /etc/cups/cups-files.conf.pacnew
fi
