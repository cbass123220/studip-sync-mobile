# Datenschutz im Prototyp

Die App speichert öffentliche Kursdateien und ihren Katalog auf dem Gerät. Die LA-Dozentenseite erhält beim Abgleich normale HTTPS-Anfragen. Beim Uni-Login verarbeiten die Hochschule und gegebenenfalls ihr MFA-Anbieter die Anmeldung. Die Android-WebView verwaltet die Sitzung. „Sitzung beenden“ entfernt deren lokale Cookies und Webspeicher. Die App erfasst keine Formularwerte. Der Systembrowser verwaltet seine Sitzung separat.

Private PDF-Exporte gehen an den im Android-Dialog ausgewählten Speicherort. Andere Apps und Personen können sie nach den Zugriffsregeln dieses Speicherorts lesen. Für die Offline-Nutzung einen lokalen Ordner wählen. App-Speicherlimit und geschätzter Verbrauch beziehen sich auf die öffentlichen PDF-Kopien im App-Speicher. Vom Nutzer exportierte, im Browser heruntergeladene oder bearbeitete Dateien werden dort nicht mitgezählt. Es gibt keinen App-Server, keine Analyse-SDKs, Werbung oder automatische Veröffentlichung von Unterlagen.
