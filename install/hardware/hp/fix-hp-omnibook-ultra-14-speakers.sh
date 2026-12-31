# Speakers and microphones for the HP OmniBook Ultra Laptop 14-kg0xxx
# (Snapdragon X2 Elite).
#
# The sound card asks for a board-named AudioReach topology and UCM profile that
# linux-firmware and alsa-ucm-conf do not carry, so without the package it never
# registers and there are no internal speakers or microphones.

if samos-hw-aarch64-qualcomm && samos-hw-match-device-tree hp,omnibook-ultra-kg0xxx; then
  SAMOS_PKG_DEFER=1 samos-pkg-add hp-omnibook-ultra-14-audio
fi
