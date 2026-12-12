# Teilen und Datenbeziehungen

Stand: 11. Dezember 2026. Diese Notiz beschreibt den vorhandenen Stand und die abgestimmte Ausbaureihenfolge für Teilen und Cloud-Synchronisierung. Stufe 1 ist als erste manuelle Teamveröffentlichung mit getrennten Leseabonnements umgesetzt; Stufen 2 bis 4 bleiben Zielbild. Es gibt noch keine automatische oder mehrseitige Synchronisierung.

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
- Ein Training kann ehreren Teams und mehreren Trainingsplänen zugeordnet sein. Es enthält Übungen als Kopien sowie Teilnahme, Kommentare und Gästenamen.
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

## Abgestimmte Ausbaustufen

Die folgende Reihenfolge wurde am 11. Dezember 2026 festgelegt. Die erste Umsetzung beschränkt sich auf Stufe 1; spätere Stufen sind bei Identitäten und Berechtigungen vorzubereiten, aber noch nicht vollständig zu implementieren.

| Stufe | Ziel | Schreibzugriff | Lesezugriff |
| --- | --- | --- | --- |
| 1 | Ein Trainer erfasst und veröffentlicht Daten; andere abonnieren sie lesend. | Ein verantwortlicher Trainer über zunächst ein schreibendes Gerät. | Abonnenten sehen den freigegebenen Teamstand. |
| 2 | Alle berechtigten Trainer können Daten erfassen. | Mehrere Trainer für die jeweils freigegebenen Teams und Datenbereiche. | Bestehende lesende Abonnements bleiben möglich. |
| 3 | Spieler melden ihre Trainingsteilnahme. | Spieler für ihre eigene Teilnahmemeldung; Trainer weiterhin gemäß ihrer Berechtigung. | Die Sichtbarkeit der Meldungen wird vor Umsetzung festgelegt. |
| 4 | Persönliche Spielerakten mit Trainerfeedback und eigenen Statistiken. | Berechtigte Trainer geben dem jeweiligen Spieler Rückmeldung. | Spieler sehen ihre eigene freigegebene Akte einschließlich Feedback und Statistiken. |

### Stufe 1: Ein Trainer und lesende Abonnements

Festgelegt am 11. Dezember 2026: Empfänger sind zunächst weitere Trainer. Der Umfang entspricht dem teambezogenen Teilen einschließlich Kader, Spielen und Statistiken, Trainings, zugehörigen Plänen und Übungen; keine globalen App-Daten. Der Server darf die Inhalte lesen, Ende-zu-Ende-Verschlüsselung ist für Stufe 1 nicht vorgesehen.

- Ein Trainer erfasst die Daten und veröffentlicht den freigegebenen Stand eines Teams. In der ersten technischen Umsetzung ist dafür zunächst ein Client der schreibende Master.
- Andere Nutzer abonnieren das Team lesend. Abonnierte Inhalte sind auf diesen Geräten schreibgeschützt und dürfen nicht als Änderungen zurückgeschrieben werden.
- Zunächst erfolgen Veröffentlichung und Abruf manuell; eine spätere Automatisierung bleibt möglich.
- Das Weitergeben einer unabhängigen `.vace`-Kopie bleibt ein anderer Vorgang als ein Abonnement: Eine Kopie erhält nicht automatisch spätere Veröffentlichungen.
- Das Leseabonnement enthält den ausdrücklich freigegebenen Teamstand einschließlich darin enthaltener personenbezogener Angaben, Teilnahme und Kommentare. Die App fragt vor dem Veröffentlichen nach der Bestätigung; die Berechtigung der Empfänger muss der Trainer sicherstellen.
- Gemeinsame Personen und Trainings mehrerer Teams dürfen keine unbeabsichtigten Daten anderer Teams offenlegen. Globale Einstellungen, Startseiten- oder Arcade-Daten gehören nicht in eine Teamveröffentlichung.
- Die bisherigen lokalen IDs dürfen weder fremde lokale Datensätze überschreiben noch gleichnamige Personen auf verschiedenen Geräten automatisch gleichsetzen.

