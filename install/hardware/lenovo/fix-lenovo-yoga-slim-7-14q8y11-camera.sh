# Front camera support for the Lenovo Yoga Slim 7 14Q8Y11 (83QR, Snapdragon X2
# Plus / Kalambo).
#
# Installs lenovo-yoga-slim-7-14q8y11-support for the system plumbing
# (v4l2loopback module config, dma_heap udev uaccess rule, and WirePlumber
# rules hiding raw CAMSS and OV08X40 nodes). The webcam relay and image tunings
# run in userland via samos-camera-tuning (started at first-run).

if samos-hw-aarch64-qualcomm && samos-hw-match-device-tree lenovo,yoga-slim7x-gen11-kalambo; then
  if [[ ${SAMOS_IMAGE_DEFERRED_HARDWARE:-} == "1" ]]; then
    samos-pkg-add lenovo-yoga-slim-7-14q8y11-support

    # An image's first boot runs this after boot loaded modules and finishes
    # without rebooting, so load v4l2loopback now for samos-camera-tuning.
    if samos-pkg-present lenovo-yoga-slim-7-14q8y11-support; then
      sudo modprobe v4l2loopback || true
      sudo udevadm control --reload-rules || true
      sudo udevadm trigger --subsystem-match=dma_heap || true
    fi
  else
    SAMOS_PKG_DEFER=1 samos-pkg-add lenovo-yoga-slim-7-14q8y11-support
  fi
fi
