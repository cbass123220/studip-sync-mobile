# Architektur und Machbarkeit

## Aus dem Windows-Projekt

Die Routenerkennung folgt den Mustern aus `parse_courses`, `all_files_url` und `is_download` im [Desktop-Quellcode](https://github.com/cbass123220/studip-sync/blob/main/studip_sync.py). Kurslinks werden auf der eigenen Veranstaltungsseite gelesen. Der Wechsel über course/go öffnet die ganze Dateiübersicht. HTTP-Validatoren, SHA-256, unveränderliche Fassungen und die Trennung öffentlicher und privater Abrufe stammen als Konzepte aus sync_core.py und public_sources.py. Der Android-Code wurde neu geschrieben.

## TU Braunschweig

Die [Original-Anmeldeseite](https://studip.tu-braunschweig.de/dispatch.php/login) verlinkt auf die SAML-Auswahl für TUBS-ID. Stud.IP dokumentiert [JSON:API unter jsonapi.php/v1](https://docs.studip.de/develop/Entwickler/JSONAPI). Eine funktionierende OAuth-Client-ID, erlaubte Scopes und ein für native Apps freigegebener PKCE-Flow sind für diese Installation noch zu bestätigen. Eine HTTP-Authentifizierungsaufforderung allein belegt das unterstützte OAuth-Verfahren nicht. Aktuelle anonyme Statuscodes lassen sich mit `dart tool/check_tu.dart` prüfen. Ansprechpartner ist der [Stud.IP-Support der TU](https://www.tu-braunschweig.de/studip/).

## Datenflüsse

* Flutter zeigt Dateikatalog, Downloadstatus, Suche, Versionshistorie und Reader. Die LA-Quelle ist im Prototyp fest hinterlegt. Nur direkt verlinkte PDFs im HTTPS-Kursverzeichnis sind zulässig. Zusammenhängende Pfadteile erscheinen als Gruppen. SQLite verwaltet Links, Prüfsummen, Aktivstatus und Versionen. Die UI serialisiert Schreibzugriffe.
* Ein temporärer Download wird gegen Länge, PDF-Signatur, Gerätespeicher und Limit geprüft. Nach SHA-256-Berechnung wird er im privaten Dateiordner veröffentlicht. Erst dann schaltet die SQLite-Transaktion den Verweis um. Bei einem Prozessabbruch vor dem Commit kann ein nicht referenzierter Blob zurückbleiben. Er zählt zum angezeigten Speicherverbrauch. Ausgelistete Offline-PDFs bleiben erhalten.
* CampusActivity zeigt ausschließlich HTTPS-Hochschul- und unterstützte MFA-Seiten an. Der Nutzer bedient die Originalseite. Die Kursauswahl liest auf der TU-Kursübersicht nur die sichtbaren Kurslinks und Tabellenüberschriften. Es gibt keine JavaScript-Schnittstelle zum nativen Code. Der Download nutzt die zur konkreten Stud.IP-URL passenden WebView-Cookies ausschließlich für gleichursprüngliche Downloadrouten. Reguläre TLS-Prüfung bleibt aktiv. Umleitungen zum Login und HTML-Antworten werden verworfen. Die native Ansicht schreibt keine Token- oder Requestprotokolle.
* Private Kurs-PDFs gehen über eine temporäre Datei an den vom Nutzer gewählten Android-Dokumentanbieter. Sie werden bei jedem Öffnen ausdrücklich ausgewählt. Der öffentliche Katalog enthält keine privaten Kurstitel, URLs oder Dateien. Android verwaltet Berechtigungen für Export und Auswahl. Android PdfRenderer liest jeweils eine Seite. Der Reader hat Lesezugriff.
* Der Projektcode bindet keine Google-Play-Services ein. Das Android-System benötigt für die eingebettete Ansicht einen funktionierenden WebView-Anbieter. Ein HyperOS-Gerät ohne Google-Dienste muss separat getestet werden.

## Abhängigkeiten

Flutter (BSD-3-Clause), crypto, html, path_provider und sqflite (BSD-Lizenzen laut Paketmetadaten). Android WebView und PdfRenderer kommen vom Gerät. Der Prototyp verwendet einen Debug-Schlüssel des Buildsystems. Vor einer stabilen Veröffentlichung müssen aufgelöste Pakete, transitive Lizenzen und Sicherheitsmeldungen für den konkreten Release-Stand erneut geprüft werden.
