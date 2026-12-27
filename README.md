# VolleyAce

Volleyball Assistenz-App für Trainer, Spieler und Schiedsrichter.

- Punktetafel - Verlauf und Auswertungen, inkl. Stop-Uhr, Auszeiten
- Taktiktafel - Mehrere Seiten, speichern/teilen
- Teams - Spieler und Trainer verwalten, Teamstatistiken einsehen
- Training - Trainings durchführen, Teilnahme erfassen, Statistiken einsehen und Bewertungen erfassen
  - Trainingspläne - Trainingsabläufe mit Übungen zusammenstellen
  - Trainingsübungen - Einzelne Übungen verwalten und konfigurieren
- Punktewertung - Bewerten wie Punkte erzielt oder verloren werden

![Vorstellungsgrafik](.notes/vorstellungsgrafik.png)

## Technologie

- [x] Flutter/Dart
  - [x] Android
  - [ ] Web Applikation (Notizen in simple present)
  - [x] Windows/Linux
- Lokaler Storage: Sembast
  - Datei: `volley_ace.db` auf Desktop/Android
  - IndexedDB im Web
  - Settings-Store: `settings`, Datensatz `app`
- [x] Cloud Sync
- [ ] Anmeldung / Einladung
- [ ] Teams inkl. Berechtigungen
  - [ ] Einladung in ein Team
  - [ ] Mitglieder
  - [ ] Trainer
- Sprachsteuerung für die Punktetafel auf Android: manuell ein- und ausschalten; benötigt Android 12 oder neuer und einen verfügbaren lokalen Spracherkenner. Als Audioeingang kann das Tablet-Mikrofon oder ein automatisch verwendetes Bluetooth-Headset gewählt werden; für Bluetooth ist die Android-Berechtigung erforderlich. Eine Änderung nach der ersten Initialisierung wird nach einem Neustart der App übernommen. Die Erkennung wird nach Pausen neu gestartet; lückenloses Zuhören ist systembedingt nicht garantiert. Der Bestätigungston hängt von den Toneinstellungen des Geräts ab.
  - [x] Befehle „Punkt Rot“ und „Punkt Blau“ ohne freie Punkteingabe
  - [x] Mindestkonfidenz, sofern Android sie liefert; unklare Befehle werden angezeigt und nicht gebucht
  - [x] System-Bestätigungston und Haptik bei gebuchtem Punkt
  - [x] Rückgängig ausschließlich über die Bildschirmbedienung
- [x] Bildschirm aktiv lassen
- [ ] Resposives Design

## Features

- [x] Punktetafel
  - [x] Punktestände importieren
  - Zwei farbige Satzpunkt-Anzeigen (blau/rot)
  - Gewonnene Sätze in der Mitte
  - Nach unten wischen: Punkt vergeben
  - Nach oben wischen: letzten Punkt zurücknehmen
  - Nach links/rechts wischen: Seiten, Farben und Spielstände tauschen
  - Satzgewinn automatisch ab 25 Punkten mit zwei Punkten Vorsprung
  - [x] Uhr / Stop-Uhr
    - [x] Stop-Uhr automatisch starten wenn erster Punkt vergeben wird (damit sie zumindest verzögert startet...)
    - Satzende pausiert die Uhr; die erste Punktbuchung des naechsten Satzes setzt sie fort, sofern sie nicht bereits laeuft. Das gilt auch fuer Fehlerbuchungen zugunsten des Gegners und fuer die Punktewertung. Die gemessene Zeit bleibt erhalten, Satzpausen werden nicht mitgezaehlt.
  - [x] Letzte Punkte pro Satz anzeigen
  - [x] Verlauf pro Satz anzeigen
  - [x] Auszeiten pro Team
        30 Sekunden Timer
        2 Stück pro Satz und Team
  - [x] Rotation / Spielerwechsel (optional)
    - [x] Spielinfos [Eingabe/Erfassung]
      - [x] Team A
        - [x] Team (optional)
        - [x] Spieler/Nummern
      - [x] Team B
        - [x] Team (optional)
        - [x] Spieler/Nummern
      - [x] Aufschlagteam
      - [x] Spielklasse auswählen (U12, U13, U14, U15, U16, U18, U20, Damen, Herren, Mixed, Freizeit)
            Rotation/Position muss je nach Spielklasse unterschiedlich sein!
            U12-U13: 3 Spieler, U14-U15: 4 Spieler, Rest: 6 Spieler
            U12-U15: Rotation nach 2 Aufschlägen und bei Aufschlagwechsel, Rest: Rotation nach Aufschlagwechsel
    - [x] WAS?
      - [x] Startaufstellung (Positionsnummern 1-6) [per D&D auf Spielfeld]
      - [x] Ersatzspieler
      - [x] Spielerwechsel
    - [x] Anzeige in einem Spielfeld auf den jeweiligen Positionen 1-6
          Bei Punktvergabe soll Rotation berücksichtigt werden, manuell soll aber auch eine Rotation ausgelöst werden können (falls ein Team außerhalb der Punkte-Rotation rotieren möchte)
