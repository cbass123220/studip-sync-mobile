# Datenschutz und lokaler Speicher

Die Anmeldung findet in der Original-Webansicht der TU Braunschweig statt. Eingaben einschließlich Passwort und MFA bleiben auf der Anmeldeseite. Die App nutzt die dort verwaltete Stud.IP-Sitzung für lesende HTTPS-Anfragen an den festgelegten Stud.IP-Host. Die öffentliche LA-Website wird mit einem getrennten HTTP-Client ohne Stud.IP-Cookies aufgerufen.

Kursnamen, Dateinamen, Quellen, Filter, lokale Fassungen und Prüfsummen liegen im privaten App-Speicher. Wenn Stud.IP eine verlässliche eigene Kontokennung liefert, wird das lokale Profil mit einem daraus abgeleiteten Hash zugeordnet. Andernfalls gilt die Zuordnung für diese Sitzung. Eine Neuanmeldung kann dann ein separates Profil ergeben. Die Android-Systemdateiauswahl gewährt lesenden Zugriff auf Dateien des aktiven Profils. Beim Öffnen in einer anderen App erhält der gewählte Betrachter Lesezugriff auf die Datei.

**Sitzung beenden** in der Stud.IP-Webansicht entfernt die dortigen Anmeldedaten. Bereits abgelegte Kursdateien bleiben auf dem Gerät. Eine ausdrücklich exportierte Datei liegt am selbst gewählten Speicherort und kann dort unabhängig bearbeitet werden. Android-Backup für den privaten App-Speicher ist deaktiviert. Die App enthält keine Telemetrie und benötigt keinen eigenen Server.
