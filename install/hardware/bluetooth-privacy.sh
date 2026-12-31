# New installs get BlueZ device privacy, so Bluetooth LE controllers such as Xbox Series pads keep their pairing.
# Only while nothing is paired: a device paired before may not recognise the private address, and the restart would drop a live connection.

if [[ ${SAMOS_FIRST_INSTALL:-0} == "1" || ${SAMOS_IMAGE_DEFERRED_HARDWARE:-0} == "1" ]] &&
  ! compgen -G '/var/lib/bluetooth/*/*/info' >/dev/null; then
  samos-apply-bluetooth-privacy
fi
