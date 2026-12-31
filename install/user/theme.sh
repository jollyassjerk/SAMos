# Setup user theme folder and seed the default only when no theme exists yet.
mkdir -p ~/.config/samos/themes

# A theme made for this computer comes first, then the one the region names (docs/regions.md).
default_theme=$(samos-theme-default)

if [[ ! -s $HOME/.local/state/samos/current/theme.name ]]; then
  # A new account starts on Kite, and setting the theme below draws it. A
  # migration does the same for accounts from before Kite.
  cursor_choice="$HOME/.local/state/samos/current/cursors.name"
  if [[ ! -e $cursor_choice ]]; then
    mkdir -p "${cursor_choice%/*}"
    echo kite >"$cursor_choice"
  fi

  # iso-chroot and provision-owner both run without a live session to notify.
  if [[ ${SAMOS_SETUP_CONTEXT:-runtime} != "runtime" ]]; then
    SAMOS_THEME_HEADLESS=1 samos-theme-set "$default_theme"
    rm -f ~/.config/google-chrome/SingletonLock ~/.config/chromium/SingletonLock # otherwise archiso owns the browser singleton
  else
    samos-theme-set "$default_theme"
  fi
fi
samos-theme-set-pi --activate
samos-theme-set-fcitx5 --activate
# A headless theme set skips the retints, so the seeded config would keep its
# default icon theme until the first switch.
samos-theme-set-qt

mkdir -p ~/.config/btop/themes
ln -snf "$HOME/.local/state/samos/current/theme/btop.theme" ~/.config/btop/themes/current.theme
