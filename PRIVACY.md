# Datenschutzerklärung für Volley Ace

Stand: 11.12.2026

## 1. Verantwortlicher

Verantwortlich für die Verarbeitung personenbezogener Daten im Zusammenhang mit Volley Ace ist:

- Name/Handle: maheis
- Kontakt: [maheis](mailto:maheis@heister.be)

## 2. Über die App

Volley Ace ist eine Volleyball-App für Punktetafel, Teams, Training, Taktik, Match-Statistiken und spielbezogene Auswertungen. Die App ist für die lokale Nutzung ausgelegt.

## 3. Welche Daten verarbeitet werden

Die App kann folgende Daten speichern, wenn du sie eingibst:

- Team- und Spielernamen, Trikotnummern und Teamzuordnungen
- Spielinformationen wie Gegner, Spielort, Datum, Uhrzeit, Sätze und Spielstände
- Punktwertungen, Fehler, Aktionen und Match-Statistiken
- Trainingsdaten, Übungen, Trainingspläne und Notizen
- Taktik- und Aufstellungsdaten
- App-Einstellungen wie Schriftart, Designmodus, Farben und Textgröße
- Unter Linux: die Preview-Einstellung für den Update-Kanal
- Optional: Serveradresse und Zertifikats-Vertrauensoption für einen manuellen Verbindungstest
- Optional: veröffentlichte und abonnierte Teamstände sowie zugehörige Lese- und Schreibzugänge

Die Eingaben können personenbezogene Daten enthalten. Du entscheidest selbst, welche Daten du in der App speicherst.

## 4. Speicherung auf deinem Gerät

Die Daten werden lokal auf deinem Gerät gespeichert. Volley Ace verwendet dafür lokale Speicherung beziehungsweise eine lokale Datenbank.

Die App übermittelt Spiel-, Team- und Trainingsdaten nicht automatisch an einen Server. Auf ausdrückliche Aktion kann ein Trainer einen teambezogenen Stand auf dem selbst konfigurierten Server veröffentlichen. Er kann personenbezogene Daten wie Namen, Geburtsdaten, Profile, Trainingsteilnahme, Kommentare und Spielstatistiken enthalten. Der veröffentlichende Trainer muss die Berechtigung zur Weitergabe an die vorgesehenen Empfänger sicherstellen. Der Serverbetreiber kann die Inhalte lesen; eine Ende-zu-Ende-Verschlüsselung ist nicht implementiert.

Andere Trainer mit Server- und Team-Lesezugang können diesen Stand abonnieren und aktualisieren. Bei laufender App werden abonnierte Teamstände beim Start, beim Zurückkehren und alle 15 Minuten über den konfigurierten Server abgerufen, um Änderungen zu erkennen. Dabei werden Server-PIN und Team-Lesezugang übertragen; der Serverbetreiber kann die Verbindungs-IP sehen. Der abgerufene Stand wird erst nach Bestätigung lokal übernommen. Abonnierte Daten werden getrennt von lokal selbst verwalteten Daten gespeichert und bleiben offline lesbar. Teamzugänge werden im sicheren Speicher des Betriebssystems abgelegt und nicht in das normale Komplettbackup aufgenommen. Ein ausdrücklich angezeigter oder kopierter Zugang ist selbst ein Geheimnis. Auf dem Server werden Teamzugänge als Argon2id-Hashes und Teamstände im Datenverzeichnis gespeichert.

Wenn du in den Einstellungen manuell einen Server-Verbindungstest startest, sendet die App die konfigurierte Server-PIN an die angegebene HTTPS-Adresse und fragt dort ausschließlich den Status-Endpunkt ab. Dabei werden keine Team-, Spiel- oder Trainingsdaten übertragen. Die Server-PIN und ein gegebenenfalls bestätigter Zertifikats-Fingerprint werden im sicheren Speicher des Betriebssystems abgelegt. Der Serverbetreiber kann die Verbindungs-IP sehen.

Unter Linux x64 prüft die App bei jedem Start über die GitHub-API auf neue Releases. GitHub erhält dabei technische Verbindungsdaten wie deine IP-Adresse und die App-Version im User-Agent, aber keine Team-, Spiel-, Trainingsdaten oder Server-PIN. Die Release-Auswahl einschließlich des Preview-Filters erfolgt lokal. Erst nach deiner Zustimmung wird das Update von GitHub beziehungsweise dessen Download-Infrastruktur geladen. Es gelten ergänzend die Datenschutzbestimmungen von GitHub. Updates werden im Benutzerverzeichnis installiert; Administratorrechte oder die Eingabe eines Betriebssystem-Passworts sind nicht erforderlich.

## 5. Zweck und Rechtsgrundlage

