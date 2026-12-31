# A language the install media preset (/etc/samos/language) becomes this
# user's desktop language; the system step generated its locale.
code=
[[ -r /etc/samos/language ]] && read -r code </etc/samos/language
if [[ -n $code ]]; then
  "$SAMOS_PATH/bin/samos-language" seed "$code" || echo "Could not set the preset language $code" >&2
fi
