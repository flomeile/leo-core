---
titel: Kern-Dateien
zweck: Legt fest, welche Dateien zum Grundgerüst gehören und bei einem Update ersetzt werden dürfen, und welche dir gehören
type: systemdoku
version: 7.0
stand: 2026-12-26
---

# Kern-Dateien: was ein Update anfassen darf

Diese Liste ist die Grundlage für den Skill `leo-mechanik-update`. Sie beantwortet eine einzige Frage: Wenn das Grundgerüst weiterentwickelt wird, welche Dateien dürfen bei dir ersetzt werden, ohne dass etwas von dir verloren geht.

Drei Kategorien, und die Zuordnung ist bindend.

## A. Kern: wird bei einem Update ersetzt

Diese Dateien sind Mechanik. Sie sind bei allen Nutzern identisch und sollen es bleiben. **Editiere sie nicht.** Was du ändern willst, gehört nach `MEIN-SYSTEM.md`.

| Datei | Was sie tut |
|---|---|
| `AGENTS.md` | Die Arbeitsregeln, die in jeder Antwort wirken, und die Tabelle der Regelmodule (seit 7.0). Enthält bewusst keine Namen und keine Pfade, die aufgelöst werden müssten |
| `10_System\Regeln\Antworten.md` | Das erste der zehn Regelmodule: der Wortlaut der Regeln, die eine bestimmte Handlung betreffen, gelesen vor dieser Handlung (seit 7.0). Nur diese zehn gehören zum Kern; ein Modul, das du daneben anlegst, gehört dir und wird in `MEIN-SYSTEM.md`, Abschnitt 2 genannt |
| `10_System\Regeln\Arbeitsbereich und Sperren.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Bauen und Testen.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Belege und Datenstand.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Dateien ablegen.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Fremde Systeme.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Git.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Grundpflege und Updates.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Skills und Harness.md` | Regelmodul (seit 7.0) |
| `10_System\Regeln\Suchen und Werkzeuge.md` | Regelmodul (seit 7.0) |
| `00_INDEX\regeln-doppelt.json` | Die Sätze, die absichtlich im Kern und in einem Modul stehen; der Health-Check prüft, dass beide Fassungen gleich sind (seit 7.0) |
| `10_System\Kern-Dateien.md` | Diese Liste |
| `02_Skills\leo-mechanik-update.md` | Der Update-Skill selbst |
| `02_Skills\leo-wrap-up.md` | Kern-Skill |
| `02_Skills\leo-system-health-check.md` | Kern-Skill |
| `02_Skills\leo-themenordner-anlegen.md` | Kern-Skill |
| `02_Skills\leo-skill-ersteller.md` | Kern-Skill |
| `02_Skills\leo-system-optimierung.md` | Kern-Skill: Regeltreue-Messung mit kaltem Prüfset (seit 1.18) |
| `02_Skills\leo-voice-check.md` | Arbeits-Skill: ausgehende Texte gegen die eigene Voice-Datei prüfen (seit 2.3) |
| `02_Skills\leo-faktencheck.md` | Arbeits-Skill: Tatsachenbehauptungen gegen Primärquellen prüfen (seit 2.3) |
| `02_Skills\leo-notiz.md` | Arbeits-Skill: offene Punkte als Status-Block mit Wiedervorlage verankern (seit 2.3) |
| `02_Skills\leo-first-principles.md` | Arbeits-Skill: Modelle und Prozesse von Grund auf neu denken (seit 2.3) |
| `02_Skills\leo-inbox-ingest.md` | Arbeits-Skill: Rohquellen aus der Inbox verlustfrei zu Wissensnotizen verarbeiten und ins Belegarchiv legen; wird vorgeschlagen, nie ungefragt gestartet (seit 4.3) |
| `02_Skills\leo-repo-einhaengen.md` | Arbeits-Skill: ein geteiltes Wissensrepo als Ordner einhängen (Owner klont, alle anderen forken), absichern, abgleichen, Änderungen per Pull Request vorschlagen (seit 4.5) |
| `00_INDEX\scripts\eingehaengtes-repo-einrichten.ps1` | Richtet ein eingehängtes Repo ein: Eintrag in der `.gitignore`, geschäftliche Git-Identität, drei Hook-Stubs, Selbsttest (seit 4.5) |
| `00_INDEX\githooks\eingehaengt-pre-commit` | Sperrbegriff-Hook für eingehängte Repos (Commit, Commit-Nachricht, Push), liest deine Liste `00_INDEX\scripts\lib\wissensrepo-sperrbegriffe.txt`; wirkt nur in den eingehängten Repos, nicht in deinem eigenen (seit 4.5) |
| `00_INDEX\scripts\lib\eingehaengt-ausschluss.ps1` | Findet eingehängte Repos, damit der Index sie als fremdes Repo markiert und der Health-Check sie nach den Regeln eines geteilten Repos prüft (Stand gegen das Original, tote Links) statt nach deinen (seit 4.5) |
| `00_INDEX\scripts\eingehaengt-hook-tests.ps1` | Regressionsreihe für Hook, Einrichtung, Suchfreigabe und Linkprüfung, 35 Fälle, Pflicht vor und nach jeder Änderung an einem der drei (seit 4.5) |
| `00_INDEX\scripts\eingehaengte-repos-aktuell.ps1` | Prüft bei jedem Sessionstart und spätestens alle 24 Stunden, ob die eingehängten Repos aktuell sind: zieht `main` per Fast-Forward nach, sperrt bei lokalen Änderungen, auseinandergelaufenem Stand, fehlendem Netz oder fehlendem Original (`AGENTS.md`, Abschnitt 1, Grundpflege; seit 4.7). Der Zeitstempel `10_System\eingehaengte-repos-last-run.txt`, den es schreibt, gehört dir und steht in der `.gitignore` |
| `00_INDEX\scripts\eingehaengte-repos-aktuell-tests.ps1` | Regressionsreihe dafür mit echten Git-Repos, 15 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 4.7) |
| `10_System\Pruefset-Vorlage.md` | Vorlage für das eigene Prüfset; die daraus angelegte `Pruefset.md` gehört dir und wird nie ersetzt (seit 1.18) |
| `02_Skills\README.md` | Erklärt, was ein Skill ist |
| `00_INDEX\scripts\build-index-geruest.ps1` | Index-Automatik |
| `00_INDEX\scripts\health-check.ps1` | Prüfskript |
| `00_INDEX\scripts\build-skill-wrapper.ps1` | Erzeugt die Skill-Zeiger für alle Werkzeuge (Abschnitt 11a) |
| `00_INDEX\scripts\guard-workspace.ps1` | Schreib-Hälfte der Standardsperre: blockiert Schreibzugriffe ausserhalb des Arbeitsbereichs und der Freigaben, jeden Schreibversuch des Agenten an den beiden Freigabelisten, jeden Aufruf von `freigeben.ps1` und `sperre-haerten.ps1` aus einer Session, jede Anforderung von Adminrechten, geplante Tasks, Dienste und Autostart, kodierte Befehle (beides seit 6.7) und erzeugte Ausgabeformate in Themenordnern (Abschnitte 5 und 18; Freigaben seit 5.0) |
| `00_INDEX\scripts\guard-workspace-tests.ps1` | Regressionsreihe für die Schreib-Hälfte, 327 Fälle unter Windows, nicht aus einer Kopie im Scratchpad zu fahren, seit 7.0 mit `-Anteil 1/4` bis `4/4` in vier gleichzeitige Läufe teilbar, Pflicht vor und nach jeder Änderung am Hook oder an `00_INDEX\scripts\lib\arbeitsbereich.ps1` (seit 3.2; seit 3.3 mit eigener Reihe für macOS/Linux; seit 4.8 mit gemeinsamen Fällen für beide Plattformen und `-Exe powershell` für Windows PowerShell 5.1; seit 5.0 mit Freigaben, Unter-Sperren, Listen und Freigabebefehl) |
| `00_INDEX\scripts\lib\arbeitsbereich.ps1` | Gemeinsame Logik der Standardsperre für Lese- und Schreib-Hook, Freigabebefehl und Health-Check: die eingebauten Orte, die beiden Listen, die Pfaderkennung im Befehlstext und der Wortlaut der Sperrmeldung mit Freigabebefehl (Abschnitt 18, seit 5.0) |
| `00_INDEX\scripts\freigeben.ps1` | Der Befehl, mit dem du selbst in deinem eigenen PowerShell-Fenster einen Ordner freigibst (er fragt jedes Mal nach der Stufe: nur Lesen oder Lesen und Schreiben), eine Freigabe zurücknimmst oder einen Unterordner wieder sperrst; verlangt eine Bestätigung an der Tastatur und committet die Änderung. Dein Agent kann ihn nicht ausführen (Abschnitt 18, seit 5.0) |
| `00_INDEX\scripts\freigeben-tests.ps1` | Regressionsreihe für den Freigabebefehl und die Listen, 72 Fälle, unter `pwsh` und mit `powershell` zu fahren (seit 5.0) |
| `00_INDEX\scripts\hooks-einrichten.ps1` | Schreibt die Kern-Hooks in `.claude\settings.json` und `.codex\hooks.json` für die Plattform dieses Rechners (Windows `powershell`, macOS/Linux absoluter `pwsh`-Pfad, in Codex der ausgeschriebene Repo-Pfad) und setzt `onFailure: block` auf die Sperren; seit 5.3 trägt es den Eintrag der Versionsprüfung unter `SessionStart` selbst ein und ersetzt einen beschädigten, seit 6.0 ebenso die beiden neuen Sperren; seit 6.0 richtet es ohne Härtung die Sperren für alle Projekte in den persönlichen Einstellungen ein, aus dem auf GitHub geprüften Versionsstand (mit `-NurProfil` ruft es die Versionsprüfung beim Sessionstart selbst auf) und trägt dort einen Eintrag beim Sessionstart ein, der eine unvollständige Kopie in jedem Projekt ohne Netz aus dem geprüften Commit wiederherstellt (`-Reparatur`, im Kind über die Versionsprüfung mit `-ImKind`), und räumt die Einträge eines verschobenen oder gelöschten Repos ab; der Agent darf es selbst ausführen (Abschnitt 18, seit 5.1) |
| `00_INDEX\scripts\sperre-haerten.ps1` | Härtung mit verwalteten Einstellungen: Schutzkopie der Sperren und Listen im Systemordner, eigene Datei in `managed-settings.d` mit `allowManagedHooksOnly`; nur du führst es aus, mit Bestätigung der Adminrechte, und nach jedem Update erneut; `-Zurueck` stellt den Stand vor dem letzten Härten wieder her, höchstens fünf Stände (Abschnitt 18, seit 5.1, Rückweg seit 6.7) |
| `00_INDEX\scripts\leo-hook.ps1` | Verteiler für die Hooks aus den verwalteten oder den persönlichen Einstellungen: startet die Sperren aus einer Kopie ausserhalb des Repos (seit 5.1), seit 6.0 in jedem Projekt des Rechners, ausserhalb des Leo-Kinds mit dem Projektordner als Arbeitsbereich; ist die Kopie unvollständig, sperrt er mit einer Meldung, die den Weg zur Heilung nennt; seit 6.3 startet er auch die Sperren aus `.claude\settings.json` im Repo und nennt bei einer fehlenden Sperre die Datei und einen Virenschutz als wahrscheinliche Ursache |
| `00_INDEX\scripts\haerten-tests.ps1` | Regressionsreihe für Hook-Einrichtung, Härtung, Verteiler und Sperren im Benutzerprofil samt Versionsprüfung beim Sessionstart und Reparatur einer unvollständigen Kopie ohne Netz, auch im Kind mitten im Update und nach einem verschobenen Repo, seit 6.7 mit dem Rückweg `-Zurueck`, 159 Fälle, in einem Testordner ohne Adminrechte und ohne das echte Benutzerprofil; die Fälle für macOS/Linux sind als ungeprüft markiert (seit 5.1) |
| `00_INDEX\scripts\guard-git.ps1` | Sperre gegen pauschales Stagen (`git add -A`, `--all`, `.`, seit 3.3), gegen Pushes auf den Standardzweig fremder Repos und auf Adressen statt Remotes, gegen schreibende `gh api`-Aufrufe am Pull Request vorbei und gegen jedes Mergen (`gh pr merge`, Merge über `gh api`, seit 6.0); als Hook wirksam in jedem Berechtigungsmodus (Abschnitt 12) |
| `00_INDEX\scripts\guard-git-tests.ps1` | Regressionsreihe dafür mit Wegwerf-Repos, 131 Fälle (seit 3.3, seit 6.0 mit Push und Merge, seit dem Schlusstest von 6.0 mit Umgehungen über Starter, Einstellungen und Remotes) |
| `00_INDEX\scripts\guard-mail.ps1` | Mailversand-Sperre: jede Mail aus einer Session geht nur über `lib\gmail-senden.py`, jeder andere Sendeweg ist blockiert (Abschnitt 16, seit 3.4) |
| `00_INDEX\scripts\guard-mail-tests.ps1` | Regressionsreihe für die Mailversand-Sperre, 24 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 3.4) |
| `00_INDEX\scripts\guard-fremdsysteme.ps1` | Sperre für Fremdsysteme: Schreiben in Google, Microsoft 365 und vergleichbare Dienste nur über ein Werkzeug mit Freigabefenster, Schlüsseldateien aus Schutzlisten, keine Schlüssel in Repos, Pflicht der Firmenschicht (Abschnitt 16, seit 6.0) |
| `00_INDEX\scripts\guard-fremdsysteme-tests.ps1` | Regressionsreihe dafür, 86 Fälle (seit 6.0) |
| `00_INDEX\scripts\guard-extern.ps1` | Connector-Sperre: Versenden (auch Posten und Einladen), Löschen, Teilen, Mergen und Schreiben in Google über einen Connector gesperrt, Freigabe nur durch den Besitzer (Abschnitt 16, seit 6.0) |
| `00_INDEX\scripts\guard-extern-tests.ps1` | Regressionsreihe dafür, 55 Fälle (seit 6.0) |
| `00_INDEX\scripts\guard-finanzen.ps1` | Finanz-Sperre: Geldplattformen, gespeicherte Anmeldedaten, Webmail und Konto-Sicherheitsseiten gesperrt, Sicherheitsmails in Werkzeugausgaben ausgeblendet, Sicherheits-Audit beim Sessionstart und im Health-Check (Abschnitt 18, seit 6.1) |
| `00_INDEX\scripts\guard-finanzen-tests.ps1` | Regressionsreihe dafür, 135 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 6.1) |
| `00_INDEX\scripts\sicherheitsmail.json` | Muster für Sicherheitsmails (Einmalcodes, Anmelde- und Passwortlinks), gelesen von der Finanz-Sperre aus jeder Kopie der Sperren (seit 6.1) |
| `00_INDEX\scripts\guard-fremdinhalt.ps1` | Fremd-Modus gegen eingeschleuste Anweisungen: nach fremdem Inhalt Rückfrage vor Abrufen auf Adressen aus dem fremden Text, vor Senden an fremde Hosts und vor Übernahmen in steuernde Dateien, Sammeldienste immer gesperrt, Suche nach eingeschleusten Anweisungen und Meldepflicht am Ende der Antwort (Abschnitt 16, seit 6.2); seit 6.7 auch die Anrede mit `@` und dem Systemnamen, ausser von deinem eigenen GitHub-Konto |
| `00_INDEX\scripts\guard-fremdinhalt-tests.ps1` | Regressionsreihe dafür, 190 Fälle mit Wegwerf-Repo und nachgebauten Verläufen, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 6.2) |
| `00_INDEX\scripts\guard-fremdinhalt-anrede-tests.ps1` | Regressionsreihe für die Anrede mit `@` (Systemname, eigenes und fremdes GitHub-Konto), 41 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 6.7) |
| `00_INDEX\scripts\fremdinhalt.json` | Regeln des Fremd-Modus: Modus, was als fremd gilt, steuernde Dateien, Sammeldienste, Muster eingeschleuster Anweisungen; gelesen aus jeder Kopie der Sperren (seit 6.2) |
| `00_INDEX\scripts\guard-fremdinhalt-gh-tests.ps1` | Regressionsreihe für das Ziel eines `gh`-Befehls (eigenes oder fremdes Repo, auch ohne genanntes Ziel), 61 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 7.0) |
| `00_INDEX\scripts\guard-fremdinhalt-gh-lesen-tests.ps1` | Regressionsreihe dafür, wie die Sperre einen `gh`-Befehl liest: Schreibweisen des Ziels, mehrere Befehle in einer Zeile, Text mit `gh` darin und lange Befehle mit Zeitgrenze, 293 Fälle, unter `pwsh` und unter `powershell` zu fahren (seit 7.0) |
| `00_INDEX\scripts\guard-pflichtlektuere.ps1` | Pflichtlektüre: hält eine Handlung an, bis das Regelmodul oder die lokale `AGENTS.md` dazu in dieser Session ganz gelesen ist, und eine Schlussantwort mit einem Entwurf an Dritte, bis die Voice-Datei gelesen ist. Eine Sorgfaltspflicht, keine Sicherheitsgrenze: Im Zweifel läuft die Arbeit weiter (seit 7.0) |
| `00_INDEX\scripts\pflichtlektuere.json` | Regeln der Pflichtlektüre: welche Datei vor welcher Handlung, dazu der Modus `scharf`, `test` oder `aus` (seit 7.0) |
| `00_INDEX\scripts\guard-pflichtlektuere-tests.ps1` | Regressionsreihe dafür mit nachgebauten Verläufen, 390 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren, mit `-Teil 1` und `-Teil 2` in zwei Hälften (seit 7.0) |
| `00_INDEX\scripts\eigene-regeln-pruefen.ps1` | Vergleicht nach einem Update Satz für Satz, ob alles noch da ist, was du selbst in deine `AGENTS.md` geschrieben hattest, und nennt den heutigen Ort (Skill `leo-mechanik-update`, Schritt 5c, seit 7.0) |
| `00_INDEX\scripts\eigene-regeln-pruefen-tests.ps1` | Regressionsreihe dafür mit einem Wegwerf-Repo, 23 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 7.0) |
| `00_INDEX\scripts\lib\schutzliste.ps1` | Liest die Schutzlisten der eingehängten Repos aus ihrer Fassung auf GitHub und prüft die Pflicht der Firmenschicht (seit 6.0) |
| `00_INDEX\scripts\pruef-frontmatter.ps1` | Frontmatter-Prüfung nach jedem Schreiben: gibt ungültiges YAML im Frontmatter einer geschriebenen `.md` sofort zur Reparatur zurück und erinnert an `stand:`, wenn das Datum vor heute liegt (Abschnitte 5 und 7, seit 4.9) |
| `00_INDEX\scripts\lib\frontmatter-pruefung.ps1` | Die Prüfregeln für Frontmatter, gemeinsam für den Hook und den Health-Check (Kategorie `Frontmatter`), damit beide dasselbe melden (seit 4.9) |
| `00_INDEX\scripts\pruef-frontmatter-tests.ps1` | Regressionsreihe für Hook und Prüfregeln, 25 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 4.9) |
| `00_INDEX\scripts\guard-read.ps1` | Lese-Hälfte der Standardsperre: blockiert in Read, Grep, Glob und den Shell-Werkzeugen das Lesen ausserhalb des Arbeitsbereichs und der Freigaben, die Unter-Sperren aus `00_INDEX\gesperrte-pfade.txt` und überall Zugangsdaten (`.env`, Schlüssel, `.ssh`, `.aws`, Token-Dateien) (Abschnitt 18, seit 3.8; Standardsperre seit 5.0) |
| `00_INDEX\scripts\guard-read-tests.ps1` | Regressionsreihe für die Lese-Hälfte, 81 Fälle unter Windows, nicht aus einer Kopie im Scratchpad zu fahren, darunter Umlaute und Leerzeichen im Pfad (seit 3.8; seit 5.0 mit Freigaben und `-Exe powershell`) |
| `00_INDEX\scripts\version-check.ps1` | Versionsprüfung ohne Modell: eingespielte Version gegen den neuesten Tag auf GitHub (seit 4.0); seit 5.3 als Hook beim Sessionstart, mit Netz höchstens einmal je 24 Stunden, mit dem Auftrag zum Einspielen bei Rückstand und den neuen Mitteilungen des Herausgebers (`AGENTS.md`, Abschnitt 1, Grundpflege). Von Hand oder als Rückfall ohne Hook eine Zeile Ausgabe plus je Mitteilung eine Zeile. Die beiden Zustandsdateien, die es schreibt (`10_System\version-check-last-run.txt` und `10_System\mitteilungen-last-run.txt`), gehören dir und stehen in der `.gitignore` |
| `00_INDEX\scripts\version-check-tests.ps1` | Regressionsreihe dafür mit echten Git-Repos, 41 Fälle (Rückstand und aktuell, beide Modi, Widerspruch, kein Netz, 24-Stunden-Takt, Mitteilungen neu, gelesen, leer, nicht abrufbar, Repo des Herausgebers, Hook-Einrichtung für Windows und macOS/Linux samt Ergänzen und Reparieren des Eintrags), unter `pwsh` und mit `-Exe powershell` zu fahren (seit 5.3) |
| `MITTEILUNGEN.md` | Die Mitteilungen des Herausgebers an alle Systeme auf diesem Kern. Gelesen wird sie von GitHub, nicht aus deiner Kopie; deine Kopie ist nur ein Abbild (seit 5.3) |
| `00_INDEX\scripts\lib\google_zugang.py` | Gemeinsame Google-Anmeldung (OAuth, Token im Benutzerprofil, eine Scope-Liste) für alle Skripte der Google-Anbindung (seit 3.4) |
| `00_INDEX\scripts\lib\mail_text.py` | HTML-, Text- und Adresshilfen für das Sendeskript (seit 3.4); entfernt seit 7.0 vor dem Freigabefenster alles, was du dort oder der Empfänger in der Mail nicht sehen könnte |
| `00_INDEX\scripts\lib\mail-text-tests.py` | Regressionsreihe dafür, 90 Fälle, ohne Google-Zugang (seit 7.0) |
| `00_INDEX\scripts\lib\gmail-senden-tests.py` | Regressionsreihe für das Sendeskript, ohne Google-Zugang und ohne Versand. Sie lädt das Sendemodul, deshalb startest nur du sie, in deinem eigenen Fenster; deinem Agenten sperrt die Mailversand-Sperre den Aufruf (seit 7.0) |
| `00_INDEX\scripts\lib\mail_sperrmuster.py` | Muster für das Mail-Sperrnetz: Zugangsdaten sperren hart, Karten-, AHV- und IBAN-Nummern werden markiert (Abschnitt 16, seit 4.10) |
| `00_INDEX\scripts\lib\mail-sperrmuster-tests.py` | Regressionsreihe dafür, 25 Fälle, Pflicht vor und nach jeder Änderung an den Mustern (seit 4.10) |
| `00_INDEX\scripts\lib\google-sheets-fetch.py` | Holt ein Google Sheet als xlsx und Markdown-Tabelle in den Zwischenspeicher, für kopflose Läufe ohne Connector (seit 3.4) |
| `10_System\Google-Anbindung.md` | Einmalige Einrichtung des Google-Zugangs (Cloud-Projekt, APIs, Nutzertyp, OAuth-Client) und Kurzfassung der Mailregeln (seit 3.4) |
| `00_INDEX\scripts\pruefkopie.ps1` | Legt die Wegwerf-Kopie an, in der die kalten Prüfläufe laufen, damit erfundener Testinhalt nie ins echte Repo gelangt (Skill `leo-system-optimierung`, Schritt 2; seit 4.3) |
| `00_INDEX\scripts\findetest.py` | Findetest: misst kalt, ob der Agent zu einer Frage die Datei mit der Antwort findet (Skill `leo-system-optimierung`, Schritt 6d; seit 6.3) |
| `00_INDEX\scripts\findetest-fragen-beispiel.json` | Beispielsatz für den Findetest zu den Dateien des Grundgerüsts; dein eigener Satz steht in `findetest-fragen.json` (Kategorie C, seit 6.3) |
| `00_INDEX\scripts\session-kosten.py` | Misst den Verbrauch aller lokalen Claude-Code-Sessions zu Listenpreisen und liefert dem Health-Check die Ausreisser (Abschnitt 13, seit 3.3); die Berichtsdatei, die dabei entsteht (`00_INDEX\session-kosten.md`), gehört dir |
| `00_INDEX\scripts\weekly-diagnose.ps1` | Unbeaufsichtigte Wochendiagnose; bei jedem Lauf entsteht `10_System\health-check-report.txt`, und diese Berichtsdatei gehört dir (seit 1.19) |
| `00_INDEX\githooks\pre-commit` | Schutz vor beschädigten Commits und vor Zugangsschlüsseln im Commit, seit 7.0 auch vor einem Grundkontext, der über deine feste Grenze wächst (nur in einer Session deines Agenten) |
| `00_INDEX\scripts\pre-commit-tests.sh` | Regressionsreihe dafür in einem Wegwerf-Repo, 30 Fälle, Aufruf `sh 00_INDEX/scripts/pre-commit-tests.sh` (seit 6.7) |
| `00_INDEX\scripts\health-check-tests.ps1` | Regressionsreihe für drei Stellen im Health-Check (Memory-Ordner, Umlaut im Dateinamen, Kernliste mit den Regelmodulen), 8 Fälle, unter `pwsh` und mit `-Exe powershell` zu fahren (seit 6.7) |
| `00_INDEX\githooks\pre-push` | Herausgeber-Gate: läuft vor jedem Push ein Prüfskript, wenn `git config leo.releaseGate` gesetzt ist; ohne den Wert tut der Hook nichts (seit 3.7) |
| `.gitattributes` | Zeilenenden-Behandlung |
| `README.md` | Was dieses Grundgerüst ist. Beschreibt die Mechanik, nicht dich |
| `.github\ISSUE_TEMPLATE\mechanik-befund.md` | Die Issue-Vorlage für Befunde am Kern; wirkt nur im Core-Repo, gehört aber zur Mechanik (Lücke, gefunden im kalten Update-Lauf am 03.09.2026) |
| `00_INDEX\README.md` | Erklärt, wie die Indexdateien zusammenspielen |

