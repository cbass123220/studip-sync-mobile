# Stud.IP Sync Mobile

Android-Prototyp für die TU Braunschweig (Flutter). Lädt das PDF-Verzeichnis der LA-f-ET-Dozentenseite, zeigt Ordner mit relevanten Dateien und speichert ausgewählte PDFs für die Offline-Ansicht. Beim nächsten Start prüft die App bereits gespeicherte öffentliche Unterlagen mit HTTP-Validatoren. Geänderte Fassungen bleiben über „Versionen“ zugänglich.

„Meine Stud.IP-Kurse“ öffnet die Original-Anmeldung in einer Android-WebView. Die Kursauswahl gruppiert die sichtbaren Veranstaltungen nach Semester. Ein ausgewähltes Kurs-PDF kann über den Android-Dateidialog gespeichert und anschließend offline gelesen werden. Der Systembrowser steht als Alternative für Hochschul-Logins bereit. Automatischer Abgleich aller privaten Veranstaltungen und getrennte persistente Nutzerprofile sind noch in Entwicklung. Der Test mit persönlichem TU-Konto ist offen.

## Android bauen

Mit Flutter 3.38.7, JDK 17 und eingerichteter Android-Toolchain im Projektverzeichnis:

```powershell
dart tool/prepare.dart
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter devices
flutter test integration_test/offline_test.dart -d <Android-Geräte-ID>
```

Der erste Befehl erzeugt den Android-Runner aus dem SDK und setzt die geprüften Android-Anpassungen ein. Änderungen am Runner gehören nach `platform/android` bzw. in das Vorbereitungsskript. Die APK liegt unter `build/app/outputs/flutter-apk/app-debug.apk`. Der CI-Workflow baut eine Test-APK und führt einen separaten Emulator-Test mit synthetischen PDFs aus. Buildstatus siehe GitHub Actions. Geräteinstallation und Testschritte stehen in [INSTALLATION.md](INSTALLATION.md).

[Architektur und API-Prüfung](docs/ARCHITECTURE.md) · [Datenschutz](PRIVACY.md) · [Entwicklungsstand](ROADMAP.md)