### Stufe 2: Mehrere schreibende Trainer

- Alle für ein Team berechtigten Trainer sollen Daten erfassen und bearbeiten können. Schreibrechte werden nicht pauschal jedem Abonnenten eingeräumt.
- Das Ein-Schreiber-Modell aus Stufe 1 wird um mehrere berechtigte Schreiber erweitert. Traineridentitäten müssen von Geräteidentitäten unterschieden werden.
- Vor dieser Umsetzung sind Regeln für konkurrierende Änderungen, Offline-Bearbeitung, Löschungen und veraltete Datenstände festzulegen. Änderungen dürfen nicht unbemerkt durch den Stand eines anderen Trainers verloren gehen.
- Einladung, Entzug von Schreibrechten, Zuständigkeit für ein Team und Wechsel des verantwortlichen Trainers sind noch auszuarbeiten.

### Stufe 3: Trainingsteilnahme durch Spieler

- Ein Spieler kann seine eigene Trainingsteilnahme melden. Dies verleiht ihm keine allgemeinen Schreibrechte auf Team-, Trainings- oder fremde Spielerdaten.
- Dafür braucht es eine verlässliche Zuordnung zwischen einem individuellen Zugang und dem zugehörigen Spieler beziehungsweise der Person.
- Noch offen sind die möglichen Meldestatus, Änderungsfristen, die Sichtbarkeit für andere Spieler und das Verhältnis zwischen Spielermeldung und vom Trainer erfasster tatsächlicher Anwesenheit.
- Ob und wie Eltern oder andere Vertretungen für einen Spieler melden dürfen, wird gesondert entschieden.

### Stufe 4: Persönliche Spielerakten

- Trainer können einem Spieler persönliche Rückmeldungen in seiner Akte geben. Der Spieler kann die für ihn freigegebenen Rückmeldungen und seine eigenen Statistiken einsehen.
- Spielerakten bilden einen eigenen geschützten Datenbereich. Ein allgemeines Team-Leseabonnement darf keinen Zugriff auf die Akten anderer Spieler vermitteln.
- Welche Trainer eine Akte sehen und bearbeiten dürfen, insbesondere bei mehreren Teams oder einem Teamwechsel, ist vor Umsetzung festzulegen.
- Ebenfalls offen sind die Trennung von internen Trainernotizen und sichtbarem Feedback, Aufbewahrung und Löschung sowie gegebenenfalls Einwilligungs- und Vertretungsregeln bei Minderjährigen.
- Die Zuordnung von Statistiken zu einer Person muss auch bei mehreren Teams zuverlässig sein, ohne dadurch Daten anderer Spieler zugänglich zu machen.

### Umsetzungsstand und Grenzen von Stufe 1

