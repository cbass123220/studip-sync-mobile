# Android-Testversion

Öffne unter [Actions](https://github.com/cbass123220/studip-sync-mobile/actions/workflows/android.yml) den gewünschten Build. Der Abschnitt „Artifacts“ enthält nach erfolgreichem APK-Build „studip-sync-mobile-debug-apk“. GitHub verlangt für den Artefakt-Download üblicherweise eine Anmeldung. Entpacke die ZIP-Datei und öffne die APK auf dem Testgerät. Alternativ mit eingerichteter Android-Toolchain und verbundenem Testgerät:

```powershell
adb install -r .\app-debug.apk
```

Entwicklungsbuilds können verschiedene Debug-Signaturen tragen. Für die spätere Verteilung an Kommilitonen ist ein eigener, dauerhaft gesicherter Release-Schlüssel vorgesehen. Eine Deinstallation kann app-interne Unterlagen entfernen.

## Erster Test mit dem eigenen Konto

1. Tippe auf „Meine Stud.IP-Kurse“ und melde dich selbst über die Originalseite mit TUBS-ID und gegebenenfalls MFA an.
2. Tippe auf „Kurse“. Auf der Veranstaltungsseite öffnet die Schaltfläche die Semester- und Kursauswahl für die aktuell von Stud.IP angezeigten Veranstaltungen. Den Stud.IP-Semesterfilter kannst du direkt auf der Seite ändern. Navigiere im gewählten Kurs zum gewünschten PDF.
3. Bestätige den PDF-Download. Wähle im Android-Dialog den Zielort und einen eindeutigen Dateinamen. Die App öffnet die gespeicherte Datei. Auf „Sitzung beenden“ werden die lokalen WebView-Sitzungsdaten entfernt. Eine im Systembrowser vorhandene SSO-Sitzung wird dort separat verwaltet.
4. Schließe die App, aktiviere den Flugmodus und öffne die Datei erneut über „PDF vom Gerät öffnen“. Bei einem externen Dateianbieter muss der gewählte Zielort auf dem Gerät offline verfügbar sein.
5. Falls die Hochschule die eingebettete Anmeldung ablehnt oder eine zusätzliche MFA-Domain benötigt, tippe auf „Systembrowser“, melde dich dort an, lade ein PDF über Stud.IP herunter und öffne es über die Dateiauswahl.

## Öffentliche Übungsblätter

„Dateiliste laden“ aktiviert das LA-Verzeichnis. Ordner erscheinen, sobald PDF-Links vorhanden sind. Beim ersten Antippen lädt die App das PDF. Bereits geladene öffentliche Dateien sind nach einem Neustart auch offline verfügbar. Während eines Online-Abgleichs bleiben lokale Kopien lesbar. Auf dem Verlaufs-Symbol kannst du gespeicherte Fassungen wählen.

## Lokaler Windows-Checkout

```powershell
git clone https://github.com/cbass123220/studip-sync-mobile.git C:\StudIP-Sync-Mobile
Set-Location C:\StudIP-Sync-Mobile
flutter doctor -v
dart tool/prepare.dart
flutter pub get
flutter run
```

Flutter 3.38.7 ist die für den Prototyp festgelegte Version. [Flutter-Installation](https://docs.flutter.dev/install/manual) · [Android-Toolchain](https://docs.flutter.dev/platform-integration/android/setup)