Die generierten Skill-Zeiger in `.claude\skills\`, `.agents\skills\`, `.gemini\skills\`, `.cursor\skills\`, `.cline\skills\` und `.opencode\skills\` stehen bewusst in keiner der drei Kategorien: Sie werden bei jedem Health-Check neu aus deinem Register erzeugt und sind jederzeit wegwerfbar. Ein Update muss sie weder ersetzen noch schützen. Eigene Skills, die du dort liegen siehst, sind kein Verlust, wenn sie verschwinden: Die Wahrheit steht in `02_Skills`.

Ausnahme innerhalb dieser Dateien: **Inhalte von `AUTO:...:BEGIN/END`-Blöcken gehören nie zum Kern.** Sie werden maschinell erzeugt (z.B. die Rollen-Tabelle in der `AGENTS.md`) und nach einem Update ohnehin neu geschrieben, sobald das Index-Skript läuft.

## B. Kern mit lokalem Anteil: wird eingearbeitet, nie ersetzt

Diese Dateien sind Mechanik, tragen aber zwingend etwas von dir. Ein Update darf sie nur inhaltlich nachziehen und muss deinen Anteil erhalten.

| Datei | Dein Anteil |
|---|---|
| `CLAUDE.md` | Die `@`-Importzeilen, die auf deine Basiskontext-Dateien zeigen |
| `GEMINI.md` | dasselbe |
| `.clinerules` | dasselbe, hier als textliche Leseanweisung statt als Import |
| `.claude\settings.json` | Hängt die Sperren ein (seit 6.0 sechs, dazu Fremdsysteme und Connectoren; Arbeitsbereich, seit 3.3 pauschales Stagen, seit 3.4 Mailversand, seit 3.8 Lesen; seit 5.0 bilden Lese- und Schreibsperre zusammen die Standardsperre), seit 5.0 unter `permissions.deny` zusätzlich Schreibverbote für die Freigabelisten (seit 6.0 drei), seit 5.1 `"onFailure": "block"` an den Sperren (gesetzt von `hooks-einrichten.ps1`), seit 6.3 starten die Sperren über den Verteiler `leo-hook.ps1` im Repo, der bei einer fehlenden Sperre sagt, welche Datei fehlt und warum wahrscheinlich (umgeschrieben von `hooks-einrichten.ps1`), seit 4.7 unter `SessionStart` und `UserPromptSubmit` die Prüfung der eingehängten Repos, seit 5.3 unter `SessionStart` zusätzlich die Versionsprüfung mit den Mitteilungen des Herausgebers, seit 4.9 unter `PostToolUse` die Frontmatter-Prüfung nach jedem Schreiben, und bringt seit 3.8 Lese-Verbote für Schlüsseldateien unter `permissions.deny` mit, seit 4.3 das Standardmodell `"model": "sonnet"` (`AGENTS.md`, Abschnitt 13; wer ein anderes will, setzt es in `.claude\settings.local.json`, die Vorrang hat und die kein Update anfasst). Dein Anteil sind eigene Berechtigungen und weitere Hooks, die ein Update nicht anfassen darf (auch die mitgelieferten `permissions.deny`-Zeilen ergänzt ein Update nicht nachträglich, du übernimmst sie selbst); unter macOS/Linux ausserdem der ausgeschriebene `pwsh`-Pfad in den Hook-Befehlen (`ANLEITUNG.md`, Teil 5, Schritt 7a) |
| `.codex\hooks.json` | Hängt dieselben Sperren in Codex ein (seit 3.2). Dein Anteil ist der ausgeschriebene Pfad zu deinem Repo, den ein Update nie durch den Platzhalter zurückersetzt, dazu eigene weitere Hooks |
| `.github\copilot-instructions.md` | dasselbe |
| `ANLEITUNG.md` | Nichts, solange du sie nicht ergänzt hast. Wenn doch, gilt sie als deine Datei |
| `.gitignore` | Deine eigenen Ignore-Zeilen. Neue Zeilen aus dem Grundgerüst werden ergänzt, deine nie entfernt (seit 6.6 neu: `.claude/settings.local.json`) |
| `10_System\Detailregeln aus AGENTS.md.md` | Alle Präzedenzfälle und Langbegründungen darin; das Grundgerüst liefert nur die leere Keimdatei (seit 1.18) |
| `00_INDEX\scripts\lib\gmail-senden.py` | Der Konfigurationsblock am Anfang zwischen `# --- KONFIGURATION` und `# --- ENDE KONFIGURATION` (dein Name, deine Adressen, Signatur, registrierte Routinen, erlaubte Domains, Wartezeit). Ein Update ersetzt alles ausserhalb des Blocks und lässt den Block stehen (seit 3.4) |
| `00_INDEX\scripts\lib\mail-sperrbegriffe.txt` | Alles darin: deine Sperrliste für den Mailversand; das Grundgerüst liefert nur die Keimdatei mit Beispielen (seit 3.4) |
| `00_INDEX\scripts\lib\wissensrepo-sperrbegriffe.txt` | Alles darin: deine Sperrliste für eingehängte, geteilte Repos; das Grundgerüst liefert nur die Keimdatei mit Beispielen (seit 4.5) |
| `00_INDEX\gesperrte-pfade.txt` | Alles darin: die Ordner, die dein Agent nie lesen oder schreiben darf, auch innerhalb einer Freigabe; das Grundgerüst liefert nur die Keimdatei mit Kommentar und Beispielen (seit 3.8). Pflege mit `freigeben.ps1 "<Pfad>" -Sperren`; dein Agent schreibt sie nie (seit 5.0) |
| `00_INDEX\extern-freigaben.txt` | Alles darin: die Connector-Werkzeuge, die du deinem Agenten trotz der Connector-Sperre erlaubt hast, seit 6.7 dazu deine GitHub-Konten für die Anrede mit `@` (`github-konto: <login>`). Pflege nur mit `freigeben.ps1 -Werkzeug <name>` und `freigeben.ps1 -GitHubKonto <login>`; ein Update legt sie nie an und schreibt sie nie (seit 6.0) |
| `00_INDEX\grundkontext-grenze.txt` | Die Zahl darin: wie viel Byte jede Session höchstens laden darf (`AGENTS.md`, `CLAUDE.md`, `MEIN-SYSTEM.md`, `01_Basiskontext`), ab Werk 100'000. Erhöhen kannst nur du sie, aus einer Session deines Agenten sperrt der Pre-Commit-Hook das; ein Update lässt sie stehen (seit 7.0) |
| `00_INDEX\freigegebene-pfade.txt` | Alles darin: die Ordner ausserhalb des Repos, die du deinem Agenten freigegeben hast, je mit der Stufe, die du gewählt hast (nur Lesen oder Lesen und Schreiben). Ab Werk leer; das Grundgerüst liefert nur den Kopf mit Erklärung. Pflege nur mit `freigeben.ps1`; dein Agent schreibt sie nie. Fehlt sie, gilt sie als leer, und `freigeben.ps1` legt sie beim ersten Aufruf an; ein Update legt sie deshalb nicht an (seit 5.0) |

