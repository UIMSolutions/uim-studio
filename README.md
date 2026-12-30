# UIM Studio – 0.2.0 in Entwicklung

## Statischer Browserbetrieb

Im entpackten Ordner lokal starten und http://127.0.0.1:8080 öffnen.

    python3 -m http.server 8080 --bind 127.0.0.1 --directory dist

Alle Bibliotheken liegen unter dist/vendor inklusive Lizenztexten. Kein Build und kein CDN erforderlich. CodeMirror 5.65.20, Lucide 0.468.0, fflate 0.8.2, Tabler 1.7.3, htmx 2.0.11.

Oben über den Projektnamen ein D-Projekt anlegen. Im Explorer neue Dateien mit relativem Pfad anlegen. Die Lupe durchsucht bis zu 100 Treffer. Projekte liegen im localStorage des jeweiligen Browserprofils und Ursprungs. Nur einen Tab gleichzeitig verwenden. Vor dem Löschen von Browserdaten per Download als ZIP sichern. Kein Reimport in dieser Version.

Prüfen kontrolliert das JSON, zwei Manifestfelder und per Textmuster den Einstiegspunkt der Vorlage. Kommentare können das Ergebnis verfälschen. Nach dem Export das Projekt in einer eigenen D-Umgebung mit dub test und dub run prüfen.

### Benchmarks und Profiling

Ein Benchmark baut das Projekt und misst 3 bis 100 Läufe des ganzen Programms, wahlweise mit mehreren Compilern. Ein zusätzlicher erster Lauf zählt nicht mit. Gemessen wird innerhalb der Sandbox, der Start eines Prozesses ist enthalten. Die Spalte „Zum letzten Mal“ vergleicht mit der vorigen Messung bei gleichem Build-Typ und gleichen Eingaben, bis die Seite neu geladen wird. Alle Läufe eines Compilers müssen zusammen innerhalb von build.buildTimeout enden. Für einzelne Funktionen gibt es das Snippet bench.

Das Laufzeitprofil zeigt je Funktion den Anteil der eigenen Zeit und die Zahl der Aufrufe, mit DMD und LDC. Das Speicherprofil zeigt, wo der Garbage Collector Speicher vergibt, nur mit DMD. Profile entstehen erst am Programmende und innerhalb von build.runTimeout. Die Messung bremst das Programm, daher sind nur die Anteile aussagekräftig.

Code lässt sich neben den Zeilennummern einklappen. F9 klappt den Block am Cursor ein oder aus, Umschalt+F9 klappt alles ein und Strg+F9 alles aus.

## Ausblick

Für semantische Diagnosen ist serve-d per LSP vorgesehen. Eine Anbindung von uim-developer soll ebenfalls nur fest definierte Aktionen anbieten.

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
    python3 tests/studio_api.py
    ./bin/uim-studio

snapshot_api.py benötigt den freien Port 8787. studio_api.py benötigt gcc, gdb, Bubblewrap und mindestens einen D-Compiler und prüft alle verfügbaren Compiler. Schneller geht es mit einem Aufruf je Compiler in getrennten Terminals, zum Beispiel mit STUDIO_TEST_COMPILERS=ldc2 und STUDIO_TEST_COMPILERS=dmd.

Nur http://127.0.0.1:8787 verwenden. Über das Datenbank-Symbol oben ein Projekt ausdrücklich sichern. Jede Sicherung braucht einen freien Namen. Eine vorhandene Sicherung lässt sich als neues Browserprojekt öffnen. Bei Namenskonflikten erhält das Projekt einen numerischen Suffix. Browserdaten sind je Ursprung getrennt. Die private Webversion und andere Ports sehen die Daten dieses Ursprungs nicht.

Der Server speichert je Sicherung ein JSON-Objekt unter data/snapshots außerhalb von dist. Dateinamen im Objekt sind nur Schlüssel. Das Dateisystem muss Hardlinks unterstützen. Das Datenverzeichnis gehört in ein privates Arbeitsverzeichnis. Nur für einen einzelnen Benutzer auf einem vertrauenswürdigen Rechner vorgesehen. Lokale Prozesse können auf die API zugreifen. Keine Benutzeranmeldung, Verschlüsselung oder Gesamtquote. Keine Portweiterleitung und kein öffentlicher Betrieb.

## Werkzeuge

Die Werkzeuge erscheinen links in der Leiste, sobald die Seite vom lokalen Server kommt. Im statischen Betrieb fehlen sie.

