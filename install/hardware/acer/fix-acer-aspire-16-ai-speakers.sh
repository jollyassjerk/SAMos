# Speakers, headset and microphones for the Acer Aspire 16 AI A16-11M
# (Snapdragon X X1-26-100).
#
# The sound card asks for a board-named topology that linux-firmware doesn't
# carry, so without the package it never registers and there is no speaker or
# microphone. Its UCM profile comes with alsa-ucm-conf.

if samos-hw-aarch64-qualcomm && samos-hw-match "Aspire A16-11M"; then
  SAMOS_PKG_DEFER=1 samos-pkg-add acer-aspire-16-ai-audio
fi