- Ein vollständiger Teamstand wird mit Formatversion 1 und monotoner Serverrevision übertragen. Ein separater `cloud_teams`-Store trennt Cloud-IDs und zugehörige lokale Daten; abonnierte Inhalte werden nicht in die lokalen Fach-Stores importiert.
- Abonnierte Teams werden gemeinsam mit den eigenen Teams in der normalen Teamliste angezeigt, jedoch mit Abonnement-Kennzeichnung und Schloss. Sie öffnen die schreibgeschützte Ansicht. Änderungen des Cloud-Caches aktualisieren die Liste, ohne lokale Team-IDs oder Personen zu überschreiben.
- Lese-PIN und zufälliger Schreibschlüssel liegen im Keyring, serverseitig nur als Argon2id-Hashes. Team-ID und Zugänge werden vor der ersten Übertragung gesichert; Wiederholungen einer unterbrochenen Anlage erzeugen kein neues Team.
- Manuelles Veröffentlichen, Abonnieren, Abrufen, Beenden einer Veröffentlichung und Entfernen eines Abonnements sind erreichbar über Teams und Cloud-Einstellungen. Der Server prüft Schreibrechte und Revisionen; ein Lesezugang kann nicht ändern oder löschen.
- Ein Schreibzugang kann ausdrücklich angezeigt, gesichert und auf einem anderen Gerät wiederhergestellt werden. Er ist nicht Teil des normalen Komplettbackups. Ohne ursprünglichen Keyring oder gesicherten Zugang ist kein administrativer Wiederherstellungsweg implementiert. Nach einem Gerätewechsel muss vor dem Veröffentlichen ein passendes lokales Team bewusst zugeordnet werden.
- Gemeinsame Mehrteam-Trainings und nicht eindeutig zugeordnete Spiele werden zunächst vor dem Upload abgewiesen. Eine sichere teambezogene Projektion dieser Inhalte ist noch offen; sie werden nicht still ausgelassen oder ungefiltert veröffentlicht.
- Die gesonderte Leseansicht zeigt die enthaltenen Daten sowie Satzstände und einfache Spieler-Punkt-/Fehlerzahlen. Die vollständigen interaktiven lokalen Analyseansichten und Taktikeditoren werden nicht eingebettet.
- Der gemeinsam genutzte Lesezugang ist noch nicht pro Empfänger widerrufbar. Zum Entziehen des Zugangs kann die Veröffentlichung beendet und neu angelegt werden; bereits heruntergeladene Kopien bleiben möglicherweise erhalten.
- Das Lesezugangsfenster zeigt Team-ID, Lese-PIN und einen QR-Code im bestehenden versionierten Zugangsformat einschließlich Serveradresse. Schreibschlüssel und Server-PIN werden nicht in diesem QR-Code geteilt. Verknüpfen erlaubt optional einen Kamera-Scan unter Android oder lokalen Bildimport unter Linux und Windows. Der Code füllt nur die Eingabefelder; Serverprüfung und ausdrückliche Bestätigung bleiben erforderlich. Die Servereinrichtung per QR-Code, automatische Serveraktualisierung und Stufen 2 bis 4 sind noch nicht implementiert.
- Der Cloud-Bereich ist direkt aus dem Hauptfenster erreichbar. Geteilte Teamkacheln bieten einen direkten Lesezugriffsbutton sowie für den veröffentlichenden Trainer einen separaten Schreibzugriffsbutton.
- Der Lesezugriff verwendet ein Brillen-Icon. Das Schreibzugriffsfenster zeigt Team-ID, Schreibschlüssel und einen eigenen, vertraulichen QR-Code mit Schreibberechtigung. Dieser ist von der reinen Leseeinladung getrennt und wird vom normalen Verknüpfen-Dialog nicht als Lesezugang angenommen.

## Technische Richtung und offene Entscheidungen

Die folgenden Punkte sind Empfehlungen beziehungsweise noch auszuarbeitende Entscheidungen. Sie sind durch die Ausbaureihenfolge nicht automatisch als konkrete Implementierung beschlossen:

### Zielbild vom 11. Dezember: Cloud-Daten wie lokale Daten nutzen

Abonnierte Teamdaten werden als lokale Projektion in die normalen Teams, Personen, Spiele, Trainings, Pläne und Übungen übernommen. Die Zuordnung nutzt stabile Quellkennungen und lokale Remapping-IDs. Nicht globale Einstellungen oder Daten anderer Teams werden nicht übernommen. Bei ausschließlich lesendem Cloud-Zugang schützt der gemeinsame `cloud_projections`-Store die projizierten lokalen IDs in Fachrepositories gegen Bearbeiten und Löschen. Eine spätere mehrschreibende Freigabe benötigt weiterhin serverseitige Rollen und eine zentrale Berechtigung; das Ausblenden eines Buttons ersetzt keine Rechteprüfung.

