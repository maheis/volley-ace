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

Lade das passende Archiv `volleyace-server-linux-amd64.tar.gz` oder `volleyace-server-linux-arm64.tar.gz` aus dem Release herunter. `uname -m` zeigt die Architektur des Servers an: `x86_64` entspricht `amd64`, `aarch64` entspricht `arm64`.

Lade genau das Archiv für die Zielarchitektur herunter. Zeige die lokale Architektur mit `uname -m` an (`x86_64` bedeutet `amd64`, `aarch64` bedeutet `arm64`) und entpacke dann das passende Archiv:

```bash
tar -xzf volleyace-server-linux-*.tar.gz && cd volleyace-server && sudo ./install.sh
# sudo ./install.sh
```

Für einen ARM64-Server im ersten Befehl stattdessen `volleyace-server-linux-arm64.tar.gz` verwenden. Das Release-Paket enthält das fertige Binary; Go wird dafür nicht benötigt. Der Installer braucht Root-Rechte und `systemd`.

### Aus dem Quellcode

Im Quellcode-Verzeichnis `server/` baut der Installer das Binary selbst. Dafür werden Go und `systemd` benötigt; der Aufruf läuft mit Root-Rechten:

```bash
sudo ./deploy/install.sh
```

Beim ersten Setup die PIN in `/etc/volleyace-server/config.json` setzen und anschließend den Dienst starten:

```bash
sudo systemctl start volleyace-server
```

Updates sichern vor dem Ersetzen die bisherige Konfiguration, Daten, Binary und Unit unter `/var/backups/volleyace-server/latest.tar.gz`. Die vorige Sicherung wird erst nach erfolgreicher Erstellung der neuen ersetzt. Wiederherstellung:

```bash
sudo ./deploy/restore.sh
```

TLS endet am Reverse Proxy. Der Proxy muss `X-Real-IP` mit der tatsächlichen Quell-IP überschreiben und den Authorization-Header aus Logs ausschließen. Der Backend-Port bleibt auf Loopback gebunden.