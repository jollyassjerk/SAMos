#!/bin/bash

set -e

# Show the sticky recovery-key notification whenever a newly enrolled recovery
# key is waiting to be saved in the user's password manager.
key_file="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/disk-recovery-key"
if [[ -f $key_file && ! -L $key_file && -s $key_file ]]; then
  title=$(samos-i18n firstRun.recoveryKeyTitle)
  samos-notification-dismiss "$title" || true
  samos-notification-send -u critical --sticky -g 󰒃 \
    "$title" \
    "$(samos-i18n firstRun.recoveryKeyBody)" \
    --exec samos-shell shell summon omarchy.recoverykey
fi