**Umsetzungsstand:** Team, Personen, Spiele, Trainings, Pläne und Übungen werden beim Abonnieren und Aktualisieren projiziert und beim Entfernen bereinigt. Die separate Cloud-Leseansicht bleibt für Metadaten und Zugänge verfügbar. Die bestehende Gesamtimport-Funktion bleibt eine eigenständige Aktion und darf nicht als automatisches Cloud-Merge-Verfahren verwendet werden.

#### Lokale und globale Personenidentität

- Lokale Personen- und Teammitglied-IDs bleiben Zahlen. Sie bleiben auf dem jeweiligen Gerät gültig und werden nicht durch Buchstaben ersetzt; vorhandene Daten und alte `.vace`-Dateien bleiben lesbar.
- Eine serverseitig registrierte Person erhält zusätzlich eine buchstabenbasierte Kennung pro Serverinstanz: `A=1`, `B=2`, `C=3`, … `Z=26`, `AA=27`, `AB=28`, `AC=29`, … `AZ=52`, `BA=53`. Die Angabe `C=4` war mit dem übrigen Beispiel nicht vereinbar und wird hier als `C=3` interpretiert.
- Die Buchstabenkennung ist eine Identifikation, **kein Geheimnis und kein Zugriffsrecht**. `A` auf zwei unabhängig betriebenen Servern darf nicht dieselbe Person bedeuten. Dazu benötigt jede Serverinstanz eine dauerhafte, zufällige Kennung; die globale Referenz besteht aus Serverinstanzkennung und Buchstabenkennung. Ein vollständiges Serverbackup muss beides einschließlich des Vergabezählers sichern; ein gezieltes Klonen als neuer unabhängiger Server braucht eine eigene Identität.
- Personen ohne Cloud-Bezug bekommen keine globale Kennung. Beim Veröffentlichen müssen Spieler einer Mannschaft serverseitig eindeutig zugeordnet oder neu registriert werden. Dieselbe bereits verknüpfte Person in mehreren Teams soll dieselbe globale Referenz behalten; Teammitglied-IDs und Teamrollen bleiben getrennt. Ob Trainer dieselbe Personenregistrierung nutzen, muss vor deren Einbindung festgelegt werden.
- Gleiche Namen oder Geburtsdaten beweisen keine Identität und dürfen nicht automatisch zu einer Zusammenführung führen. **Entscheidung für den ersten Vereins-Test:** Spieler und Trainer dürfen bei bestehendem Serverzugang anhand einer bekannten globalen Kennung lokal zugeordnet werden. Die App prüft die Kennung und fragt vor dem Speichern ausdrücklich nach Bestätigung. Es gibt keine öffentliche Personenliste; die Kennungsprüfung liefert keine personenbezogenen Daten. Die leicht erratbare Buchstabenkennung ist kein Geheimnis. Individuelle Freigaben oder Bestätigungen durch die betroffene Person gehören zu einer späteren Stufe mit weiteren Schreibberechtigungen.
- Die Vergabe muss bei parallelen Veröffentlichungen und nach Abstürzen eindeutig und dauerhaft sein. Wiederholte Anfragen nach Netzwerkfehlern dürfen keine zusätzlichen Personen anlegen. Eine einmal vergebene Kennung darf auch nach Löschung nicht erneut für eine andere Person verwendet werden.
- **Offene Grenze bei Backup-Rücksetzung:** Ein älteres Serverbackup kann den Vergabezähler und seine Einträge zurücksetzen, obwohl Clients bereits neuere Kennungen erhalten haben. Die bisherigen Restore-Skripte verhindern die daraus entstehende Wiedervergabe nicht. Vor produktivem Einsatz muss eine Wiederherstellungsstrategie festgelegt und implementiert werden, die dies verhindert; bis dahin kein älteres Backup zur Fortsetzung der Registrierung verwenden, ohne die seitdem vergebenen IDs abzugleichen.

