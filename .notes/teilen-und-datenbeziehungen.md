# Teilen und Datenbeziehungen

Stand: 8. Dezember 2026. Diese Notiz beschreibt den vorhandenen Stand als Grundlage für die Diskussion über Cloud-Synchronisierung. Cloud-Sync ist bisher nicht implementiert.

## Formate und Transport

Die App teilt strukturierte Daten als JSON in `.vace`-Dateien. Unter Linux und Windows werden diese über einen Dateidialog gespeichert; auf anderen Plattformen werden sie über die Teilen-Funktion angeboten. Die Importdialoge akzeptieren in der Regel auch `.json`-Dateien.

Statistiken, Spielverläufe und Gesamtberichte können zusätzlich als PDF exportiert werden. PDFs sind zum Lesen oder Drucken gedacht, nicht zum Datenimport.

## Was kann geteilt werden?

| Export | Inhalt |
| --- | --- |
| Komplettbackup | Alle Teams, Personen, Punktewertungen und Trainings; außerdem Trainingspläne, Übungen, Punktetafel, Taktiktafel, Einstellungen, Startseiten- und Arcade-Daten, sofern vorhanden. |
| Team | Das ausgewählte Team mit Spielern und Trainern sowie ausgewählte zugehörige Personen, Spiele, Trainings, Pläne und Übungen. Weitere globale Daten können unbeabsichtigt enthalten sein; siehe unten. |
| Einzelnes Spiel oder mehrere Spiele | Spielinformationen, Spieler und Trainer, Wertungen und Verlauf, Rotation, Uhr und Spielbericht. Team- und Spieler-IDs werden mitgegeben; vollständige Teamdatensätze werden nicht separat beigefügt. |
| Training | Eine Trainingseinheit mit Teilnahme, Kommentaren, Gästen und eingebetteten Übungen. Team- und Plan-IDs sind enthalten; die Team- und Plan-Datensätze werden nicht separat beigefügt. |
| Trainingsplan | Ein Plan mit eingebetteten Übungskopien. |
| Trainingsübung | Eine Übung, gegebenenfalls mit eingebetteter Taktiktafel. |
| Taktik | Eine gespeicherte Taktik mit ihren Seiten und deren Inhalt. |
| Punktetafel | Ein gespeicherter Punktetafel-Stand. |
| PDF | Statistik, Spielverlauf oder Gesamtbericht für ein oder mehrere Spiele. |

Die Paketdefinitionen für Komplettbackup, Team und Spiele stehen in [app_backup_service.dart](../lib/src/backup/app_backup_service.dart).

## Datenbeziehungen

```mermaid
flowchart TD
    Person[Person] --- Mitglied[Spieler oder Trainer im Team]
    Team --> Mitglied
    Team --> Spiel[Punktewertung oder Spiel]
    Team --> Training
    Spiel --> Aufstellung[Spieler, Trainer, Verlauf und Rotation]
    Training --> Plan[Trainingsplan]
    Training --> Uebung[Übungskopie]
    Plan --> Uebung
    Uebung --> Taktik[Eingebettete Taktiktafel]
```

- Eine Person kann mehreren Teams angehören. Teamspieler und -trainer können über `personId` auf einen zentralen Personendatensatz verweisen. Trikotnummer, Position und Profil werden beim Teammitglied gespeichert.
- Ein Spiel kann über `teamId` einem Team zugeordnet sein. Spielteilnehmer speichern zusätzlich Name und Nummer sowie gegebenenfalls IDs des Herkunftsteams und Teamspielers. Verlauf und weitere Spielinformationen gehören zum Spiel.
- Ein Training kann mehreren Teams und mehreren Trainingsplänen zugeordnet sein. Es enthält Übungen als Kopien sowie Teilnahme, Kommentare und Gästenamen.
- Ein Trainingsplan enthält ebenfalls Übungskopien. Übungen können eine Taktiktafel eingebettet enthalten; separat gespeicherte Taktiken sind ein eigener Datenbereich.
- Beziehungen sind nicht ausschließlich ein Baum: Personen und Trainings können mehrere Teams betreffen. Einzelne gespeicherte Datensätze und eingebettete Kopien müssen daher unterschieden werden.

Siehe [Teams und Personen](../lib/src/teams/teams_page.dart), [Spieldaten](../lib/src/analytics/match_stats_page.dart), [Training](../lib/src/training/training_page.dart) und [Trainingspläne](../lib/src/training/training_plans_page.dart).

## Team-Bundle im Detail

Für den Teamexport wählt die App derzeit:

