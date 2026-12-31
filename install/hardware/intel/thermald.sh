# Enable thermald for Intel laptops (Sandy Bridge and newer)
# Thermald is useful for Intel Sandy Bridge (2nd gen Core, model 42/45) and newer CPUs,
# except ThinkPads with Lenovo DYTC lapmode where thermald refuses to run.

if samos-hw-intel && [[ ! -e /sys/devices/platform/thinkpad_acpi/dytc_lapmode ]]; then
  # Check if Sandy Bridge or newer (model >= 42). Sandy Bridge: model 42 (mobile), 45 (desktop)
  cpu_model=$(grep -m1 "^model\s*:" /proc/cpuinfo 2>/dev/null | cut -d: -f2 | tr -d ' ')
  cpu_model=${cpu_model:-0}
  if ((cpu_model >= 42)) && samos-battery-present; then
    if [[ -n ${SAMOS_PKG_QUEUE_FILE:-} && -n ${SAMOS_SERVICE_QUEUE_FILE:-} ]]; then
      SAMOS_PKG_DEFER=1 samos-pkg-add thermald
      printf '%s\n' thermald.service >>"$SAMOS_SERVICE_QUEUE_FILE"
    else
      samos-pkg-add thermald
      sudo systemctl enable thermald.service
    fi
  fi
fi
