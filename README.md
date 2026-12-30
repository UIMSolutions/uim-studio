# UIM Studio 0.1.0 – Web-Prototyp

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
