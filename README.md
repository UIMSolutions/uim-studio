cd 

# UIM Studio

Lokale Entwicklungsumgebung für die Programmiersprache D. UIM Studio läuft im Browser oder in einem eigenen Fenster und kann D-Projekte bearbeiten, bauen, debuggen, messen, analysieren und dokumentieren. Compiler und Programme laufen dabei in einer Sandbox.

Stand: Version 0.2.0 in Entwicklung, nur für Linux. Gedacht für einen einzelnen Benutzer auf dem eigenen Rechner oder, mit Benutzerkonten, für mehrere Mandanten auf einem Server.

## Inhalt

- [Schnellstart](#schnellstart)
- [Betriebsarten](#betriebsarten)
- [Funktionen](#funktionen)
- [Sicherheit](#sicherheit)
- [Konfiguration](#konfiguration)
- [API](#api)
- [Entwicklung](#entwicklung)
- [Architektur](#architektur)
- [Ausblick](#ausblick)
- [Lizenz](#lizenz)

## Schnellstart

Zum Bauen sind LDC oder DMD und DUB nötig. Damit das Studio selbst Programme übersetzen und debuggen kann, braucht es außerdem `/usr/bin/bwrap` (Bubblewrap), `/usr/bin/prlimit` und `gdb`. Der erste Build lädt Abhängigkeiten aus dem Netz, sofern sie nicht im DUB-Cache liegen.

```sh
dub build --compiler=ldc2
./bin/uim-studio
```

Danach [http://127.0.0.1:8787](http://127.0.0.1:8787) öffnen. Das Beispielprojekt ist bereits geladen, F5 öffnet die Build-Ansicht, ein weiteres F5 übersetzt und startet es.

## Betriebsarten

|                                      | Statisch                           | Server               | Desktop                        | Flatpak                                          |
| ------------------------------------ | ---------------------------------- | -------------------- | ------------------------------ | ------------------------------------------------ |
| Start                                | beliebiger Webserver für `dist` | `./bin/uim-studio` | `./bin/uim-studio --desktop` | `flatpak run io.github.UIMSolutions.UIMStudio` |
| Oberfläche                          | Browser                            | Browser              | eigenes Fenster                | eigenes Fenster                                  |
| Adresse                              | frei wählbar                      | `127.0.0.1:8787`   | `127.0.0.1:8788`             | nur innerhalb der App                            |
| Bearbeiten, Suchen, ZIP-Export       | ja                                 | ja                   | ja                             | ja                                               |
| Bauen, Debuggen, Messen, Analysieren | nein                               | ja                   | ja                             | ja                                               |
| Zugangsschlüssel                    | –                                 | wahlweise            | immer                          | immer                                            |
| Isolierung der Programme             | –                                 | Bubblewrap           | Bubblewrap                     | Flatpak-Portal                                   |

Projekte liegen im localStorage des Browsers oder Fensters. Dieser Speicher ist je Adresse und Port getrennt, daher zeigt ein anderer Port andere Projekte. Nur einen Tab gleichzeitig verwenden und Projekte vor dem Löschen von Browserdaten als ZIP oder auf dem Server sichern. Ein ZIP lässt sich noch nicht wieder einlesen.

### Statisch

Benötigt keinen Build und kein CDN, alle Bibliotheken liegen mit ihren Lizenztexten unter `dist/vendor`.

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory dist
```

„Prüfen“ kontrolliert hier nur die JSON-Syntax, zwei Felder der Paketbeschreibung und per Textmuster den Einstiegspunkt. Kommentare können das Ergebnis verfälschen.

### Server

Das Datenbank-Symbol oben sichert ein Projekt auf dem Server oder öffnet eine Sicherung als neues Projekt. Jede Sicherung braucht einen freien Namen, vorhandene werden nie überschrieben. Ist der Projektname beim Öffnen schon vergeben, erhält das Projekt eine Nummer.

Die Daten liegen unter `data`. Das Dateisystem muss Hardlinks unterstützen.

#### Mehrere Benutzer

Mit Benutzerkonten können mehrere Personen das Studio nutzen, getrennt nach Mandanten:

```sh
STUDIO_ACCOUNTS=true ./bin/uim-studio
```

Der erste Start legt den Mandanten `default` mit dem Benutzer `admin` an und zeigt dessen Passwort einmalig im Terminal. `STUDIO_ADMIN_PASSWORD` gibt es stattdessen vor, mit mindestens 10 Zeichen. Wer nur eine Person ist, braucht keine Konten.

| Rolle | Darf |
| --- | --- |
| Benutzer | Eigene Projekte anlegen und in freigegebenen mitarbeiten |
| Admin | Zusätzlich Benutzer und Gruppen des eigenen Mandanten sowie alle dort abgelegten Projekte verwalten |
| Betreiber | Zusätzlich Mandanten anlegen, sperren und deren Konten verwalten. Projekte anderer Mandanten sieht er im Studio nicht. |

Die Verwaltung ist das Schild links in der Leiste. Gesperrte Benutzer und Mandanten verlieren den Zugang sofort. Wird ein Benutzer gelöscht, gehen seine abgelegten Projekte an einen Admin über, Sicherungen und Token werden entfernt.

| Bereich | Gilt für |
| --- | --- |
| Projekte im Browser, Sicherungen, GitHub-Token, Builds, Debugger | den Benutzer |
| Sprachen, Snippets, Vorlagen, Benutzer, Gruppen, abgelegte Projekte | den Mandanten |

#### Gemeinsame Projekte

Unter „Zusammenarbeit“ legt „Auf dem Server ablegen“ das aktuelle Projekt auf den Server. Danach lassen sich Benutzer und Gruppen des Mandanten hinzufügen, mit dem Recht „lesen“, „bearbeiten“ oder „verwalten“. Sie finden das Projekt oben über den Projektnamen.

- Strg+S überträgt die Änderungen. Änderungen anderer erscheinen innerhalb von etwa zehn Sekunden.
- Haben zwei Personen dieselbe Datei geändert, fragt das Studio vor dem Überschreiben. Gleichzeitiges Schreiben in derselben Datei wie in einem Online-Dokument gibt es nicht.
- Bei mehreren Rechten, zum Beispiel über Gruppen, gilt das höchste.

#### Erreichbar im Netzwerk

Der Server hört nur auf `127.0.0.1`. Andere Rechner erreichen ihn am besten über einen Reverse Proxy mit HTTPS auf derselben Maschine, der den Header `Host` unverändert weitergibt:

```sh
STUDIO_ACCOUNTS=true STUDIO_PUBLIC_URL=https://studio.example.org ./bin/uim-studio
```

Ohne Proxy kommen `STUDIO_ADDRESS=0.0.0.0` sowie Zertifikat und Schlüssel hinzu. Der Server verlangt für andere Adressen als `127.0.0.1` Benutzerkonten und eine öffentliche Adresse mit HTTPS. Vorher den Abschnitt [Benutzerkonten](#benutzerkonten) lesen.

### Desktop

Benötigt WebKitGTK 6.0 und GTK 4, unter Ubuntu das Paket `libwebkitgtk-6.0-4`. Der Serverbetrieb braucht beides nicht.

- Das Schließen des Fensters beendet auch den Server.
- Daten liegen unter `~/.local/share/uim-studio`, die optionale Konfiguration unter `~/.config/uim-studio/config.json`.
- Das Fenster zeigt nur das Studio selbst, keine anderen Webseiten oder lokalen Dateien. Angeklickte Links ins Web öffnen sich im Browser. Downloads fragen nach dem Speicherort.
- Je Datenverzeichnis läuft nur ein Fenster.

#### Projekte in Ordnern

Neben den Projekten im Fenster lassen sich auch Projekte auf der Festplatte bearbeiten: oben auf den Projektnamen klicken und „Ordner öffnen …“ wählen. Der Ordner braucht `dub.json` oder `dub.sdl`.

- Strg+S oder das Speichern-Symbol schreibt in den Ordner. Bis dahin bleiben Änderungen im Fenster erhalten, auch nach einem Neustart.
- Änderungen anderer Programme erscheinen, sobald das Fenster wieder aktiv wird. Wurde dieselbe Datei auf beiden Seiten geändert, fragt das Studio vor dem Überschreiben.
- Gebaut wird eine Kopie mit dem Stand aus dem Editor. Programme und Build-Ergebnisse landen nicht im Ordner. Pakete außerhalb des Ordners, zum Beispiel `path="../lib"`, fehlen dabei.
- Geladen werden bis zu 240 Textdateien mit zusammen 896 KiB, D-Quellen zuerst. Versteckte Dateien und `node_modules` werden übergangen, Links und Binärdateien nicht geladen. Das Studio nennt Dateien, die fehlen.
- `"access": {"folders": false}` schaltet die Funktion ab. Im Serverbetrieb ist sie aus. Mit `true` verlangt der Server einen Zugangsschlüssel, und der Pfad wird eingetippt.

### Flatpak

Die App enthält LDC, DUB und gdb. Zum Bauen einmalig SDK und Erweiterungen installieren:

```sh
flatpak install --user flathub org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.ldc//26.08 org.freedesktop.Sdk.Extension.llvm22//26.08
```

Danach im Ordner `packaging/flatpak` bauen und starten:

```sh
flatpak-builder --user --install --force-clean build-dir io.github.UIMSolutions.UIMStudio.yml
flatpak run io.github.UIMSolutions.UIMStudio
```

Eine Datei zum Weitergeben erzeugen und auf dem Zielrechner installieren. Beim Installieren lädt Flatpak die Laufzeitumgebung von Flathub.

```sh
flatpak-builder --force-clean --repo=repo build-dir io.github.UIMSolutions.UIMStudio.yml
flatpak build-bundle repo uim-studio.flatpak io.github.UIMSolutions.UIMStudio --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user uim-studio.flatpak
```

Die App hat keinen Zugriff auf Netzwerk und persönliche Dateien, außer auf Projektordner, die im Dialog gewählt werden. Daten und Konfiguration liegen unter `~/.var/app/io.github.UIMSolutions.UIMStudio` in `data/uim-studio` und `config/uim-studio/config.json`. Weitere Rechte vergibst du selbst:

| Zweck                                            | Befehl                                                                                       |
| ------------------------------------------------ | -------------------------------------------------------------------------------------------- |
| Lokale DUB-Pakete verwenden                      | `flatpak override --user --filesystem=~/.dub/packages:ro io.github.UIMSolutions.UIMStudio` |
| Ordner freigeben, zusätzlich zu `access.read` | `flatpak override --user --filesystem=~/Daten:ro io.github.UIMSolutions.UIMStudio`         |
| Netzwerk für GitHub und für `access.network` | `flatpak override --user --share=network io.github.UIMSolutions.UIMStudio`                 |
| Auf den Debugger verzichten                      | `flatpak override --user --disallow=devel io.github.UIMSolutions.UIMStudio`                |
| DMD ergänzen                                    | `flatpak install --user flathub org.freedesktop.Sdk.Extension.dmd//26.08`                  |

### GitHub

Repositorys lassen sich in jeder Betriebsart außer der statischen öffnen: oben auf den Projektnamen klicken und „Von GitHub öffnen …“ wählen. Öffentliche Repositorys sind ohne Anmeldung lesbar.

Für private Repositorys und zum Schreiben ein Token im Profil (links in der Leiste) speichern. Auf GitHub unter Settings → Developer settings → Personal access tokens anlegen, am besten ein „Fine-grained token“ mit dem Recht „Contents: Read and write“ nur für die benötigten Repositorys. Bei Repositorys einer Organisation muss sie beim Token als „Resource owner“ gewählt sein. Wer Dateien unter `.github/workflows` ändert, braucht zusätzlich das Recht „Workflows“. Benutzername und Passwort nimmt GitHub für Programme nicht an.

- Strg+S fragt nach einer Beschreibung und erzeugt einen Commit auf dem aktuellen oder einem neuen Branch. Pull Requests entstehen auf GitHub.
- Neue Commits anderer erscheinen, wenn das Fenster wieder aktiv wird, höchstens einmal je Minute geprüft. Bei Änderungen an derselben Datei fragt das Studio vor dem Überschreiben. Ein Commit überschreibt nie die Historie.
- Es gelten die Grenzen wie bei [Projekten in Ordnern](#projekte-in-ordnern). Nicht geladene Dateien bleiben im Repository unverändert.
- Untermodule und Git LFS werden nicht aufgelöst.
- Tokens speichert der Server nur im Desktop-Modus, mit Zugangsschlüssel oder mit Benutzerkonten.

## Funktionen

Projekte werden oben über den Projektnamen angelegt, Dateien im Explorer mit ihrem relativen Pfad. Die Projektsuche zeigt bis zu 100 Treffer. Die übrigen Werkzeuge erscheinen links in der Leiste, sobald die Seite vom lokalen Server kommt.

| Werkzeug                       | Zweck                                                                                                                       |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------- |
| Kompilieren, Starten, Debuggen | Compiler und Build-Typ wählen, Argumente und Standardeingabe angeben. Haltepunkte per Klick neben die Zeilennummer setzen. |
| Benchmarks und Profiling       | Laufzeiten vergleichen, teure Funktionen und Speicheranforderungen finden                                                   |
| Analyse                        | Module, Importe und Verwendungen aller Deklarationen                                                                        |
| Dokumentation                  | Markdown aus Ddoc-Kommentaren, als `docs/API.md` im Projekt speichern oder herunterladen                                  |
| Code-Snippets                  | Codebausteine einfügen und eigene anlegen, auch aus der Auswahl im Editor                                                  |
| Projektvorlagen                | Das aktuelle Projekt als Vorlage speichern und neue Projekte daraus anlegen                                                 |
| Sprachen                       | Sprachen für das Projekt auswählen und eigene anlegen                                                                     |
| Zusammenarbeit                 | Projekt auf dem Server ablegen und für Benutzer und Gruppen freigeben, nur mit Benutzerkonten                              |
| Verwaltung                     | Mandanten, Benutzer und Gruppen, nur für Admins                                                                            |
| Profil                         | GitHub-Token, eigenes Passwort, Abmelden                                                                                    |

Hilfe (F1) und Info stehen unten in der Leiste, auch im statischen Betrieb.

Mitgelieferte Snippets, Vorlagen und Sprachen sind nicht änderbar. Die gewählten Sprachen und der Compiler stehen im Projekt in `uim-studio.json`.

### Farben, Fehler und Warnungen

Der Editor zeigt Datentypen, Funktionen und Bezeichner in D, JavaScript und TypeScript in eigenen Farben. Er entscheidet nach der Schreibweise: Eigene Datentypen beginnen mit einem Großbuchstaben, auf Funktionen folgt eine Klammer oder in D ein Template-Argument. Aufrufe ohne Klammern sehen daher wie Bezeichner aus.

Fehler sind immer rot, Warnungen gelb. Meldungen des letzten Builds stehen in der Build-Ansicht, unter „Probleme“ und direkt unter der betroffenen Zeile.

### Markdown

Für Markdown-Dateien gibt es eine Werkzeugleiste und eine Vorschau, die mit dem Text mitläuft. Links auf Projektdateien öffnen diese im Editor. HTML zeigt die Vorschau als Text und statt Bildern deren Beschreibung, damit eine fremde Datei weder Skripte ausführen noch andere Server erreichen kann.

### Tastenkürzel

| Taste                | Wirkung                                                                  |
| -------------------- | ------------------------------------------------------------------------ |
| F1                   | Hilfe                                                                    |
| F5                   | Build-Ansicht öffnen, darin übersetzen und starten                     |
| F9                   | Block am Cursor ein- oder ausklappen                                     |
| Umschalt+F9, Strg+F9 | Alles einklappen, alles ausklappen                                       |
| Umschalt+F12         | Verwendungen des Namens am Cursor                                        |
| Strg+Leertaste       | Snippets anzeigen                                                        |
| Tab                  | Kürzel durch das Snippet ersetzen, danach zur nächsten Stelle springen |
| Strg+B, Strg+I, Strg+K | In Markdown: fett, kursiv, Link |
| Esc                  | Ausfüllen des Snippets beenden                                          |

### Werte beim Debuggen

Im angehaltenen Programm zeigt die Build-Ansicht die Variablen der aktuellen Funktion. „+“ neben einem Wert oder das Eingabefeld nimmt ihn in „Überwachte Werte“ auf. Diese Liste gehört zum Projekt und bleibt für spätere Sitzungen erhalten. Hat sich ein Wert seit dem letzten Halt geändert, ist er hervorgehoben.

| Art | Anzeige |
| --- | --- |
| Struct, Klasse | Felder zum Aufklappen, bei Klassen die des tatsächlichen Typs mit den Feldern der Basisklassen |
| `JSONValue` aus `std.json`, `Json` aus vibe.d | JSON-Text, bis 4000 Zeichen |
| Arrays, assoziative Arrays | Elemente, höchstens 50 |

Überwachen lassen sich Namen, Felder und Elemente wie `bestellung.posten[0].name` oder `daten["liste"][1]`. Aufrufe und Rechnungen sind nicht möglich, damit das Überwachen das Programm nicht verändert. Die Ansicht braucht gdb ab Version 12 mit Python, sonst erscheinen die Werte im Format von gdb. DMD beschreibt Enums unvollständig, ihr Wert fehlt dann.

### Benchmarks und Profiling

Ein Benchmark baut das Projekt und misst 3 bis 100 Läufe des ganzen Programms, wahlweise mit mehreren Compilern. Ein zusätzlicher erster Lauf zählt nicht mit. Gemessen wird innerhalb der Sandbox, der Start des Prozesses ist enthalten. Alle Läufe eines Compilers müssen zusammen innerhalb von `build.buildTimeout` enden. „Zum letzten Mal“ vergleicht mit der vorigen Messung bei gleichem Build-Typ und gleichen Eingaben, bis die Seite neu geladen wird. Für einzelne Funktionen gibt es das Snippet `bench`.

| Profil   | Zeigt                                                    | Compiler |
| -------- | -------------------------------------------------------- | -------- |
| Laufzeit | Anteil der eigenen Zeit und Zahl der Aufrufe je Funktion | DMD, LDC |
| Speicher | Stellen, an denen der Garbage Collector Speicher vergibt | DMD      |

Profile entstehen erst am Programmende, das innerhalb von `build.runTimeout` erreicht sein muss. Die Messung bremst das Programm, daher sind nur die Anteile aussagekräftig.

### Analyse

Namen werden ohne Typinferenz aufgelöst. Mehrdeutige Treffer sind markiert.

### Snippets und Vorlagen

In Snippets markiert `${1:Text}` eine Stelle zum Ausfüllen. Gleiche Nummern werden gemeinsam geändert, `${0}` ist die letzte Cursorposition.

In Vorlagen steht `{{name}}` für den Projektnamen und `{{module}}` für den Namen als D-Bezeichner. Beim Speichern eines Projekts als Vorlage wird nur der Name in der Paketbeschreibung automatisch ersetzt.

### dub.json und dub.sdl

Die Build-Ansicht wechselt zwischen beiden Formaten. DUB wandelt die Datei um, dabei gehen Kommentare und Formatierung verloren. Sind beide Dateien vorhanden, gilt `dub.json`.

## Sicherheit

Der Server ist standardmäßig nur unter `127.0.0.1` erreichbar. Außer Tokens verschlüsselt er gespeicherte Daten nicht, und er begrenzt ihre Gesamtmenge nicht. Ohne Benutzerkonten keine Portweiterleitung einrichten.

### Isolierung

Compiler, Programme und Debugger laufen ohne Netzwerk und ohne Zugriff auf das Benutzerverzeichnis. Dafür sorgt Bubblewrap, in der Flatpak-App das Flatpak-Portal.

- Mit Bubblewrap sind außer dem Projekt `/usr`, wenige Systemdateien aus `/etc`, die Verzeichnisse aus `build.mounts` und lesend `~/.dub/packages` sichtbar.
- DUB lädt nichts nach. Abhängigkeiten vorher mit `dub fetch` holen.
- Grenzen je Befehl sind 8 GiB Adressraum, 512 MiB je Datei, 256 KiB Ausgabe und die eingestellten Laufzeiten.
- Je Benutzer läuft immer nur ein Vorgang gleichzeitig, insgesamt höchstens `build.parallel`.

Unter Ubuntu ab 23.10 kann AppArmor Bubblewrap blockieren. Dann ein AppArmor-Profil für `/usr/bin/bwrap` einrichten.

> **Achtung:** Mit `STUDIO_SANDBOX=off` laufen Compiler und Programme mit allen Rechten des Benutzers. Nur für eigenen Code verwenden.

### Freigaben

Programme bekommen nur, was in der Konfiguration unter `access` steht und beim Start mit „Freigaben für diesen Start verwenden“ eingeschaltet wird. Das gilt für Starten, Debuggen, Benchmarks und Profile, nicht für Compiler und Tests. Projekte und Vorlagen können keine Freigaben erteilen.

```json
"access": {"network": false, "read": "~/Daten", "write": "/srv/ausgabe"}
```

Mehrere Ordner trennt ein Doppelpunkt. Im Programm haben sie denselben Pfad. Systemordner, das Datenverzeichnis des Studios und seine Konfiguration lassen sich nicht freigeben.

Das Netzwerk umfasst auch Dienste auf diesem Rechner und abstrakte Sockets, unter X11 möglicherweise die grafische Oberfläche. Deshalb verlangt der Server dann einen Zugangsschlüssel.

### Zugangsschlüssel

Ohne Schlüssel erreichen alle Programme und Benutzer dieses Rechners den Server. Mit `STUDIO_TOKEN=auto` erzeugt jeder Start einen neuen und zeigt die vollständige Adresse an. Ein eigener Schlüssel braucht mindestens 16 Buchstaben, Ziffern oder Bindestriche. Skripte senden ihn im Header `Authorization: Bearer`.

### Benutzerkonten

- Passwörter werden mit scrypt gespeichert. Nach fünf Fehlversuchen verdoppelt sich die Wartezeit jeweils, bis fünf Minuten. Hinter einem Proxy zählen alle Anmeldungen als ein Rechner, dort kann jemand einen fremden Benutzer so kurzzeitig aussperren.
- Eine Sitzung endet nach zwölf Stunden ohne Anfrage, beim Neustart des Servers, bei neuem Passwort und bei Sperrung.
- Mit Konten sind `server.token`, `access.folders`, `access.write` und `STUDIO_SANDBOX=off` nicht erlaubt. `access.read` und `access.network` gelten für alle Mandanten.
- Alle Mandanten teilen sich einen Prozess, einen Systembenutzer und den Kernel. Bubblewrap trennt ihre Programme, ersetzt aber keine virtuellen Maschinen. Personen, denen du nicht vertraust, brauchen getrennte Installationen.
- Browserdaten bleiben nach dem Abmelden auf dem Rechner. An gemeinsam genutzten Rechnern getrennte Browserprofile verwenden.
- Es gibt kein Protokoll der Zugriffe und keine Zwei-Faktor-Anmeldung.

### GitHub-Token

Das Token liegt mit AES-256-GCM verschlüsselt unter `storage.path`, der Schlüssel dazu in `secret.key` im selben Ordner. Wer den ganzen Ordner lesen kann, kann auch das Token lesen. Der Schlüssel schützt also nur einzelne Dateien, zum Beispiel in einer Sicherungskopie ohne `secret.key`. Das Studio zeigt ein Token nie wieder an, gibt es nicht an Programme weiter und sendet es nur an die Adresse aus `github.api`.

## Konfiguration

Der Server liest `config/default.json` oder die Datei aus `STUDIO_CONFIG`. Im Desktop-Modus gilt ohne `STUDIO_CONFIG` die Konfiguration des Benutzers. Umgebungsvariablen haben Vorrang.

| Einstellung               | Umgebungsvariable          | Standard           | Werte                                    |
| ------------------------- | -------------------------- | ------------------ | ---------------------------------------- |
| `server.port`           | `STUDIO_PORT`            | 8787, Desktop 8788 | Portnummer                               |
| `server.tlsCertificate` | `STUDIO_TLS_CERTIFICATE` | leer               | Pfad, nur zusammen mit `server.tlsKey` |
| `server.tlsKey`         | `STUDIO_TLS_KEY`         | leer               | Pfad                                     |
| `server.token`          | `STUDIO_TOKEN`           | leer               | `auto` oder eigener Schlüssel         |
| `server.address`        | `STUDIO_ADDRESS`         | `127.0.0.1`      | IP-Adresse, siehe [Netzwerk](#erreichbar-im-netzwerk) |
| `server.publicUrl`      | `STUDIO_PUBLIC_URL`      | leer               | Adresse im Browser, zum Beispiel `https://studio.example.org` |
| `accounts.enabled`      | `STUDIO_ACCOUNTS`        | `false`          | `true`, `false`, im Desktop-Modus immer `false` |
| `accounts.adminPassword` | `STUDIO_ADMIN_PASSWORD` | leer               | Passwort für den ersten Start, leer erzeugt eines |
| `github.api`            | `STUDIO_GITHUB_API`      | `https://api.github.com` | Für GitHub Enterprise `https://…/api/v3` |
| `github.certificates`   | `STUDIO_GITHUB_CERTIFICATES` | leer           | Datei mit vertrauenswürdigen Zertifikaten, leer für die des Systems |
| `access.network`        | `STUDIO_ACCESS_NETWORK`  | `false`          | `true`, `false`                      |
| `access.read`           | `STUDIO_ACCESS_READ`     | leer               | Ordner, mit Doppelpunkt getrennt         |
| `access.write`          | `STUDIO_ACCESS_WRITE`    | leer               | Ordner, mit Doppelpunkt getrennt         |
| `access.folders`        | `STUDIO_ACCESS_FOLDERS`  | `false`, Desktop `true` | `true`, `false`                 |
| `storage.type`          | `STUDIO_STORAGE`         | `filesystem`     | `filesystem`, `memory`               |
| `storage.path`          | `STUDIO_STORAGE_PATH`    | `data`           | Ordner                                   |
| `build.sandbox`         | `STUDIO_SANDBOX`         | `required`       | `required`, `off`                    |
| `build.mounts`          | `STUDIO_BUILD_MOUNTS`    | leer               | Ordner, mit Doppelpunkt getrennt         |
| `build.buildTimeout`    | `STUDIO_BUILD_TIMEOUT`   | 120                | 1 bis 3600 Sekunden                      |
| `build.runTimeout`      | `STUDIO_RUN_TIMEOUT`     | 10                 | 1 bis 3600 Sekunden                      |
| `build.parallel`        | `STUDIO_BUILD_PARALLEL`  | 4                  | 1 bis 64 gleichzeitige Vorgänge aller Benutzer |
| `logging.level`         | `STUDIO_LOG_LEVEL`       | `info`           | `debug`, `info`, `warn`, `error` |

### Compiler

DMD, LDC und GDC sind eingetragen. Compiler außerhalb von `/usr` brauchen einen Eintrag in `build.mounts` und müssen im `PATH` stehen oder mit absolutem Pfad angegeben sein.

Ein weiterer Compiler braucht nur einen Eintrag unter `compilers`. Ohne `build` wird er über DUB verwendet. Seine Sprache muss unter Sprachen angelegt sein.

```json
{"id": "gcc", "name": "GCC", "language": "c", "executable": "gcc",
 "build": ["{executable}", "-g", "-o", "{output}", "{sources}"]}
```

Platzhalter sind `{executable}`, `{mode}`, `{output}` und `{sources}`. Ein optionaler Befehl `test` ermöglicht den Testlauf.

## API

Alle Pfade beginnen mit `/api/v1`. Jeder Aufruf benötigt den Header `X-UIM-Studio: 1`, POST und PUT mit Inhalt außerdem `Content-Type: application/json`.

```sh
curl -H 'X-UIM-Studio: 1' http://127.0.0.1:8787/api/v1/compilers
```

| Aufruf                               | Ergebnis                                                                                             |
| ------------------------------------ | ---------------------------------------------------------------------------------------------------- |
| `GET /snapshots/`                  | Namen der Sicherungen                                                                                |
| `GET /snapshots/{name}`            | Projektdateien                                                                                       |
| `POST /snapshots/{name}`           | 201 angelegt, 409 Name belegt                                                                        |
| `POST /folders/read`              | Projekt aus dem Ordner in `path`: `name`, `files`, `versions` und nicht geladene Dateien in `skipped` |
| `POST /folders/write`             | Neue `versions`, 409 wenn eine Datei inzwischen geändert wurde |
| `GET, POST /languages`             | Liste der Sprachen, neue Sprache                                                                     |
| `PUT, DELETE /languages/{id}`      | Sprache ändern, löschen                                                                            |
| `GET, POST /snippets`              | Liste der Snippets, neues Snippet                                                                    |
| `PUT, DELETE /snippets/{id}`       | Snippet ändern, löschen                                                                            |
| `GET, POST /templates`             | Liste der Vorlagen ohne Dateien, neue Vorlage                                                        |
| `GET, PUT, DELETE /templates/{id}` | Vorlage mit Dateien lesen, ändern, löschen                                                         |
| `POST /templates/{id}/projects`    | Dateien eines neuen Projekts für den Namen in `name`                                              |
| `POST /recipes`                    | Umgewandelte Paketbeschreibung, 409 bei gleichem Format                                              |
| `GET /compilers`                   | Compiler mit Verfügbarkeit und Version                                                              |
| `GET /sandbox`                     | Art der Isolierung und Freigaben                                                                     |
| `POST /builds`                     | Ergebnis von Build und Programm mit Diagnosen                                                        |
| `POST /benchmarks`                 | Messwerte in Mikrosekunden je Compiler                                                               |
| `POST /profiles`                   | Teuerste Funktionen, 400 wenn der Compiler kein Profil liefert                                       |
| `POST /debug`                      | 201 Sitzung gestartet, 422 Build fehlgeschlagen                                                      |
| `POST /debug/{session}/{command}`  | Neuer Zustand der Sitzung nach `next`, `step`, `finish`, `continue`, `pause`, `inspect` oder `stop` |
| `PUT /debug/{session}/watches`   | Zustand der Sitzung mit den neuen überwachten Werten aus `watches` |
| `POST /analysis`                   | Module, Deklarationen und Probleme                                                                   |
| `POST /documentation`              | Dokumentation als Markdown                                                                           |

Profil und GitHub:

| Aufruf | Ergebnis |
| --- | --- |
| `GET /profile` | Mandant, Benutzer, Rolle und GitHub-Name oder `null` |
| `PUT, DELETE /profile/github` | Token aus `token` prüfen und speichern, entfernen |
| `GET /github/repositories` | Repositorys, auf die das Token Zugriff hat |
| `POST /github/branches` | Namen der Branches von `repository` |
| `POST /github/read` | Dateien aus `repository` und `branch` wie bei `folders/read`, dazu `commit`. Ohne Dateien, wenn `known` der neueste Commit ist. |
| `POST /github/commit` | Commit aus `repository`, `branch`, `message` und `changes`, mit `target` auf einem neuen Branch |

Nur mit Benutzerkonten. Die Anmeldung ist `POST /login` mit den Formularfeldern `tenant`, `user` und `password`, danach gilt das Cookie der Antwort.

| Aufruf | Ergebnis |
| --- | --- |
| `POST /session/logout` | Sitzung beendet |
| `PUT /profile/password` | Passwort aus `password` gesetzt, `current` ist das bisherige |
| `GET, POST /tenants` | Mandanten, neuer Mandant mit `id`, `name`, `admin`, `password` |
| `PUT /tenants/{id}` | Name und `isDisabled` ändern |
| `GET, POST /users` | Benutzer, neuer Benutzer mit `id`, `name`, `password`, `role` |
| `PUT, DELETE /users/{id}` | Benutzer ändern, löschen. `role` ist `member`, `admin` oder `operator`. |
| `GET, POST /groups` | Gruppen, neue Gruppe mit `id`, `name`, `members` |
| `PUT, DELETE /groups/{id}` | Gruppe ändern, löschen |
| `GET, POST /projects` | Sichtbare Projekte, neues Projekt aus `name` und `files` |
| `GET, DELETE /projects/{id}` | Projekt mit Dateien lesen, löschen |
| `GET /projects/{id}/state` | Projekt ohne Dateien, `revision` steigt mit jeder Änderung |
| `POST /projects/{id}/write` | Wie `folders/write`, ohne `path` |
| `PUT /projects/{id}/members` | Mitglieder aus `members` mit `id`, `isGroup` und `right`: `read`, `write` oder `manage` |

Bei Benutzern und Gruppen wählt der Betreiber mit `?tenant=` einen anderen Mandanten.

| Status | Bedeutung                                                            |
| ------ | -------------------------------------------------------------------- |
| 201    | Angelegt                                                             |
| 400    | Ungültige Angaben                                                   |
| 401    | Zugangsschlüssel oder Anmeldung fehlt oder ist falsch               |
| 403    | Header `X-UIM-Studio` fehlt, falscher Host, fremde Herkunft oder fehlendes Recht |
| 404    | Unbekannter Name                                                     |
| 409    | Name, Kennung oder Dateiendung belegt, Eintrag mitgeliefert oder Datei inzwischen geändert |
| 415    | Inhalt ist kein JSON                                                 |
| 503    | Compiler oder Sandbox fehlt, oder ein anderer Vorgang läuft         |

### Daten

| Objekt    | Felder                                                                                              |
| --------- | --------------------------------------------------------------------------------------------------- |
| Sicherung | Relative Pfade mit ihren Textinhalten                                                               |
| Sprache   | `id`, `name`, `extensions`, `editorMode`, `fileTemplate`                                  |
| Snippet   | `id`, `name`, `language`, `prefix`, `text`. Ohne `language` gilt es für alle Sprachen. |
| Vorlage   | `id`, `name`, `description`, `files`                                                        |
| Projekt   | `name`, `files`                                                                                 |

Projekte und Sicherungen haben höchstens 256 Dateien und 1 MiB einschließlich JSON. `dub.json` oder `dub.sdl` ist erforderlich. Auch unfertige Dateien können gesichert werden.

`folders/write` erwartet `path` und `changes`. Jede Änderung hat `file`, `content` und die `version`, auf der sie beruht. Ohne `content` wird die Datei gelöscht. `"force": true` überschreibt fremde Änderungen.

Builds, Benchmarks, Profile, Debugger, Analyse, Dokumentation und `recipes` erwarten ein Projekt. Weitere Felder:

| Feld            | Aufruf                              | Bedeutung                          |
| --------------- | ----------------------------------- | ---------------------------------- |
| `compiler`    | builds, profiles, debug             | Kennung aus `/compilers`         |
| `action`      | builds                              | `compile`, `run` oder `test` |
| `compilers`   | benchmarks                          | Liste von Kennungen                |
| `runs`        | benchmarks                          | 3 bis 100 Läufe, ohne Angabe 10   |
| `kind`        | profiles                            | `time` oder `memory`           |
| `mode`        | builds, benchmarks                  | `debug` oder `release`         |
| `arguments`   | builds, benchmarks, profiles, debug | Liste von Programmargumenten       |
| `input`       | builds, benchmarks, profiles, debug | Standardeingabe, höchstens 64 KiB |
| `access`      | builds, benchmarks, profiles, debug | `true` verwendet die Freigaben   |
| `breakpoints` | debug                               | Liste wie `source/app.d:12`      |
| `watches`     | debug                               | Liste wie `item.data["list"][1]`, höchstens 50 |
| `format`      | recipes                             | Zielformat `json` oder `sdl`   |

## Entwicklung

### Verzeichnisse

| Pfad                  | Inhalt                                  |
| --------------------- | --------------------------------------- |
| `source`            | Server und Desktop-Fenster in D         |
| `views`             | Diet-Vorlagen der HTML-Fragmente        |
| `views/gdb`          | Skript, das im Debugger D-Werte liest  |
| `dist`              | Oberfläche im Browser mit Bibliotheken |
| `config`            | Standardkonfiguration                   |
| `packaging/flatpak` | Manifest und Metadaten der Flatpak-App  |
| `tests`             | Tests der Oberfläche und der API       |

### Tests

```sh
node --test tests/*.test.cjs             # Oberfläche, Node.js ab Version 20
sha256sum --check tests/vendor.sha256    # Bibliotheken unverändert
dub test --compiler=ldc2                 # Unit-Tests
python3 tests/snapshot_api.py            # Sicherungen, braucht den freien Port 8787
python3 tests/studio_api.py              # Werkzeuge, braucht gcc, gdb, Bubblewrap und einen D-Compiler
python3 tests/accounts_api.py            # Konten, Freigaben und GitHub mit einem Ersatzserver, braucht openssl
```

Die Python-Tests verwenden das zuvor gebaute Programm. `studio_api.py` prüft alle verfügbaren Compiler. Schneller geht es mit einem Aufruf je Compiler in getrennten Terminals, zum Beispiel mit `STUDIO_TEST_COMPILERS=ldc2` und `STUDIO_TEST_COMPILERS=dmd`. Die CI führt alle Tests mit den aktuellen Versionen von DMD und LDC aus, baut aber das Flatpak-Paket nicht.

Manueller Test im Browser mit einem separaten Profil:

1. Im Beispielprojekt `dub.json` öffnen und vor der ersten Klammer ein x eingeben.
2. Die Problemliste muss ungültiges JSON melden. Nach einem Neuladen muss der Fehler erhalten bleiben.
3. Das x entfernen und die leere Problemliste prüfen.
4. Ein zweites Projekt erstellen, eine Datei unter `source/domain` anlegen und per Projektsuche öffnen.
5. ZIP exportieren und den Inhalt mit dem Projekt vergleichen.

### Abhängigkeiten

Der Server verwendet vibe.d 0.10.7, UIM Foundation 0.3.0, UIM Framework 26.12.4 und libdparse 0.25.1. Die Oberfläche verwendet CodeMirror 5.65.20, Tabler 1.7.3, htmx 2.0.11, Lucide 0.468.0, fflate 0.8.2 und markdown-it 15.3.0.

Nach Änderungen an `dub.selections.json` in `packaging/flatpak` die Quellenliste mit `python3 update-dub-sources.py` erneuern.

## Architektur

Hexagonale Architektur unter `source/uim/studio`: Die Fachregeln kennen weder Webserver noch Dateisystem oder Compiler.

| Schicht                             | Aufgabe                                                                                                              |
| ----------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `presentation`                    | JSON-Schnittstelle (`rest`), HTML-Fragmente für htmx (`web`), Zugangsprüfung (`http`), Fenster (`desktop`) |
| `application`                     | Anwendungsfälle                                                                                                     |
| `domain`                          | Regeln ohne Ein- und Ausgabe                                                                                         |
| `ports`                           | Schnittstellen nach außen                                                                                           |
| `persistence`, `infrastructure` | Implementierungen der Ports für Dateien, Compiler, Debugger und Parser                                              |
| `container.d`                     | Verbindet Anwendungsfälle und Implementierungen                                                                     |

Ausführlich beschrieben in:

- [UML.md](UML.md): Anwendungsfälle, Klassen, Abläufe, Zustände und Verteilung als UML-Diagramme
- [NAFv41.md](NAFv41.md): Architekturbeschreibung nach dem NATO Architecture Framework 4.1

## Ausblick

Für semantische Diagnosen ist serve-d per LSP vorgesehen. Eine Anbindung von uim-developer soll nur fest definierte Aktionen anbieten.

## Lizenz

Apache License 2.0, siehe [LICENSE](LICENSE). Die Bibliotheken unter `dist/vendor` haben eigene Lizenzen, deren Texte dort liegen.