- [x] Taktiktafel
  - [x] Speichern von Taktiken
  - [x] Taktiken importieren
  - [x] Mehrere Seiten pro Taktik
  - [x] Text-Notizen pro Seite
- [x] Spieler / Trainer
  - [x] Eigener Hauptmenüpunkt über Teams mit Personenliste nach ID
  - [x] Freitextfilter nach Person und/oder Mannschaft
  - [x] Spieler und Trainer zentral mit Name und Geburtsdatum pflegen
  - [x] Ursprünglichen Namen und separat gespeicherten Anzeigenamen für Spieler und Trainer verwalten
  - [x] Anzeigenamen standardmäßig aus dem Namen übernehmen und in Teams, Trainings, Spielen und Aufstellungen verwenden
  - [x] Mannschaftsverknüpfungen anzeigen und passenden Team-Bereich direkt öffnen
  - [x] Personen ohne Mannschaft anlegen und einer Mannschaft zuordnen
  - [x] Trikotnummer, Position und Profile bleiben mannschaftsspezifisch
- [x] Team
  - [x] Info
    - [x] Teamname
    - [x] Teamlogo
    - [x] Teamfarben
    - [x] Spielklasse
    - [x] Teamprofil
    - [ ] Teamstatistik
    - [ ] Teambewertung
    - [ ] Achievements
  - [x] Spieler
    - [x] Trikotnummer
    - [x] Position
    - [x] Spielerprofil
    - [ ] Spielerstatistik
    - [x] Spielerstatistik
      - [x] Punktewertung
      - [ ] Trainingsstatistik
    - [ ] Trainingsteilnahme
    - [ ] Trainingsbewertungen
    - [ ] Trainingsstände
    - [ ] Achievements
  - [ ] Spielerbewertung
  - [x] Trainer
    - [x] Name
    - [x] Geburtsdatum / Alter
    - [x] Position
    - [x] Trainerprofil
    - [x] Trainerstatistik
    - [ ] Trainerbewertung
    - [ ] Achievements
  - [ ] Mannschaftskasse