- Das Team mit seinen Spielern und Trainern.
- Zentrale Personen über die Personen-IDs der Teammitglieder sowie gegebenenfalls Personen, deren Name oder Anzeigename einem Trainingsgast entspricht.
- Spiele, die das Team direkt über `teamId` nennen oder einen Spieler mit passender `sourceTeamId` enthalten.
- Trainings, deren `teamId` oder `teamIds` das Team enthalten. Ein Training mehrerer Teams wird dabei als vollständiger Trainingsdatensatz aufgenommen.
- Zu diesen Trainings referenzierte Trainingspläne sowie über Übungs-IDs gefundene Übungen aus dem Übungsspeicher. Übungen sind außerdem bereits als Kopien in Trainings und Plänen enthalten.

### Achtung: zusätzliche globale Daten

Die Bundle-Erstellung beginnt mit dem vollständigen Backup (`...backup`) und ersetzt anschließend nur bestimmte Bereiche durch die gefilterten Teamdaten. Dadurch können zusätzlich globale Daten der Punktetafel, Taktiktafel, Einstellungen, Startseite und Arcade in der Teamdatei enthalten sein, sofern vorhanden. Das betrifft den Inhalt der exportierten Datei, auch wenn sie als Team-Backup bezeichnet wird.

Der Import über den Team-Importdialog filtert diese globalen Bereiche heraus. Beim direkten Öffnen einer `.vace`-Datei kann dagegen der allgemeine Backup-Importpfad greifen und auch diese globalen Bereiche verarbeiten. Dies sollte vor einer Verwendung des Team-Bundles für Cloud-Sync und insbesondere unter Datenschutzgesichtspunkten bereinigt werden.

## Heutiges Importverhalten

- Der allgemeine Backup-Import führt Datensätze zusammen. Datensätze mit gleicher ID und gleichem Inhalt bleiben unverändert. Bei Unterschieden werden, sofern vergleichbare Zeitstempel vorliegen, neuere importierte Datensätze übernommen; ansonsten wird nachgefragt. Einige herangezogene Zeitstempel sind Ereignis- oder Termindaten und nicht zwingend Änderungszeitpunkte.
- Über den Team-Importdialog werden ein einzelnes Team oder ein Einzelteam-Bundle importiert; ein Komplettbackup wird dort abgewiesen. Das Teilen eines einzelnen Teams bleibt im Teamdetail verfügbar.
- Ein Training oder Trainingsplan wird über den jeweiligen Importdialog als neue lokale Kopie mit neuer ID angelegt. Beim Training bleiben die mitgespeicherten Team- und Plan-IDs erhalten.
- Die vorhandenen IDs sind lokale Werte, nicht zuverlässig geräteübergreifend eindeutige Identitäten. Gleiche IDs auf verschiedenen Geräten können unterschiedliche Datensätze bezeichnen. Die heutigen Importwege sind daher noch keine verlässliche Synchronisierung.
- Das direkte Öffnen einer `.vace`-Datei und der Import über eine Fachseite können unterschiedliche Importpfade und damit unterschiedliches Verhalten verwenden.

## Bisher besprochene Sync-Richtung

Dies sind Diskussionsentscheidungen, keine bereits implementierten Funktionen:

- Zunächst manueller Sync; eine spätere Automatisierung bleibt möglich.
- Ein Client ist pro veröffentlichtem Team zunächst der schreibende Master. Weitere Clients erhalten zunächst nur Lesezugriff.
- Abonnierte Teams sind auf lesenden Geräten schreibgeschützt. Welche zugehörigen Spiele, Trainings und gemeinsam genutzten Datensätze darunterfallen, ist noch festzulegen.
- Ein teambezogenes Paket und ein Server mit getrennten Lese- und Schreibberechtigungen sind eine mögliche Grundlage. Identität, Schlüsselverwaltung, Wiederherstellung des Schreibzugangs und Schutz personenbezogener Daten müssen noch ausgearbeitet werden.
- Eine Strategie für Schreibkonflikte wird später benötigt, falls mehrere Clients Daten bearbeiten dürfen. Auch für die erste Version müssen lokale Überschreibungen und unbeabsichtigtes Offenlegen fremder Daten ausgeschlossen werden.

Offene fachliche Frage: Welche zugehörigen Daten sollen beim Veröffentlichen eines Teams enthalten sein, insbesondere gemeinsame Personen, Trainingspläne und Trainings mehrerer Teams?

## Serverkonzept: erste Grundlage

Die Cloud-Synchronisierung ist noch nicht implementiert. Vorhanden ist der erste Go-Serverkern mit PIN-geschütztem Status-Endpunkt, Argon2id-Konfiguration, IP-Sperre und Linux-`systemd`-Installationsgrundlage. Team- und Daten-Sync-Routen fehlen noch; Betriebsanleitung und Tests stehen unter [server/README.md](../server/README.md).

### Vorgaben

