# Android-App installieren

1. Öffne den [Android-Build](https://github.com/cbass123220/studip-sync-mobile/actions/workflows/android.yml) und wähle einen erfolgreichen Lauf für die gewünschte Version. Zum Herunterladen von Actions-Artefakten bei GitHub anmelden.
2. Lade unter **Artifacts** das ZIP **studip-sync-mobile-0.2-parallel** herunter und entpacke es. Ziehe **studip-sync-mobile-0.2.apk** auf den laufenden Android-Emulator. Auf dem Tablet öffnest du die APK im Dateimanager und erlaubst dieser App bei Bedarf die Installation.
3. Öffne **Stud.IP Sync Mobile 0.2**. Die Schritte für den vollständigen Download stehen in der [Kurzanleitung](README.md).

## Vorhandene Installationen

Die Parallel-APK hat eine eigene Android-Paketkennung. Die bisherige App mit ihren Dateien bleibt installiert. Bereits über den Android-Dateidialog exportierte PDFs bleiben an ihrem bisherigen Ziel und lassen sich über **PDF vom Gerät öffnen** aufrufen.

Falls du den öffentlichen Offline-Katalog und die gespeicherten PDF-Versionen von 0.1 in die Parallel-App übernehmen möchtest, installiere beide Apps auf demselben Gerät. **Vor dem ersten Öffnen der Parallel-App** aus diesem Repository ausführen (Python ab 3.11, Android Platform Tools, für ein Tablet USB-Debugging):

```powershell
py -3 tool/migrate_preview.py --serial emulator-5554
```

Für ein Tablet die von `adb devices` angezeigte Seriennummer einsetzen. Das Skript schließt beide Apps, kopiert den öffentlichen Katalog und prüft die Inhaltsprüfsummen. Eine bereits eingerichtete Zielbibliothek wird geschützt. Die Anmeldung erfolgt in der neuen App erneut.

Für eine normale Erstinstallation ist auch **studip-sync-mobile-debug-apk** mit **app-debug.apk** verfügbar. Ein Update mit identischer Paketkennung und gleichem Signaturschlüssel migriert den bestehenden Katalog beim Öffnen. GitHub-Testläufe können unterschiedliche Debugschlüssel verwenden. Bei einem Signaturkonflikt die Parallel-APK wählen, damit die alten lokalen Daten erhalten bleiben.

## Selbst bauen

Mit Flutter 3.38.7, JDK 17 und eingerichteter Android-Toolchain im Projektverzeichnis:

```powershell
dart tool/prepare.dart
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter devices
flutter test integration_test/offline_test.dart -d emulator-5554
```

Die normale APK liegt unter `build/app/outputs/flutter-apk/app-debug.apk`. Die CI führt den Gerätetest im Flugmodus aus.
