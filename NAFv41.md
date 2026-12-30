12
# UIM Studio nach NAF 4.1

Architekturbeschreibung von UIM Studio 0.2.0 nach dem Raster des [NATO Architecture Framework 4.1](https://www.nato.int/content/dam/nato/webready/documents/publications-and-reports/NATO-Architecture-Framework-v4-1-en.pdf) (Dokumentversion 2026.03). Sie richtet sich an alle, die das Studio einordnen, betreiben, prüfen oder weiterentwickeln.

NAF verlangt keine vollständige Abdeckung, sondern eine Auswahl passender Sichten. Dieses Dokument verwendet Namen und Zweck der Sichten aus NAF 4.1, aber eine vereinfachte Darstellung in Tabellen und Mermaid-Diagrammen. Es ist kein formales Modell in UAF oder ArchiMate und wurde nicht auf Konformität geprüft. UIM Studio hat keinen militärischen Bezug.

Grundlage sind Quelltext, Konfiguration und [README](README.md). Vision und Fähigkeiten sind daraus abgeleitet und vom Projektverantwortlichen bestätigt.

## Übersicht

### A2 Architecture Products

Verlinkte Sichten sind in diesem Dokument beschrieben. Ein Strich bedeutet, dass die Sicht [bewusst fehlt](#nicht-ausgearbeitete-sichten). C6 gibt es in NAF 4.1 nicht.

| | Taxonomy | Structure | Connectivity | Processes | States | Sequences | Information | Constraints | Roadmap |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Concepts** | [C1](#c1-capability-taxonomy) | [C2](#c2-enterprise-vision) | [C3](#c3-capability-dependencies) | – | – | | – | [C8](#c8-planning-constraints) | [Cr](#cr-capability-roadmap) |
| **Service** | [S1](#s1-service-taxonomy) | [S2](#s2-service-structure) | [S3](#s3-service-interfaces) | [S4](#s4-service-functions) | – | – | [S7](#s7-service-interface-parameters) | [S8](#s8-service-constraints) | – |
| **Logical** | [L1](#l1-logical-taxonomy) | [L2](#l2-logical-structure) | [L3](#l3-logical-interactions) | [L4](#l4-logical-activities) | – | – | [L7](#l7-information-model) | [L8](#l8-logical-constraints) | – |
| **Physical Resource** | [P1](#p1-resource-taxonomy) | [P2](#p2-resource-structure) | [P3](#p3-resource-interactions) | [P4](#p4-resource-functions) | [P5](#p5-resource-states) | [P6](#p6-resource-sequence) | [P7](#p7-data-model) | [P8](#p8-resource-constraints) | – |
| **Architecture Foundation** | [A1](#a1-metadata-definitions) | [A2](#a2-architecture-products) | [A3](#a3-architecture-correspondence) | – | [A5](#a5-architecture-status) | [A6](#a6-architecture-versions) | – | [A8](#a8-architecture-standards) | – |

Dazu kommen die verbindenden Sichten [C1-S1](#c1-s1-service-to-capability-mapping) und [L4-P4](#l4-p4-activity-to-function-mapping).

| Beteiligte | Anliegen | Sichten |
| --- | --- | --- |
| Entwickler, die das Studio nutzen | Was kann es, was passiert mit meinem Code? | C1, S1, L4, L8 |
| Betreiber | Wie wird es betrieben, was darf es? | P2, P3, P8, S8 |
| Sicherheitsprüfer | Wo verlaufen Grenzen, wer darf was? | L3, P3, P6, P8 |
| Entwickler des Studios | Wie ist es aufgebaut, wo passt eine Änderung hin? | S3, S4, P4, P7, A8 |

### A1 Metadata Definitions

| Begriff | Bedeutung |
| --- | --- |
| Studio | UIM Studio, bestehend aus Oberfläche und lokalem Server |
| Projekt | Benannte Menge von Textdateien mit Paketbeschreibung und `source/app.d` |
| Paketbeschreibung | `dub.json` oder `dub.sdl` |
| Sicherung | Unveränderliche Kopie eines Projekts auf dem Server |
| Vorlage | Dateien mit Platzhaltern, aus denen ein neues Projekt entsteht |
| Snippet | Codebaustein, den der Editor einfügt |
| Sprache | Zuordnung von Dateiendungen zu Editor-Modus, Dateivorlage und Compilern |
| Vorgang | Build, Messung, Umwandlung oder Debugger-Befehl. Je Benutzer läuft immer nur einer. |
| Sandbox | Isolierte Umgebung für Compiler, Debugger und Programme |
| Freigabe | Vom Betreiber erlaubter Zugriff auf Netzwerk oder Ordner, den ein Start anfordern muss |
| Zugangsschlüssel | Geheimnis, das Clients dem Server vorlegen |
| Betreiber | Wer Konfiguration und Umgebungsvariablen festlegt, meist der Entwickler selbst |
| Mandant | Abgeschlossener Bereich mit eigenen Benutzern, Gruppen, Katalogen und Projekten |
| Admin | Verwaltet Benutzer, Gruppen und Projekte eines Mandanten |
| Gemeinsames Projekt | Projekt auf dem Server, an dem Benutzer und Gruppen eines Mandanten mit eigenen Rechten arbeiten |

## Concepts

### C1 Capability Taxonomy

```mermaid
flowchart LR
    C0[D-Software lokal entwickeln]
    C0 --> C1[C1.1 Projekte bearbeiten]
    C0 --> C2[C1.2 Programme bauen und prüfen]
    C0 --> C3[C1.3 Code verstehen]
    C0 --> C4[C1.4 Wissen wiederverwenden]
    C0 --> C5[C1.5 Rechner schützen]
    C1 --> C11[Editieren und suchen]
    C1 --> C12[Sichern und exportieren]
    C1 --> C13[Gemeinsam bearbeiten]
    C1 --> C14[GitHub-Repositorys bearbeiten]
    C2 --> C21[Übersetzen, starten, testen]
    C2 --> C22[Debuggen]
    C2 --> C23[Leistung messen]
    C3 --> C31[Verwendungen analysieren]
    C3 --> C32[Dokumentation erzeugen]
    C4 --> C41[Vorlagen und Snippets]
    C4 --> C42[Sprachen und Compiler ergänzen]
    C5 --> C51[Programme isolieren]
    C5 --> C52[Zugriff gezielt freigeben]
    C5 --> C53[Benutzer und Mandanten trennen]
```

### C2 Enterprise Vision

**Vision:** Eine vollständige Arbeitsumgebung für D und UIM, die auf dem eigenen Rechner läuft und fremden Code nicht mit den Rechten des Benutzers ausführt.

| Ziel | Benötigte Fähigkeiten |
| --- | --- |
| Ohne Cloud und CDN arbeiten | C1.1, C1.2 |
| Den Weg vom Quelltext zum gemessenen Programm abdecken | C1.2, C1.3 |
| Projekte gefahrlos übersetzen und starten | C1.5 |
| Um eigene Bausteine und Compiler erweiterbar sein | C1.4 |

| Phase | Schwerpunkt |
| --- | --- |
| 0.1 | Bearbeiten im Browser (C1.1) |
| 0.2 | Lokaler Server mit Werkzeugen, Isolierung und Desktop-App (C1.2 bis C1.5) |

### C3 Capability Dependencies

| Fähigkeit | Hängt ab von | Grund |
| --- | --- | --- |
| C1.2 Bauen und prüfen | C1.1 Bearbeiten | Übersetzt wird der aktuelle Stand aus dem Editor |
| C1.2 Bauen und prüfen | C1.5 Schützen | Ohne Sandbox startet nichts, außer der Betreiber schaltet sie ab |
| C1.2 Leistung messen | C1.3 Verstehen | Die Analyse ordnet Funktionen im Laufzeitprofil ihren Quellzeilen zu |
| C1.3 Verstehen | C1.1 Bearbeiten | Ausgewertet werden die Projektdateien, ein Compiler ist nicht nötig |
| C1.4 Wiederverwenden | C1.1 Bearbeiten | Vorlagen und Snippets entstehen aus Projekten und Auswahl |

### C8 Planning Constraints

| Annahme | Betroffene Fähigkeiten |
| --- | --- |
| Ein Benutzer auf einem vertrauenswürdigen Rechner, oder Mandanten, die einander nicht angreifen und dem Betreiber vertrauen | alle |
| Linux mit unprivilegierten Benutzer-Namensräumen oder Flatpak | C1.2, C1.5 |
| Compiler und Abhängigkeiten sind bereits vorhanden, das Studio lädt nichts nach | C1.2 |
| D steht im Mittelpunkt, Analyse und Profile gibt es nur dafür | C1.2, C1.3 |

### Cr Capability Roadmap

| Meilenstein | Zuwachs | Stand |
| --- | --- | --- |
| 0.1.0 | Bearbeiten, Suchen, ZIP-Export | veröffentlicht als `v0.1.0` |
| 0.2.0 | Sicherungen, Bauen, Debuggen, Messen, Analyse, Dokumentation, Vorlagen, Snippets, Sprachen, Isolierung, Desktop-App, GitHub, Mandanten, gemeinsame Projekte | in Entwicklung |
| offen | Semantische Diagnosen mit serve-d | vorgesehen, ohne Termin |
| offen | Anbindung von uim-developer mit fest definierten Aktionen | vorgesehen, ohne Termin |

## Service Specifications

### S1 Service Taxonomy

| Gruppe | Dienst | Zweck |
| --- | --- | --- |
| Ablage | SV1 Sicherungen | Projekte benannt ablegen und lesen |
| Ablage | SV2 Kataloge | Sprachen, Snippets und Vorlagen verwalten |
| Ausführung | SV3 Build | Übersetzen, starten, testen, Paketbeschreibung umwandeln |
| Ausführung | SV4 Messung | Benchmarks und Profile |
| Ausführung | SV5 Debugger | Programm schrittweise ausführen |
| Auswertung | SV6 Analyse | Module, Deklarationen und Verwendungen |
| Auswertung | SV7 Dokumentation | Markdown aus Ddoc-Kommentaren |
| Auskunft | SV8 Umgebung | Verfügbare Compiler, Isolierung und Freigaben |
| Zusammenarbeit | SV9 Konten | Anmeldung, Mandanten, Benutzer und Gruppen |
| Zusammenarbeit | SV10 Gemeinsame Projekte | Projekte ablegen, freigeben und abgleichen |
| Zusammenarbeit | SV11 GitHub | Repositorys lesen, Commits erzeugen, Token verwahren |

### S2 Service Structure

```mermaid
flowchart LR
    SV3[SV3 Build]
    SV4[SV4 Messung] --> SV3
    SV4 --> SV6[SV6 Analyse]
    SV5[SV5 Debugger] --> SV3
    SV7[SV7 Dokumentation] --> SV6
    SV3 --> SV2[SV2 Kataloge]
    SV3 --> SV8[SV8 Umgebung]
    SV1[SV1 Sicherungen]
    SV10[SV10 Gemeinsame Projekte] --> SV9[SV9 Konten]
    SV11[SV11 GitHub]
```

SV2 liefert dem Build die Dateiendungen der Sprachen. SV3, SV4 und SV5 teilen sich je Benutzer eine Sperre, weil sie dieselben Verzeichnisse verwenden. SV1 ist unabhängig.

### S3 Service Interfaces

Jeder Dienst hat zwei gleichwertige Schnittstellen auf dieselben Anwendungsfälle: JSON unter `/api/v1` für Skripte und HTML-Fragmente unter `/ui` für die Oberfläche. SV1 gibt es nur als JSON.

| Dienst | JSON unter `/api/v1` | HTML unter `/ui` |
| --- | --- | --- |
| SV1 | `/snapshots/`, `/snapshots/{name}`, `/folders/read`, `/folders/write` | – |
| SV2 | `/languages`, `/snippets`, `/templates` | `/languages`, `/snippets`, `/templates` |
| SV3 | `/builds`, `/recipes` | `/build`, `/build/{action}` |
| SV4 | `/benchmarks`, `/profiles` | `/performance/benchmark`, `/performance/profile/{kind}` |
| SV5 | `/debug`, `/debug/{session}/{command}`, `/debug/{session}/watches` | `/debug/start`, `/debug/watch`, `/debug/{command}` |
| SV6 | `/analysis` | `/analysis` |
| SV7 | `/documentation` | `/documentation` |
| SV8 | `/compilers`, `/sandbox` | Teil von `/build` und `/performance` |
| SV9 | `/session/logout`, `/profile/password`, `/tenants`, `/users`, `/groups` | `/profile`, `/administration`, außerdem `/login` |
| SV10 | `/projects`, `/projects/{id}`, `/projects/{id}/state`, `/projects/{id}/write`, `/projects/{id}/members` | `/sharing` |
| SV11 | `/profile/github`, `/github/repositories`, `/github/branches`, `/github/read`, `/github/commit` | `/profile/token` |

Nur die JSON-Schnittstelle trägt eine Version und ist für andere Programme gedacht. Die Oberfläche nutzt sie ebenfalls, zum Beispiel für Sicherungen und die Umwandlung der Paketbeschreibung.

### S4 Service Functions

| Dienst | Funktionen | Anwendungsfall im Code |
| --- | --- | --- |
| SV1 | sichern, laden, auflisten, Projektordner lesen und ändern | `Workspaces`, `ManageFolders` |
| SV2 | auflisten, anlegen, ändern, löschen, Projekt aus Vorlage erzeugen | `ManageLanguages`, `ManageSnippets`, `ManageTemplates` |
| SV3 | übersetzen, starten, testen, umwandeln | `BuildProject` |
| SV4 | Läufe messen, Laufzeit- und Speicherprofil erstellen | `MeasureProject` |
| SV5 | starten, steuern, Werte überwachen, beenden | `BuildProject` mit dem Port `Debugger` |
| SV6 | Module, Deklarationen und Verwendungen bestimmen | `AnalyzeProject` |
| SV7 | Markdown erzeugen | `AnalyzeProject` und `markdownrenderer` |
| SV8 | Compiler prüfen, Schutz beschreiben | `BuildProject`, `Sandbox` |
| SV9 | anmelden, abmelden, Konten verwalten | `ManageAccounts`, `Sessions` |
| SV10 | ablegen, lesen, ändern, freigeben, löschen | `ManageProjects` |
| SV11 | Repositorys lesen, Commit erzeugen, Token prüfen | `ManageRepositories` |

### S7 Service Interface Parameters

Felder, Wertebereiche und Statuscodes aller Aufrufe stehen in der [API-Beschreibung der README](README.md#api).

### S8 Service Constraints

| Regel | Dienste |
| --- | --- |
| Höchstens 256 Dateien und 1 MiB je Projekt | SV1 bis SV7 |
| Pfade sind relativ, höchstens 120 Zeichen lang und ohne `..` | SV1 bis SV7 |
| Vorhandene Sicherungen werden nie überschrieben | SV1 |
| Projektordner nur mit `access.folders`, fremde Änderungen werden nur auf Wunsch überschrieben | SV1 |
| Mitgelieferte Einträge sind nicht änderbar | SV2 |
| Höchstens 100 Sprachen, 500 Snippets und 100 Vorlagen einschließlich der mitgelieferten | SV2 |
| Ein Vorgang je Benutzer und `build.parallel` insgesamt, weitere erhalten 503 | SV3, SV4, SV5 |
| Eine Debug-Sitzung je Benutzer, sie endet nach 15 Minuten ohne Befehl | SV5 |
| Clients wählen Compiler nur aus der Konfiguration des Betreibers, eigene Befehle sind nicht möglich | SV3, SV4, SV5 |
| Zugriff nur auf Daten des eigenen Mandanten, fremde Projekte antworten wie fehlende | SV9, SV10 |
| Fremde Änderungen werden nur auf Wunsch überschrieben, die Historie eines Branches nie | SV10, SV11 |
| Tokens nur auf geschützten Servern, sie werden nie ausgegeben | SV11 |

### C1-S1 Service to Capability Mapping

| Fähigkeit | SV1 | SV2 | SV3 | SV4 | SV5 | SV6 | SV7 | SV8 |
| --- | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: |
| C1.1 Projekte bearbeiten | ● | | | | | | | |
| C1.2 Programme bauen und prüfen | | | ● | ● | ● | | | ● |
| C1.3 Code verstehen | | | | | | ● | ● | |
| C1.4 Wissen wiederverwenden | | ● | | | | | | |
| C1.5 Rechner schützen | | | ● | ● | ● | | | ● |

SV10 und SV11 tragen zu C1.1 bei, SV9 zu C1.5.

Editieren, Suchen und ZIP-Export leistet die Oberfläche ohne Dienst. Deshalb funktionieren sie auch im statischen Betrieb.

## Logical Specifications

### L1 Logical Taxonomy

| Art | Knoten | Aufgabe |
| --- | --- | --- |
| Beteiligte | N1 Entwickler | Schreibt Code und startet Vorgänge |
| Beteiligte | N2 Betreiber | Legt Compiler, Freigaben und Zugang fest |
| Beteiligte | N3 Skript | Nutzt die Dienste ohne Oberfläche |
| Verarbeitung | N4 Arbeitsoberfläche | Bearbeitet Projekte und zeigt Ergebnisse |
| Verarbeitung | N5 Studio-Dienst | Prüft Anfragen und führt Anwendungsfälle aus |
| Verarbeitung | N6 Ausführungsumgebung | Führt Compiler, Debugger und Programme isoliert aus |
| Ablage | N7 Projektspeicher | Aktueller Stand der Projekte |
| Ablage | N8 Dienstablage | Sicherungen, eigene Kataloge, Konten, gemeinsame Projekte und Tokens |
| Extern | N9 GitHub | Repositorys außerhalb des Studios |

### L2 Logical Structure

```mermaid
flowchart LR
    N1[N1 Entwickler] --- N4[N4 Arbeitsoberfläche]
    N4 --- N7[(N7 Projektspeicher)]
    N4 --- N5[N5 Studio-Dienst]
    N3[N3 Skript] --- N5
    N2[N2 Betreiber] --- N5
    N5 --- N8[(N8 Dienstablage)]
    subgraph iso[Nicht vertrauenswürdig]
        N6[N6 Ausführungsumgebung]
    end
    N5 --- N6
    N5 --- N9[N9 GitHub]
```

Projektcode wird nur in N6 ausgeführt. N5 behandelt dessen Ausgaben und Dateien als nicht vertrauenswürdig.

### L3 Logical Interactions

| Von | Nach | Information | Bedingung |
| --- | --- | --- | --- |
| N1 | N4 | Quelltext, Eingaben, Befehle | – |
| N4 | N7 | Projekte | – |
| N4, N3 | N5 | Projekt, Auswahl, Eingaben | Eigene Herkunft, Zugangsschlüssel falls eingestellt |
| N5 | N4, N3 | Ergebnisse, Diagnosen, Berichte | – |
| N2 | N5 | Compiler, Freigaben, Grenzen | Nur beim Start des Dienstes |
| N5 | N8 | Sicherungen, Sprachen, Snippets, Vorlagen | – |
| N5 | N6 | Projektdateien, Befehl, Eingaben, Freigaben | Freigaben nur auf Anforderung |
| N6 | N5 | Ausgabe, Programm, Profil, Zustand des Debuggers | Begrenzte Menge und Zeit |
| N5 | N9 | Token, Anfragen, Commits | Nur auf Anforderung des Benutzers, mit geprüftem Zertifikat |
| N9 | N5 | Dateien, Branches, Commits | Begrenzte Menge |

### L4 Logical Activities

Hauptablauf beim Entwickeln:

```mermaid
flowchart LR
    subgraph N4[N4 Arbeitsoberfläche]
        T1[T1 Code bearbeiten]
        T6[T6 Ergebnis zeigen]
    end
    subgraph N5[N5 Studio-Dienst]
        T2[T2 Anfrage prüfen]
        T5[T5 Ergebnis auswerten]
        T7[T7 Code analysieren]
    end
    subgraph N6[N6 Ausführungsumgebung]
        T3[T3 Übersetzen]
        T4[T4 Ausführen, messen<br/>oder debuggen]
    end
    T1 -- Projekt --> T2
    T2 -- Build --> T3
    T2 -- Analyse --> T7
    T3 -- Programm --> T4
    T3 -- Fehler --> T5
    T4 -- Ausgabe, Profil --> T5
    T5 -- Diagnosen --> T6
    T7 -- Bericht --> T6
    T6 -- Korrektur --> T1
```

### L7 Information Model

```mermaid
erDiagram
    PROJEKT ||--|{ DATEI : enthält
    PROJEKT ||--o{ SICHERUNG : "wird kopiert in"
    VORLAGE |o--o{ PROJEKT : erzeugt
    SPRACHE |o--o{ DATEI : "erkennt an der Endung"
    SPRACHE |o--o{ SNIPPET : "gilt für"
    SPRACHE ||--o{ COMPILER : "wird übersetzt von"
    PROJEKT ||--o{ BUILDERGEBNIS : "führt zu"
    COMPILER ||--o{ BUILDERGEBNIS : erstellt
    BUILDERGEBNIS ||--o{ DIAGNOSE : enthält
    PROJEKT ||--o{ BERICHT : "wird analysiert in"
    PROJEKT ||--o{ MESSUNG : "wird gemessen in"
    COMPILER ||--o{ MESSUNG : betrifft
    MANDANT ||--|{ BENUTZER : hat
    MANDANT ||--o{ GRUPPE : hat
    GRUPPE }o--o{ BENUTZER : enthält
    MANDANT ||--o{ GEMEINSAMES_PROJEKT : besitzt
    BENUTZER }o--o{ GEMEINSAMES_PROJEKT : "arbeitet mit"
    GRUPPE }o--o{ GEMEINSAMES_PROJEKT : "arbeitet mit"
    PROJEKT }o--o| GEMEINSAMES_PROJEKT : "ist Kopie von"
    BENUTZER ||--o| TOKEN : speichert
```

Dauerhaft gespeichert werden Projekte, Sicherungen sowie eigene Vorlagen, Sprachen und Snippets, außerdem Konten, gemeinsame Projekte und Tokens. Compiler stammen aus der Konfiguration. Ergebnisse, Berichte und Messungen entstehen für jede Anfrage neu.

### L8 Logical Constraints

| Nr. | Regel | Betrifft |
| --- | --- | --- |
| R1 | Projektcode läuft nur in der isolierten Umgebung. Abschalten kann das nur der Betreiber. | N6 |
| R2 | Projekte, Vorlagen und Anfragen können keine Freigaben erteilen, sondern nur vorhandene anfordern. | N5, N6 |
| R3 | Compiler und Tests erhalten nie Freigaben. | N6 |
| R4 | Andere Webseiten dürfen weder Projekte lesen noch Vorgänge starten. | N5 |
| R5 | Dürfen Programme das Netzwerk nutzen, verlangt der Dienst einen Zugangsschlüssel oder Benutzerkonten. | N5 |
| R6 | Der Dienst ist nur auf dem eigenen Rechner erreichbar, außer der Betreiber richtet Benutzerkonten und HTTPS ein. | N5 |
| R7 | Dateien, die ein Programm anlegt, dürfen den Dienst nicht zu Zielen außerhalb des Projekts führen. | N5, N6 |
| R8 | Kein Benutzer erreicht Daten eines anderen Mandanten, außer der Betreiber dessen Konten. | N5, N8 |
| R9 | Tokens verlassen den Dienst nur in Richtung GitHub. | N5, N8 |

## Physical Resource Specifications

### P1 Resource Taxonomy

| Art | Ressource | Realisiert |
| --- | --- | --- |
| Software des Studios | Oberfläche aus `dist` mit CodeMirror, Tabler, htmx, Lucide, fflate, markdown-it | N4 |
| Software des Studios | Prozess `uim-studio` auf Basis von vibe.d | N5 |
| Software des Studios | Prozess `uim-studio --window` mit WebKitGTK 6.0 | N4 |
| Fremdsoftware | Browser | N4 |
| Fremdsoftware | DMD, LDC, GDC, DUB, gdb | N6 |
| Fremdsoftware | Bubblewrap, `prlimit`, Flatpak-Portal | N6 |
| Speicher | localStorage des Browsers oder Fensters | N7 |
| Speicher | Verzeichnis aus `storage.path` | N8 |

### P2 Resource Structure

| Konfiguration | Oberfläche | Dienst | Isolierung | Daten |
| --- | --- | --- | --- | --- |
| Statisch | Browser | beliebiger Webserver für `dist` | – | localStorage |
| Server | Browser | `127.0.0.1:8787` | Bubblewrap | `data` |
| Desktop | WebKitGTK | `127.0.0.1:8788` | Bubblewrap | `~/.local/share/uim-studio` |
| Flatpak | WebKitGTK | `127.0.0.1:8788` in der App | Flatpak-Portal | `~/.var/app/io.github.UIMSolutions.UIMStudio` |

Das [Verteilungsdiagramm](UML.md#verteilungsdiagramm) zeigt Server und Flatpak im Bild, das [Paketdiagramm](UML.md#paketdiagramm) den inneren Aufbau des Dienstes.

### P3 Resource Interactions

| Von | Nach | Protokoll oder Standard | Inhalt |
| --- | --- | --- | --- |
| Oberfläche | `uim-studio` | HTTP/1.1, wahlweise TLS, standardmäßig nur Loopback | HTML, JSON, Formulardaten |
| `uim-studio` | Prozess mit Fenster | Pipe, eine Zeile JSON | Adresse mit Schlüssel, Fensterdaten |
| `uim-studio` | Bubblewrap | Prozessstart, Pipes | Befehl, Ein- und Ausgabe |
| `uim-studio` | Flatpak-Portal | `flatpak-spawn`, D-Bus | Befehl, sichtbare Verzeichnisse |
| `uim-studio` | gdb | GDB/MI Version 3 über Pipes | Debugger-Befehle und Zustand |
| `uim-studio` | `storage.path` | Dateisystem, JSON in UTF-8 | Sicherungen, Kataloge, Build-Verzeichnisse |
| `uim-studio` | GitHub | HTTPS, REST-Schnittstelle Version 3 | Dateien als ZIP, Commits, Token |

### P4 Resource Functions

| Funktion | Ausgeführt von | Verwendet | Liefert |
| --- | --- | --- | --- |
| F1 Projekt bearbeiten und exportieren | Oberfläche | localStorage | Projektdateien, ZIP |
| F2 Anfrage prüfen | `Guard` | Host, Origin, Schlüssel | Freigegebene Anfrage |
| F3 Projekt übersetzen und testen | `ProcessToolchain`, DUB, Compiler | Projektdateien, `~/.dub/packages` | Programm, Ausgabe |
| F4 Programm starten und messen | `ProcessToolchain`, `Sandbox` | Programm, Eingaben, Freigaben | Ausgabe, Zeiten, Profil |
| F5 Programm debuggen | `GdbDebugger`, gdb | Programm, Haltepunkte | Aufrufliste, Variablen |
| F6 Quelltext analysieren | `DparseSourceParser`, `UsageAnalyzer` | D-Dateien und Diet-Vorlagen | Bericht |
| F7 Diagnosen und Profile auswerten | `parseDiagnostics`, `parseTimeProfile`, `parseMemoryProfile` | Ausgabe, `trace.log`, `profilegc.log` | Probleme, teuerste Funktionen |
| F8 Daten ablegen | `FileSnapshots`, `FileItems` | JSON | Dateien |
| F9 Benutzer zuordnen | `Gateway`, `Sessions`, `ManageAccounts` | Cookie, Konten | Objekte dieses Benutzers |
| F10 Mit GitHub abgleichen | `GithubHost`, `OpensslSecrets` | Token | Dateien, Commits |

### L4-P4 Activity to Function Mapping

| Aktivität | F1 | F2 | F3 | F4 | F5 | F6 | F7 | F8 |
| --- | :-: | :-: | :-: | :-: | :-: | :-: | :-: | :-: |
| T1 Code bearbeiten | ● | | | | | | | ● |
| T2 Anfrage prüfen | | ● | | | | | | |
| T3 Übersetzen | | | ● | | | | | |
| T4 Ausführen, messen oder debuggen | | | | ● | ● | | | |
| T5 Ergebnis auswerten | | | | | | ● | ● | |
| T6 Ergebnis zeigen | ● | | | | | | | |
| T7 Code analysieren | | | | | | ● | | |

### P5 Resource States

Mit Benutzerkonten gelten diese Zustände für jeden Benutzer einzeln. Der Dienst nimmt nur im Zustand „frei“ einen neuen Vorgang an. Die Zustände einer Sitzung zeigt das [Zustandsdiagramm](UML.md#zustand-debug-sitzung).

```mermaid
stateDiagram-v2
    state "frei" as idle
    state "Vorgang läuft" as busy
    state "Debug-Sitzung offen" as debugging
    [*] --> idle
    idle --> busy : Build, Messung oder Umwandlung
    busy --> idle : fertig, Fehler oder Zeitgrenze
    busy --> debugging : Build für den Debugger erfolgreich
    debugging --> idle : Programmende, stop oder 15 Minuten ohne Befehl
```

Während einer Debug-Sitzung bleiben Debugger-Befehle und die Umwandlung der Paketbeschreibung möglich, jeweils einzeln. Analyse, Dokumentation, Sicherungen und Kataloge sind von der Sperre nicht betroffen.

### P6 Resource Sequence

Die Abläufe zwischen den Ressourcen stehen in UML.md:

- [Anfrage prüfen](UML.md#sequenz-anfrage-prüfen)
- [Programm starten](UML.md#sequenz-programm-starten)
- [Debuggen](UML.md#sequenz-debuggen)
- [Desktop-Modus](UML.md#sequenz-desktop-modus)

### P7 Data Model

| Ablage | Format | Schreibweise |
| --- | --- | --- |
| localStorage, Schlüssel `uim-studio-v1` | JSON mit Projekten, offenem Projekt und Schriftgröße | bei jeder Änderung vollständig |
| `snapshots/<name>.json` | Objekt aus Pfaden und Inhalten | einmalig, per Hardlink veröffentlicht |
| `languages/<id>.json` | Sprache | ersetzt durch Umbenennen |
| `snippets/<id>.json` | Snippet | ersetzt durch Umbenennen |
| `templates/<id>.json` | Vorlage mit Dateien | ersetzt durch Umbenennen |
| `builds/<projekt>/source` | Projektdateien und Build-Ergebnis | vor jedem Build geleert |
| `builds/<projekt>/home` | Zwischenspeicher von DUB und Compilern | bleibt erhalten |
| `accounts/<mandant>.json` | Mandant | ersetzt durch Umbenennen |
| `secret.key` | Schlüssel für Tokens, nur für den Besitzer lesbar | einmalig |

Mit Benutzerkonten liegen Kataloge, `users`, `groups`, `projects` und `contents` unter `tenants/<mandant>`, Sicherungen, `credentials` und `builds` unter `tenants/<mandant>/personal/<benutzer>`. Der Schlüssel im localStorage enthält dann Mandant und Benutzer.

Die Verzeichnisse liegen unter `storage.path`. Bei `storage.type` = `memory` entfallen Sicherungen und Kataloge auf der Platte, `builds` gibt es immer. Die Felder zeigen die Klassendiagramme zu [Ablage](UML.md#klassen-ablage), [Build und Messung](UML.md#klassen-build-und-messung) und [Analyse](UML.md#klassen-analyse).

### P8 Resource Constraints

| Vorgabe | Umsetzung | Erfüllt Regel |
| --- | --- | --- |
| Eigene Namensräume, leere Umgebungsvariablen, nur nötige Verzeichnisse | `Sandbox` mit Bubblewrap oder Portal | R1 |
| Freigaben nur aus Konfiguration und Umgebungsvariablen, einzeln angefordert | `Settings`, `ProgramInput.usesAccess` | R2, R3 |
| Systemordner, Datenverzeichnis und Konfiguration nicht freigebbar | Prüfung beim Start | R2 |
| Prüfung von Host, Origin und `X-UIM-Studio`, Content Security Policy, keine Einbettung | `Guard` | R4 |
| Zufälliger Schlüssel mit 256 Bit, Cookie mit HttpOnly und SameSite=Strict | `Settings`, `Guard` | R4, R5 |
| Bindung an `127.0.0.1`, andere Adressen nur mit Konten und HTTPS | `Settings`, `server.d` | R6 |
| Eigener `Container` je Benutzer, Ablage nach Mandanten getrennt | `Gateway`, `Platform`, `FileAccounts` | R8 |
| scrypt für Passwörter, Wartezeit nach Fehlversuchen | `OpensslSecrets`, `Sessions` | R8 |
| AES-256-GCM für Tokens, Zertifikatsprüfung, kein Token an umgeleitete Adressen | `OpensslSecrets`, `GithubHost` | R9 |
| Symbolischen Links aus Projekten wird nicht gefolgt | `ProcessToolchain`, `GdbDebugger` | R7 |
| 8 GiB Adressraum, 512 MiB je Datei, 256 KiB Ausgabe | `prlimit`, `Sandbox` | R1 |
| 120 Sekunden je Build, 10 Sekunden je Programm, einstellbar | `build.buildTimeout`, `build.runTimeout` | R1 |

Bekannte Restrisiken:

- Im Serverbetrieb ist standardmäßig kein Zugangsschlüssel eingestellt. Andere Benutzer und Programme desselben Rechners erreichen dann den Dienst.
- Freigegebenes Netzwerk umfasst auch lokale Dienste und abstrakte Sockets.
- Gespeicherte Daten sind außer Tokens nicht verschlüsselt, ihre Gesamtmenge ist nicht begrenzt. Der Schlüssel für Tokens liegt im selben Verzeichnis.
- Mandanten teilen sich Prozess, Systembenutzer und Kernel. Ein Fehler darin hebt ihre Trennung auf.
- Es gibt weder ein Protokoll der Zugriffe noch Zwei-Faktor-Anmeldung.
- Die Flatpak-App braucht für gdb die Berechtigung `--allow=devel`.

## Architecture Foundation

### A3 Architecture Correspondence

| Element hier | Element im Code | Diagramm in UML.md |
| --- | --- | --- |
| Dienste SV1 bis SV11 | `application/usecases`, `presentation/rest`, `presentation/web` | [Anwendungsfälle und Ports](UML.md#klassen-anwendungsfälle-und-ports) |
| N4 Arbeitsoberfläche | `dist`, `views`, `presentation/desktop` | [Desktop-Modus](UML.md#sequenz-desktop-modus) |
| N5 Studio-Dienst | `source/uim/studio` | [Paketdiagramm](UML.md#paketdiagramm) |
| N6 Ausführungsumgebung | `infrastructure/clients` | [Werkzeuge und Sandbox](UML.md#klassen-werkzeuge-und-sandbox) |
| N8 Dienstablage | `persistence` | [Ablage](UML.md#klassen-ablage) |

Eine Änderung an Diensten, Ports, Ablage oder Isolierung betrifft damit in der Regel README, UML.md und dieses Dokument.

### A5 Architecture Status

| Dokument | Status |
| --- | --- |
| [README.md](README.md) | Entwurf zu 0.2.0 |
| [UML.md](UML.md) | Entwurf zu 0.2.0, aus dem Quelltext abgeleitet |
| NAFv41.md | Entwurf zu 0.2.0, Vision und Fähigkeiten bestätigt |

### A6 Architecture Versions

| Version | Architektur |
| --- | --- |
| 0.1.0 | Reine Browseranwendung ohne Server |
| 0.2.0 | Lokaler Dienst in hexagonaler Architektur, Isolierung, Desktop- und Flatpak-Betrieb, Mandanten und GitHub |

Frühere Fassungen dieses Dokuments stehen in der Git-Historie.

### A8 Architecture Standards

| Bereich | Standard oder Festlegung |
| --- | --- |
| Architekturbeschreibung | NAF 4.1, UML in Mermaid |
| Aufbau | Hexagonale Architektur: `domain` ohne Abhängigkeit von anderen Schichten, Zugriffe nach außen nur über Ports |
| Schnittstellen | HTTP, JSON, HTML |
| Paketbeschreibung | `dub.json`, `dub.sdl` |
| Dokumentation im Code | Ddoc |
| Debugger | GDB/MI |
| Desktop-Integration | Flatpak, Desktop Entry, AppStream |
| Lizenz | Apache License 2.0 |

## Nicht ausgearbeitete Sichten

| Sichten | Grund |
| --- | --- |
| C4, C5, C7 | Es gibt keine festgelegten Standardprozesse, Wirkungen oder Messgrößen für die Fähigkeiten. |
| S5, S6 | Die Dienste sind bis auf den Debugger zustandslos. Zustände und Abläufe zeigen P5 und P6. |
| L5, L6 | Sie würden P5 und P6 ohne neue Aussage wiederholen. |
| Sr, Lr, Pr, Ar | Es gibt keine Terminplanung. Die Reihenfolge der Fähigkeiten zeigt Cr. |
| A4, A7 | Vorgehen und Bewertungsmaßstäbe für die Architektur sind nicht festgelegt. |
