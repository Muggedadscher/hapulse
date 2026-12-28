#!/usr/bin/env bash
# Fragt Token und Apple-Schlüssel ab, legt beides mit den richtigen Rechten ab und startet den Dienst (apps/push/README.md).
# Als root auf dem Rechner des Dienstes. Leere Eingabe = lassen, wie es ist; mehrmals aufrufen ist in Ordnung.
set -euo pipefail

DIR=${PUSH_ETC:-/etc/hapulse-push}
ENV_FILE=$DIR/env
KEY_FILE=$DIR/apns.p8
UNIT=hapulse-push

die() { echo "Abgebrochen: $*" >&2; exit 1; }
[ -f "$ENV_FILE" ] || die "$ENV_FILE fehlt (Vorlage: env.example)"
umask 077

get() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -n 1; }

# set_env NAME WERT: ersetzt die Zeile, auch die auskommentierte aus der Vorlage; der Wert steht nie in einer Befehlszeile
set_env() {
  local tmp line done=''
  tmp=$(mktemp "$DIR/.env.XXXXXX")
  while IFS= read -r line || [ -n "$line" ]; do
    if [[ $line =~ ^#?$1= ]]; then
      if [ -z "$done" ]; then printf '%s=%s\n' "$1" "$2"; fi
      done=1
    else
      printf '%s\n' "$line"
    fi
  done <"$ENV_FILE" >"$tmp"
  if [ -z "$done" ]; then printf '%s=%s\n' "$1" "$2" >>"$tmp"; fi
  chmod 600 "$tmp"
  mv "$tmp" "$ENV_FILE"
}

ask_id() { # ask_id NAME TEXT
  local v
  while :; do
    read -rp "$2: " v || die "keine Eingabe"
    v=${v//[[:space:]]/}
    [ -z "$v" ] && [ -n "$(get "$1")" ] && return
    [[ $v =~ ^[A-Z0-9]{10}$ ]] && break
    echo "  Das sind 10 Großbuchstaben und Ziffern."
  done
  set_env "$1" "$v"
}

echo "1. Home Assistant: langlebiges Token des Benutzers „Mitteilungen“ einfügen (unsichtbar), dann Enter."
read -rs token || die "keine Eingabe"
token=${token//[[:space:]]/}
if [ -n "$token" ]; then
  [[ $token =~ ^[A-Za-z0-9._-]+$ ]] || die "das sieht nicht wie ein Token aus. Nichts geändert."
  code=$(printf 'header = "Authorization: Bearer %s"\n' "$token" |
    curl -sS -m 10 -o /dev/null -w '%{http_code}' -K - "$(get HA_URL)/api/" || true)
  [ "$code" = 200 ] || die "Home Assistant nimmt das Token nicht an (Antwort $code). Nichts geändert."
  set_env HA_TOKEN "$token"
  echo "   Token angenommen und gespeichert."
fi
[ -n "$(get HA_TOKEN)" ] && [ "$(get HA_TOKEN)" != PLATZHALTER ] || die "es ist noch kein Token gespeichert"

echo "2. Apple: Inhalt der .p8-Datei einfügen (von BEGIN bis END), oder nur Enter für „später“ bzw. „nicht ändern“."
pem=''
while IFS= read -r line; do
  line=${line%$'\r'}
  [ -z "$line" ] && [ -z "$pem" ] && break
  pem+=$line$'\n'
  [[ $line == *'END PRIVATE KEY'* ]] && break
done
if [ -n "$pem" ]; then
  tmp=$(mktemp "$DIR/.apns.XXXXXX")
  printf '%s' "$pem" >"$tmp"
  if ! node -e 'require("node:crypto").createPrivateKey(require("node:fs").readFileSync(process.argv[1]))' "$tmp" 2>/dev/null; then
    rm -f "$tmp"
    die "das ist kein vollständiger Schlüssel von Apple. Der bisherige bleibt."
  fi
  ask_id APNS_KEY_ID "   Key ID"
  ask_id APNS_TEAM_ID "   Team ID"
  chgrp "$UNIT" "$tmp"
  chmod 640 "$tmp"
  mv "$tmp" "$KEY_FILE"
  set_env APNS_KEY_FILE "$KEY_FILE"
  echo "   Schlüssel gespeichert."
fi

systemctl enable --quiet "$UNIT"
systemctl restart "$UNIT"
sleep 5
systemctl is-active --quiet "$UNIT" || { journalctl -u "$UNIT" -n 10 --no-pager -o cat; die "der Dienst läuft nicht"; }
journalctl -u "$UNIT" -n 5 --no-pager -o cat
echo "Fertig, der Dienst läuft."