- [x] Punktewertung
      Bewerten wie Punkte gemacht werden um eine Statistik zu Spielern und Teams zu erstellen.
      Es soll eine persistente Liste an Spielen geben, wird ein neues Spiel gestartet sollen die Spielinfos abgefragt werden.
      Wählt man ein Spiel aus, kann man entweder Punktewertung erfassen oder die Statistik einsehen.
  - [x] Spielinfos
        Abfragen beim Spielstart, um die Statistik zu speichern.
    - [x] Spielort
    - [x] Gegnerteam
    - [x] Spieltag / Datum (Heute) / Uhrzeit (Jetzt)
    - [x] Spieltyp (Liga, Turnier, Freundschaftsspiel, Trainingsspiel)
    - [x] Team / Spieler / Trainer
          Im Ersten Schritt pro Wertungsbogen Spieler (Name und Trikotnummer) mit + und - Buttons hinzufügen oder entfernen.
          Im zweiten Schritt Spieler aus dem Team welches vorab angelegt wird ausgewählt werden und die Punktewertung pro Spieler speichern.
    - [x] Spielklasse
  - [x] Punktewertung erfassen
        Bei Zuspiel wird der Spieler auf Position 2 (U13) bzw. 3 (U15) markiert. Bei Aufschlag steht der aktuelle Aufschläger oben. Für „Sonstiges“ beginnt die Wartezeit von sieben Sekunden nach jeder Texteingabe erneut; danach wird der eingegebene Text übernommen.
        Über **Punktestand korrigieren** lässt sich der aktuelle Satzstand ändern. Die Korrektur erscheint im Verlauf und kann rückgängig gemacht werden; Spielerstatistiken und Rotation bleiben unverändert. Ein erreichter Satzsieg beendet den Satz und erfordert für den nächsten Satz eine neue Aufschlagwahl.
    - [x] Punkt / Fehler
          Zwei Buttons Grün und Rot die je für Punkt / Fehler stehen und dann zur Abfrage des Spielers scrollen.
          Spielstand / Uhrzeit / Stopuhr
          - [x] Auszeiten pro Team anzeigen
          - [ ] Spielerwechsel pro Team anzeigen ?
          - [x] Rotation für unsere Spieler anzeigen
    - [x] Wertung
          - Punkte - Auswahl wie ein Punkt erreicht wurde.
            - Aufschlag
              - Ass
              - Netzroller
              - Scharf
              - Gegenfehler
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Angriff
              - Auge / Lücke
              - Angriffsschlag
              - Gegner Annahmefehler
              - Zuspieler-Finte
              - Netzroller
              - Glück
              - Annahme
              - Pritsch
              - Bagger
              - Rettung
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Block
            - Gegnerfehler
              - Aufschlagfehler
              - Annahmefehler
              - Angrifffehler
              - Netzfehler
              - Blockfehler
              - Provoziert
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Sonstiges
              - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
          - Fehler - Auswahl Welcher Fehler gemacht wurde.
            - Aufschlag
              - Ball ins **seitliche** Aus
              - Ball ins **hintere** Aus
              - Ball ins **Netz**
              - Ball **zu Kurz**
              - Übertritt
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Annahme
              - Zugeschaut
              - Absprache
              - Tusch
              - **Untere** Annahme
              - **Obere** Annahme
              - zu langsam
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Angriff
              - Ball ins **seitliche** Aus
              - Ball ins **hintere** Aus
              - Ball ins **Netz**
              - Ball **nicht rüber**
              - Absprache
              - Hinterfeldangriff
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Zuspiel
              - Absprache
              - **Unteres** Zuspiel
              - **Oberes** Zuspiel
              - zu langsam
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Block
            - Netz
              - Berührung
              - Übertritt
              - Sonstiges
                - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
            - Sonstiges
              - Text-Eingabe (Mit Auswahl letzter 10 Eingaben)
      - [x] Auszeit (wichtig für den Verlauf / Impact)
    - [x] Wer
          Spieler als Karte mit Name und Trikotnummer, die man nach oben oder unten scrollen kann, um den Spieler auszuwählen.
    - [x] Verlauf
    - [x] Statistik
      - [x] Spielstand
      - [x] Satzstand
      - [x] Punkte pro Art
      - [x] Fehler pro Art
      - [x] Diagram über Punkte/Fehler im Zeitverlauf
      - [x] Spieler
        - [x] Punkte / Fehler pro Spieler
        - [x] Punkte pro Art
        - [x] Fehler pro Art
        - [x] Diagram über Punkte/Fehler im Zeitverlauf
        - [x] Aufklappbare Details pro Spieler
      - [ ] Export
        - [x] PDF inkl. Grafiken
        - [ ] Format das in Excel importiert werden kann?
    - [x] Spielbericht
- [x] Training
  - [x] Training
    - [x] Mehrere Trainings speichern
    - [x] Trainings teilen
    - [x] Trainings importieren
    - [x] Infos
      - [x] Name
      - [x] Datum / Uhrzeit
      - [x] Ort
      - [x] Dauer
      - [x] Beschreibung
      - [x] Team
    - [x] Trainingsteilnahme (Trainer, Spieler)
      - [x] Teilnahme
        - [x] Manuell Trainer und Spieler hinzufügen
      - [x] Entschuldigt
      - [x] Unentschuldigt
    - [x] Trainingsplan mit Übungen, Sortierung, Abschluss und Überspringen
      - [x] Übungen
        - [x] Typ (Aufwärmen, Technik, Taktik, Spiel, Kraft, Ausdauer, Koordination, Dehnen, Cooldown)
        - [x] Ziel
        - [x] Dauer
        - [x] Beschreibung
    - [ ] Trainingsstatistik
    - [ ] Trainingsbewertung
  - [x] Trainingspläne
    - [x] Trainingsplan erstellen
      - [x] Thema
      - [x] Dauer
      - [x] Beschreibung
      - [x] Übungen aus den Trainingsübungen hinzufügen
      - [x] Übungen sortieren per D&D
    - [x] Import / Teilen von Trainingsplänen
    - [x] Trainingspläne kopieren und löschen
  - [x] Trainingsübungen
    - [x] Einzelne Übungen erstellen und konfigurieren
      - [x] Typ (Aufwärmen, Technik, Taktik, Spiel, Kraft, Ausdauer, Koordination, Dehnen, Cooldown)
      - [x] Ziel
      - [x] Dauer
      - [x] Beschreibung
    - [x] Import / Teilen von Trainingsübungen
    - [x] Trainingsübungen kopieren und löschen
    - [x] Filterung nach Typ, Name
