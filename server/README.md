# VolleyAce Sync Server

Der Server ist ein separates Go-Projekt und implementiert:

- HTTP-Listener mit Standardadresse `127.0.0.1:8443`.
- JSON-Konfiguration; eine gültige Klartext-Server-PIN wird beim Start atomar durch einen Argon2id-PHC-Hash ersetzt.
- `Authorization: Bearer <server-pin>` für alle Anfragen.
- Sperre der Quell-IP nach fünf ungültigen PIN-Versuchen für 30 Minuten; erfolgreiche Authentifizierung setzt den Zähler zurück.
- Die Sperrliste liegt im Arbeitsspeicher und wird bei einem Serverneustart zurückgesetzt.
- Geschützter `GET /api/v1/status`-Endpunkt.
- Persistente Teamveröffentlichungen mit getrennten Lese-PINs und Schreibschlüsseln, Revisionen und manueller Aktualisierung.
- Linux-`systemd`-Unit sowie Installations- und Wiederherstellungsskripte mit jeweils einer letzten Sicherung.

Der Dienst spricht bewusst nur HTTP und soll ausschließlich lokal hinter einem HTTPS-Reverse-Proxy erreichbar sein. Es gibt noch keine gleichzeitige Bearbeitung durch mehrere Trainer und keine Spielerzugänge.

## Teamveröffentlichungen: Stufe 1

Ein Trainer veröffentlicht vollständige teambezogene Stände; andere Trainer abonnieren sie lesend. Der Server darf die Inhalte lesen, es gibt keine Ende-zu-Ende-Verschlüsselung. Der Client fragt vor der Veröffentlichung ausdrücklich nach der Freigabe einschließlich personenbezogener Inhalte.

Alle Routen verlangen weiterhin die Server-PIN als `Authorization: Bearer`. Lesen und Änderungen benötigen zusätzlich `X-Team-Key`: achtstellige Team-Lese-PIN oder separater zufälliger Schreibschlüssel. Nur der Schreibschlüssel erlaubt Aktualisieren und Löschen. Die Zugangsdaten liegen serverseitig als individuelle Argon2id-Hashes vor.

| Methode und Route | Funktion |
| --- | --- |
| `POST /api/v1/teams` | Teamstand anlegen. Der Client sendet vorab sicher gespeicherte `X-Team-ID`, `X-Team-Read-PIN` und `X-Team-Key`; eine Wiederholung mit denselben Zugängen liefert den vorhandenen Stand. Ohne diese Header erzeugt der Server Zugänge und gibt sie einmalig zurück. |
| `GET /api/v1/teams/{id}` | Aktuellen Stand mit Team-Lese-PIN oder Schreibschlüssel laden. |
| `PUT /api/v1/teams/{id}` | Mit Schreibschlüssel und `If-Match: <revision>` veröffentlichen. Veraltete Revisionen erhalten HTTP 409. |
| `DELETE /api/v1/teams/{id}` | Mit Schreibschlüssel und passender Revision die Veröffentlichung beenden und einen Widerrufsvermerk anlegen. |

Für die globale Personenidentität bieten `POST /api/v1/people` (wiederholbare Registrierung mit zufälligem 32-Byte-Token als 64-stellige Hex-Zeichenfolge im JSON-Feld `token`) und `GET /api/v1/people/{id}` (gezielte Kennungsprüfung) ausschließlich unter gültiger Server-PIN die serverbezogene Buchstabenkennung an. Die Antworten enthalten `serverId` und `value`, keine Namen oder sonstigen Personendaten. Eine Personenliste wird nicht angeboten. Im ersten Vereins-Test ist die gezielte Zuordnung für alle mit Serverzugang möglich; eine individuelle Zustimmung der betroffenen Person ist noch nicht implementiert. Die serverseitige Registrierung liegt unter `teams/.person-registry` und muss einschließlich Server-ID und Zähler gesichert werden. Ein fehlendes Register in einem vorhandenen Verzeichnis wird nicht automatisch neu angelegt. Zugangstoken dürfen nicht protokolliert werden.

**Wiederherstellung:** Das Zurückspielen eines älteren Serverbackups kann den Personen-ID-Zähler zurücksetzen und dadurch bereits an Clients vergebene Kennungen erneut vergeben. Ein Verfahren zur sicheren Wiederherstellung und gegebenenfalls Migration der Serveridentität ist noch nicht implementiert. Solange dies offen ist, kein älteres Backup zur Fortsetzung der Personenregistrierung einsetzen, ohne den Stand mit allen seitdem vergebenen IDs abzugleichen. Die bisherigen Wiederherstellungsskripte lösen dieses Problem nicht automatisch.

POST und PUT übertragen ein JSON-Objekt vom Typ `team-publication`, Formatversion 1, mit genau einem Team und dessen zugehörigen Daten. Globale Backup-Bereiche wie Einstellungen werden abgewiesen. Die maximale Nutzlast beträgt 32 MiB; der Reverse Proxy muss diese Größe ebenfalls erlauben, beispielsweise mit `client_max_body_size 32m` bei Nginx. Auch `X-Team-Key` und `X-Team-Read-PIN` dürfen nicht protokolliert werden; Anfrage- und Antwortkörper enthalten personenbezogene Daten beziehungsweise bei der Erstellung Zugangsdaten.

Teamstände liegen unter `data_directory/teams` mit Verzeichnisrechten 0700 und Dateirechten 0600. Standard für `data_directory` ist `/var/lib/volleyace-server`. Ein abweichendes Datenverzeichnis muss absolut sein; bei systemd sind dann auch `ReadWritePaths` und die Sicherungsskripte passend anzupassen. Der Standardpfad ist bereits Teil der Installationssicherung. Dateien werden vor dem Ersetzen vollständig geschrieben und synchronisiert.

Falsche Teamzugänge werden unabhängig von der Server-PIN pro Quell-IP begrenzt. Nach fünf Fehlversuchen werden weitere Teamanfragen für 30 Minuten abgewiesen. Es gibt keine öffentliche Teamliste. Wer den Lesezugang kennt, kann alle veröffentlichten Inhalte dieses Teams lesen; individuelle Trainerkonten und Einzelwiderruf sind noch nicht implementiert. Zum Entziehen des gemeinsamen Lesezugangs die Veröffentlichung beenden und mit neuen Zugängen erneut anlegen.

Beim Beenden wird der Teamstand durch einen dauerhaft gespeicherten Widerrufsvermerk ersetzt. Dieser enthält Team-ID, Revision, Zeitpunkt und die bestehenden Zugangshashes, aber keine Teamdaten. Berechtigte Anfragen erhalten HTTP 410 mit `code: team_publication_revoked` und der vollständigen Team-ID; unberechtigte Anfragen erhalten keinen Widerrufsstatus. Aktuelle Clients entfernen daraufhin das lokale Leseabo. HTTP 404 oder andere Fehler lösen keine Löschung aus. Bereits vor dem Serverupdate gelöschte Veröffentlichungen besitzen keinen solchen Vermerk; ältere Clients verstehen ihn nicht. Exporte, Backups und andere Kopien auf Geräten der Empfänger bleiben davon unberührt.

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
tar -xzf volleyace-server-linux-*.tar.gz
cd volleyace-server
sudo ./install.sh
cd ..
rm -r volleyace-server*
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