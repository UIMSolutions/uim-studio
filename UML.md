# UIM Studio in UML

Diagramme zu Aufbau und Verhalten von UIM Studio 0.2.0, abgeleitet aus dem Quelltext. Sie sind in [Mermaid](https://mermaid.js.org) geschrieben, GitHub zeigt sie direkt an. Klassendiagramme zeigen nur die Elemente, die für das Verständnis nötig sind.

Bedienung, Konfiguration und API beschreibt die [README](README.md). Die Einordnung in Fähigkeiten, Dienste und Ressourcen steht in [NAFv41.md](NAFv41.md).

| Struktur | Verhalten |
| --- | --- |
| [Paketdiagramm](#paketdiagramm) | [Anwendungsfälle](#anwendungsfälle) |
| [Klassen: Anwendungsfälle und Ports](#klassen-anwendungsfälle-und-ports) | [Sequenz: Anfrage prüfen](#sequenz-anfrage-prüfen) |
| [Klassen: Konten und gemeinsame Projekte](#klassen-konten-und-gemeinsame-projekte) | [Sequenz: Gemeinsames Projekt ändern](#sequenz-gemeinsames-projekt-ändern) |
| [Klassen: Ablage](#klassen-ablage) | [Sequenz: Programm starten](#sequenz-programm-starten) |
| [Klassen: Werkzeuge und Sandbox](#klassen-werkzeuge-und-sandbox) | [Sequenz: Debuggen](#sequenz-debuggen) |
| [Klassen: Build und Messung](#klassen-build-und-messung) | [Sequenz: Desktop-Modus](#sequenz-desktop-modus) |
| [Klassen: Analyse](#klassen-analyse) | [Aktivität: Profil erstellen](#aktivität-profil-erstellen) |
| [Verteilungsdiagramm](#verteilungsdiagramm) | [Zustand: Debug-Sitzung](#zustand-debug-sitzung) |

## Anwendungsfälle

Mermaid kennt keine eigene Notation für Anwendungsfälle. Abgerundete Knoten stehen für Anwendungsfälle, Rechtecke für Akteure.

```mermaid
flowchart LR
    dev[Entwickler]
    op[Betreiber]
    script[Skript]
    subgraph studio[UIM Studio]
        edit([Projekt bearbeiten])
        zip([Als ZIP exportieren])
        save([Projekt sichern und öffnen])
        build([Bauen, starten, testen])
        debug([Debuggen])
        bench([Benchmark messen])
        prof([Profil erstellen])
        ana([Code analysieren])
        doc([Dokumentation erzeugen])
        conv([dub.json und dub.sdl umwandeln])
        manage([Sprachen, Snippets und Vorlagen verwalten])
        conf([Compiler, Freigaben und Zugang festlegen])
        github([GitHub-Repository lesen und ändern])
        share([An gemeinsamen Projekten arbeiten])
        accounts([Benutzer und Gruppen verwalten])
        tenants([Mandanten verwalten])
    end
    admin[Admin eines Mandanten]
    dev --- github & share
    admin --- accounts
    op --- tenants
    dev --- edit & zip & save & build & debug & bench & prof & ana & doc & conv & manage
    script --- save & build & debug & bench & prof & ana & doc & conv & manage
    op --- conf
    debug -. include .-> build
    bench -. include .-> build
    prof -. include .-> build
    prof -. include .-> ana
    doc -. include .-> ana
```

Skripte verwenden die JSON-Schnittstelle. Betreiber und Entwickler sind meist dieselbe Person, aber nur die Konfiguration des Betreibers kann Compiler und Freigaben festlegen. „Bauen“ steht bei `include` für die Übersetzung ohne anschließenden Start.

## Paketdiagramm

Pfeile sind Importe. `domain` hängt von keiner anderen Schicht ab, `application` kennt nur `domain` und `ports`.

```mermaid
flowchart TD
    app[app.d]
    container[container.d]
    subgraph presentation
        desktop
        http
        rest
        web
    end
    subgraph application
        usecases
        services
        dtos
    end
    ports
    domain
    subgraph adapters[Adapter]
        persistence
        infrastructure
    end
    app --> desktop
    app --> http
    app --> container
    desktop --> http
    http <--> rest
    http <--> web
    presentation --> container
    presentation --> application
    presentation --> domain
    container --> application
    container --> adapters
    application --> ports
    application --> domain
    adapters -. implementiert .-> ports
    adapters --> domain
    ports --> domain
```

Einige Importe fehlen im Bild, damit es lesbar bleibt. Zum Beispiel lesen `app.d` und `presentation` die Einstellungen aus `infrastructure.configuration`, und `presentation.http` verwendet den Typ `Breakpoint` aus `ports`.

## Klassen: Anwendungsfälle und Ports

```mermaid
classDiagram
    direction TB
    class Container {
        +Settings settings
        +Workspaces workspaces
        +Identity identity
        +ManageFolders folders
        +ManageRepositories repositories
        +ManageAccounts accounts
        +ManageProjects projects
        +ManageLanguages languages
        +ManageSnippets snippets
        +ManageTemplates templates
        +BuildProject builder
        +AnalyzeProject analyzer
        +MeasureProject measurer
        +Sandbox sandbox
    }
    class BuildProject {
        -bool isBusy
        +list() CompilerStatus[]
        +forProject(project) CompilerStatus[]
        +execute(project, compiler, action, mode, input) BuildResult
        +startDebugging(project, compiler, input, breakpoints, watches, build) DebugState
        +control(session, command) DebugState
        +watch(session, watches) DebugState
        +convertRecipe(project, target) string
        +close()
    }
    class MeasureProject {
        +benchmark(project, compilers, mode, input, runs) Benchmark[]
        +profile(project, compiler, kind, input) Profile
    }
    class AnalyzeProject {
        +analyze(project) Report
    }
    class Workspaces {
        +save(name, data) SaveResult
        +load(name) string
        +list() string[]
    }
    class ManageFolders {
        +isAvailable() bool
        +read(directory) Folder
        +write(directory, changes, isForced) versions
    }
    class FolderStore {
        <<interface>>
    }
    class ManageLanguages
    class ManageSnippets
    class ManageTemplates
    class Toolchain {
        <<interface>>
        +status(compiler) CompilerStatus
        +build(job) CommandResult
        +test(job) CommandResult
        +run(job, input) CommandResult
        +measure(job, input, runs) Measurement
        +readProfile(job) string
        +convertRecipe(content, target) string
    }
    class Debugger {
        <<interface>>
        +isAvailable() bool
        +start(job, input, breakpoints, watches) DebugState
        +watch(session, watches) DebugState
        +execute(session, command) DebugState
        +isActive() bool
        +close()
    }
    class ISourceParser {
        <<interface>>
        +parse(file) SourceUnit
    }
    class SnapshotStore {
        <<interface>>
    }
    class ItemStore~T~ {
        <<interface>>
    }
    Container *-- BuildProject
    Container *-- MeasureProject
    Container *-- AnalyzeProject
    Container *-- Workspaces
    Container *-- ManageFolders
    Container *-- ManageLanguages
    Container *-- ManageSnippets
    Container *-- ManageTemplates
    MeasureProject --> BuildProject
    MeasureProject --> AnalyzeProject
    MeasureProject --> Toolchain
    BuildProject --> Toolchain
    BuildProject --> Debugger
    BuildProject --> ManageLanguages
    ManageSnippets --> ManageLanguages
    AnalyzeProject --> ISourceParser
    Workspaces --> SnapshotStore
    ManageFolders --> FolderStore
    ManageLanguages --> ItemStore~T~
    ManageSnippets --> ItemStore~T~
    ManageTemplates --> ItemStore~T~
```

`RestController` und `WebController` erhalten den `Container` und rufen dieselben Anwendungsfälle auf. Der eine antwortet mit JSON, der andere mit HTML-Fragmenten.

## Klassen: Konten und gemeinsame Projekte

```mermaid
classDiagram
    direction TB
    class Gateway {
        -Entry[string] entries
        +register(router)
    }
    class Platform {
        +Settings settings
        +ManageAccounts accounts
        +Sessions sessions
        +containerOf(identity) Container
    }
    class Container {
        +Identity identity
    }
    class Sessions {
        +open(tenant, user) string
        +find(token) bool
        +closeAll(tenant, user)
        +checkAttempt(key)
    }
    class ManageAccounts
    class ManageProjects {
        +list(by) ProjectView[]
        +read(by, id) ProjectView
        +write(by, id, changes, isForced) versions
        +setMembers(by, id, members) ProjectView
    }
    class ManageRepositories
    class AccountStores {
        <<interface>>
    }
    class Secrets {
        <<interface>>
    }
    class RepositoryHost {
        <<interface>>
    }
    class Tenant
    class User {
        +Role role
        +bool isDisabled
    }
    class Group {
        +string[] members
    }
    class SharedProject {
        +string owner
        +ulong revision
        +rightOf(user, groups) ProjectRight
    }
    class ProjectMember {
        +bool isGroup
        +ProjectRight right
    }
    Gateway --> Platform
    Gateway --> "je Benutzer" Container
    Platform *-- Sessions
    Platform *-- ManageAccounts
    Platform ..> Container : erzeugt
    Container *-- ManageProjects
    Container *-- ManageRepositories
    ManageAccounts --> AccountStores
    ManageAccounts --> Secrets
    ManageProjects --> AccountStores
    ManageRepositories --> RepositoryHost
    ManageRepositories --> Secrets
    AccountStores <|.. FileAccounts
    Secrets <|.. OpensslSecrets
    RepositoryHost <|.. GithubHost
    Tenant *-- "*" User
    Tenant *-- "*" Group
    Tenant *-- "*" SharedProject
    Group o-- "*" User
    SharedProject *-- "*" ProjectMember
```

Jeder Benutzer hat einen eigenen `Container`, dessen Ablage nur die Ordner seines Mandanten und seine eigenen kennt. Ohne Konten gibt es genau einen.

## Klassen: Ablage

```mermaid
classDiagram
    direction LR
    class SnapshotStore {
        <<interface>>
        +insert(id, data) bool
        +lookup(id) string
        +names() string[]
    }
    class ItemStore~T~ {
        <<interface>>
        +list() T[]
        +save(item)
        +remove(id) bool
    }
    class FileSnapshots {
        -string root
    }
    class MemorySnapshots
    class FileItems~T~ {
        -string root
    }
    class MemoryItems~T~
    class Language {
        +string id
        +string name
        +string[] extensions
        +string editorMode
        +string fileTemplate
        +bool isBuiltIn
        +validate()
    }
    class Snippet {
        +string id
        +string name
        +string language
        +string prefix
        +string text
        +bool isBuiltIn
        +validate()
    }
    class Template {
        +string id
        +string name
        +string description
        +string[string] files
        +bool isBuiltIn
        +validate()
        +instantiate(project) string[string]
    }
    SnapshotStore <|.. FileSnapshots
    SnapshotStore <|.. MemorySnapshots
    FolderStore <|.. DiskFolders
    ItemStore~T~ <|.. FileItems~T~
    ItemStore~T~ <|.. MemoryItems~T~
    ItemStore~T~ ..> Language : T
    ItemStore~T~ ..> Snippet : T
    ItemStore~T~ ..> Template : T
```

`DiskFolders` liest und schreibt Projektordner des Benutzers direkt und lehnt Änderungen ab, wenn eine Datei inzwischen eine andere Version hat.

`storage.type` entscheidet, ob der `Container` die Klassen für Dateien oder für den Arbeitsspeicher einsetzt. `FileSnapshots` überschreibt nie: Eine Sicherung wird vollständig geschrieben und dann per Hardlink unter ihrem Namen veröffentlicht. `FileItems` ersetzt Einträge durch Umbenennen.

## Klassen: Werkzeuge und Sandbox

```mermaid
classDiagram
    direction TB
    class Toolchain {
        <<interface>>
    }
    class Debugger {
        <<interface>>
    }
    class ISourceParser {
        <<interface>>
    }
    class ProcessToolchain {
        -string root
        -uint buildTimeout
        -uint runTimeout
        +directoryOf(project) JobDirectory
        +programOf(job) string
    }
    class GdbDebugger {
        +idleTimeout = 15 min
    }
    class Session {
        <<private>>
        +string id
        +bool isRunning
        +bool isClosed
    }
    class DparseSourceParser
    class Sandbox {
        +maxOutput = 256 KiB
        -Isolation isolation
        -Access access
        +problem() string
        +protection() Protection
        +find(executable) string
        +start(directory, command, usesAccess) ProcessPipes
        +run(directory, command, input, timeout, usesAccess) CommandResult
    }
    class Isolation {
        <<enumeration>>
        none
        bubblewrap
        flatpak
    }
    class Access {
        +bool network
        +string[] readable
        +string[] writable
    }
    class Protection {
        +string name
        +bool isActive
        +Access access
    }
    Toolchain <|.. ProcessToolchain
    Debugger <|.. GdbDebugger
    ISourceParser <|.. DparseSourceParser
    ProcessToolchain --> Sandbox
    GdbDebugger --> Sandbox
    GdbDebugger --> ProcessToolchain
    GdbDebugger *-- "0..1" Session
    Sandbox --> Isolation
    Sandbox --> Access
    Sandbox ..> Protection
    Protection --> Access
```

Alle externen Befehle laufen durch `Sandbox`. Der Parser arbeitet dagegen im Prozess des Servers und führt keinen Projektcode aus.

## Klassen: Build und Messung

```mermaid
classDiagram
    direction LR
    class Project {
        +string name
        +string[string] files
        +filesWith(extensions) string[]
        +languages() string[]
        +isLibrary() bool
    }
    class Compiler {
        +string id
        +string name
        +string language
        +string executable
        +string[] buildCommand
        +string[] testCommand
        +usesDub() bool
    }
    class BuildJob {
        +string project
        +string[string] files
        +string[] sources
        +BuildMode mode
    }
    class BuildMode {
        <<enumeration>>
        debug_
        release
        profile
        profileMemory
    }
    class ProgramInput {
        +string[] arguments
        +string standardInput
        +bool usesAccess
    }
    class CommandResult {
        +int exitCode
        +string output
        +bool isTimeout
        +bool isTruncated
        +isSuccess() bool
    }
    class BuildResult {
        +BuildAction action
        +bool hasRun
    }
    class Diagnostic {
        +Location location
        +size_t column
        +Severity severity
        +string message
    }
    class Benchmark {
        +isSuccess() bool
    }
    class Measurement {
        +long[] samples
        +int exitCode
        +bool isTimeout
    }
    class Timing {
        +size_t runs
        +double fastest
        +double median
        +double mean
        +double deviation
    }
    class Profile {
        +ProfileKind kind
        +bool hasRun
        +ulong total
    }
    class ProfileEntry {
        +string name
        +Location location
        +ulong count
        +ulong amount
        +double share
        +double totalShare
        +string type
    }
    Project ..> BuildJob : wird zu
    BuildJob --> Compiler
    BuildJob --> BuildMode
    BuildJob .. ProgramInput : zusammen ausgeführt
    BuildResult *-- "1" CommandResult : build
    BuildResult *-- "0..1" CommandResult : program
    BuildResult *-- "*" Diagnostic
    Benchmark --> Compiler
    Benchmark *-- "1" CommandResult : build
    Benchmark *-- Measurement
    Benchmark *-- Timing
    Profile *-- "1..2" CommandResult
    Profile *-- "*" ProfileEntry
```

## Klassen: Analyse

```mermaid
classDiagram
    direction LR
    class SourceUnit {
        +string moduleName
        +string file
        +string[] imports
        +bool isTest
    }
    class Declaration {
        +string name
        +SymbolKind kind
    }
    class Occurrence {
        +string name
        +size_t line
    }
    class Scope {
        +int parent
        +ScopeKind kind
    }
    class UsageAnalyzer {
        +analyze(units) Identifier[]
    }
    class Report {
        +coverage() size_t[2]
    }
    class SourceModule {
        +string name
        +string file
        +string[] imports
        +string[] externalImports
        +string[] importedBy
    }
    class Identifier {
        +string qualifiedName
        +SymbolKind kind
        +Visibility visibility
        +UsageStatus usage
        +uint references
        +uint testReferences
        +bool isUncertain
    }
    class Problem {
        +string file
        +size_t line
        +string message
    }
    class Documentation {
        +string text
        +DocParameter[] parameters
        +DocSection[] sections
    }
    class UsageStatus {
        <<enumeration>>
        used
        testOnly
        implicit
        publicUnused
        unused
    }
    SourceUnit *-- "*" Scope
    SourceUnit *-- "*" Declaration
    SourceUnit *-- "*" Occurrence
    SourceUnit *-- "*" Problem
    UsageAnalyzer ..> SourceUnit : liest
    UsageAnalyzer ..> Identifier : erzeugt
    Report *-- "*" SourceModule
    Report *-- "*" Identifier
    Report *-- "*" Problem
    Identifier *-- Documentation
    SourceModule *-- Documentation
    Identifier --> UsageStatus
```

## Sequenz: Anfrage prüfen

`Guard` prüft jede Anfrage, bevor sie einen Controller erreicht. Ohne eingestellten Schlüssel entfällt der mittlere Teil.

```mermaid
sequenceDiagram
    participant C as Client
    participant G as Guard
    participant H as Controller
    C->>G: HTTP-Anfrage
    alt Host ist nicht die eigene Adresse
        G-->>C: 403
    else Schlüssel eingestellt
        alt Startadresse mit gültigem token
            G-->>C: Weiterleitung auf / mit Cookie
        else weder Cookie noch Bearer gültig
            G-->>C: 401
        end
    end
    opt Pfad unter /api/ oder /ui/
        Note over G: X-UIM-Studio muss 1 sein,<br/>Origin fehlt oder ist die eigene
        G-->>C: 403, falls nicht erfüllt
    end
    G->>H: geprüfte Anfrage
    H-->>C: Antwort
```

Mit Benutzerkonten gibt es keinen Schlüssel. Stattdessen sucht `Gateway` nach `Guard` die Sitzung zum Cookie, prüft, ob Benutzer und Mandant noch aktiv sind, und übergibt an die Controller dieses Benutzers. Sonst antwortet es mit 401 oder leitet auf `/login` weiter.

## Sequenz: Gemeinsames Projekt ändern

```mermaid
sequenceDiagram
    participant A as Browser von Ada
    participant P as ManageProjects
    participant B as Browser von Bob
    A->>P: write(Änderungen mit ihren Versionen)
    P->>P: Recht prüfen, Versionen vergleichen
    P-->>A: neue Versionen
    loop alle 10 Sekunden
        B->>P: state
        P-->>B: revision
    end
    B->>P: read, falls revision neu ist
    P-->>B: Dateien, ungespeicherte von Bob bleiben
    B->>P: write mit alter Version derselben Datei
    P-->>B: 409, zuletzt von Ada
    opt Bob bestätigt
        B->>P: write mit force
    end
```

GitHub-Repositorys folgen demselben Muster, `GithubHost` übersetzt es in Trees, Commits und Refs der REST-Schnittstelle.

## Sequenz: Programm starten

Ablauf von `POST /ui/build/run`. `POST /api/v1/builds` unterscheidet sich nur in Eingabe und Ausgabe.

```mermaid
sequenceDiagram
    actor D as Entwickler
    participant B as Browser
    participant W as WebController
    participant U as BuildProject
    participant T as ProcessToolchain
    participant S as Sandbox
    D->>B: F5 in der Build-Ansicht
    B->>W: Projektdateien, Compiler, Eingaben
    W->>U: execute(project, compiler, run, mode, input)
    U->>T: status(compiler)
    T-->>U: verfügbar
    U->>U: Sperre setzen, sonst 503
    U->>T: build(job)
    T->>T: Projekt in ein leeres Verzeichnis schreiben
    T->>S: run(dub build)
    S-->>T: CommandResult
    T-->>U: CommandResult
    opt Build erfolgreich
        U->>T: run(job, input)
        T->>S: run(dub describe)
        S-->>T: Pfad des Programms
        T->>S: run(Programm, Argumente, usesAccess)
        S-->>T: CommandResult
        T-->>U: CommandResult
    end
    U->>U: Diagnosen aus der Ausgabe lesen, Sperre lösen
    U-->>W: BuildResult
    W-->>B: HTML-Fragment
    B-->>D: Ausgabe und Probleme
```

## Sequenz: Debuggen

```mermaid
sequenceDiagram
    participant B as Browser
    participant U as BuildProject
    participant T as ProcessToolchain
    participant D as GdbDebugger
    participant G as gdb in der Sandbox
    B->>U: Start mit Haltepunkten
    U->>T: build(job, debug)
    alt Build fehlgeschlagen
        U-->>B: Diagnosen
    else Build erfolgreich
        U->>D: start(job, input, breakpoints, watches)
        D->>G: starten, values.py laden, Haltepunkte setzen, -exec-run
        G-->>D: stopped
        D->>G: Aufrufliste, Variablen und überwachte Werte lesen
        G-->>D: Werte
        D-->>B: DebugState mit Sitzungskennung
        loop bis das Programm endet
            B->>U: next, step, finish, continue oder pause
            U->>D: execute(session, command)
            D->>G: Befehl über GDB/MI
            G-->>D: neuer Zustand
            D-->>B: DebugState
        end
        B->>U: stop
        U->>D: execute(session, stop)
        D->>G: Prozess beenden
    end
```

`BuildProject` verlangt, dass jeder Haltepunkt zu einer Projektdatei gehört und jeder überwachte Wert ein Pfad aus Namen, Feldern und Elementen ist. `values.py` liest Structs, Klassen und JSON nur aus dem Speicher und ruft keine Funktionen des Programms auf. Während einer Sitzung lehnt es weitere Builds, Messungen und Sitzungen ab.

## Sequenz: Desktop-Modus

GTK und der Server brauchen je eine eigene Hauptschleife, deshalb läuft das Fenster in einem zweiten Prozess desselben Programms.

```mermaid
sequenceDiagram
    actor D as Entwickler
    participant L as uim-studio --desktop
    participant W as uim-studio --window
    D->>L: starten
    L->>L: Schlüssel erzeugen, Datenverzeichnis sperren
    alt Sperre belegt
        L-->>D: Hinweis, dass das Studio bereits läuft
    else
        L->>L: Server auf 127.0.0.1:8788 öffnen
        L->>W: starten, Adresse mit Schlüssel über die Standardeingabe
        W->>L: GET / mit token
        L-->>W: Cookie, danach die Oberfläche
        W-->>D: Fenster
        Note over W: Startbild, bis die Oberfläche geladen ist,<br/>mindestens 1,2 Sekunden
        D->>W: schließen
        W-->>L: Prozessende
        L->>L: Server und Debugger beenden
    end
```

Endet umgekehrt der Server zuerst, beendet er das Fenster. Fällt er unerwartet aus, übernimmt das der Kernel (`PR_SET_PDEATHSIG`).

## Aktivität: Profil erstellen

```mermaid
flowchart TD
    start((Start)) --> check{Compiler verfügbar<br/>und über DUB?}
    check -- nein --> error[Fehler melden]
    check -- ja --> build[Mit Profiling bauen]
    build --> ok{Erfolgreich?}
    ok -- nein --> result[Bisheriges Ergebnis anzeigen]
    ok -- ja --> run[Programm einmal starten]
    run --> ended{Rechtzeitig und ohne<br/>abgeschnittene Ausgabe beendet?}
    ended -- nein --> result
    ended -- ja --> read{Profildatei vorhanden?}
    read -- nein --> error
    read -- ja --> kind{Art}
    kind -- Laufzeit --> time[trace.log auswerten]
    time --> locate[Projekt analysieren und<br/>Funktionen zuordnen]
    kind -- Speicher --> memory[profilegc.log auswerten]
    locate --> show[Teuerste Einträge anzeigen]
    memory --> show
    show --> finish((Ende))
    result --> finish
    error --> finish
```

## Zustand: Debug-Sitzung

```mermaid
stateDiagram-v2
    [*] --> running : start
    running --> paused : Haltepunkt, Schrittende, Signal oder pause
    paused --> running : next, step, finish, continue
    running --> finished : Programmende, stop oder Zeitgrenze
    paused --> finished : stop oder Zeitgrenze
    finished --> [*]
```

Die Zustände entsprechen `DebugStatus`. Die Zeitgrenze sind 15 Minuten ohne Befehl. Für eine beendete Sitzung antwortet die API mit 404.

## Verteilungsdiagramm

```mermaid
flowchart TB
    subgraph pc[Linux-Rechner]
        subgraph server[Serverbetrieb]
            browser[Browser<br/>dist, localStorage]
            srv[Prozess uim-studio<br/>127.0.0.1:8787]
            data[(data)]
            subgraph bwrap[Bubblewrap]
                tools1[Compiler, dub, gdb<br/>und Programme]
            end
            browser -- HTTP oder HTTPS --> srv
            srv --> data
            srv -- Pipes --> tools1
        end
        subgraph flatpak[Flatpak-App io.github.UIMSolutions.UIMStudio]
            win[Prozess mit Fenster<br/>WebKitGTK 6.0]
            app[Prozess uim-studio<br/>127.0.0.1:8788, eigenes Netzwerk]
            win -- HTTP mit Schlüssel --> app
        end
        appdata[(~/.var/app)]
        portal[Flatpak-Portal]
        subgraph sub[Weitere Sandbox]
            tools2[LDC, dub, gdb<br/>und Programme]
        end
        app --> appdata
        app -- flatpak-spawn --> portal
        portal --> tools2
    end
```

Der Desktop-Modus ohne Flatpak verbindet beides: Fenster und Schlüssel wie in der Flatpak-App, Bubblewrap wie im Serverbetrieb, Daten unter `~/.local/share/uim-studio`. Im statischen Betrieb gibt es nur den Browser und einen beliebigen Webserver für `dist`.
