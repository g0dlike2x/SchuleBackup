# Backupkonzept für den Webserver der TechNova Micro-Cloud

Automatische, verschlüsselte Sicherung des nginx-Webservers (Docker Compose im LXC) mit [restic](https://restic.net) per SFTP in einen zweiten LXC.

Projekt im Lernfeld 10 (12ITS), Team: Julian, Elia, Jan.

| Datei | Zweck | Ziel im Quell-LXC |
| --- | --- | --- |
| `backup/backup.sh` | Sicherung, Aufbewahrung (7 Tages- + 4 Wochenstände), Prüfung | `/usr/local/sbin/backup.sh` |
| `backup/restic-backup.service` | systemd-Dienst, startet das Skript | `/etc/systemd/system/` |
| `backup/restic-backup.timer` | startet den Dienst täglich um 02:00 Uhr, holt verpasste Läufe nach | `/etc/systemd/system/` |

> **Keine Passwörter im Repo.** Das restic-Passwort liegt nur in `/root/.restic-pw` (chmod 600) und im Passwortmanager.

## Schnelleinrichtung mit Skripten

Die LXC selbst werden nicht per Skript angelegt (das ginge nur auf dem Proxmox-Host). Die Skripte richten zwei **vorhandene** LXC ein:

| Skript | Wo ausführen (als root) | Was es tut |
| --- | --- | --- |
| `setup/setup-quelle.sh <Ziel-IP> [Projektordner]` | Webserver-LXC | restic installieren, SSH-Schlüssel + Config, Passwort abfragen, Repository anlegen, Skript + Timer installieren, erste Sicherung |
| `setup/setup-ziel.sh "<öffentlicher Schlüssel>"` | Ziel-LXC | SSH-Server, Benutzer `backup` (ohne Passwort/sudo, nur SFTP), `/srv/restic/web`, Schlüssel mit `restrict` eintragen |

Ablauf:

1. Repo in **beiden** LXC klonen: `git clone https://github.com/g0dlike2x/SchuleBackup.git && cd SchuleBackup`
2. Im Webserver-LXC: `./setup/setup-quelle.sh <IP-Ziel-LXC> /opt/webstack` – das Skript zeigt einen Befehl an und wartet.
3. Diesen Befehl im Ziel-LXC ausführen (`./setup/setup-ziel.sh "ssh-ed25519 …"`), dann im Webserver-LXC Enter drücken.
4. Passwort vergeben und **sofort im Passwortmanager speichern**.

Beide Skripte kann man mehrfach ausführen; was schon eingerichtet ist, wird übersprungen.

## Einrichtung von Hand

**Ziel-LXC:** Benutzer `backup` ohne sudo verwenden (gibt es unter Debian/Ubuntu schon als System-Benutzer mit `nologin`), Verzeichnis `/srv/restic/web` erstellen. Damit restic trotz `nologin` per SFTP zugreifen kann, in `/etc/ssh/sshd_config.d/70-backup-sftp.conf` eintragen:

```
Match User backup
  ForceCommand internal-sftp
```

Danach `systemctl reload ssh`.

**Quell-LXC (Webserver):**

```bash
apt install restic
ssh-keygen -t ed25519 -f /root/.ssh/id_backup -N ""
ssh-copy-id -i /root/.ssh/id_backup.pub backup@ZIEL-LXC
# SSH soll diesen Schlüssel für den Ziel-LXC nutzen:
printf 'Host ZIEL-LXC\n  User backup\n  IdentityFile /root/.ssh/id_backup\n' >> /root/.ssh/config

# Passwort setzen (nicht ins Repo!)
nano /root/.restic-pw && chmod 600 /root/.restic-pw

restic -r sftp:backup@ZIEL-LXC:/srv/restic/web -p /root/.restic-pw init

install -m 700 backup/backup.sh /usr/local/sbin/backup.sh
cp backup/restic-backup.service backup/restic-backup.timer /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now restic-backup.timer
```

In `backup.sh` vorher `ZIEL-LXC` und `PROJEKT` anpassen.

## Kontrolle

```bash
systemctl list-timers restic-backup.timer     # letzter / nächster Lauf
journalctl -u restic-backup.service           # Ausgabe des letzten Laufs
restic -r sftp:backup@ZIEL-LXC:/srv/restic/web -p /root/.restic-pw snapshots
```

## Wiederherstellung

1. Auf dem (ggf. neu aufgesetzten) Quell-LXC Docker und restic installieren: `apt install restic`
2. Repository-Passwort aus dem Passwortmanager in `/root/.restic-pw` speichern (`chmod 600`), SSH-Zugang zum Ziel-LXC herstellen (siehe oben).
3. Verfügbare Stände anzeigen:
   `restic -r sftp:backup@ZIEL-LXC:/srv/restic/web -p /root/.restic-pw snapshots`
4. Stand zurückspielen (statt `latest` geht auch eine Snapshot-ID):
   `restic -r sftp:backup@ZIEL-LXC:/srv/restic/web -p /root/.restic-pw restore latest --target /`
5. Stack starten: `cd /opt/webstack && docker compose up -d`
6. Prüfen: Website im Browser aufrufen, `docker compose ps` zeigt den nginx-Container als „Up“.

Einzelne Datei zurückholen:

```bash
restic -r sftp:backup@ZIEL-LXC:/srv/restic/web -p /root/.restic-pw \
  restore latest --target /tmp/restore --include /opt/webstack/html/index.html
cp /tmp/restore/opt/webstack/html/index.html /opt/webstack/html/
```