#### Einordnung, Aktualisierung und Rechte

- Für jede importierte Entität muss die App Herkunft, Serveridentität, globale Identität oder eine andere stabile Quellkennung, lokale Zahlen-ID, Revision und Berechtigung verlässlich zuordnen. Das gilt neben Personen auch für Teams, Spiele, Trainings, Pläne, Übungen und deren Beziehungen. Die Personenkennung allein löst die ID-Kollisionen der anderen Datenbereiche nicht.
- Cloud-Daten erhalten lokale Zuordnungen transaktional. Ein erneuter Abruf aktualisiert zugehörige Datensätze anhand der stabilen Quellidentität, erzeugt keine Duplikate und überschreibt keine fremden lokalen oder anderswo freigegebenen Datensätze. Bei unbekannter oder mehrdeutiger Zuordnung muss angehalten und der Konflikt geklärt werden.
- Eine Person kann lokal und in mehreren Teams verwendet werden. **Entscheidung:** Eine bereits lokal bearbeitbare Person und dieselbe Person aus einem Lese-Abonnement bleiben zunächst getrennte Einträge mit ausdrücklicher Verknüpfung. Die lokale Person bleibt bearbeitbar, die Cloud-Kopie geschützt; keine automatische Zusammenführung oder Überschreibung. Eine lokale Bearbeitung darf keine schreibgeschützten Cloud-Daten verändern.
- Freigabeentzug, entfernte Mitglieder und Löschungen brauchen eine explizite Regel für lokale Kopien und gemeinsame Beziehungen. Offline verfügbare Daten und bereits exportierte Kopien können nicht verlässlich zurückgerufen werden. Änderungen und Löschungen sind transaktional und ohne verwaiste Referenzen anzuwenden.
- Schreibschutz ist zentral in den jeweiligen Repositories beziehungsweise Transaktionen durchzusetzen, einschließlich direkter Bearbeitung, Löschen, Mehrfachaktionen, Import und Wiederherstellung. Unbekannte oder veraltete Berechtigungen müssen schreibgeschützt behandelt werden. Der Server prüft Schreibrechte unabhängig davon weiterhin selbst.
- Für existierende Cloud-Abonnements und alte lokale Daten ist eine rückwärtskompatible Migration erforderlich. Sie darf weder die bisherigen Cloud-Zugänge verlieren noch vorhandene lokale Daten anhand kollidierender IDs automatisch überschreiben. Backup, Wiederherstellung und Abbruch bei unvollständiger Migration sind vor Umstellung zu testen.

#### Bereits begonnene Grundlage

- Der Server enthält eine getestete, dauerhafte Registrierung mit zufälliger Serverinstanzkennung und der angegebenen Buchstabenfolge. Beim Veröffentlichen werden verknüpfte lokale Spieler und Trainer registriert beziehungsweise ihre bestehenden Kennungen auf dem eingestellten Server geprüft. Eine Registrierung ist mit einem kryptografisch zufälligen 32-Byte-Token wiederholbar; der Server speichert davon nur den Hash, der Client das Token im sicheren Gerätespeicher. Eine zufällige lokale Registrierungskennung verhindert Verwechslungen bei Wiederverwendung einer lokalen Zahlen-ID. Vergabe und Speichern sind innerhalb eines Serverprozesses serialisiert und atomar; Neustart, parallele Vergabe und beschädigter Speicher sind getestet. Die Dateispeicherung setzt einen einzelnen Serverprozess pro Datenverzeichnis voraus.
- `LocalPerson` kann optional eine globale Referenz aus `serverId` und `value` speichern; alte Personen ohne Referenz bleiben unverändert. Die Referenz wird beim Kopieren, Speichern und im Gesamtbackup beibehalten; ungültige Referenzen werden abgewiesen. In der Personenliste sind lokale und globale Kennungen unterscheidbar, in den Details steht zusätzlich die vollständige Serverinstanzkennung. Eine bekannte globale ID lässt sich dort für Spieler oder Trainer prüfen und nach Bestätigung lokal zuordnen.
- Projektion und lesender Schutz sind für die normalen Fachbereiche implementiert. Gesperrte Einträge sind optisch grau beziehungsweise mit Schloss gekennzeichnet. Team-, Personen-, Spiel-, Trainings-, Plan- und Übungsänderungen werden zentral abgefangen. Teilen und unabhängiges Kopieren bleiben möglich, weil sie eine neue lokale Kopie erzeugen. Noch offen bleiben revisionssichere Feldzusammenführung, eine umfassende Schutzabdeckung in allen direkten UI-Speicherwegen, Konfliktauflösung, Berechtigungsentzug und Offline-Betrieb mit mehrschreibenden Trainern. Die globale Personen-ID aktiviert ohne Quell-Mapping keine automatische Zusammenführung lokaler und Cloud-Datensätze.