Die Daten werden ausschließlich verarbeitet, um die Funktionen von Volley Ace bereitzustellen, insbesondere Punktetafel, Teamverwaltung, Training, Taktik und Statistik.

Die Verarbeitung erfolgt zur Erfüllung der App-Funktionen und aufgrund deiner freiwilligen Eingaben.

## 6. Weitergabe an Dritte

Volley Ace veröffentlicht gespeicherte Daten nicht automatisch an Dritte. Die automatische Prüfung eingerichteter Leseabonnements kontaktiert den konfigurierten Server. Es sind keine Analyse-, Werbe-, Tracking- oder Crash-Reporting-Dienste integriert.

Wenn du Daten selbst exportierst, kopierst oder über eine andere App teilst, gelten zusätzlich die Datenschutzbestimmungen des jeweiligen Zielortes oder Dienstes.

Bei einer bestätigten Cloud-Veröffentlichung werden die ausgewählten teambezogenen Daten an den konfigurierten Server und über den Team-Lesezugang an die eingeladenen Trainer weitergegeben. Der Zugang wird in Stufe 1 gemeinsam genutzt; individuelle Empfängerkonten gibt es noch nicht.

## 7. Berechtigungen und technische Dienste

Die App benötigt für ihre Kernfunktionen keine Benutzerkonten und keine Cloud-Dienste. Unter Linux setzt der sichere Speicher einen verfügbaren Secret Service/Keyring voraus; unter Windows wird der Windows Credential Manager und unter Android der Android Keystore genutzt. Die Funktion, den Bildschirm während der Nutzung aktiv zu halten, verwendet eine technische Gerätefunktion und übermittelt dabei keine personenbezogenen Daten.

Zum optionalen Einlesen eines Team-QR-Codes kann die App unter Android nach ausdrücklichem Öffnen des Scanners die Kameraberechtigung anfordern. Die QR-Erkennung erfolgt auf dem Gerät; Kamerabilder werden weder gespeichert noch hochgeladen. Alternativ können ausgewählte Bilddateien lokal ausgewertet werden. Der erkannte Lesezugang wird zunächst nur in die Eingabefelder übernommen; erst die Bestätigung des Abonnements startet eine Serveranfrage. Die manuelle Eingabe bleibt ohne Kameraberechtigung möglich.

## 8. Speicherdauer und Löschung

Die Daten bleiben auf deinem Gerät gespeichert, bis du sie in der App löschst, App-Daten entfernst oder die App deinstallierst. Exportdateien musst du gegebenenfalls separat löschen.

Das Beenden einer Veröffentlichung entfernt den aktuellen Teamstand vom Server. Ein dauerhafter Widerrufsvermerk mit Team-ID, Revision, Zeitpunkt und Zugangshashes bleibt ohne Teamdaten erhalten; Serverbackups unterliegen der Aufbewahrung des Betreibers. Bei der nächsten erfolgreichen Prüfung entfernen aktuelle Clients das widerrufene Abo und zugehörige Cloud-Daten; eigene lokale Daten bleiben erhalten. Bei älteren Abos bleiben Personen unklarer Herkunft vorsorglich bestehen. Offline-Geräte werden erst bei erneuter Verbindung aktualisiert. Exporte, Backups, alte Clients und separat gesicherte Kopien können nicht aus der Ferne gelöscht werden.

## 9. Datensicherheit

Eigene Team-, Spiel- und Trainingsdaten werden lokal gespeichert und nur auf ausdrückliche Aktion veröffentlicht. Abonnierte Teamstände werden bei der regelmäßigen Änderungsprüfung vom Server abgerufen. Schütze dein Gerät mit einer Bildschirmsperre und sichere wichtige Spiel- oder Trainingsdaten bei Bedarf lokal. Update-Downloads werden anhand des von GitHub gelieferten SHA-256-Digests geprüft; dies ersetzt keine unabhängige Signatur des Herausgebers.

## 10. Deine Rechte

Du hast im Rahmen der gesetzlichen Vorschriften insbesondere das Recht auf:

- Auskunft über die Verarbeitung deiner personenbezogenen Daten
- Berichtigung unrichtiger Daten
- Löschung deiner Daten
- Einschränkung der Verarbeitung
- Datenübertragbarkeit

Für Fragen zur Verarbeitung deiner Daten oder zur Ausübung deiner Rechte kannst du dich an den oben genannten Verantwortlichen wenden.

## 11. Änderungen dieser Datenschutzerklärung

Diese Datenschutzerklärung kann angepasst werden, wenn sich die App oder die Datenverarbeitung ändert. Die aktuelle Fassung ist in diesem Repository unter `PRIVACY.md` verfügbar.
