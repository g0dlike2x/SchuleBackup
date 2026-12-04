#!/bin/bash
# Einrichtung des WEBSERVER-LXC (Quelle der Sicherung).
# Als root im geklonten Repo ausführen:
#   ./setup/setup-quelle.sh <IP-oder-Hostname-Ziel-LXC> [Projektordner]
# Beispiel:
#   ./setup/setup-quelle.sh 10.0.0.42 /opt/webstack
set -euo pipefail

ZIEL="${1:-}"
PROJEKT="${2:-/opt/webstack}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCHLUESSEL="/root/.ssh/id_backup"
PASSWORTDATEI="/root/.restic-pw"

if [[ $EUID -ne 0 ]]; then
  echo "Bitte als root ausführen." >&2; exit 1
fi
if [[ -z "$ZIEL" ]]; then
  echo "Aufruf: $0 <IP-oder-Hostname-Ziel-LXC> [Projektordner]" >&2; exit 1
fi
if [[ ! -d "$PROJEKT" ]]; then
  echo "Projektordner $PROJEKT existiert nicht." >&2; exit 1
fi

export RESTIC_REPOSITORY="sftp:backup@$ZIEL:/srv/restic/web"
export RESTIC_PASSWORD_FILE="$PASSWORTDATEI"

echo "==> restic und SSH-Client installieren"
apt-get update -qq
apt-get install -y -qq restic openssh-client
restic version

echo "==> SSH-Schlüssel für die Sicherung"
install -d -m 700 /root/.ssh
if [[ ! -f "$SCHLUESSEL" ]]; then
  ssh-keygen -q -t ed25519 -f "$SCHLUESSEL" -N "" -C "restic@$(hostname)"
fi
if ! grep -q "^Host $ZIEL\$" /root/.ssh/config 2>/dev/null; then
  cat >> /root/.ssh/config <<EOF

Host $ZIEL
  User backup
  IdentityFile $SCHLUESSEL
  StrictHostKeyChecking accept-new
EOF
  chmod 600 /root/.ssh/config
fi

echo
echo "------------------------------------------------------------------"
echo "Im ZIEL-LXC als root ausführen:"
echo
echo "  ./setup/setup-ziel.sh \"$(cat "$SCHLUESSEL.pub")\""
echo "------------------------------------------------------------------"
read -r -p "Danach hier Enter drücken ... "

echo "==> Verbindung zum Ziel-LXC testen"
if ! echo "ls" | sftp -b - "$ZIEL" >/dev/null; then
  echo "SFTP-Verbindung zu $ZIEL fehlgeschlagen. Schlüssel im Ziel-LXC eingetragen?" >&2
  exit 1
fi

echo "==> Repository-Passwort"
if [[ ! -f "$PASSWORTDATEI" ]]; then
  read -r -s -p "Neues restic-Passwort: " PW1; echo
  read -r -s -p "Wiederholen: " PW2; echo
  [[ "$PW1" == "$PW2" && -n "$PW1" ]] || { echo "Passwörter leer oder ungleich." >&2; exit 1; }
  ( umask 077; printf '%s' "$PW1" > "$PASSWORTDATEI" )
  unset PW1 PW2
  echo "!!  Passwort JETZT im Passwortmanager speichern - ohne es ist die Sicherung wertlos."
fi
chmod 600 "$PASSWORTDATEI"

echo "==> restic-Repository anlegen (falls noch nicht vorhanden)"
if restic cat config >/dev/null 2>&1; then
  echo "    Repository existiert bereits."
else
  restic init
fi

echo "==> Backup-Skript und systemd-Units installieren"
sed -e "s|ZIEL-LXC|$ZIEL|" -e "s|^PROJEKT=.*|PROJEKT=\"$PROJEKT\"|" \
  "$REPO_DIR/backup/backup.sh" > /usr/local/sbin/backup.sh
chmod 700 /usr/local/sbin/backup.sh
cp "$REPO_DIR/backup/restic-backup.service" "$REPO_DIR/backup/restic-backup.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now restic-backup.timer

read -r -p "Erste Sicherung jetzt ausführen? [J/n] " ANTWORT
if [[ "${ANTWORT:-J}" =~ ^[JjYy]$ ]]; then
  systemctl start restic-backup.service || echo "!!  Sicherung fehlgeschlagen - siehe Log:"
  journalctl -u restic-backup.service -n 20 --no-pager
  restic snapshots
fi

echo
echo "Fertig. Nächster automatischer Lauf:"
systemctl list-timers restic-backup.timer --no-pager
