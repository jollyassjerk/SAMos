if samos-hw-match '^MacBookPro12,1$' && samos-hw-pci 14e4:43ba; then
  # Every sleep that writes a hibernation image saves the driver's state, so each is guarded.
  for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
    sudo install -Dm644 "$SAMOS_PATH/default/systemd/system/samos-brcmfmac-hibernate.conf" \
      "/etc/systemd/system/$unit.service.d/samos-brcmfmac.conf"
  done
  sudo systemctl daemon-reload
fi