- **Getrennte Datenbestände:** Abonnierte Teamstände getrennt von lokal selbst verwalteten Datensätzen speichern. Eine bewusst gewünschte Übernahme als bearbeitbare Kopie wäre eine eigene Aktion.
- **Identitäten:** Geräteübergreifend eindeutige Team- und Datenidentitäten sowie eine explizite Zuordnung zu lokalen Datensätzen vorsehen. Persönliche Zugänge werden spätestens mit Stufe 3 benötigt; mehrere Trainer müssen bereits in Stufe 2 getrennt autorisierbar sein.
- **Übertragung in Stufe 1:** Als einfache Grundlage vollständige, ausdrücklich gefilterte Teamstände mit Schema-Version und Veröffentlichungsrevision prüfen. Noch kein ungeprüftes Hochladen des heutigen Team-Bundles und keine mehrseitige Datensatz-Synchronisierung.
- **Berechtigungen:** Serverzugang, Team-Lesezugang, Trainer-Schreibzugang und später persönliche Spielerrechte getrennt behandeln und serverseitig durchsetzen. Eine ausgeblendete Schaltfläche im Client ist keine Zugriffskontrolle.
- **Schutzumfang:** Vor Umsetzung festlegen, welche Inhalte auf dem Server gespeichert werden, wer sie entschlüsseln beziehungsweise lesen kann und ob zusätzlich zur Transportverschlüsselung eine Ende-zu-Ende-Verschlüsselung erforderlich ist.
- **Wiederherstellung:** Verlust von Gerät oder Schreibzugang, Gerätewechsel und Übergabe an einen anderen Trainer ausdrücklich regeln. Ein separat sicherbarer Wiederherstellungsschlüssel ist ein Vorschlag, noch keine beschlossene Lösung.
- **Löschungen und Abonnementende:** Festlegen, wie gelöschte oder nicht mehr freigegebene Daten beim nächsten Abruf behandelt werden und was nach Ende eines Abonnements offline erhalten bleiben darf. Bereits heruntergeladene Daten lassen sich nicht zuverlässig aus fremden Kopien zurückrufen.

Die nächste fachliche Entscheidung für Stufe 1 ist der konkrete Veröffentlichungsumfang: Kader, Spiele und Statistiken, Trainings, Trainingspläne und Übungen sowie der Umgang mit gemeinsamen Personen und Trainings mehrerer Teams. Danach folgen Paketformat und Berechtigungsablauf.

## Serverkonzept: erste Grundlage

Vorhanden sind der Go-Serverkern mit PIN-geschütztem Status-Endpunkt, Argon2id-Konfiguration, IP-Sperre und Linux-`systemd`-Installationsgrundlage sowie persistente Teamveröffentlichungsrouten mit Lese-/Schreibtrennung und Revisionsprüfung. Betriebsanleitung und Tests stehen unter [server/README.md](../server/README.md).

