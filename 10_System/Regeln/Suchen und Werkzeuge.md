---
titel: Regeln Suchen und Werkzeuge
zweck: Regelmodul zur Root-AGENTS.md, zu lesen vor dem Gang ins Belegarchiv, vor der Arbeit mit einem eingehängten oder fremden Repo, vor dem Schreiben eines Windows-Pfads über die Shell und vor der Meldung, etwas fehle
type: systemdoku
stand: 2026-12-26
---

# Regeln: Suchen und Werkzeuge

**Wann:** vor dem Gang ins Belegarchiv, vor der Arbeit mit einem eingehängten oder fremden Repo, vor dem Schreiben eines Windows-Pfads über die Shell und vor der Meldung, etwas fehle.

Dieses Modul gilt in voller Härte wie die Root-`AGENTS.md`, aus der sein Wortlaut stammt; die Abschnittsnummern sind gleich geblieben, und was aus einer Aufzählung hier fehlt, steht vollständig dort. Es ist Mechanik und wird bei einem Update ersetzt: Eigene Regeln gehören nach `MEIN-SYSTEM.md`, Abschnitt 2, nie hierher.

## Zu Abschnitt 3. Werkzeuge

- **Coding-Agent** (Claude Code, Codex, Gemini CLI etc.): native Lese-, Such- (Grep/Glob) und Schreibwerkzeuge für alles. PowerShell nur für Git, Zeitstempel und das Index-Skript.
- **Chat-Harness** (ein Chat-Programm mit Datei- und Werkzeug-Zugriff auf den Ordner): Filesystem-Tool (lesen, schreiben, listen) plus PowerShell. Achtung: `search_files` des Filesystem-Tools sucht NUR Dateinamen. Inhaltssuche IMMER via PowerShell `Select-String`.

**Windows-Pfade nie über ein Bash-Heredoc in ein Python- oder Shell-Skript schreiben.** Auf dem Weg durch das Bash-Werkzeug wird aus einem doppelten Backslash ein einfacher, und was danach im Skript ankommt, liest die Zielsprache als Escape-Sequenz: Aus einem Pfad der Form `<Laufwerk>\<Ordner>\<Zweistellige Nummer>_<Name>` wird eine Zeichenkette mit unsichtbaren Steuerzeichen, weil Python eine Ziffernfolge nach dem Backslash als Oktalzahl liest. Der Schreibvorgang meldet Erfolg, die Datei sieht im Editor fast richtig aus, und erst eine byteweise Prüfung zeigt den Schaden. Richtig ist eines von beiden: das native Schreibwerkzeug deines Werkzeugs benutzen, oder PowerShell, wo der Backslash kein Escape-Zeichen ist. Das gilt für jeden Weg, auf dem ein Windows-Pfad durch die Shell in eine andere Sprache gelangt, auch für ein `python -c` mit dem Pfad im String-Literal.

Fehlerausgabe in einer Bash-Shell immer mit `2>/dev/null` unterdrücken, nie mit `2>nul`. `nul` ist die Schreibweise von cmd.exe und PowerShell; in der Bash-Shell legt sie eine echte Datei namens `nul` im Repo-Root an, die PowerShell danach nicht mehr sehen oder löschen kann, weil der Name unter Windows ein reservierter Gerätename ist. Aufräumen geht dann nur über die Bash-Shell.

**Ein fremdes Repo, das als Ordner statt per Klon ankommt, bekommt keinen Git-Befehl, bevor seine `.git\config` gelesen ist** (seit 4.1): Ein dort gesetztes `core.fsmonitor` oder ein anderer Schlüssel, der einen Befehl startet, läuft bei jedem Statusabruf mit, und mehrere Coding-Agenten fragen den Status beim Öffnen eines Ordners von selbst ab (Sicherheitsbefund "GitSpawn", September 2026). Eine globale Git-Einstellung hebt das nicht auf, weil die Einstellung im Projekt Vorrang hat. Fremde Repos kommen deshalb per `git clone`, nie als Ordnerkopie mit `.git`; die Anleitung dazu für den Menschen steht in `ANLEITUNG.md`, Teil 5, Schritt 0.4a.

## Zu Abschnitt 4. Suchstrategie (bei jeder Wissensfrage, in dieser Reihenfolge)

3. **Volltextsuche mit Synonymen:** Verlass dich nie nur auf das wörtliche Frage-Wort. Generiere selbst mehrere Synonyme und verwandte Begriffe und suche im Datei-INHALT. Coding-Agent: Grep-Werkzeug. Chat-Harness:
   ```powershell
   Get-ChildItem -Path 'C:\Leo' -Recurse -Filter '*.md' | Select-String -Pattern 'Begriff1','Synonym2','Synonym3' -List | Select-Object -ExpandProperty Path
   ```

   Gibt nur Trefferpfade zurück, kaum Tokens.

Der Index ist Beschleuniger, nicht Filter: Er gibt den semantischen Einstieg, die Synonym-Volltextsuche ist das Sicherheitsnetz gegen versteckte Informationen.

**Eingehängte Repos gehören zur Suche** (seit 4.5): Ein geteiltes Wissensrepo, das als Ordner in einem Themenordner hängt (Skill `leo-repo-einhaengen`), wird bei jeder Frage zu seinem Thema genauso gelesen und durchsucht wie die eigenen Dateien. Der Index führt es mit seinen Dateien, als fremdes Repo markiert; Einstieg sind `README.md` und `AGENTS.md` darin, und die `AGENTS.md` des Repos gilt wie eine lokale Rolle. Die Volltextsuche findet es, weil das Einrichtungsskript den Ordner in `.ignore` freigibt; fehlt die Freigabe, wird mit dem Ordner als Suchpfad gesucht. Eine Antwort aus einem eingehängten Repo nennt die Quelle als solche ("laut dem geteilten Repo X"), weil sein Inhalt anderen gehört und sich ändert; vor einer Antwort, die auf seinem Stand beruht, wird er abgeglichen (Skill, Schritt "Stand abgleichen").

**Ein eingehängtes Repo wird nur auf dem neuesten Stand benutzt** (seit 4.7). Kein Agent liest, durchsucht oder ändert ein eingehängtes Repo, dessen Stand nicht in dieser Session oder in den letzten 24 Stunden geprüft wurde (Grundpflege in Abschnitt 1, dritter Schritt). Ein gesperrtes Repo bleibt unbenutzt, bis es abgeglichen ist; eine Antwort zu seinem Thema sagt dann, dass sie ohne das Repo entstanden ist und warum. Wer für ein geteiltes Repo Werkzeuge baut, die in fremden Systemen schreiben, lässt sie den Stand zusätzlich selbst prüfen und bei Rückstand abbrechen, weil ein Agent, der ein Werkzeug direkt aufruft, eine Textregel überliest.

## Zu Abschnitt 15. Live-Daten

- Echte Deep Research läuft extern (Gemini, Claude); Berichte werden als Markdown in `90_Inbox` importiert.
