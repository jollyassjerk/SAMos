# Snapdragon cameras run through libcamera, which apps reach through
# PipeWire's libcamera backend.

if samos-hw-aarch64-qualcomm; then
  samos-pkg-add pipewire-libcamera
fi