### Vorgaben

- Der Server wird in Go geschrieben und kann als dauerhafter Dienst betrieben werden.
- Er stellt eine REST-API über HTTP bereit. Der interne Listen-Port ist konfigurierbar; Standard ist `8443`.
- Ein Installationsskript richtet den Server und seinen Dienst ein. Die Serverkonfiguration erfolgt über eine JSON-Datei.
- Der Go-Dienst verwaltet selbst keine TLS-Zertifikate. HTTPS und Zertifikate gehören zum verpflichtenden Reverse Proxy.
- Zielsystem für Installation und Dienstbetrieb ist zunächst ausschließlich Linux mit `systemd`.
- Der Server darf aus dem Internet nur über den Reverse Proxy erreichbar sein; empfohlen wird zusätzlich eine Firewall.
- In der ersten Version laufen Reverse Proxy und Go-Dienst auf demselben Host. Der Go-Dienst ist nur lokal erreichbar; der Reverse Proxy terminiert TLS und leitet Anfragen per HTTP an den Go-Dienst weiter. Remote-Proxies werden vorerst nicht unterstützt.
- Jede Anfrage an die Server-API benötigt die Server-PIN. Anfragen ohne gültige PIN werden abgewiesen.
- Die Server-PIN schützt ausschließlich den Zugang zum Server. Teambezogener Zugriff ist separat zu autorisieren; Team-PINs sind der bisherige Ansatz für Stufe 1, keine ausreichende Grundlage für persönliche Spielerrechte in Stufe 3 und 4.

### PIN und Konfiguration

- Der Administrator setzt die Server-PIN selbst in der JSON-Konfiguration.
- Beim Start erkennt der Dienst Klartext und ein unterstütztes Hash-Format. Einen Klartextwert hasht er und ersetzt ihn in der Konfiguration; danach enthält sie nur noch den Hash.
- Die Hash-Erkennung verwendet ein eindeutiges, versioniertes PHC-Format, damit Klartext nicht versehentlich als Hash gilt. Empfehlung für Argon2id: `m=19456 KiB`, `t=2`, `p=1`, 16 Byte kryptografisch zufällige Salt und 32 Byte Ausgabe. Das entspricht einem konservativen OWASP-Basiswert; Laufzeit und Parallelitätslimit sind vor Release auf Zielhardware zu prüfen.
- Für eine PIN-Änderung trägt der Administrator die neue PIN als Klartext in die Konfiguration ein und startet den Dienst neu. Der Dienst ersetzt den Wert erneut durch einen Hash.
- Clients müssen ihre Server-PIN manuell aktualisieren; der Administrator kommuniziert die neue PIN an sie.
- Die globale Server-PIN hat mindestens acht Zeichen und enthält mindestens eine Zahl sowie Groß- und Kleinbuchstaben.
- Der bisherige Entwurf für Stufe 1 sieht zwei Team-Geheimnisse vor: eine Lese-PIN mit acht Ziffern und eine separate Master-PIN für Schreibrechte mit mindestens zwölf Zeichen aus Buchstaben, Zahlen und Sonderzeichen. Dieses Modell einschließlich der Stärke der Lese-PIN ist vor Umsetzung zu prüfen; es ersetzt keine individuellen Zugänge für spätere Stufen.
- Der Master erzeugt und verteilt die Team-PINs; Änderungen und Rücksetzungen erfolgen über den Master. Die Server-PIN ist keine Team-Rollen-Autorisierung.
- Die frühere Annahme eines unwiederbringlichen Verlusts bei verlorenem Master-Gerät oder verlorener Master-PIN ist nicht als endgültige Vorgabe festgelegt. Wiederherstellung, Zugangssicherung und Trainerwechsel bleiben vor Umsetzung von Stufe 1 zu entscheiden; der Verlust eines Zugangsmittels bedeutet nicht automatisch, dass der Serverbestand gelöscht ist.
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