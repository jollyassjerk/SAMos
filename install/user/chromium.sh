# Chrome ships in the base packages, so it never goes through
# samos-install-browser, and fresh installs mark every migration as already
# applied. /etc/skel gives it its flags, but the native messaging hosts the
# bundled extensions talk to have to be registered here.
samos-install-chromium-copy-url
samos-install-chromium-ytdlp

# Its first profile starts on the system title bar, for Samos's titlebar when
# it floats. A lock left in the profile directory by the image build reads as a
# running browser, so the next login gets the retry.
samos-install-chromium-system-title-bar >/dev/null ||
  samos-provision-next-boot add samos-install-chromium-system-title-bar
