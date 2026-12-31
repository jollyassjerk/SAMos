# Install OpenRazer on Razer laptops so the keyboard lighting follows the theme.

if samos-hw-razer; then
  # --ask 4 lets pacman replace a hand-installed openrazer-driver-dkms, which conflicts.
  if samos-pkg-present openrazer-driver-dkms; then
    pacman -S --noconfirm --needed --ask 4 linux-samos-openrazer openrazer-driver
  else
    SAMOS_PKG_DEFER=1 samos-pkg-add linux-samos-openrazer openrazer-driver
  fi

  # Only the openrazer group may write the lighting controls. Create the system
  # group up front when openrazer-driver is deferred so usermod does not need a
  # separate post-flush queue; systemd-sysusers is a no-op once it exists.
  if [[ -n ${SAMOS_INSTALL_USER:-} ]]; then
    groupadd -rf openrazer
    usermod -aG openrazer "$SAMOS_INSTALL_USER"
  else
    mkdir -p /var/lib/omarchy/provisioning
    grep -qxF openrazer /var/lib/omarchy/provisioning/groups 2>/dev/null || echo openrazer >>/var/lib/omarchy/provisioning/groups
  fi
fi
