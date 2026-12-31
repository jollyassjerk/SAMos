# The Marvell Wi-Fi firmware is for x86 Surfaces only; Snapdragon Surfaces use Qualcomm Wi-Fi.
if samos-hw-surface && samos-hw-x86; then
  SAMOS_PKG_DEFER=1 samos-pkg-add linux-firmware-marvell
fi
