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