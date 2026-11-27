#!/bin/bash
# Tägliche Sicherung des nginx-Webservers mit restic
# Installation: nach /usr/local/sbin/backup.sh kopieren, chmod 700
set -euo pipefail

# Anpassen: Ziel-LXC und Projektordner
export RESTIC_REPOSITORY="sftp:backup@ZIEL-LXC:/srv/restic/web"
export RESTIC_PASSWORD_FILE="/root/.restic-pw"   # liegt NICHT im Repo
PROJEKT="/opt/webstack"                         # docker-compose.yml, nginx-Konfig, html/

# 1. Sicherung des Projektordners
restic backup "$PROJEKT" --tag webserver

# 2. Aufbewahrung: 7 Tages- und 4 Wochenstände
restic forget --keep-daily 7 --keep-weekly 4 --prune

# 3. Repository auf Fehler prüfen
restic check