- [ ] Volley-Arcade

## ToDo

- [x] satzende soll automatisch erkannt werden?!
- [x] aufklappbare inapp statistik
- [x] angleich export und inapp statistik
- [x] Punkte als Punktetafel groß machen; Hochformat öffnet eine querformatige Darstellung, erneuter Tip schließt sie wieder.
- [x] Aufstellung zum Zeitpunkt des Eintrags für jeden Verlaufseintrag aufrufbar
- [x] Satzstart und Satzende im Verlauf aufnehmen
- [x] dopplung in traingsteilnahme rausnehmen (trainer und spieler die in mehreren mannschaften sind)
- [x] neue spieler in der mannschaft zum angelegten training hinzufügen und in den kommentar "neu angelegter spieler"
- [x] trainingsteilnahme sortieren nach anzeigenamen
- [x] eigene mannschaft auf punktewertungkarte mit anzeigen
- [x] anzeigen wer aufschlag hat
- [x] anzeigen der wieviele aufschlag es ist!
- [x] bei zeitstart fragen wer aufschlag hat, wenn es nicht bei der startausstellung explizt ausgewählt wurde - heißt bei startaufstellung ist per default kein aufschlag ausgewählt!
- [x] nicht nach startaufstellung beim satz fragen
- [x] bei gegnerfehler muss kein spieler ausgewählt werden!
- [x] auf der mannschaft "punktewertungen "aufrufen -> punnktewertung aufgrufen und filter diese mannschaft setzten!
- [x] wenn wir keinen aufschlag haben, kann aufschlag als punktwertung ausgeblendet werden
- [x] bei fehler "aufschlag" aufschlagsspieler markieren, aktuell wird er nur bei punkt markiert!
- [x] seit dem gegnerfehler kategorisiert werden können, werden gegener fehler in der statistik korrekt erfasst, gegnerfehlerkurve soll alle gegnerfehler anzeigen
- [x] in der statistik den punktewertungsbaum aufklappbar machen
- [x] bei horizontalem Scrollen in der Statistikansicht die punktewertungsbaum stehen lassen und nur die spieler scrollen
- [x] punkte und fehler in eine tabelle, damit man sie zusammen scrollen kann
- [x] gesamt teilen button raus nach hauptscreen
- [x] automatisches update
- [x] einzelspieler statistik auch in app wie bei export
- [x] keine gegnerfehler bei einzelspielerdiagramm
- [x] mannschaft oben vor spieler und unbekannt immer ganz unten
- [x] gegnerfehler auch als tabelle
- [x] bei mehrfacher Auswahl und statistikaufruf werden zuerst Gesamtstatistik und Spielerzusammenfassung aller Spiele angezeigt, danach folgen die Einzelspiele mit eigener Spielerzusammenfassung und Spielerstatistik.
- [x] Import / Export (Teams, Punktewertung, Taktiktafel)
  - [ ] Diff / import-Date vs. Änderungsdatum
- [ ] Diagramm mit Differenzpunkten?
- [ ] Punktetafel mit Trainingsübungen (Spiel) Verknüpfen (Teams/Spielerstatistik über Rotation möglich)
- [ ] Spieler/Trainer Statistik muss über alle Mannschaften hinweg möglich sein und angezeigt werden.
- [ ] html export
- [ ] punktetafel mit soundboard und teams anfeuern oder sprüche drücken!
- [ ] soundboard
- [x] cloud-sync
  - [x] teamid zu kompliziert,vereinfachen oder teamnamen als alias?
  - [ ] auto sync!
  - [x] Halbautomatischer Abgleich: neue Lesestände bestätigen und eigene Veröffentlichungen gesammelt synchronisieren
  - [x] wird eine teamfreigabe aufgehoben sollen das team bei den anderen Clients entfernt werden!
  - [ ] schreibend...
  - [x] Spieler-ID und Global-ID gemeinsam anzeigen, getrennt durch einen Bindestrich
  - [x] Team-ID und Lese-PIN bei einem fehlgeschlagenen Abonnement beibehalten
- [ ] mikrofon auswahl bei punktewertung spracheingabe (wenn z.B. bluetoothbox angeschlossen!)
- [x] zuspieler markieren bei zuspiel themen (bei u13 die postion 2, bei u15 die postion 3)
- [x] aufschläger oben anbieten bei aufschlag buchung
- [x] punkte stand muss auch händisch editiert werden können, wenn schiris fehler gemacht haben (im verlauf vermerlken)
- [x] tippt man ein "sonstiges" ein, darf zeit erst nach der letzten texteingabe loslaufen, sprich tippen setzt zeit immer wieder zurück...
- [x] statistik pro spieler auf dem spieler, pro mannschaft und über alle mannschaften hinweg mit zeitraum/saison filter
- [x] statistik uhrzeit nur bei Einzelpunktwertung sonst einfach kontinuierlicher Verlauf
- [ ] neue Buchungen <- ?
- [x] Kamera unter Linux für QR-Code-Scan nutzbar
- [x] Schreibzugang mit Stift statt Schlüssel anzeigen