- **Kompilieren, Starten und Debuggen** (F5): Compiler und Build-Typ wählen, Argumente und Standardeingabe angeben. Haltepunkte per Klick neben die Zeilennummer setzen.
- **Benchmarks und Profiling**: siehe unten.
- **Analyse**: Module, Importe und Verwendungen aller Deklarationen. Umschalt+F12 zeigt die Verwendungen des Namens am Cursor. Namen werden ohne Typinferenz aufgelöst, mehrdeutige Treffer sind markiert.
- **Dokumentation**: aus Ddoc-Kommentaren erzeugtes Markdown, als docs/API.md im Projekt speichern oder herunterladen.
- **Code-Snippets** (Strg+Leertaste): eigene Snippets anlegen, auch aus der Auswahl im Editor. Im Editor das Kürzel tippen und Tab drücken. Tab springt zur nächsten Stelle, Esc beendet.
- **Projektvorlagen**: das aktuelle Projekt als Vorlage speichern und neue Projekte daraus anlegen. Die Vorlage ist auch im Dialog für neue Projekte wählbar.
- **Sprachen**: Sprachen für das Projekt auswählen und eigene anlegen. Mitgelieferte Sprachen, Snippets und Vorlagen sind nicht änderbar.

In Snippets markiert ${1:Text} eine Stelle zum Ausfüllen. Gleiche Nummern werden gemeinsam geändert, ${0} ist die letzte Cursorposition. In Vorlagen steht {{name}} für den Projektnamen und {{module}} für den Namen als D-Bezeichner. Beim Speichern eines Projekts als Vorlage wird nur der Name in der Paketbeschreibung automatisch ersetzt.

Die Build-Ansicht wechselt zwischen dub.json und dub.sdl. DUB wandelt die Datei um, dabei gehen Kommentare und Formatierung verloren. Sind beide Dateien vorhanden, gilt dub.json.

Die gewählten Sprachen und der Compiler stehen in uim-studio.json im Projekt.

## Desktop-Modus

    ./bin/uim-studio --desktop

Öffnet das Studio in einem eigenen Fenster, Schließen beendet auch den Server. Benötigt WebKitGTK 6.0 und GTK 4, unter Ubuntu das Paket libwebkitgtk-6.0-4. Der reine Serverbetrieb braucht beides nicht.

- Daten liegen unter ~/.local/share/uim-studio, die optionale Konfiguration unter ~/.config/uim-studio/config.json.
- Der Server nutzt Port 8788 und verlangt immer einen Zugangsschlüssel, der bei jedem Start neu entsteht. Projekte im Fenster sind getrennt von denen im Browser. Ein anderer Port zeigt andere Projekte.
- Das Fenster öffnet nur das Studio selbst, keine anderen Webseiten oder lokalen Dateien. Downloads fragen nach dem Speicherort.
- Je Datenverzeichnis läuft nur ein Fenster.

### Flatpak

Die App enthält LDC, DUB und gdb. Zum Bauen einmalig SDK und Erweiterungen installieren:

    flatpak install --user flathub org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.ldc//26.08 org.freedesktop.Sdk.Extension.llvm22//26.08

Danach im Ordner packaging/flatpak bauen und starten:

    flatpak-builder --user --install --force-clean build-dir io.github.UIMSolutions.UIMStudio.yml
    flatpak run io.github.UIMSolutions.UIMStudio

Eine Datei zum Weitergeben erzeugen. Beim Installieren lädt Flatpak die Laufzeitumgebung von Flathub.

    flatpak-builder --force-clean --repo=repo build-dir io.github.UIMSolutions.UIMStudio.yml
    flatpak build-bundle repo uim-studio.flatpak io.github.UIMSolutions.UIMStudio --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo
    flatpak install --user uim-studio.flatpak

Nach Änderungen an dub.selections.json die Quellenliste mit python3 update-dub-sources.py erneuern.

Die App hat keinen Zugriff auf Netzwerk und Dateien. Daten und Konfiguration liegen unter ~/.var/app/io.github.UIMSolutions.UIMStudio in data/uim-studio und config/uim-studio/config.json. Weitere Rechte vergibst du selbst:

| Zweck | Befehl |
| --- | --- |
| Lokale DUB-Pakete verwenden | flatpak override --user --filesystem=~/.dub/packages:ro io.github.UIMSolutions.UIMStudio |
| Ordner freigeben, zusätzlich zu access.read | flatpak override --user --filesystem=~/Daten:ro io.github.UIMSolutions.UIMStudio |
| Netzwerk, zusätzlich zu access.network | flatpak override --user --share=network io.github.UIMSolutions.UIMStudio |
| Auf den Debugger verzichten | flatpak override --user --disallow=devel io.github.UIMSolutions.UIMStudio |
| DMD ergänzen | flatpak install --user flathub org.freedesktop.Sdk.Extension.dmd//26.08 |

