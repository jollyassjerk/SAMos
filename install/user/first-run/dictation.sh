#!/bin/bash

# Fresh installs come with Superwhisper selected but not set up. Samos
# Dictation takes over in the languages it understands. Superwhisper's per-user
# setup (service, shortcuts, bar panel) needs a live session, so it runs here
# rather than in the image. Unattended: no settings window, no toast. An image
# built without the packages is left alone, since first-run cannot ask for sudo.

set -e

[[ $(samos-default-dictation 2>/dev/null) == "superwhisper" ]] || exit 0

# setup-user creates this link, so whoever has it already uses Superwhisper.
if samos-pkg-present samos-dictation && [[ ! -e ${XDG_DATA_HOME:-$HOME/.local/share}/superwhisper/app/current ]]; then
  case $(samos-language) in
    ar | de | el | en | es* | fr | it | ja | ko | nl | pl | pt* | vi | zh*)
      samos-dictation-use dictate
      samos-restart-hyprctl
      exit 0
      ;;
  esac
fi

if samos-pkg-present superwhisper-bin; then
  samos-install-dictation-superwhisper --background
fi
