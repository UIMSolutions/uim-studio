# UIM Studio – 0.2.0 in Entwicklung

## Statischer Browserbetrieb

Im entpackten Ordner lokal starten und http://127.0.0.1:8080 öffnen.

    python3 -m http.server 8080 --bind 127.0.0.1 --directory dist

Alle Bibliotheken liegen unter dist/vendor inklusive Lizenztexten. Kein Build und kein CDN erforderlich. CodeMirror 5.65.20, Lucide 0.468.0, fflate 0.8.2.

Oben über den Projektnamen ein D-Projekt anlegen. Im Explorer neue Dateien mit relativem Pfad anlegen. Die Lupe durchsucht bis zu 100 Treffer. Projekte liegen im localStorage des jeweiligen Browserprofils und Ursprungs. Nur einen Tab gleichzeitig verwenden. Vor dem Löschen von Browserdaten per Download als ZIP sichern. Kein Reimport in dieser Version.

Prüfen kontrolliert das JSON, zwei Manifestfelder und per Textmuster den Einstiegspunkt der Vorlage. Kommentare können das Ergebnis verfälschen. Nach dem Export das Projekt in einer eigenen D-Umgebung mit dub test und dub run prüfen.

## Ausblick

Die statische Oberfläche führt keine Befehle aus. Geplant sind ein vibe.d-Adapter für versionierte Arbeitsbereiche und ein isolierter Build-Dienst mit fest definierten Aktionen für uim-developer, DUB und LDC. Keine Shell-Eingabe vom Browser übernehmen. Builds pro Projekt mit Ressourcenlimits und standardmäßig ohne Netzwerk ausführen. Für semantische Diagnosen ist serve-d per LSP vorgesehen.

## Tests

Im Projektverzeichnis mit Node.js 20 oder neuer und GNU Coreutils ausführen.

    node --test tests/*.test.cjs
    sha256sum --check tests/vendor.sha256

Manueller Browsertest mit einem separaten Profil

1. Im Beispielprojekt dub.json öffnen und vor der ersten Klammer ein x eingeben.
2. Die Problemliste muss ungültiges JSON melden. Nach einem Neuladen muss der Fehler erhalten bleiben.
3. Das x entfernen und die leere Problemliste prüfen.
4. Ein zweites Projekt erstellen, eine Datei unter source/domain anlegen und per Projektsuche öffnen.
5. ZIP exportieren und den Inhalt mit dem Projekt vergleichen.

## Lokaler Server für Linux

Im Projektverzeichnis mit LDC oder DMD und DUB starten. Die erste Auflösung benötigt Netzwerkzugriff oder einen befüllten DUB-Cache. Die mitgelieferte Versionsauswahl verwendet UIM Foundation 0.3.0 für die Workspace-ID, UIM Framework 26.12.4 für HTTP-Statuscodes und vibe.d 0.10.7.

    dub build --compiler=ldc2
    dub test --compiler=ldc2
    python3 tests/snapshot_api.py
    ./bin/uim-studio

Nur http://127.0.0.1:8787 verwenden. Über das Datenbank-Symbol oben ein Projekt ausdrücklich sichern. Jede Sicherung braucht einen freien Namen. Eine vorhandene Sicherung lässt sich als neues Browserprojekt öffnen. Bei Namenskonflikten erhält das Projekt einen numerischen Suffix. Browserdaten sind je Ursprung getrennt. Die private Webversion und andere Ports sehen die Daten dieses Ursprungs nicht.

Der Server speichert je Sicherung ein JSON-Objekt unter data/snapshots außerhalb von dist. Dateinamen im Objekt sind nur Schlüssel. Das Dateisystem muss Hardlinks unterstützen. Das Datenverzeichnis gehört in ein privates Arbeitsverzeichnis. Nur für einen einzelnen Benutzer auf einem vertrauenswürdigen Rechner vorgesehen. Lokale Prozesse können auf die API zugreifen. Keine Benutzeranmeldung, Verschlüsselung oder Gesamtquote. Keine Portweiterleitung und kein öffentlicher Betrieb.

| Aufruf | Ergebnis |
| --- | --- |
| GET /api/v1/snapshots/ | Liste der Namen |
| POST /api/v1/snapshots/{name} | 201 angelegt, 409 belegt, 400 ungültig |
| GET /api/v1/snapshots/{name} | Projektdateien oder 404 |

Alle API-Aufrufe benötigen den Header X-UIM-Studio mit dem Wert 1. POST erwartet application/json mit relativen Pfaden und Textinhalten. Maximal 256 Dateien und 1 MiB pro Sicherung einschließlich JSON. dub.json und source/app.d sind erforderlich. Auch unfertige Dateien können gesichert werden.

Die Präsentationsschicht ruft Workspaces über den lokalen HTTP-Adapter auf. Der Anwendungsdienst nutzt den Port SnapshotStore. DiskSnapshots implementiert ihn. Eine spätere Anbindung von uim-developer soll in einem getrennten Prozess erfolgen. Diese Version führt keine Build- oder CLI-Befehle aus.
