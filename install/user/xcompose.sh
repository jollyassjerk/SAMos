# Set default XCompose that is triggered with Shift + CapsLock
tee ~/.XCompose >/dev/null <<EOF
# Run samos-restart-xcompose to apply changes

# Include fast emoji access
include "/usr/share/samos/default/xcompose"

# Identification
<Multi_key> <space> <n> : "$SAMOS_USER_NAME"
<Multi_key> <space> <e> : "$SAMOS_USER_EMAIL"
EOF
