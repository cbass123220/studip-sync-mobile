# Stud.IP Sync Mobile

Flutter-App für die TU Braunschweig. Wähle ein Semester und die gewünschten Veranstaltungen. Die App durchsucht die Stud.IP-Dateibereiche bis in die Unterordner und speichert die gefundenen Unterlagen auf dem Android-Gerät. Im Standardmodus genügt eine Bestätigung für den gesamten ersten Download.

## Erste Synchronisation

1. Öffne **Anmelden und Kurse wählen** und melde dich auf der Originalseite der TU an. Öffne die Veranstaltungsübersicht. Falls Stud.IP selbst die Liste filtert, stelle dort das gewünschte Semester oder „Alle Semester“ ein.
2. Tippe auf **Kurse übernehmen**, wähle die Semester und Veranstaltungen und lasse **Alle relevanten Dateien automatisch herunterladen** eingeschaltet.
3. Tippe auf **Auswahl speichern und synchronisieren**. Die Vorschau zeigt die Dateianzahl und die bekannten Größen. Bestätige mit **Alle herunterladen**.
4. Unter **Unterlagen** führt der Pfad von der Hochschule über Semester und Veranstaltung in die ursprünglichen Kursordner. Die Suche erfasst alle sichtbaren Dateien. Die Kennzeichnung **Offline verfügbar** und die Abschlussmeldung zeigen, was auf dem Gerät angekommen ist.

Beim nächsten Start bzw. bei Rückkehr in die App beginnt der nächste Abgleich. **Jetzt synchronisieren** startet ihn manuell. Ein unterbrochener Download wird beim nächsten Abgleich neu begonnen. Bereits gespeicherte Dateien bleiben währenddessen lesbar. Fehlgeschlagene Dateien erscheinen in der Zusammenfassung.

## Speicher und Quellen

Das voreingestellte Limit beträgt 5 GB. In den Einstellungen lassen sich Semester, Kurse, Ordnernamen, Dateiendungen, Videos und Größen filtern. WLAN-Bindung und Download bei Bedarf sind optional. Über das Dateimenü kannst du eine lokale Kopie gezielt entfernen. Sie bleibt bis zur ausdrücklichen Wiederaufnahme ausgeschlossen.

Die öffentliche LA-Dozentenseite lässt sich einem Kurs zuordnen. Dort erscheinen ihre Dateien unter **Dozentenwebseite**. Identische Inhalte teilen sich den Speicher, auch zwischen Stud.IP und der Website. Beide ursprünglichen Fundstellen bleiben auffindbar. Alte Fassungen und auf dem Server entfernte, lokal gespeicherte Unterlagen bleiben auf dem Gerät.

[Installation und Aktualisierung](INSTALLATION.md) · [Testumfang](docs/TESTS.md) · [Datenschutz](PRIVACY.md) · [Technik](docs/ARCHITECTURE.md)