## C. Deins: wird nie angefasst

Alles andere. Ein Update liest diese Dateien höchstens, um zu prüfen, ob deine eigenen Bauten noch zur neuen Mechanik passen, und meldet dir das. Geändert wird hier nichts.

- `MEIN-SYSTEM.md`, Abschnitte 1, 2 und 5: dein Inhalt, ein Update fasst ihn nie an.

  **Eine eng begrenzte Ausnahme, Abschnitt 3 und 4 derselben Datei.** Die beiden sind die Buchhaltung des Update-Skills über sich selbst und nicht dein Inhalt: Abschnitt 4 trägt die eingespielte Version, Abschnitt 3 die Liste deiner Abweichungen an Kern-Dateien. Beides schreibt der Skill fort, weil er sonst beim nächsten Lauf nicht weiss, von welchem Stand du kommst und was dir gehört. Er darf dort ausschliesslich diese beiden Dinge und den Schutzhinweis darüber schreiben, nie etwas anderes und nie in Abschnitt 1, 2 oder 5.
- `01_Basiskontext\*` (deine Person, dein Stil, deine Ziele)
- Alle Themenordner, die du angelegt hast, samt ihrer lokalen `AGENTS.md` und `_INDEX.md`
- `10_System\*`, soweit oben nicht genannt (Architektur, Technik, Manual, Modellwahl, Zielsetzung beschreiben **dein** System, sobald du es aufgebaut hast)
- Alle Skills, die du selbst gebaut hast
- `02_Skills\Skill-Register.md` (dein Verzeichnis, wächst mit deinen Skills; der Update-Skill schlägt dir nur die Zeile für neue Kern-Skills vor)
- `00_INDEX\INDEX.md`, `00_INDEX\INDEX-Geruest.md` und alle `_INDEX.md` (maschinell erzeugt, aus deinen Inhalten)
- `00_INDEX\drift-ausnahmen.txt` (Commits, die der Health-Check bei der Drift-Prüfung überspringt; sie stammen aus deiner Historie, deshalb gehört die Datei dir. Sie liegt bewusst neben dem Prüfskript und nicht darin, weil das Skript Kategorie A ist und ein dort eingetragener Hash beim nächsten Update verloren wäre)
- `00_INDEX\lean-baseline.txt` (die Referenzgrössen, gegen die der Health-Check das Wachstum deines Pflichtkontexts misst. Sie beschreiben dein System, nicht das Grundgerüst, und der Check schreibt sie selbst fort. Löschen ist ungefährlich: Der nächste Lauf legt sie mit deinen heutigen Werten neu an)
- Der Kostenbericht, der bei jedem Health-Check neu entsteht: `00_INDEX\session-kosten.md` (mechanisch erzeugt aus deinen Transkripten, deshalb deins; steht in der `.gitignore`, weil er die Titel aller Sessions deines Rechners trägt)
- `03_Sessionlogs\*`, `04_Changelog\*`, `90_Inbox\*`
- `00_INDEX\scripts\findetest-fragen.json` (seit 6.3): dein Fragensatz für den Findetest, aus deinen Themenordnern; das Grundgerüst liefert ihn nicht, nur den Beispielsatz daneben
- `.ignore` (seit 4.5): die Suchfreigaben für deine eingehängten Repos, angelegt vom Einrichtungsskript; das Grundgerüst liefert diese Datei nicht

