# VolleyAce Sync Server: erster Implementierungsschritt

Der Server ist ein separates Go-Projekt. Dieser erste Slice implementiert nur:

- HTTP-Listener mit Standardadresse `127.0.0.1:8443`.
- JSON-Konfiguration; eine gültige Klartext-Server-PIN wird beim Start atomar durch einen Argon2id-PHC-Hash ersetzt.
- `Authorization: Bearer <server-pin>` für alle Anfragen.
- Sperre der Quell-IP nach fünf ungültigen PIN-Versuchen für 30 Minuten; erfolgreiche Authentifizierung setzt den Zähler zurück.
- Die Sperrliste liegt im Arbeitsspeicher und wird bei einem Serverneustart zurückgesetzt.
- Geschützter `GET /api/v1/status`-Endpunkt.
- Linux-`systemd`-Unit sowie Installations- und Wiederherstellungsskripte mit jeweils einer letzten Sicherung.

Es gibt noch keine Team- oder Datensynchronisierungsrouten. Der Dienst spricht bewusst nur HTTP und soll ausschließlich lokal hinter einem HTTPS-Reverse-Proxy erreichbar sein.

## Lokal starten

```bash
cd server
cp config.example.json config.json
```

Setze in `config.json` eine Server-PIN mit mindestens acht Zeichen, darunter mindestens eine Zahl sowie Groß- und Kleinbuchstaben. Beim ersten Start wird sie in der Datei durch ihren Hash ersetzt.

```bash
go run ./cmd/volleyace-server -config ./config.json
```

Status prüfen:

```bash
curl -H 'Authorization: Bearer DEINE_SERVER_PIN' http://127.0.0.1:8443/api/v1/status
```

## Linux-Dienst installieren

### Aus einem GitHub-Release

Lade genau das Archiv für die Zielarchitektur aus dem Release herunter. `uname -m` zeigt die lokale Architektur an: `x86_64` entspricht `amd64`, `aarch64` entspricht `arm64`. Beispiel für `amd64`:

```bash
tar -xzf volleyace-server-linux-amd64.tar.gz
cd volleyace-server
sudo ./install.sh
```

Für einen ARM64-Server im ersten Befehl stattdessen `volleyace-server-linux-arm64.tar.gz` verwenden. Das Release-Paket enthält das fertige Binary; Go wird dafür nicht benötigt. Der Installer braucht Root-Rechte und `systemd`.

Für neue Servicekonten verwendet der Installer standardmäßig UID und GID `1903`. Prüfe vorab, dass diese IDs nicht von gestoppten Containern oder Dateien in deren Mount-Verzeichnissen verwendet werden. Der Installer prüft Host-Konten und effektive IDs laufender Prozesse, kann aber gestoppte Container und Dateibesitz nicht zuverlässig ausschließen. Falls `1903` belegt ist, bricht er ab; nach Prüfung anderer IDs kannst du sie mit `VOLLEYACE_UID` und `VOLLEYACE_GID` setzen.

Bei einem bereits vorhandenen `volleyace-server`-Konto verwendet der Installer dessen bestehende IDs nur, wenn er keinen anderen laufenden Prozess mit derselben effektiven UID oder GID findet. Andernfalls bricht er vor Installationsänderungen ab; das bestehende Konto und fremde Container dürfen nicht automatisch geändert werden. Dies ersetzt nicht die Prüfung gestoppter Container und ihrer Daten.

### Aus dem Quellcode

Im Quellcode-Verzeichnis `server/` baut der Installer das Binary selbst. Dafür werden Go und `systemd` benötigt; der Aufruf läuft mit Root-Rechten:

```bash
sudo ./deploy/install.sh
```

Bei einer Neuinstallation fragt der Installer verdeckt nach der Server-PIN und ihrer Bestätigung. Sie muss mindestens acht alphanumerische Zeichen sowie Großbuchstaben, Kleinbuchstaben und eine Zahl enthalten. Beim ersten Start wird sie in der Konfigurationsdatei durch ihren Hash ersetzt; bei einem Update bleibt eine bereits gesetzte PIN erhalten.

Falls die PIN nachträglich geändert werden muss, bearbeite `/etc/volleyace-server/config.json` und starte den Dienst neu:

```bash
sudo systemctl start volleyace-server
```

### Deinstallation

Das Deinstallationsskript stoppt und deaktiviert den Dienst, erstellt bei vorhandenen Dateien zuerst ein nur für root lesbares Backup unter `/var/backups/volleyace-server/` und entfernt anschließend Unit und Binary. Konfiguration, Zustand sowie Servicekonto bleiben standardmäßig erhalten:

```bash
sudo ./deploy/deinstall.sh
```

Für eine vollständige Neuinstallation mit neu gewählter UID/GID müssen die Konfiguration, der Zustand und das alte Konto ausdrücklich entfernt werden. Das Skript sichert die Dateien vorher und verweigert das Entfernen des Kontos, solange ein laufender Prozess dessen UID oder GID verwendet:

```bash
sudo ./deploy/deinstall.sh --remove-data --remove-account
```

Im Release-Archiv liegt dasselbe Skript als `./deinstall.sh`. Die Backups unter `/var/backups/volleyace-server/` werden auch bei `--remove-data` nicht gelöscht. Bei Mailcow/Docker kann die Kontoentfernung daher ein Wartungsfenster erfordern; das Skript ändert keine Containerkonten oder fremden Dateibesitzer.

Updates sichern vor dem Ersetzen die bisherige Konfiguration, Daten, Binary und Unit unter `/var/backups/volleyace-server/latest.tar.gz`. Die vorige Sicherung wird erst nach erfolgreicher Erstellung der neuen ersetzt. Wiederherstellung:

```bash
sudo ./deploy/restore.sh
```

TLS endet am Reverse Proxy. Der Proxy muss `X-Real-IP` mit der tatsächlichen Quell-IP überschreiben und den Authorization-Header aus Logs ausschließen. Der Backend-Port bleibt auf Loopback gebunden.