- Der Server wird in Go geschrieben und kann als dauerhafter Dienst betrieben werden.
- Er stellt eine REST-API über HTTP bereit. Der interne Listen-Port ist konfigurierbar; Standard ist `8443`.
- Ein Installationsskript richtet den Server und seinen Dienst ein. Die Serverkonfiguration erfolgt über eine JSON-Datei.
- Der Go-Dienst verwaltet selbst keine TLS-Zertifikate. HTTPS und Zertifikate gehören zum verpflichtenden Reverse Proxy.
- Zielsystem für Installation und Dienstbetrieb ist zunächst ausschließlich Linux mit `systemd`.
- Der Server darf aus dem Internet nur über den Reverse Proxy erreichbar sein; empfohlen wird zusätzlich eine Firewall.
- In der ersten Version laufen Reverse Proxy und Go-Dienst auf demselben Host. Der Go-Dienst ist nur lokal erreichbar; der Reverse Proxy terminiert TLS und leitet Anfragen per HTTP an den Go-Dienst weiter. Remote-Proxies werden vorerst nicht unterstützt.
- Jede Anfrage an die Server-API benötigt die Server-PIN. Anfragen ohne gültige PIN werden abgewiesen.
- Die Server-PIN schützt ausschließlich den Zugang zum Server. Teambezogener Zugriff wird zusätzlich über Team-PINs geregelt.

### PIN und Konfiguration

- Der Administrator setzt die Server-PIN selbst in der JSON-Konfiguration.
- Beim Start erkennt der Dienst Klartext und ein unterstütztes Hash-Format. Einen Klartextwert hasht er und ersetzt ihn in der Konfiguration; danach enthält sie nur noch den Hash.
- Die Hash-Erkennung verwendet ein eindeutiges, versioniertes PHC-Format, damit Klartext nicht versehentlich als Hash gilt. Empfehlung für Argon2id: `m=19456 KiB`, `t=2`, `p=1`, 16 Byte kryptografisch zufällige Salt und 32 Byte Ausgabe. Das entspricht einem konservativen OWASP-Basiswert; Laufzeit und Parallelitätslimit sind vor Release auf Zielhardware zu prüfen.
- Für eine PIN-Änderung trägt der Administrator die neue PIN als Klartext in die Konfiguration ein und startet den Dienst neu. Der Dienst ersetzt den Wert erneut durch einen Hash.
- Clients müssen ihre Server-PIN manuell aktualisieren; der Administrator kommuniziert die neue PIN an sie.
- Die globale Server-PIN hat mindestens acht Zeichen und enthält mindestens eine Zahl sowie Groß- und Kleinbuchstaben.
- Für Teamzugriff gibt es zwei Geheimnisse: eine Lese-PIN mit acht Ziffern und eine separate Master-PIN für Schreibrechte mit mindestens zwölf Zeichen aus Buchstaben, Zahlen und Sonderzeichen.
- Der Master erzeugt und verteilt die Team-PINs; Änderungen und Rücksetzungen erfolgen über den Master. Die Server-PIN ist keine Team-Rollen-Autorisierung.
- Geht Master-Gerät oder Master-PIN verloren, gibt es keine Wiederherstellung. Das Team und sein Serverbestand sind dann verloren; diese Konsequenz muss beim Einrichten klar angezeigt werden.
- Nach fünf fehlgeschlagenen PIN-Versuchen wird die Quell-IP für 30 Minuten blockiert. Ein erfolgreicher Versuch setzt den Fehlversuchszähler zurück. Eine Gerätekennung wird in der ersten Version nicht verwendet.

### Servereinrichtung per QR-Code

- Ein dauerhaft gültiger QR-Code soll die Verbindungsdaten für die Client-Einrichtung enthalten: öffentliche HTTPS-Adresse des Reverse Proxys, Server-PIN und gegebenenfalls den Fingerprint des Proxy-Zertifikats, falls der Client die Prüfung eines ungültigen Zertifikats ausdrücklich übergehen soll.
- Der QR-Code enthält damit ein dauerhaft gültiges Zugangsmittel und ist wie ein Geheimnis zu behandeln: nur auf ausdrückliche Aktion anzeigen und weder protokollieren noch automatisch als Bild speichern. Bei einer Server-PIN-Änderung muss ein neuer QR-Code erstellt und verteilt werden. Team-PINs bleiben davon getrennt.

### Ergänzungen für einen sicheren Betrieb