## Wenn du doch eine Kern-Datei ändern willst

Erlaubt, aber trag es in `MEIN-SYSTEM.md`, Abschnitt 3 ein. Der Update-Skill liest das, überschreibt deine Änderung dann nicht stillschweigend, sondern legt dir die neue Fassung daneben und arbeitet deine Anpassung ein.

Ohne diesen Eintrag merkt der Skill die Abweichung trotzdem (er vergleicht), aber er muss dich dann fragen, statt es zu wissen. Das kostet dich eine Rückfrage, nicht deine Arbeit.

Ergänzen ist dort erwünscht, löschen nicht: Was der Update-Skill in Abschnitt 3 hinterlassen hat, bleibt stehen. Und die Tabelle in Abschnitt 4 wird gar nicht von Hand angefasst, auch nicht kosmetisch; warum, steht dort.

**Seit 3.0 sagt dir der Agent das vorher, nicht erst beim Update.** Willst du eine Datei der Kategorie A ändern oder ihn ändern lassen, protestiert er einmal, bevor er schreibt (`AGENTS.md`, Abschnitt "Diese Datei ist Mechanik"): Die Änderung geht beim nächsten Update verloren oder blockiert es, und es gibt zwei Wege, auf denen sie sicher ist. Der Health-Check prüft dasselbe laufend (Kategorie `Mein-System`): Er vergleicht jede Kern-Datei mit der Fassung der bei dir eingespielten Version und meldet Abweichungen, die in `MEIN-SYSTEM.md`, Abschnitt 3 nicht stehen. Dafür braucht er den Remote `upstream` auf das Core-Repo; fehlt der, sagt er das und prüft nicht stillschweigend nichts.

