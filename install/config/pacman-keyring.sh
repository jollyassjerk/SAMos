# Start making this machine's pacman keyring, which post-install/pacman.sh
# moves into place (install/helpers/pacman-keyring.sh).
source "$SAMOS_INSTALL/helpers/pacman-keyring.sh"
samos_pacman_keyring_start