## Teams in der Cloud teilen

Stufe 1 unterstützt Teamveröffentlichungen durch einen Trainer und getrennte, schreibgeschützte Abonnements für weitere Trainer. Zuerst unter **Einstellungen → Cloud** Serveradresse und Server-PIN speichern und die Verbindung prüfen. Es werden sowohl eine aktuelle App als auch ein Server mit den Team-Endpunkten benötigt.

Der Eintrag **Cloud** im Hauptfenster öffnet die Veröffentlichungen und Abonnements. Derselbe Bereich ist über das Wolkensymbol unter **Teams**, die Cloud-Einstellungen und das Teamdetail erreichbar. Auf jeder geteilten Teamkachel gibt es **Lesezugriff anzeigen** als Brillen-Icon; nur der veröffentlichende Trainer sieht zusätzlich **Schreibzugriff anzeigen** als Stift-Icon.

1. **Team veröffentlichen:** Lokales Team auswählen und die Freigabe bestätigen. Übertragen werden Kader, zugeordnete Spiele einschließlich Verlauf und Statistiken, Trainings mit Teilnahme und Kommentaren sowie die zugehörigen Pläne, Übungen und eingebetteten Taktiken. Der Serverbetreiber kann die Inhalte lesen; es gibt keine Ende-zu-Ende-Verschlüsselung.
   In der Spieler-/Trainerverwaltung werden lokale und globale Personen-ID zusammen angezeigt, z. B. `2-AB`. Ohne globale ID erscheint nur die lokale Nummer. Für die Zuordnung auf einem anderen Gerät wird der globale Teil nach dem Bindestrich verwendet; er gilt nur für den zugehörigen Server.
2. **Lesezugriff anzeigen:** Das Fenster zeigt Team-ID und achtstellige Lese-PIN einzeln kopierbar sowie einen QR-Code mit Team-ID, Lese-PIN, Serveradresse und Formatversion. Der QR-Code enthält weder Schreibschlüssel noch Server-PIN. Den Zugang vertraulich an die anderen Trainer weitergeben. Diese richten dieselbe Serververbindung ein und wählen **Team abonnieren**. Im Verknüpfen-Dialog ist die manuelle Eingabe oder optional das Einlesen des QR-Codes möglich: unter Android, macOS und Linux per Kamera oder Bilddatei, unter Windows per Bilddatei. Ein Scan füllt nur die Felder; erst **Abonnieren** lädt den Teamstand. Codes für andere Server oder mit Schreibschlüssel werden abgewiesen. Alternativ lässt sich ein gesicherter Zugang über **Team-Zugang wiederherstellen** einlesen.
   Sind unter Linux mehrere Kameras verfügbar, kann im Scanner über **Kamera wechseln** die gewünschte Kamera ausgewählt werden.
   Ein Tipp auf den angezeigten QR-Code öffnet ihn groß auf schwarzem Hintergrund. Erneut tippen oder Zurück wählen, um die Vollbildansicht zu schließen. Je nach Android-Version können Systemleisten sichtbar bleiben. Beim Scannen von einem Bildschirm Spiegelungen vermeiden und gegebenenfalls die Bildschirmhelligkeit erhöhen.
   Schlägt das Abonnieren fehl, bleiben Team-ID und Lese-PIN im Dialog stehen und können korrigiert oder erneut gesendet werden.