**Die zwei sicheren Wege, je nachdem, für wen die Änderung ist:**

1. **Nur für dich:** als eigene Regel nach `MEIN-SYSTEM.md`, Abschnitt 2. Sie hat Vorrang vor dem Kern, und kein Update fasst sie an. Das ist der Weg für neunzig Prozent der Fälle, auch wenn die Änderung sich wie eine Verbesserung an der Mechanik anfühlt.
2. **Für alle Systeme auf diesem Kern:** als Pull Request gegen das Core-Repo (Adresse in `MEIN-SYSTEM.md`, Abschnitt 4). Dafür brauchst du einen Fork des Core-Repos auf GitHub, nicht deine Kopie aus der Vorlage; wie das geht, steht in `ANLEITUNG.md`, Teil 8. Ein Issue meldet einen Befund und überlässt die Behebung dem Herausgeber; ein Pull Request liefert die fertige Änderung mit. Beides wird gegen das Core-Repo gemessen, nicht ungeprüft übernommen, und beides ist öffentlich: kein Inhalt aus deinem System, keine Personendaten, keine wörtlichen Zitate aus privaten Dateien.

Die direkte Änderung an der Kern-Datei bleibt erlaubt; sie ist nur der Weg, der beim nächsten Update Arbeit kostet. Bestehst du darauf, trägt der Agent die Abweichung im selben Zug in `MEIN-SYSTEM.md`, Abschnitt 3 ein.

## Für den Fall, dass diese Liste und die Wirklichkeit auseinandergehen

Findest du eine Datei, die hier nicht steht, entscheidet die Kategorie C: Im Zweifel gehört sie dir und wird nicht angefasst. Ein Update, das eine unbekannte Datei überschreibt, ist ein Fehler, kein Feature.
