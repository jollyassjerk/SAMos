# Toasts stack newest-on-top, so the theme invitation goes first to sit below
# the keybindings one.
samos-notification-send -u critical -g 󰸌 "$(samos-i18n firstRun.themeTitle)" \
  "$(samos-i18n firstRun.themeBody)" \
  --exec samos-shell shell summon omarchy.image-picker '{"source":"themes"}'

# The catalog entry holds a real newline, not a literal \n: the card renders the
# body as it arrives, and elides past three lines.
samos-notification-send -u critical -g  "$(samos-i18n firstRun.keybindingsTitle)" \
  "$(samos-i18n firstRun.keybindingsBody)" \
  --exec samos-menu-keybindings