3. **Aktualisieren:** Bei laufender App werden Leseabonnements beim Start, beim Zurückkehren zur App und alle 15 Minuten auf neue Revisionen geprüft. Dazu wird der Teamstand vom Server abgerufen; lokal übernommen wird er erst nach Bestätigung. **Später** unterdrückt die automatische Frage für diese Revision bis zum nächsten App-Start oder einer neueren Revision. Über **Aktualisieren** kann weiterhin jederzeit manuell geladen werden. Fehler bei der Prüfung werden angezeigt. Abonnierte Teams erscheinen direkt neben den eigenen Teams in der normalen Teamliste, mit Schloss und Kennzeichnung als Abonnement. Beim Öffnen bleibt die Ansicht schreibgeschützt. Die Liste übernimmt Änderungen und entfernte Abonnements automatisch aus dem lokalen Cache. Die Daten bleiben offline lesbar und werden trotz der gemeinsamen Liste nicht mit eigenen Teams oder Personen zusammengeführt.
4. **Schreibzugang sichern:** Das Fenster zeigt Team-ID und Schreibschlüssel (Master-PIN) einzeln kopierbar sowie einen eigenen QR-Code. Dieser enthält zusätzlich zum Lesezugang den Schreibschlüssel und erlaubt Änderungen und Löschung. Nur vertraulich sichern, niemals als Leseeinladung weitergeben. Der normale Verknüpfen-Dialog akzeptiert ihn absichtlich nicht; Schreibzugänge werden ausdrücklich über **Team-Zugang wiederherstellen** übernommen. Ohne gesicherten Zugang oder den ursprünglichen Keyring ist kein Wiedererlangen der Schreibrechte vorgesehen. Die Server-PIN allein ersetzt ihn nicht. Beim Wiederherstellen wird noch kein lokales Team überschrieben; vor erneutem Veröffentlichen muss ein passendes lokales Team ausgewählt werden.

Lese- und Schreibzugänge liegen im sicheren Gerätespeicher und nicht in der normalen App-Datenbank oder im Komplettbackup. Eine abgebrochene Erstveröffentlichung kann mit denselben lokal gesicherten Zugängen wiederholt werden. Veraltete Veröffentlichungen werden mit einem Konflikthinweis abgewiesen; dann zuerst den Serverstand aktualisieren.

Der **Sync-Knopf** oben auf der Cloud-Seite veröffentlicht die aktuellen lokalen Daten aller bereits veröffentlichten eigenen Teams erneut und prüft alle Leseabonnements. Neue Lesestände werden nach Bestätigung importiert; der Knopf fragt auch bei zuvor aufgeschobenen Revisionen erneut. Noch nicht veröffentlichte Teams werden nicht automatisch freigegeben. Bei einzelnen Fehlern oder Revisionskonflikten werden die übrigen Teams und Abonnements weiter abgeglichen und die Fehler angezeigt. Wiederhergestellte Schreibzugänge ohne lokales Team müssen zunächst über **Veröffentlichen** zugeordnet werden.

Globale Einstellungen, Startseiten-, Arcade- und unabhängige Taktiktafeldaten werden nicht veröffentlicht. Gemeinsame Trainings mehrerer Teams und nicht eindeutig zugeordnete Spiele werden in dieser ersten Umsetzung vor dem Upload abgewiesen, statt fremde Daten mitzuteilen. Die Leseansicht zeigt die enthaltenen Daten und einfache Spielauswertungen, nicht alle interaktiven Analysewerkzeuge der lokalen Spielverwaltung. Mehrere schreibende Trainer, Spielerrückmeldungen, vollautomatische Synchronisierung und persönliche Spielerakten gehören zu späteren Stufen.

**Veröffentlichung beenden** löscht den Serverstand, nicht die ursprünglichen lokalen Daten. Der Server hält einen Widerrufsvermerk ohne Teamdaten bereit. Bei der nächsten Prüfung oder Synchronisierung entfernen aktuelle Clients das betroffene Leseabo samt zugeordneten Cloud-Daten und melden dies; offline geschieht dies erst bei erneuter Verbindung. Eigene lokale Daten und von anderen Teams benötigte Personen bleiben erhalten. Bei älteren Abos bleiben Personen mit unklarer Herkunft sicherheitshalber bestehen. Eine bloße Nichtverfügbarkeit oder ein Verbindungsfehler löscht nichts. Dafür müssen Server und Clients die Widerrufsfunktion unterstützen; bereits vor dem Serverupdate gelöschte Freigaben können nicht nachträglich erkannt werden und müssen am Client manuell entfernt werden. **Abonnement entfernen** löscht den lokalen Cloud-Cache und die Zugänge. Exporte, Backups und Kopien außerhalb der App lassen sich nicht zurückrufen.

## Linux-Installation

Das Linux-Release entpacken und im entpackten Verzeichnis ausfuehren:

```bash
bash ./install-client.sh
```

Der Installer benoetigt Bash und `rsync`, aber weder Root-Rechte noch ein Flutter-SDK. Er installiert das fertige Bundle nach `~/.local/share/volleyace` und bietet Startmenue- und Desktop-Verknuepfungen an. Der Desktop-Ordner wird ueber `xdg-user-dir` ermittelt, falls verfuegbar. Bei Updates wird nach Bestaetigung die bisherige Installation unter einem eindeutigen `.bak.*`-Namen gesichert. Nutzerdaten bleiben unveraendert.