## Isolierung

Compiler, Programme und Debugger laufen in Bubblewrap ohne Netzwerk und ohne Zugriff auf das Benutzerverzeichnis. In der Flatpak-App übernimmt das Flatpak-Portal diese Aufgabe. Erforderlich sind /usr/bin/bwrap und /usr/bin/prlimit, zum Debuggen zusätzlich gdb. Sichtbar sind /usr, die Verzeichnisse aus build.mounts und lesend ~/.dub/packages. DUB lädt nichts nach. Abhängigkeiten vorher mit dub fetch holen.

Grenzen je Befehl sind 8 GiB Adressraum, 512 MiB je Datei, 256 KiB Ausgabe und die eingestellten Laufzeiten. Es läuft immer nur ein Vorgang gleichzeitig.

Mit STUDIO_SANDBOX=off laufen Compiler und Programme mit allen Rechten des Benutzers. Nur für eigenen Code verwenden.

### Freigaben

Programme bekommen nur, was in der Konfiguration unter access steht und beim Start mit „Freigaben für diesen Start verwenden“ eingeschaltet wird. Das gilt für Starten, Debuggen, Benchmarks und Profile, nicht für Compiler und Tests. Projekte und Vorlagen können keine Freigaben erteilen.

    "access": {"network": false, "read": "~/Daten", "write": "/srv/ausgabe"}

Mehrere Ordner trennt ein Doppelpunkt. Im Programm haben sie denselben Pfad. Systemordner, das Datenverzeichnis des Studios und seine Konfiguration lassen sich nicht freigeben.

Das Netzwerk umfasst auch Dienste auf diesem Rechner und abstrakte Sockets, unter X11 möglicherweise die grafische Oberfläche. Deshalb verlangt der Server dann einen Zugangsschlüssel.

### Zugangsschlüssel

Ohne Schlüssel erreichen alle Programme und Benutzer dieses Rechners den Server. Mit STUDIO_TOKEN=auto erzeugt jeder Start einen neuen und zeigt die vollständige Adresse an. Ein eigener Schlüssel braucht mindestens 16 Buchstaben, Ziffern oder Bindestriche. Skripte senden ihn im Header Authorization: Bearer.

Unter Ubuntu ab 23.10 kann AppArmor Bubblewrap blockieren. Dann ein AppArmor-Profil für /usr/bin/bwrap einrichten.

## Konfiguration

Der Server liest config/default.json oder die Datei aus STUDIO_CONFIG, im Desktop-Modus stattdessen die Konfiguration des Benutzers. Umgebungsvariablen haben Vorrang.

| Einstellung | Umgebungsvariable | Standard |
| --- | --- | --- |
| server.port | STUDIO_PORT | 8787 |
| server.tlsCertificate | STUDIO_TLS_CERTIFICATE | leer |
| server.tlsKey | STUDIO_TLS_KEY | leer |
| server.token | STUDIO_TOKEN | leer, sonst auto oder eigener Schlüssel |
| access.network | STUDIO_ACCESS_NETWORK | false |
| access.read | STUDIO_ACCESS_READ | leer, Ordner mit Doppelpunkt getrennt |
| access.write | STUDIO_ACCESS_WRITE | leer, Ordner mit Doppelpunkt getrennt |
| storage.type | STUDIO_STORAGE | filesystem, sonst memory |
| storage.path | STUDIO_STORAGE_PATH | data |
| build.sandbox | STUDIO_SANDBOX | required, sonst off |
| build.mounts | STUDIO_BUILD_MOUNTS | leer, absolute Pfade mit Doppelpunkt getrennt |
| build.buildTimeout | STUDIO_BUILD_TIMEOUT | 120 Sekunden |
| build.runTimeout | STUDIO_RUN_TIMEOUT | 10 Sekunden |
| logging.level | STUDIO_LOG_LEVEL | info, sonst debug, warn oder error |

Compiler außerhalb von /usr brauchen einen Eintrag in build.mounts und müssen im PATH stehen oder mit absolutem Pfad angegeben sein.

Ein weiterer Compiler braucht nur einen Eintrag unter compilers. Ohne build wird er über DUB verwendet. Die Sprache muss unter Sprachen angelegt sein.

    {"id": "gcc", "name": "GCC", "language": "c", "executable": "gcc",
     "build": ["{executable}", "-g", "-o", "{output}", "{sources}"]}

