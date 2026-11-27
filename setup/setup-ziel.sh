#!/bin/bash
# Einrichtung des ZIEL-LXC (dort, wo die Sicherungen liegen).
# Als root im Ziel-LXC ausführen:
#   ./setup-ziel.sh "ssh-ed25519 AAAA... root@webserver"
# Den Schlüssel gibt setup-quelle.sh auf dem Webserver-LXC aus.
set -euo pipefail

BENUTZER="backup"
VERZEICHNIS="/srv/restic/web"
PUBKEY="${1:-}"

if [[ $EUID -ne 0 ]]; then
  echo "Bitte als root ausführen." >&2; exit 1
fi

echo "==> SSH-Server installieren und starten"
apt-get update -qq
apt-get install -y -qq openssh-server
systemctl enable --now ssh

echo "==> Benutzer '$BENUTZER' anlegen (ohne sudo)"
if ! id "$BENUTZER" &>/dev/null; then
  useradd --create-home --shell /bin/bash "$BENUTZER"
  passwd --lock "$BENUTZER" >/dev/null   # Anmeldung nur per Schlüssel
fi

echo "==> Sicherungsverzeichnis $VERZEICHNIS anlegen"
mkdir -p "$VERZEICHNIS"
chown -R "$BENUTZER:$BENUTZER" "$(dirname "$VERZEICHNIS")"
chmod 700 "$(dirname "$VERZEICHNIS")" "$VERZEICHNIS"

HOME_DIR="$(getent passwd "$BENUTZER" | cut -d: -f6)"
install -d -m 700 -o "$BENUTZER" -g "$BENUTZER" "$HOME_DIR/.ssh"
touch "$HOME_DIR/.ssh/authorized_keys"
chown "$BENUTZER:$BENUTZER" "$HOME_DIR/.ssh/authorized_keys"
chmod 600 "$HOME_DIR/.ssh/authorized_keys"

if [[ -n "$PUBKEY" ]]; then
  # 'restrict' verbietet Port-Forwarding, PTY usw.; SFTP für restic funktioniert weiter
  EINTRAG="restrict $PUBKEY"
  if grep -qF "$PUBKEY" "$HOME_DIR/.ssh/authorized_keys"; then
    echo "==> Schlüssel ist bereits eingetragen"
  else
    echo "$EINTRAG" >> "$HOME_DIR/.ssh/authorized_keys"
    echo "==> Schlüssel des Webserver-LXC eingetragen"
  fi
else
  echo "!!  Kein Schlüssel übergeben. Später erneut aufrufen mit:"
  echo "    $0 \"ssh-ed25519 AAAA... root@webserver\""
fi

echo
echo "Fertig. IP dieses LXC (für setup-quelle.sh):"
hostname -I