### Automatische Linux-Updates

Beim Start auf Linux x64 fragt die App die Releases von `maheis/volley-ace` auf GitHub ab. Eine neuere Version mit passendem Linux-Paket und SHA-256-Digest wird zur Installation angeboten. Ohne Verbindung oder bei einem GitHub-Fehler startet die App normal weiter. Pre-Releases werden nur mit aktivierter Checkbox **Preview** in den Einstellungen angeboten; die Option ist standardmaessig ausgeschaltet und gilt bei der naechsten Startpruefung. Es gibt keine automatischen Downgrades.

Nach Zustimmung wird das Paket heruntergeladen, anhand des von GitHub gelieferten SHA-256-Digests geprueft und ohne Ausfuehrung heruntergeladener Installationsskripte entpackt. Die Installation erfolgt benutzerlokal unter `~/.local/share/volleyace`, ohne Administratorrechte oder Passwortdialog. Benoetigt werden nur Bash und die ueblichen GNU-Kommandozeilenwerkzeuge; `sudo`, `zenity` und `kdialog` werden nicht verwendet.

Das bisherige benutzerlokale Bundle bleibt als `~/.local/share/volleyace.bak.*` erhalten. Schlaegt das Ersetzen fehl, wird es automatisch wiederhergestellt. Startmenue- und vorhandene Desktop-Verknuepfungen werden auf die neue Installation umgestellt. Eine eventuell vorhandene alte Installation unter `/opt/volleyace` wird nicht veraendert. Team-, Spiel- und Trainingsdaten werden nicht ersetzt. Nach erfolgreicher Installation bietet die App einen Neustart an. Alte App-Versionen ohne diesen Updater muessen einmal manuell auf ein Release mit Updater aktualisiert werden. Release-Tags muessen semantische Versionen sein, zum Beispiel `v0.7.0` oder `v0.8.0-beta.1`.

Unter Linux benoetigt die optionale Serververbindung einen laufenden Secret Service/Keyring (zum Beispiel GNOME Keyring oder KWallet), um die Server-PIN sicher zu speichern. Der Live-Kamera-QR-Scan benötigt GStreamer mit den Plugins `gstreamer1.0-plugins-good`; bei Flatpak-Installationen muss Kamerazugriff über PipeWire erlaubt sein. Linux-Entwicklungsbuilds benoetigen zusätzlich `libsecret-1-dev` sowie die GStreamer-Entwicklungspakete `libgstreamer1.0-dev` und `libgstreamer-plugins-base1.0-dev`.

Aus dem Quellcode zuerst das Linux-Bundle bauen und dann installieren:

```bash
flutter build linux --release
bash deploy/install-client.sh
```

Ein anderes Bundle kann als erstes Argument uebergeben werden. Alternativ installiert `bash deploy/install-linux-desktop.sh` das gebaute Bundle ohne Rueckfragen nach `~/.local/opt/volleyace` und legt einen Startmenue-Eintrag an.

Zur Deinstallation im entpackten Release `bash ./uninstall-client.sh` ausfuehren; im Repository lautet der Aufruf `bash deploy/uninstall-client.sh`. Nach Bestaetigung werden Programmdateien, VolleyAce-Verknuepfungen und das App-Icon entfernt. Datenbank, Exporte und Update-Sicherungen bleiben erhalten.

Der isolierte Installationstest verwendet ein temporaeres HOME und ein Test-Bundle; er veraendert keine echte Installation:

```bash
bash test/linux_installation_test.sh
```

## PDF-Export und Dateinamen

Die Statistikansicht zeigt getrennte Tabellen fuer Gesamtpunkte und Gesamtfehler sowie die jeweiligen Spielerbäume. Unterkategorien werden eingerueckt dargestellt; Oberkategorien und Gesamt enthalten jeweils die aufsummierten Werte. Spieler stehen als Tabellenspalten, Wertungen als Zeilen. Im PDF bleiben diese Tabellen erhalten; ein Gesamt-Kategoriediagramm wird nicht exportiert.

Statistik, Gesamtexport und Spielverlauf bieten beim PDF-Export drei Layouts:

- **Endlos (Bildschirm):** eine lange Seite ohne Seitenwechsel. Die Seitenhoehe richtet sich nach dem Inhalt; es wird kein pauschaler leerer Anhang angehaengt.
- **DIN A4 hoch (Druck):** Seite 1 mit Spielinfos sowie gruppiertem Punkte-/Fehler-Diagramm und Tabelle nach Hauptkategorie. Danach folgen Gesamt-Zeitverlauf, Spieluebersicht und Spieleruebersicht. Die Spieler-Zeitverlaeufe stehen auf eigenen Seiten mit maximal drei Spielern pro Seite; bei weniger Spielern wird die verfuegbare Hoehe auf deren Diagramme verteilt. Bei Mehrspielauswahl erhaelt jeder Spieler eine Seite mit Gesamtverlauf und darunter seinem Spielvergleich.
- **DIN A4 Kachel (zum Kleben):** Der fortlaufende Statistikbericht wird ohne Umbruch neu zu layouten in feste A4-Fenster aufgeteilt und an den Blattgrenzen hart abgeschnitten. Oben gibt es keinen Rand, seitlich und unten jeweils 0,5 cm; der untere Rand dient als Schnitt-/Klebekante.

Bei mehreren ausgewaehlten Spielen zeigen App und Statistikexport zuerst den fortlaufend aggregierten Zeitverlauf und darunter einen Spielvergleich. Auch unter dem jeweiligen Gesamtverlauf jedes Spielers steht ein eigener Spielvergleich. Im Vergleich beginnen Punkte, Fehler und Gegnerfehler je Partie bei 0; die Spiele stehen chronologisch in gleich breiten Abschnitten nebeneinander. Wie im Gesamtdiagramm stehen Gruen fuer Punkte, Rot fuer Fehler und Blau fuer Gegnerfehler.

Die Spielerstatistik ist auch in den Spieler-Stammdaten erreichbar und kann auf eine verknuepfte Mannschaft, eine Saison (1. Juli bis 30. Juni) und einen einschliesslichen Datumszeitraum eingeschraenkt werden. Die Filter wirken gemeinsam. Spiele lassen sich nur zuordnen, solange die zugehoerige Spielerverknuepfung vorhanden ist; alte Eintraege ohne Spieler-ID werden nur bei eindeutiger Namenszuordnung beruecksichtigt. In zusammengefassten Verlaeufen werden Spielzeiten ohne die Pausen zwischen den Spielen aneinandergehaengt und keine Uhrzeiten an der Achse angezeigt. In Einzelpunktwertungen bleiben Uhrzeiten sichtbar; dies gilt auch fuer den PDF-Export.

Unterkategorien bleiben als separate Detailtabelle erhalten. Beide Layouts enthalten ausserdem Fehler pro Spieler nach Fehlerart mit Anzahl und Gesamtsumme; Spieler ohne Fehler werden mit 0 ausgewiesen. An den Spieler-Zeitverlaeufen stehen Punkte und Fehler zusaetzlich als Zahlen. Sehr grosse Kategorie- oder Uebersichtstabellen werden auf Folgeseiten fortgesetzt. Bei mehreren Partien folgen die Einzelberichte nach demselben Aufbau; Spielbericht und Verlauf bleiben im Gesamtexport enthalten.

PDFs haben feste Seitenformate. Eine endlose Seite kann beim normalen Drucken nicht automatisch in A4-Seiten umgebrochen werden; manche Reader bieten dafuer einen Poster-/Kacheldruck. Fuer verlaessliches Drucken das A4-Layout waehlen. Ein A4-PDF kann im Reader trotzdem in einer fortlaufenden Scrollansicht gelesen werden, hat aber weiterhin Seitengrenzen.

Spiel-Exporte beginnen mit Datum und Uhrzeit des chronologisch ersten ausgewaehlten Spiels, danach folgen dessen Standort und die Gegnerteams in Spielreihenfolge (ohne doppelte Namen). Dies gilt fuer einzelne und mehrere Spiel-Backups sowie fuer PDFs. PDF-Namen enden zusaetzlich mit Exporttyp und Layout, zum Beispiel:

`2026-10-27_18-30_sporthalle_team-rot_team-blau_statistik_a4-hoch.pdf`

## Datenschutz

Volley Ace speichert Teams, Spieler, Trainingsdaten, Taktiken, Spielstaende und Statistiken lokal auf dem Geraet. Cloud-Veroeffentlichungen erfolgen auf ausdrueckliche Aktion; Leseabonnements werden bei laufender App regelmaessig auf neue Staende geprueft. Details stehen in `PRIVACY.md`.

## Rechtliches

Der Source Code steht unter MIT-Lizenz. Name, Logo, Icons und sonstige Brand Assets sind separat geschuetzt. Details stehen in `LICENSE`, `TRADEMARK.md` und `THIRD_PARTY_LICENSES.md`.

## footnote

Developed with the kind support of Copilot
