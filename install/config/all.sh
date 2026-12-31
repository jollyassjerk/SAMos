source "$SAMOS_INSTALL/helpers/image-target.sh"
if samos_image_is_cloud; then
  samos_cloud_image=1
else
  samos_cloud_image=0
fi

run_logged "$SAMOS_INSTALL/config/pacman-keyring.sh"
run_logged "$SAMOS_INSTALL/config/theme-system.sh"
run_logged "$SAMOS_INSTALL/config/browser-policy.sh"
run_logged "$SAMOS_INSTALL/config/increase-lockout-limit.sh"
run_logged "$SAMOS_INSTALL/config/lockscreen-pam.sh"
run_logged "$SAMOS_INSTALL/config/ssh-command-path.sh"
run_logged "$SAMOS_INSTALL/config/ssh-keepalive.sh"
run_logged "$SAMOS_INSTALL/config/docker.sh"
if (( ! samos_cloud_image )); then
  run_logged "$SAMOS_INSTALL/config/ntsync.sh"
fi
run_logged "$SAMOS_INSTALL/config/locale.sh"
run_logged "$SAMOS_INSTALL/config/language.sh"
run_logged "$SAMOS_INSTALL/config/region.sh"
if (( samos_cloud_image )); then
  run_logged "$SAMOS_INSTALL/config/cloud.sh"
else
  run_logged "$SAMOS_INSTALL/config/snapper.sh"
  run_logged "$SAMOS_INSTALL/config/enable-services.sh"
  run_logged "$SAMOS_INSTALL/config/firewall.sh"
fi