- **Zertifikatsvertrauen:** Der Client prüft das Zertifikat des HTTPS-Reverse-Proxys. Standardmäßig muss dessen Zertifikatskette vollständig gültig sein und zum Servernamen passen. Ein Client-Schalter darf das Vertrauen in ein ungültiges oder selbstsigniertes Proxy-Zertifikat ausdrücklich erlauben. Das ist eine bewusste Sicherheitsabsenkung und sollte pro Server gelten.
- **Zertifikatswechsel:** Bei einer bewusst unsicheren Verbindung merkt sich der Client den Fingerprint des Reverse-Proxy-Zertifikats. Ändert sich dieser, muss der Anwender den neuen Fingerprint bestätigen. Bei einer gültigen Zertifikatskette gelten die normalen Prüfregeln.
- **PIN-Schutz:** Die PIN wird ausschließlich über HTTPS im `Authorization: Bearer`-Header übertragen, niemals als URL-Parameter, und nie in Logs oder Fehlermeldungen ausgegeben. Der Reverse Proxy muss den Header unverändert weiterleiten und aus seinen Logs ausschließen. Die JSON-Konfiguration enthält nach dem Einrichten nur den Hash und braucht restriktive Dateirechte.
- **Rate-Limits:** Nach fünf fehlgeschlagenen Versuchen wird die Quell-IP für 30 Minuten blockiert; nach erfolgreicher Authentifizierung wird der Zähler zurückgesetzt. Hinter dem Reverse Proxy wird ausschließlich die vom vertrauenswürdigen lokalen Proxy übermittelte Client-IP ausgewertet. Timeouts und Größenbegrenzungen für Anfragen gehören ebenfalls zum Schutz des Dienstes.
- **Berechtigungen:** Die Server-PIN ist nur die erste Zugangsschranke. Team-PINs und Lese-/Schreibrollen werden unabhängig davon geprüft.
- **Reverse Proxy:** Der Proxy terminiert HTTPS und leitet per HTTP an den Go-Dienst auf demselben Host weiter. Der sichere Standard ist ein Listener auf `127.0.0.1:8443`. Er überschreibt eingehendes `X-Real-IP` mit der tatsächlichen Quell-IP (zum Beispiel `$remote_addr` bei Nginx); der Go-Dienst akzeptiert diesen Header ausschließlich von Loopback-Verbindungen. Vom Client gelieferte Werte dürfen nicht übernommen werden.
- **Dienst und Dateien:** Das Installationsskript soll Datenverzeichnis, Dienstbenutzer, Dateirechte und Updates klar definieren und sicher handhaben. Der `systemd`-Dienst sollte mit einem eigenen unprivilegierten Benutzer laufen. Bind-Adresse, Datenverzeichnis, PIN-Hash, Rate-Limits und vertrauenswürdige Proxy-Adressen sind mögliche JSON-Konfigurationseinstellungen.
- **Installation und Updates:** Das Skript muss vorhandene Konfiguration und Daten erkennen und sie nur nach ausdrücklicher Bestätigung überschreiben. Vor jedem Update wird eine Sicherung erstellt; es bleibt nur die letzte Sicherung erhalten. Die bisherige Sicherung wird erst gelöscht, wenn eine neue erfolgreich erstellt wurde. Ein separates Wiederherstellungsskript spielt die letzte Sicherung zurück. TLS-Zertifikate und Schlüssel liegen beim Reverse Proxy und werden vom Go-Dienst-Installer nicht erzeugt, ersetzt oder gelöscht.
- **Betrieb und Datenschutz:** Logs dürfen weder PINs noch Zugangsdaten oder Inhalte von Anfragen enthalten. Datensicherung, Wiederherstellung, Ablauf und Erneuerung des Reverse-Proxy-Zertifikats sowie ein Verfahren zur PIN-Änderung müssen dokumentiert werden. HTTPS schützt den Transport, verschlüsselt gespeicherte Daten aber nicht automatisch.
- **API und Grenzen:** Eine versionierte API sowie eindeutige HTTP-Fehlerantworten erleichtern spätere Änderungen. Welche Endpunkte und Daten gespeichert werden, bleibt vorerst offen; auch Diagnose-Endpunkte müssen zur gewählten Authentifizierungsregel passen.

### Festgelegte Protokollempfehlungen

- **Client-IP:** Der Reverse Proxy überschreibt `X-Real-IP` anhand der TCP-Quell-IP. Der Go-Dienst akzeptiert den Wert nur von Loopback-Verbindungen. Vom Client eingesandte Forwarding-Header werden nicht vertraut.
- **PIN-Transport:** `Authorization: Bearer` über HTTPS; niemals URL-Parameter. Der Reverse Proxy leitet den Header unverändert weiter und redaktiert ihn aus seinen Logs.
- **PIN-Hash:** Argon2id im versionierten PHC-Format mit individueller 16-Byte-Salt, 32-Byte-Ausgabe und `m=19456 KiB, t=2, p=1`. Laufzeit und maximale parallele Verifikationen vor Release auf Zielhardware messen.