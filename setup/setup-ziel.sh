#!/bin/bash
# Einrichtung des ZIEL-LXC (dort, wo die Sicherungen liegen).
# Als root im Ziel-LXC ausführen:
#   ./setup/setup-ziel.sh "ssh-ed25519 AAAA... root@webserver"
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
# Debian und Ubuntu haben bereits einen System-Benutzer 'backup'
# (Home /var/backups, Shell /usr/sbin/nologin). Er wird weiterverwendet.
if ! id "$BENUTZER" &>/dev/null; then
  useradd --create-home --shell /usr/sbin/nologin "$BENUTZER"
  passwd --lock "$BENUTZER" >/dev/null   # Anmeldung nur per Schlüssel
fi

echo "==> SSH-Zugang von '$BENUTZER' auf SFTP beschränken"
# internal-sftp läuft im SSH-Server selbst und braucht keine Login-Shell,
# deshalb funktioniert es auch mit nologin. Andere Befehle sind gesperrt.
SSHD_REGEL="/etc/ssh/sshd_config.d/70-backup-sftp.conf"
if grep -qiE '^\s*Include\s+/etc/ssh/sshd_config\.d/' /etc/ssh/sshd_config; then
  printf 'Match User %s\n  ForceCommand internal-sftp\n' "$BENUTZER" > "$SSHD_REGEL"
elif ! grep -qx "Match User $BENUTZER" /etc/ssh/sshd_config; then
  printf '\nMatch User %s\n  ForceCommand internal-sftp\n' "$BENUTZER" >> /etc/ssh/sshd_config
fi
sshd -t
systemctl reload ssh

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