Platzhalter sind {executable}, {mode}, {output} und {sources}. Ein optionaler Befehl test ermöglicht den Testlauf.

## API

| Aufruf | Ergebnis |
| --- | --- |
| GET /api/v1/snapshots/ | Liste der Namen |
| POST /api/v1/snapshots/{name} | 201 angelegt, 409 belegt, 400 ungültig |
| GET /api/v1/snapshots/{name} | Projektdateien oder 404 |
| GET /api/v1/languages | Liste der Sprachen |
| POST /api/v1/languages | 201 angelegt, 409 Kennung oder Endung belegt |
| PUT /api/v1/languages/{id} | Sprache geändert, 409 bei mitgelieferten |
| DELETE /api/v1/languages/{id} | Sprache gelöscht, 409 bei mitgelieferten |
| GET, POST /api/v1/snippets | Liste der Snippets, neues Snippet wie bei Sprachen |
| PUT, DELETE /api/v1/snippets/{id} | Snippet ändern oder löschen wie bei Sprachen |
| GET, POST /api/v1/templates | Liste der Vorlagen ohne Dateien, neue Vorlage |
| GET, PUT, DELETE /api/v1/templates/{id} | Vorlage mit Dateien lesen, ändern oder löschen |
| POST /api/v1/templates/{id}/projects | Dateien eines neuen Projekts für den Namen in name |
| POST /api/v1/recipes | Umgewandelte Paketbeschreibung, 409 bei gleichem Format |
| GET /api/v1/compilers | Compiler mit Verfügbarkeit und Version |
| GET /api/v1/sandbox | Art der Isolierung und Freigaben |
| POST /api/v1/builds | Ergebnis von Build und Programm mit Diagnosen |
| POST /api/v1/benchmarks | Messwerte in Mikrosekunden je Compiler |
| POST /api/v1/profiles | Teuerste Funktionen, 400 wenn der Compiler kein Profil liefert |
| POST /api/v1/debug | 201 Sitzung gestartet, 422 Build fehlgeschlagen |
| POST /api/v1/debug/{session}/{command} | Neuer Zustand der Sitzung |
| POST /api/v1/analysis | Module, Deklarationen und Probleme |
| POST /api/v1/documentation | Dokumentation als Markdown |

Alle API-Aufrufe benötigen den Header X-UIM-Studio mit dem Wert 1. POST und PUT erwarten application/json. Ungültige Angaben ergeben 400, unbekannte Namen 404. 503 bedeutet, dass ein Compiler fehlt oder ein anderer Vorgang läuft.

Eine Sicherung ist ein Objekt aus relativen Pfaden und Textinhalten. Maximal 256 Dateien und 1 MiB pro Sicherung einschließlich JSON. source/app.d und dub.json oder dub.sdl sind erforderlich. Auch unfertige Dateien können gesichert werden.

Eine Sprache hat die Felder id, name, extensions, editorMode und fileTemplate. Ein Snippet hat id, name, language, prefix und text, ohne language gilt es für alle Sprachen. Eine Vorlage hat id, name, description und files.

Builds, Benchmarks, Profile, Debugger, Analyse, Dokumentation und recipes erwarten das Projekt mit name und files. Für files gelten dieselben Regeln wie für Sicherungen. Weitere Felder:

| Feld | Aufruf | Bedeutung |
| --- | --- | --- |
| compiler | builds, profiles, debug | Kennung aus /api/v1/compilers |
| action | builds | compile, run oder test |
| compilers | benchmarks | Liste von Kennungen |
| runs | benchmarks | 3 bis 100 Läufe, ohne Angabe 10 |
| kind | profiles | time oder memory |
| mode | builds, benchmarks | debug oder release |
| arguments | builds, benchmarks, profiles, debug | Liste von Programmargumenten |
| input | builds, benchmarks, profiles, debug | Standardeingabe, höchstens 64 KiB |
| format | recipes | Zielformat json oder sdl |
| access | builds, benchmarks, profiles, debug | true verwendet die Freigaben |
| breakpoints | debug | Liste wie source/app.d:12 |

Befehle des Debuggers sind next, step, finish, continue, pause und stop.

## Architektur

Die Schichten liegen unter source/uim/studio. presentation enthält die JSON-Schnittstelle (rest) und die HTML-Fragmente für htmx (web, Vorlagen in views). application enthält die Anwendungsfälle, domain die Regeln ohne Ein- und Ausgabe. ports beschreibt die Schnittstellen nach außen, persistence und infrastructure implementieren sie. container.d verbindet alles.
