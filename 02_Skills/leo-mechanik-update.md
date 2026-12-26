---
name: leo-mechanik-update
trigger: '"core update", "core aktualisieren", "neue core-version", "mechanik update", "grundgeruest aktualisieren", "starter update", "update ziehen", "neue version holen"'
zweck: Verbesserungen am Grundgerüst übernehmen, ohne eigene Anpassungen und eigene Bauten zu beschädigen
type: skill
version: 1.30
---

# Skill: Mechanik aktualisieren

Holt die aktuelle Fassung des Kerns (Leo Core) von `https://github.com/flomeile/leo-core` und arbeitet sie hier ein. Bis Version 2.6 hiess das Repo `leo-starter`; GitHub leitet die alte Adresse dauerhaft um, trotzdem wird der Remote in Schritt 2 auf die neue Adresse gesetzt.

**Oberste Regel, sie steht über allem anderen in diesem Skill: Es geht nichts von `[NAME]` verloren.** Lieber ein Update, das an einer Stelle stehen bleibt und nachfragt, als eines, das durchläuft und etwas überschreibt. Wenn du an irgendeinem Punkt unsicher bist, ob eine Datei dem Nutzer gehört: Sie gehört ihm. Nicht anfassen, melden.

## Wann ausführen

Wenn `[NAME]` sagt, dass eine neue Version des Grundgerüsts verfügbar ist, oder von sich aus prüfen lassen will, ob es eine gibt. **Und seit 6.0 nach Ankündigung und Ja, in beiden Nutzungsmodi**, sobald die Versionsprüfung beim Sessionstart einen Rückstand meldet (`AGENTS.md`, Abschnitt 1, Grundpflege): Du nennst `[NAME]` die neue Version, je Version die Release Note in zwei, drei Sätzen (Versionszeile in `ANLEITUNG.md` der neuen Version, etwa mit `git show upstream/main:ANLEITUNG.md`) und fragst, ob du sie jetzt einspielen sollst. Nach seinem Ja dieser Skill, danach seine Frage; ohne Ja arbeitest du an seiner Frage weiter. Die Zusammenfassung in Schritt 4 sagst du dann als Ansage, nicht als zweite Frage; jede Rückfrage, die dieser Skill an einer bestimmten Stelle vorsieht (Konflikt in Schritt 4b, lokal veränderte Kern-Datei, fehlendes PowerShell 7, Sonderfall vor 1.3), bleibt eine Rückfrage. Nicht im Wrap-Up, nicht im Health-Check.

## Was du vorher gelesen haben musst

1. `10_System\Kern-Dateien.md` (welche Datei zu welcher Kategorie gehört)
2. `MEIN-SYSTEM.md` (eingespielte Version, eigene Regeln, eigene Bauten, eigene Änderungen an Kern-Dateien)

**Fehlt eine der beiden Dateien lokal, kommt dieses System von einer Version vor 1.3.** Dann gilt zuerst der Sonderfall ganz unten in diesem Skill, und die beiden Dateien liest du so lange aus der Zielversion (`git show <Zielversion>:10_System/Kern-Dateien.md`) statt lokal.

## Schritte

### 1. Sicherheitsnetz spannen

Ohne diesen Schritt wird nicht weitergearbeitet.

```powershell
cd <Repo-Pfad aus MEIN-SYSTEM.md>
git status --short
```

Ist irgendetwas offen, alles committen, bevor das Update beginnt:

```powershell
$offen = @(git status --porcelain | ForEach-Object { ($_.Substring(3) -split ' -> ')[-1].Trim('"') })
if ($offen.Count -gt 0) { git add -- $offen; git commit -m "Stand vor Mechanik-Update" }
```

Hier wird bewusst alles Offene gestaged, abweichend von der Regel "nur die eigenen Pfade" in der `AGENTS.md`, Abschnitt 12: Der Zweck ist genau, den kompletten Ist-Zustand einzufrieren, damit jeder Schritt danach rückgängig gemacht werden kann. Aufgezählt statt pauschal, weil seit 3.3 der Hook `guard-git.ps1` die Formen `git add -A`, `--all` und `.` in jedem Modus sperrt und dieser Skill sich sonst selbst blockieren würde (gefunden im kalten Messlauf zum Release 3.3, bevor es ein Nutzer fand). Die Liste aus `git status` ergibt denselben Commit, nur mit sichtbaren Pfaden, und die Sperre bleibt unangetastet. Sag `[NAME]` in einem Satz, dass dieser Commit der Rückweg ist und wie er ihn nutzt: `git reset --hard <Commit-Hash>` stellt den Zustand von jetzt wieder her.

Gibt es kein Git-Repo in diesem Ordner, brich hier ab und sag es. Ohne Versionierung ist ein Update nicht verantwortbar; der Weg dorthin steht in `ANLEITUNG.md`, Teil 5.

### 2. Quelle anbinden und holen

Einmalig, falls noch nicht vorhanden:

```powershell
git remote add upstream https://github.com/flomeile/leo-core.git
git remote set-url --push upstream DISABLED
```

Existiert `upstream` bereits und zeigt noch auf die alte Adresse `flomeile/leo-starter` (prüfen mit `git remote -v`), wird er aktiv umgesetzt, statt auf die Umleitung von GitHub zu vertrauen; die Umleitung bricht, sobald jemand den alten Namen neu belegt:

```powershell
git remote set-url upstream https://github.com/flomeile/leo-core.git
git remote set-url --push upstream DISABLED
```

Dann immer:

```powershell
git fetch upstream --tags
```

Prüfe mit `git remote -v`, ob `upstream` schon existiert, bevor du ihn hinzufügst. Ein zweiter Versuch schlägt sonst fehl, was kein Problem ist, aber unnötig verwirrt.

**Die zweite Zeile ist neu und wird auch dann ausgeführt, wenn `upstream` schon existiert.** Sie schaltet die Push-Adresse dieses Remotes ab. `upstream` zeigt auf ein öffentliches Repository und wird nur zum Holen gebraucht; ein versehentliches `git push upstream main` hätte dagegen den kompletten Inhalt dieses privaten Systems dorthin geschrieben. In den meisten Fällen fängt GitHub das ohnehin ab, weil niemand ausser dem Herausgeber dort schreiben darf, aber das ist eine fremde Einstellung und keine eigene Absicherung. Nach `git remote -v` muss bei `(push)` `DISABLED` stehen; `git fetch upstream` funktioniert unverändert weiter, ein Push scheitert hörbar. Sag `[NAME]` in einem Satz, dass du das gemacht hast und warum.

### 3. Ausgangs- und Zielversion bestimmen

- **Zielversion:** der höchste Tag `vX.Y` nach dem Fetch, ermittelt mit `git tag -l "v*" --sort=v:refname`; der letzte Eintrag der Liste ist die Zielversion. Der Zusatz `--sort=v:refname` ist nicht optional: Ohne ihn sortiert Git die Tags als Text, und dabei steht `v1.10` vor `v1.9`, was die ältere Fassung zur Zielversion machen würde.
- **Ausgangsversion:** der Wert aus `MEIN-SYSTEM.md`, Abschnitt 4.

Sind beide gleich, ist nichts zu tun. Sag das und höre auf.

Ist die Angabe nicht lesbar (bei Systemen vor Version 1.3 fehlt sie ganz, bei späteren kann die Tabelle umgebaut worden sein), ermittle die Ausgangsversion selbst. **Nimm dafür die `AGENTS.md`**, sie ist der zuverlässigste Marker: bei allen Nutzern identisch, in jeder Version anders, und ihr Name ändert sich nie. Vergleiche sie gegen `git show vX.Y:AGENTS.md` der verfügbaren Tags und nimm die Version, die exakt passt; im Trockenlauf am 31.08.2026 traf das die richtige Version auf Anhieb, bei einem System mit zerstörter Versionstabelle. Die Kern-Skills taugen dafür nur eingeschränkt, weil sie bei umbenannten Systemen anders heissen als im Tag. Findest du keine Übereinstimmung, arbeite ohne Ausgangsversion weiter und behandle in Schritt 5 jede Kern-Datei als "lokal verändert". Das ist langsamer und fragt öfter, aber es ist sicher.

### 3b. Ab hier gilt die Fassung dieses Skills aus der Zielversion (seit 7.0)

Du liest gerade die Fassung, die zu deiner alten Version gehört. Die neue kennt die Besonderheiten des Sprungs, die alte kann sie nicht kennen. Bevor du irgendetwas schreibst, liest du sie deshalb ganz und arbeitest ab Schritt 4 nach ihr weiter; die Schritte 1 bis 3 sind erledigt:

```powershell
git show <Zielversion>:02_Skills/leo-mechanik-update.md
```

Ebenso `git show <Zielversion>:10_System/Kern-Dateien.md`: Die Kernliste der Zielversion entscheidet, was zum Kern gehört, denn neue Kern-Dateien stehen nur dort. Liest du diese Zeilen schon in der Fassung der Zielversion, ist der Schritt damit getan.

### 4. Verstehen, was sich geändert hat

Lies zwei Dinge, bevor du irgendetwas schreibst:

```powershell
git diff <Ausgangsversion>..<Zielversion> --stat
```

Und den Abschnitt "Versionen dieses Pakets" in der Upstream-Fassung der Anleitung:

```powershell
git show <Zielversion>:ANLEITUNG.md
```

**Der Diff ist kumulativ, und genau so ist er gemeint.** Er vergleicht den Zustand dieses Systems mit dem Zustand, der eingespielt werden soll, und überspringt dabei jede Zwischenversion. Das ist richtig und nicht ungenau: Springt ein System von 1.9 auf 2.6, zählt der Unterschied zwischen 1.9 und 2.6, nicht die sieben Schritte dazwischen. Eine Regel, die unterwegs eingeführt und wieder entfernt wurde, taucht deshalb gar nicht auf, und das ist korrekt, weil sie heute nicht gilt. Die Changelog-Zeilen liest du dagegen für **alle** übersprungenen Versionen, nicht nur für die Zielversion: Der Diff zeigt, was anders ist, die Zeilen sagen, warum. Sie stehen ohnehin alle in derselben Datei.

Fasse `[NAME]` in drei bis fünf Sätzen zusammen, was die neue Version bringt und warum es ihn interessiert. Kommt er über mehrere Versionen, sag ihm das ausdrücklich und nenne die Spanne. Das ist keine Höflichkeit: Wer nicht weiss, was sich ändert, kann in Schritt 5 nicht entscheiden. Dieselben Versionszeilen sind nach dem Update die Grundlage der Release Note, die den Bericht eröffnet (Schritt 9, Punkt 1); lies sie deshalb ganz, nicht nur die neueste.

### 4b. Konflikt-Check gegen die persönliche Ebene

Dieser Schritt läuft **vor dem ersten Schreibvorgang**, und dafür gibt es einen Grund: Solange nichts geschrieben ist, ist Nichtstun noch die billigste Option. Ein Konflikt zwischen der neuen Mechanik und dem, was `[NAME]` sich selbst eingerichtet hat, kann die Frage berühren, ob dieses Update überhaupt so eingespielt wird.

**Was gegen was gemessen wird:** links der heutige Zustand dieses Systems, rechts der Zustand nach dem Update, also die Zielversion. Nicht die Zwischenversionen, nicht "was v2.4 gebracht hat", sondern der kumulative Unterschied aus Schritt 4.

Auf der linken Seite liest du genau vier Dinge:

1. `MEIN-SYSTEM.md`, Abschnitt 2 (eigene Regeln)
2. `MEIN-SYSTEM.md`, Abschnitt 3 (eigene Bauten und eigene Änderungen an Kern-Dateien)
3. `MEIN-SYSTEM.md`, Abschnitt 5 (Setup: Werkzeug, Automatik, Besonderheiten)
4. Die eigenen Skills in `02_Skills`, die nicht in der Kernliste stehen

Für jede neue oder geänderte Regel aus Schritt 4: Widerspricht sie einem dieser vier Punkte? Typische Treffer sind ein neu zur Pflicht gewordenes Frontmatter-Feld gegen eine eigene Regel, die es aussetzt, ein umbenannter Kern-Skill, auf den ein eigener Skill zeigt, ein neuer Automatismus gegen eine Setup-Notiz, die ihn abgeschaltet hat, oder eine Regel, die sich umgekehrt hat.

**Lokale `AGENTS.md` in Themenordnern werden hier nicht durchsucht**, das wäre bei jedem Update ein kompletter Lesedurchgang über alle Themen. Stattdessen gehört in den Bericht ein Satz an `[NAME]`: Lokale Regeln unterhalb der Wurzel dürfen dem Grundgerüst nicht widersprechen, und wenn dir eine solche Stelle im Alltag auffällt, melde sie. Für dich als LLM gilt derselbe Satz als Daueraufgabe: Fällt dir bei normaler Arbeit in einem Themenordner eine lokale Regel auf, die gegen die Wurzel-`AGENTS.md` läuft, behandelst du sie nach denselben zwei Stufen wie unten.

**Zwei Stufen, wenn etwas gefunden wird:**

- **Stufe 1, du entscheidest**, wenn der Fall eindeutig ist: Die eigene Regel bezieht sich auf etwas, das es nicht mehr gibt, oder die neue Mechanik sagt dasselbe in besseren Worten. Dann trag die Auflösung vor und mach sie, sag im Bericht in einem Satz, was du getan hast.
- **Stufe 2, `[NAME]` entscheidet**, sobald es nicht eindeutig ist. Dann legst du es ihm so vor, dass ein Wort als Antwort reicht: was er heute eingestellt hat, was die neue Fassung will, was passiert, wenn er nichts tut, und ein empfohlener Weg, zuerst genannt und begründet. Keine Fachbegriffe aus dem Systeminneren, kein Diff, kein Dateipfad ohne Erklärung dazu.

**Steht in `MEIN-SYSTEM.md`, Abschnitt 5 der Nutzungsmodus `benutzen`, gilt Stufe 2 verschärft.** Dieser Mensch arbeitet inhaltlich mit dem System und hat nicht vor, sich mit seiner Mechanik zu befassen. Er bekommt den Konflikt in zwei, drei Sätzen Alltagssprache, mit deiner Empfehlung und der Frage, ob er ihr folgen will. Verstehe seine Antwort als Entscheidung und trag sie selbst ein. Kann er auch damit nichts anfangen, wähle den Weg, der seine eigene Einstellung erhält, und sag ihm, dass du das getan hast.

Findest du keinen Konflikt, steht das ebenfalls im Bericht, in einer Zeile. Ein stiller Schritt sieht aus wie ein vergessener.

### 5. Dateien einarbeiten, Kategorie für Kategorie

Gehe die Liste aus `10_System\Kern-Dateien.md` durch. Für jede Datei gilt genau einer der folgenden Fälle.

**Vorher, einmal für den ganzen Schritt: den lokalen Dateinamen bestimmen.** Die Kernliste nennt die Skills mit dem Präfix des Grundgerüsts (`leo-`). Hat der Nutzer sein System umbenannt, heissen seine Dateien anders, und dann zeigt die Liste auf einen Namen, den es hier nicht gibt. Löse deshalb für jeden Kern-Skill zuerst auf, wie er lokal wirklich heisst:

1. Präfix aus `MEIN-SYSTEM.md`, Abschnitt 1, Zeile "Skill-Präfix" lesen.
2. In `02_Skills` die Datei suchen, deren Name auf denselben Teil hinter dem Präfix endet (aus `leo-wrap-up.md` wird bei Präfix `w1-` also `w1-wrap-up.md`).
3. Gibt es sie, ist das der lokale Name. Gibt es sie nicht, ist der Skill neu und wird unter dem lokalen Präfix angelegt.
4. Existieren beide Namen nebeneinander, wird nichts überschrieben: melden und `[NAME]` fragen, welcher gilt. Zwei Dateien mit denselben Trigger-Worten sind ein stiller Fehler, der erst auffällt, wenn der falsche Skill läuft.

Fehlt `MEIN-SYSTEM.md` oder steht dort noch der Platzhalter, gilt `leo-` wie ausgeliefert.

**Beim Sprung über 7.0 kommt die `AGENTS.md` als Letzte dran, auch wenn sie lokal unverändert ist:** zuerst Schritt 5c, Punkt 1, sonst stehen die Regeln der Module zwischendurch nirgends.

**Kategorie A, lokal unverändert.** Bei gleichnamigen Dateien fragst du das Git selbst, statt Texte zu vergleichen:

```powershell
git diff --quiet <Ausgangsversion> -- "<datei>"
```

Exitcode 0 heisst unverändert, alles andere heisst verändert. **Vergleiche den Text nicht von Hand**, und wenn doch, normalisiere vorher die Zeilenenden. Der Grund ist gemessen (Trockenlauf 31.08.2026): Der Pre-Commit-Hook lag lokal mit LF und kam aus `git show` mit CRLF zurück, Byte für Byte derselbe Inhalt, 218 Unterschiede im nackten Textvergleich. Ein Kind-System hätte die Datei fälschlich als "vom Nutzer angepasst" behandelt und den Nutzer unnötig gefragt. Git kennt die Regeln aus `.gitattributes` und macht diesen Fehler nicht.

Für umbenannte Dateien (anderes Präfix) geht dieser Befehl nicht, weil Git sie als andere Datei sieht. Dort vergleichst du den Inhalt gegen `git show <Ausgangsversion>:02_Skills/leo-<name>.md` und ersetzt vorher in beiden Fassungen `\r\n` durch `\n`.

Unterschiede innerhalb von `AUTO:...:BEGIN/END`-Blöcken zählen in beiden Fällen nicht, die werden ohnehin neu erzeugt. Ist die Datei unverändert, übernimm die neue Fassung.

Bei gleichem Dateinamen genügt:

```powershell
git checkout <Zielversion> -- "<datei>"
```

Heisst die Datei lokal anders, wird der Inhalt geholt und unter dem lokalen Namen abgelegt, damit nicht eine zweite Datei neben der eigenen entsteht:

```powershell
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # sonst zerfallen die Umlaute, wenn PowerShell aus einer anderen Shell startet
git show "<Zielversion>:02_Skills/leo-<name>.md" | Set-Content -LiteralPath "02_Skills\<lokales-praefix><name>.md" -Encoding UTF8
```

Der Dateiname des Nutzers bleibt in beiden Fällen unangetastet, aktualisiert wird nur der Inhalt.

**Kategorie A, lokal verändert.** Der Nutzer hat eingegriffen, ob absichtlich oder nicht. Jetzt wird nicht ersetzt. Lies drei Fassungen: die lokale, die alte Upstream-Fassung, die neue Upstream-Fassung. Bestimme daraus, was die neue Version inhaltlich ändert, und trage genau diese Änderung in die lokale Fassung ein, ohne die Anpassung des Nutzers anzurühren. Berührt die Neuerung dieselbe Stelle, an der der Nutzer etwas geändert hat, entscheidest du nicht selbst: Zeig beide Fassungen und frag, welche gilt.

Melde am Ende jede Datei dieser Gruppe, auch die, die glattgegangen ist. `[NAME]` muss wissen, wo sein System vom Grundgerüst abweicht. **Für die `AGENTS.md` beim Sprung über 7.0 gilt stattdessen Schritt 5c**, weil ihr Text dort auf Kern und Module verteilt wurde.

**Sonderfall `00_INDEX\scripts\guard-workspace.ps1` beim Sprung über 5.0.** Bis 4.11 trug der Besitzer eigene Orte ausserhalb des Repos von Hand in die Liste `$allowPatterns` im Skript ein. Seit 5.0 gibt es dafür die Freigabeliste, und eine eigene Zeile in `$allowPatterns` würde nur das Schreiben öffnen, nicht das Lesen, und für ihn unsichtbar bleiben. Deshalb wird diese Anpassung **nicht** in die neue Fassung übertragen: Die Datei wird durch die Zielversion ersetzt, und jeder eigene Eintrag aus `$allowPatterns` (Vergleich gegen `git show <Ausgangsversion>:00_INDEX/scripts/guard-workspace.ps1`) wandert als fertiger Freigabebefehl in den Bericht (Schritt 7). Du führst diese Befehle nie selbst aus.

**Kategorie B.** Immer einarbeiten, nie ersetzen. Welche Dateien dazugehören, steht in `10_System\Kern-Dateien.md` und nicht in dieser Aufzählung; die Liste dort wächst, diese hier ist nur die Erklärung, was "einarbeiten" jeweils heisst. Ein Vergleich gegen die Liste ist Pflicht, bevor du eine Datei anfasst.

- **`CLAUDE.md`, `GEMINI.md`, `.clinerules`, `.github\copilot-instructions.md`:** Der lokale Anteil sind die `@`-Importzeilen bzw. die textliche Leseanweisung, die auf die tatsächlich vorhandenen Basiskontext-Dateien zeigen. Übernimm alles Neue aus der Zielversion, lass die Zeilen des Nutzers unverändert stehen, auch wenn sie andere Dateinamen tragen als das Grundgerüst.
- **`.claude\settings.json`:** Das ist eine JSON-Datei, kein Fliesstext, und sie wird zusammengeführt statt überschrieben. Vorgehen: Lies die lokale Datei vollständig, nimm aus der Zielversion NUR die Schlüssel dazu, die lokal fehlen, und lass alles Bestehende unangetastet, insbesondere `permissions.allow` und `permissions.deny`. In der Regel sind die einzigen neuen Einträge die Hooks unter `hooks.PreToolUse`: die Arbeitsbereich-Sperre (`guard-workspace.ps1`), seit 3.3 die Sperre gegen pauschales Stagen (`guard-git.ps1`), seit 3.4 die Mailversand-Sperre (`guard-mail.ps1`) und seit 3.8 die Lese-Sperre (`guard-read.ps1`, Matcher `Read|Grep|Glob|NotebookRead|Bash|PowerShell`); fehlt einer davon lokal, wird genau dieser Eintrag ergänzt. **Seit 6.0 kommen zwei Sperren dazu, `guard-fremdsysteme.ps1` und `guard-extern.ps1`; ihre Einträge schreibt `hooks-einrichten.ps1` in Schritt 7, nie du von Hand.** **Seit 6.1 kommt die Finanz-Sperre `guard-finanzen.ps1` dazu, mit drei Einträgen (`hooks.PreToolUse`, `hooks.PostToolUse` und `hooks.SessionStart`); auch diese schreibt `hooks-einrichten.ps1`, nie du von Hand, und nur der Eintrag unter `PreToolUse` bekommt `onFailure`.** **Seit 6.2 kommt der Fremd-Modus `guard-fremdinhalt.ps1` dazu, ebenfalls mit drei Einträgen (`hooks.PreToolUse`, `hooks.PostToolUse` und erstmals `hooks.Stop`, das Ereignis am Ende jeder Antwort); `hooks-einrichten.ps1` schreibt alle drei, nie du von Hand, und `onFailure` bekommt wieder nur der Eintrag unter `PreToolUse`.** **Seit 6.3 starten die Sperren über den Verteiler im Repo** (`...\leo-hook.ps1" -Repo "..." -Skript guard-<name>` statt `...\guard-<name>.ps1"`), damit eine fehlende Sperre, etwa nach einem Fehlalarm des Virenschutzes, mit einer verständlichen Meldung sperrt; die alte Form schreibt `hooks-einrichten.ps1` um, nie du von Hand, und du setzt die neue Form nie zurück. **Seit 7.0 kommt die Pflichtlektüre `guard-pflichtlektuere.ps1` dazu, mit zwei Einträgen (`hooks.PreToolUse` und `hooks.Stop`), und das Zeitlimit der Sperren steigt von 15 auf 60 Sekunden; beides schreibt `hooks-einrichten.ps1`, nie du von Hand.** Ebenso neu seit 6.0 ist die Liste `00_INDEX\extern-freigaben.txt` (Kategorie B): Wie die beiden Pfadlisten legt das Update sie nie an und schreibt sie nie; fehlt sie, gilt sie als leer. **Seit 4.7 kommen zwei Schlüssel ausserhalb von `hooks.PreToolUse` dazu:** `hooks.SessionStart` und `hooks.UserPromptSubmit`, beide mit der Prüfung der eingehängten Repos (`eingehaengte-repos-aktuell.ps1 -Hook SessionStart` bzw. `-Hook UserPromptSubmit`). Fehlen sie lokal, werden sie genauso ergänzt; hat der Nutzer dort schon eigene Einträge, kommt der neue daneben in dieselbe Liste. **Seit 5.3 kommt unter `hooks.SessionStart` ein zweiter Eintrag dazu:** die Versionsprüfung mit den Mitteilungen des Herausgebers (`version-check.ps1 -Hook SessionStart`, `timeout` 60). **Diesen Eintrag schreibst du nicht von Hand:** `hooks-einrichten.ps1` trägt ihn in Schritt 7 selbst ein und ersetzt einen beschädigten. Gemessen im kalten Update-Lauf zu 5.3: Das Modell schrieb den Eintrag über die Shell, aus `\00_INDEX` und `\version` wurden ein NUL- und ein Tabulatorzeichen, und der Hook hätte nie gestartet. Ohne den Eintrag kommt ein neuer Kern nur über die Textregel an, und der Health-Check warnt. **Seit 4.9 kommt `hooks.PostToolUse` dazu:** die Frontmatter-Prüfung nach jedem Schreiben (`pruef-frontmatter.ps1`, Matcher `Write|Edit|MultiEdit`, `timeout` 20). Fehlt der Eintrag, wird er auf dieselbe Weise ergänzt; ohne ihn meldet der Health-Check eine Warnung. Die Zielversion trägt seit 3.8 ausserdem `permissions.deny` mit Lese-Verboten für Schlüsseldateien; das ist die zweite, werkzeugeigene Ebene neben dem Hook und wird beim Nutzer NICHT ergänzt, weil `permissions` ihm gehört; er kann die Zeilen aus der Zielversion selbst übernehmen. Zur Standardsperre gehören die beiden Listen `00_INDEX\freigegebene-pfade.txt` und `00_INDEX\gesperrte-pfade.txt` (Kategorie B). **Beide legt das Update nie an und schreibt sie nie** (seit 5.0): Sie gehören `[NAME]`, die Hooks blockieren jeden Schreibversuch, auch `git checkout`, und eine fehlende Liste gilt als leer; `freigeben.ps1` legt sie beim ersten Aufruf an. Hat der Nutzer dort bereits eigene Hooks, wird der neue Eintrag ergänzt und kein bestehender ersetzt. Läuft das System unter macOS/Linux, trägt der lokale Anteil in jedem Hook-Befehl den ausgeschriebenen `pwsh`-Pfad statt `powershell`; ein neuer Eintrag bekommt dieselbe Form wie die vorhandenen. **Den Schlüssel `onFailure` (seit 5.1) trägst du hier nicht von Hand ein:** Das macht `hooks-einrichten.ps1` in Schritt 7, nachdem auf macOS/Linux geprüft ist, dass PowerShell 7 da ist; sonst ist der Agent mitten im Update ausgesperrt. **Claude Code fragt beim Schreiben dieser Datei immer nach**, weil sie Hooks trägt; in einem Lauf ohne Bedienung (etwa `claude -p`) wird der Prompt nie bestätigt. Dann nicht dreimal probieren, sondern einmal, und den fertigen JSON-Block für den fehlenden Eintrag im Bericht vorlegen, damit `[NAME]` ihn selbst einträgt oder den Prompt in einer bedienten Session bestätigt (gemessen im kalten Lauf zu 3.3). Existiert die Datei lokal gar nicht, leg sie aus der Zielversion an. **Diese Datei nie blind mit `git checkout <Zielversion> -- .claude/settings.json` überschreiben:** Der Nutzer verliert damit stillschweigend alle Berechtigungen, die er sich eingerichtet hat, und merkt es erst, wenn ihn das Werkzeug bei jedem zweiten Befehl wieder fragt.

- **`00_INDEX\grundkontext-grenze.txt`** (seit 7.0): Fehlt sie, kommt sie aus der Zielversion; gibt es sie lokal, bleibt die Zahl von `[NAME]` stehen. Du erhöhst sie nie; die Startzahl beim ersten Einspielen regelt Schritt 5c, Punkt 6.
- **`00_INDEX\scripts\lib\gmail-senden.py` und `mail-sperrbegriffe.txt`** (seit 3.4): Beim Sendeskript ist der lokale Anteil der Konfigurationsblock am Anfang zwischen `# --- KONFIGURATION` und `# --- ENDE KONFIGURATION` (Name, Adressen, Signatur, Routinen, Domains, Wartezeit). Vorgehen: die lokale Datei lesen, den Block herausschneiden, die Zielversion übernehmen und den lokalen Block an die Stelle des Blocks der Zielversion setzen; bringt die Zielversion einen neuen Schlüssel im Block mit, wird er mit seinem Standardwert ergänzt und im Bericht genannt. Die Datei nie mit `git checkout <Zielversion> -- ...` überschreiben: Der Nutzer verliert damit seine Adressen, und das Skript sendet danach nicht mehr (Platzhalter-Sperre), was erst beim nächsten Mailversuch auffällt. Die Sperrliste `mail-sperrbegriffe.txt` gehört dem Nutzer vollständig; existiert sie lokal, bleibt sie unangetastet, fehlt sie, kommt die Keimdatei aus der Zielversion. Dasselbe gilt seit 4.5 für `00_INDEX\scripts\lib\wissensrepo-sperrbegriffe.txt`, die Sperrliste für eingehängte Repos.
- **`.codex\hooks.json`:** Ebenfalls JSON und ebenfalls zusammenführen statt überschreiben, mit einer Besonderheit: Der lokale Anteil ist der ausgeschriebene Pfad zum Repo des Nutzers. Codex kennt keine Pfad-Abkürzung, deshalb steht dort ein echter Pfad, wo die Zielversion nur den Platzhalter `PFAD-ZU-DEINEM-REPO` trägt. **Diesen Platzhalter nie zurückschreiben:** Damit wäre die Sperre in Codex ab dem nächsten Start wirkungslos, ohne dass irgendetwas fehlschlägt. Existiert die Datei lokal nicht und arbeitet der Nutzer gar nicht mit Codex, leg sie an und sag ihm in einem Satz, dass sie unbenutzt danebenliegt, statt sie stillschweigend wegzulassen. Und weise ihn darauf hin, dass ein neuer Hook in Codex erst nach seiner Freigabe in der Oberfläche wirkt (`ANLEITUNG.md`, Teil 5, Schritt 7b).

Ein Hinweis zur Arbeitsbereich-Sperre, damit du sie richtig einordnest: Die mitgelieferten Hook-Befehle rufen als Windows-Vorlage `powershell` auf. Unter macOS/Linux muss der lokale Anteil stattdessen den absoluten Pfad zu `pwsh` und POSIX-Pfade enthalten (`ANLEITUNG.md`, Teil 5, Schritt 7a/7b). Solange das nicht eingerichtet und gegengemessen ist, schlägt der Hook-Aufruf dort fehl, ohne etwas zu blockieren; die Regel in `AGENTS.md` Abschnitt 18 gilt dann als reine Textregel weiter. Melde das dem Nutzer, statt den Hook-Eintrag stillschweigend wegzulassen.

**Kategorie C.** Nicht anfassen. Kein Ausnahmefall, keine Ausrede, auch nicht "das wäre aber besser so".

**Dateien, die in keiner der drei Kategorien stehen, gehören zu C und werden nicht ersetzt.** Das gilt auch dann, wenn sie lokal unverändert sind und ein Ersetzen deshalb harmlos aussieht: Genau so verschwindet eine Anpassung, die jemand später gemacht hat und die niemand mehr findet. Gemessen am 31.08.2026 in einem kalten Lauf, in dem ein Update vier solche Dateien mitnahm und das selbst als Ermessensentscheidung bezeichnete. Fällt dir eine Datei auf, die offensichtlich zum Grundgerüst gehört und trotzdem fehlt, ist das ein Fehler in der Liste: melden, damit sie dort ergänzt wird, und in diesem Lauf die Finger davon lassen.

**Neue Kern-Dateien.** Bringt die Zielversion eine Datei mit, die es lokal nicht gibt, leg sie an und sag, wozu sie da ist.

**Gelöschte Kern-Dateien.** Fehlt eine Datei in der Zielversion, die lokal existiert: nicht löschen, nur melden. Löschen entscheidet `[NAME]`.

### 5b. Skill-Register nachziehen

`02_Skills\Skill-Register.md` gehört dem Nutzer (Kategorie C) und wird deshalb nie ersetzt. Trotzdem hängt die Mechanik daran: Das Index-Skript baut aus dem Register die Skill-Kurzliste in der `AGENTS.md`, und nur was dort steht, sieht das LLM im Alltag. Bleibt das Register auf dem alten Stand, ist ein neuer Kern-Skill zwar als Datei da und für die tägliche Arbeit trotzdem unsichtbar.

Gemessen im Trockenlauf am 31.08.2026 an einem System, das von 2.0 kam: Nach einem formal fehlerfreien Update standen vier neue Kern-Skills im Ordner und in keiner Liste, und die Spalte "Von selbst, wenn" blieb komplett leer, weil das Register sie noch gar nicht kannte. Die situative Skill-Auslösung, das Hauptmerkmal der Version, wäre bei diesem Nutzer nie angesprungen, ohne dass irgendetwas nach Fehler ausgesehen hätte.

Deshalb dieser Schritt, und weil die Datei dem Nutzer gehört, mit Ansage statt stillschweigend. Drei Dinge, in dieser Reihenfolge:

1. **Spalten angleichen.** Vergleiche die Kopfzeile der Register-Tabelle mit der aus der Zielversion (`git show <Zielversion>:02_Skills/Skill-Register.md`). Fehlt eine Spalte, ergänze sie samt Trennzeile und fülle sie für die Kern-Skills aus deren Zielfassung. Für die eigenen Skills des Nutzers lässt du die neue Zelle leer und sagst ihm, was dort hingehört und warum es sich lohnt.
2. **Dateinamen auf das lokale Präfix ziehen.** Nennt das Register `leo-…`, während die Dateien anders heissen, sind das tote Verweise; der Health-Check meldet sie als FAIL. Namen angleichen, Zweck und Trigger unverändert lassen.
3. **Neue Kern-Skills eintragen**, mit Name, Trigger-Worten, Datei unter dem lokalen Präfix, Zweck und dem situativen Anlass aus der Zielfassung.
4. **Dieselbe Namensangleichung in den kuratierten Index-Beschreibungen** in `00_INDEX\INDEX.md`. Dort steht je Datei eine Zeile `- **Pfad** — Beschreibung`; nennt sie einen Skill unter dem Grundgerüst-Präfix, den es lokal anders gibt, zieh den Namen nach. Sonst meldet der Health-Check diese Zeilen als tote Verweise (FAIL, Kategorie Index-Abdeckung).
**Seit 5.3, eine Zelle in einer bestehenden Zeile:** In der Zeile dieses Skills (`leo-mechanik-update` unter dem lokalen Präfix) die Spalte "Von selbst, wenn" auf die Zielfassung ziehen. Die alte Fassung "nie ohne Ja" widerspricht sonst der Grundpflege in der `AGENTS.md`, und die Kurzliste dort wird aus dem Register erzeugt. Hat `[NAME]` die Zelle selbst geändert (anders als in der Ausgangsversion), nicht überschreiben, sondern melden.
5. **Für jeden neu dazugekommenen Kern-Skill eine kuratierte Index-Beschreibung schreiben**, im selben Format wie die bestehenden. Ohne sie findet keine Suche den Skill, und der Health-Check meldet ihn als unbeschrieben.

Eigene Skills des Nutzers rührst du dabei nicht an, ausser um eine fehlende Spalte anzulegen. Sag in einem Satz, was du am Register und an den Index-Beschreibungen geändert hast.

### 5c. Sprung über 7.0: die geteilte `AGENTS.md` (nur wenn die Ausgangsversion unter 7.0 liegt)

Seit 7.0 trägt die `AGENTS.md` nur noch, was in jeder Antwort wirkt. Der übrige Wortlaut steht in den Modulen unter `10_System\Regeln`, mit denselben Abschnittsnummern. Es wurde nichts gestrichen, deshalb darf auch hier nichts verloren gehen. Die Reihenfolge ist Pflicht:

1. **Zuerst die Module, dann die `AGENTS.md`.** Sieh vorher nach, ob lokal schon ein Ordner `10_System\Regeln` mit eigenen Dateien liegt: Sie bleiben liegen, und trägt eine davon den Namen eines Moduls, hältst du an und fragst, bevor du etwas holst. Danach alle zehn Dateien aus `10_System\Regeln` der Zielversion holen (`git checkout <Zielversion> -- 10_System/Regeln`) und zählen. Erst dann kommt die neue `AGENTS.md`. Bricht der Lauf dazwischen ab, steht jede Regel doppelt statt nirgends.
2. **War die `AGENTS.md` lokal unverändert** (ausserhalb der `AUTO`-Blöcke), übernimmst du die neue Fassung. Weiter mit Punkt 4.
3. **War sie angepasst, wandert jede eigene Stelle mit.** Den Unterschied liest du aus `git diff <Ausgangsversion> HEAD -- AGENTS.md`. Danach übernimmst du die neue Fassung und setzt jede Stelle an ihren neuen Ort:
   - **Ein eigener, zusätzlicher Satz** kommt wörtlich in die neue `AGENTS.md`, in den Abschnitt mit derselben Nummer. Dort wirkt er wie bisher in jeder Session. Gibt es den Abschnitt dort nicht mehr, oder bezieht sich der Satz auf einen, der nur noch im Modul steht ("Ausser am Wochenende."), kommt er im Modul direkt hinter diesen Satz. Lies ihn am neuen Ort mit seinen Nachbarn: Das Skript in Punkt 4 findet nur, dass er da ist, ob er dort noch dasselbe sagt, siehst nur du.
   - **Ein umformulierter Satz des Grundgerüsts** wird dort geändert, wo er heute steht: im Kern, im Modul mit derselben Abschnittsnummer oder in beiden (eine Volltextsuche nach dem alten Wortlaut in `AGENTS.md` und `10_System\Regeln` zeigt es). Steht er in `00_INDEX\regeln-doppelt.json`, änderst du ihn dort mit, sonst meldet der Health-Check den Unterschied.
   - **Ein gelöschter Satz** wird am neuen Ort ebenfalls entfernt.
   - **Jede dieser Stellen trägst du in `MEIN-SYSTEM.md`, Abschnitt 3 ein**, mit der Datei, in der sie jetzt steht.
   - **Im Bericht empfiehlst du `[NAME]`, seine eigenen Sätze nach `MEIN-SYSTEM.md`, Abschnitt 2 zu verschieben**, und bietest an, es zu tun. Dort fasst sie kein Update mehr an. Ohne sein Ja bleiben sie, wo du sie hingesetzt hast.
4. **Der Beweis, dass nichts fehlt** (nach dem Übernehmen der Skripte, vor dem Commit in Schritt 8): Das Skript vergleicht Satz für Satz, was `[NAME]` vor dem Update selbst in seiner `AGENTS.md` stehen hatte, und nennt je Satz den heutigen Ort. Meldet es `FEHLT`, ist das Update nicht fertig. Eine Zeile `steht wieder in` zeigt einen Satz, den `[NAME]` gelöscht oder umformuliert hatte; den ziehst du nach Punkt 3 nach.

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File 00_INDEX\scripts\eigene-regeln-pruefen.ps1 -Stand <Hash aus Schritt 1>
   ```

   Unter macOS/Linux mit `pwsh -NoProfile -File`. **Den Hash gibst du immer an:** Hat ein automatisches Backup mitten im Update committet, trägt der letzte Commit schon die neue Fassung, und das Skript könnte nichts mehr vergleichen. Ist die alte Version nicht lesbar, gibst du sie zusätzlich mit `-Von vX.Y` an. Meldet es `Nicht pruefbar`, ist der Beweis nicht erbracht, und du behebst den genannten Grund. Einträge mit `KURZ` findet es an einer Stelle, die zufällig dasselbe Wort enthalten kann; dort siehst du selbst nach.
5. **Verweise in eigenen Skills und lokalen `AGENTS.md`** auf "`AGENTS.md`, Abschnitt n" bleiben gültig, du änderst sie nicht: Steht die Stelle nicht im Kern, steht sie im Modul mit derselben Abschnittsnummer, und die `AGENTS.md` sagt das.
6. **Die feste Grenze.** Was jede Session lädt (`AGENTS.md`, `CLAUDE.md`, `MEIN-SYSTEM.md`, `01_Basiskontext`), hat seit 7.0 eine Obergrenze, `00_INDEX\grundkontext-grenze.txt`. Meldet der Health-Check in Schritt 7, dass dieses System schon darüber liegt, streichst und kürzt du nichts. Du nennst `[NAME]` den gemessenen Stand und die grössten Dateien und schlägst ihm vor, die Startzahl auf diesen Stand plus 10 Prozent zu setzen: Sein Bestand bleibt, wie er ist, und angehalten wird erst neues Wachstum darüber hinaus. Nach seinem Ja trägst du die Zahl vor dem Commit in Schritt 8 ein. Ohne sein Ja bleibt die Zahl ab Werk; das System arbeitet weiter, nur neues Wachstum hält der Commit an. Das geht einmal, solange die Datei mit diesem Update neu dazukommt. Steht die Zahl schon in einem Commit (auch in dem eines automatischen Backups mitten im Update), hält der Pre-Commit-Hook jede höhere aus deiner Session an; dann gibst du `[NAME]` Zahl und Befehl für sein eigenes Fenster. Im Bericht empfiehlst du ihm, Inhalte, die nur ein Thema betreffen, in die lokale `AGENTS.md` dieses Themas zu verschieben.
7. **Diese Session hat noch die alte `AGENTS.md` geladen.** Hält dich die neue Sperre schon während des Updates an und nennt ein Modul, liest du es ganz und wiederholst den Aufruf; das ist kein Fehler. Im Bericht sagst du `[NAME]`, dass die neue Fassung ab der nächsten Session gilt.

### 6. Prüfen, ob die eigenen Bauten noch passen

Der Teil, den kein Git-Befehl leisten kann und der der eigentliche Grund ist, warum dieser Skill existiert.

Nimm die Liste "Was ich selbst gebaut habe" aus `MEIN-SYSTEM.md` und dazu alles, was in `02_Skills` liegt und nicht in der Kern-Liste steht. Prüfe für jeden eigenen Skill und jede eigene Konvention, ob die Änderungen aus Schritt 4 sie berühren. Typische Fälle: Das Frontmatter-Schema wurde erweitert, eine Statuszeile hat neue Token bekommen, ein Kern-Skill wurde umbenannt und ein eigener Skill verweist auf den alten Namen, eine Regel hat sich umgekehrt.

Git meldet hier nichts, weil sich die Dateien nicht berühren. Ein eigener Skill, der gegen die alte Norm arbeitet, läuft nach dem Update weiter und tut das Falsche.

Melde jeden Fund mit der konkreten Zeile und einem fertigen Vorschlag, was zu ändern wäre. Ändere die eigenen Skills des Nutzers nicht selbst, ausser er sagt es.

### 7. Nachziehen und prüfen

```powershell
powershell -File 00_INDEX\scripts\build-index-geruest.ps1
```

Das füllt die `AUTO:...`-Blöcke wieder, insbesondere die Rollen-Tabelle und die Skill-Kurzliste in der `AGENTS.md`. Danach die Skill-Zeiger neu erzeugen, sonst fehlen die neuen Skills in allen Werkzeug-Verzeichnissen und springen dort nicht an:

```powershell
powershell -File 00_INDEX\scripts\build-skill-wrapper.ps1
```

Und zuletzt:

```powershell
powershell -File 00_INDEX\scripts\health-check.ps1
```

Meldet der Health-Check etwas Neues, das vorher nicht da war, gehört es in den Bericht.

**Führt das Update auf 5.0 oder darüber, ist ab jetzt die Standardsperre scharf** (AGENTS.md, Abschnitt 18): Dein Agent liest und schreibt nur noch im Repo, in `<Repo> Archiv`, `<Repo> Artifacts` und im Scratchpad; alles andere ist zu, bis `[NAME]` es mit `freigeben.ps1` selbst freigibt, und seine Freigabeliste startet leer. Der Health-Check prüft die Sperre mit einem Selbsttest; meldet er dort FAIL, ist das Update nicht fertig. Drei Dinge gehören noch in diese Antwort:

1. **Sag es ihm in zwei, drei Sätzen Alltagssprache**, mit dem Grund (was der Agent liest, landet beim Modellanbieter; ab Werk zu ist sicherer als eine Liste, an die man denken muss) und mit der Grenze: Die Hooks schützen gegen das Versehen, nicht gegen Absicht.
2. **Finde die Orte ausserhalb, die er bisher gebraucht hat**, und leg je Ort den fertigen Befehl vor, den er selbst ausführt, je einer in einem eigenen Codeblock (`powershell -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\freigeben.ps1" "<Ordner>"`). Quellen: seine eigenen Einträge in `$allowPatterns` der alten `guard-workspace.ps1` (Sonderfall in Schritt 5), absolute Pfade ausserhalb des Repos in `MEIN-SYSTEM.md`, Abschnitt 5, in seinen eigenen Skills und in den lokalen `AGENTS.md` (eine Suche nach Laufwerksbuchstaben und `~\` genügt). Sag je Ort, wozu er gebraucht wurde und welche Stufe genügt (nur Lesen oder Lesen und Schreiben, mit dem Risiko jeder Stufe); die Stufe wählt er selbst, der Befehl fragt ihn danach. Schlag den kleinsten passenden Ordner vor. Findest du nichts, sag das in einer Zeile. Du führst keinen dieser Befehle aus und schreibst keine der beiden Listen.
3. **Hatte `gesperrte-pfade.txt` schon Einträge**, bleiben sie gültig und gelten jetzt für Lesen und Schreiben; ein alter Marker `keine` ist bedeutungslos und darf stehen bleiben. Die neuen Zeilen in `permissions.deny` der Zielversion (Schreibverbote für die beiden Listen, weitere Schlüsseldateien) nennst du ihm, weil das Update `permissions` nicht anfasst.

**Führt das Update auf 5.1 oder darüber, sperren die Sperren auch dann, wenn ihr Hook nicht startet** (`"onFailure": "block"`, AGENTS.md Abschnitt 18). Das hat eine Folge, die `[NAME]` vorher wissen muss, sonst kann sein Agent nach dem Update plötzlich nichts mehr, was er vorher konnte. Deshalb in dieser Reihenfolge, und zwar bevor `.claude\settings.json` angefasst wird:

1. **Plattform prüfen.** Unter Windows ist `powershell` immer da; weiter mit Punkt 3. Unter macOS oder Linux prüfst du, ob PowerShell 7 da ist (`command -v pwsh`, sonst `ls /opt/homebrew/bin/pwsh /usr/local/bin/pwsh /usr/local/microsoft/powershell/7/pwsh`).
2. **Fehlt PowerShell 7, hältst du hier an** und sagst `[NAME]` klar, ohne Fachjargon: Nach diesem Update kann dein Agent keine Datei mehr lesen, nichts mehr schreiben und keinen Befehl mehr ausführen, solange PowerShell 7 fehlt, denn die Sperren laufen damit und bleiben absichtlich zu, wenn sie nicht starten. Bis heute liefen sie auf diesem Rechner gar nicht. Dazu, was er tun muss: das Installationspaket (`.pkg`) von Microsoft installieren, Stichwort "Install PowerShell on macOS" (nicht über Homebrew: den Befehl `brew install --cask powershell` gibt es nicht mehr, und das `pwsh` der Homebrew-Formel startete als Sperre nicht). Erst wenn er bestätigt, dass `pwsh -v` eine Version zeigt, geht das Update weiter.
3. **Nach dem Übernehmen der Skripte** (Schritt 5) richtest du die Hooks mit `00_INDEX\scripts\hooks-einrichten.ps1` ein, statt `onFailure` von Hand in `.claude\settings.json` zu tragen: Windows `powershell -NoProfile -ExecutionPolicy Bypass -File 00_INDEX\scripts\hooks-einrichten.ps1`, macOS/Linux `pwsh -NoProfile -File 00_INDEX/scripts/hooks-einrichten.ps1`. Das Skript fasst nur die Kern-Hooks an, schreibt ihre Befehle für die Plattform, trägt fehlende Sperren selbst ein (seit 6.0 auch `guard-fremdsysteme.ps1` und `guard-extern.ps1`, seit 7.0 `guard-pflichtlektuere.ps1`), setzt `onFailure` auf die Sperren, richtet seit 6.0 die Sperren für alle Projekte in den persönlichen Einstellungen von Claude Code ein (aus dem auf GitHub geprüften Versionsstand, braucht Netz; nicht nötig, wenn die Härtung eingerichtet ist). Diesen letzten Teil macht es erst, wenn `MEIN-SYSTEM.md` und `AGENTS.md` dieselbe Version nennen, also nach Schritt 8; bis dahin meldet es "Update noch nicht abgeschlossen" und lässt die bisherige Kopie stehen. Das ist gewollt: Eine Kopie aus dem Tag der alten Version passt nicht zu den neuen Einträgen und sperrte jeden Werkzeugaufruf in jedem Projekt. **Du startest es immer ohne Schalter:** Das Eintragen in die persönlichen Einstellungen gehört zum Update und ist von `AGENTS.md`, Abschnitt 18, gedeckt; `-OhneProfil` ist nur für die Testreihen (gemessen im kalten Update-Lauf zu 6.0: mit dem Schalter blieb der Agent in jedem anderen Projekt ungesperrt). Fehlen die Sperren für alle Projekte trotzdem, holt sie die Versionsprüfung beim nächsten Sessionstart ohne Modell nach; die Projektdateien (`.claude\settings.json`, `.codex\hooks.json`) richtet nur dieser Aufruf ein. Meldet es eine Claude-Code-Fassung unter 2.1.295, sag `[NAME]`, dass er `claude update` ausführen soll.
4. **Die Härtung einmal vorlegen** (AGENTS.md Abschnitt 18, "Die Hooks schützen gegen das Versehen, nicht gegen Absicht"): was sie bewirkt, dass sie seine Hooks in anderen Projekten abschaltet, dass er sie nach jedem Update erneut ausführt, dazu der Befehl in einem Codeblock. Hat er Adminrechte, empfiehlst du sie ausdrücklich: Ohne Härtung laufen die Sperren im eigenen Repo doppelt (aus den Projekt- und aus den persönlichen Einstellungen), und jeder Befehl wartet spürbar länger (gemessen mit 6.0 unter Windows: rund 1,3 statt 0,8 Sekunden je Shell-Befehl). Ist sie schon eingerichtet, meldet der Health-Check sie nach dem Update als veraltet; dann sagst du ihm nur, dass er denselben Befehl erneut ausführen soll, damit die neuen Sperren gelten. Du führst ihn nie selbst aus.

### 8. Stand fortschreiben und committen

In `MEIN-SYSTEM.md`, Abschnitt 4: eingespielte Version und Datum auf den neuen Stand. Trägt der Nutzer Abweichungen an Kern-Dateien mit sich, ergänze Abschnitt 3 um das, was du in Schritt 5 gefunden hast.

**Danach die Sperren für alle Projekte nachziehen** (seit 6.0, ohne Härtung): Windows `powershell -NoProfile -ExecutionPolicy Bypass -File 00_INDEX\scripts\hooks-einrichten.ps1 -NurProfil`, macOS/Linux `pwsh -NoProfile -File 00_INDEX/scripts/hooks-einrichten.ps1 -NurProfil`. Erst jetzt nennen beide Dateien die neue Version, und die Kopie kommt aus ihrem Tag. Meldet es "Tag ... auf dem Grundgeruest nicht erreichbar", ist der Tag noch nicht veröffentlicht oder das Netz fehlt; dann bleibt die bisherige Kopie, und die Versionsprüfung holt es beim nächsten Sessionstart nach.

**Das sind die einzigen beiden Abschnitte dieser Datei, in die du je schreibst**, dazu der Schutzhinweis unmittelbar darunter. Abschnitt 1, 2 und 5 gehören dem Nutzer, dort ändert ein Update nichts (`10_System\Kern-Dateien.md`, Kategorie C).

**Schutzhinweis nachtragen, falls er fehlt.** Systeme, die vor 2.4 eingerichtet wurden, haben über Abschnitt 3 und 4 keinen Hinweis stehen, dass diese beiden Abschnitte der Skill führt. Ohne ihn baut früher oder später jemand die Versionstabelle um, und danach findet weder dieses Update noch der Health-Check die eingespielte Version. Vorgehen:

1. Prüfen, ob über Abschnitt 3 und über Abschnitt 4 bereits ein solcher Hinweis steht (erkennbar am Zitatblock mit `>` direkt unter der Überschrift).
2. Fehlt er, hol den Wortlaut aus der Zielversion (`git show <Zielversion>:MEIN-SYSTEM.md`) und setz genau diese zwei Blöcke ein, jeweils direkt unter die Überschrift. Sonst nichts an der Datei ändern.
3. Steht er schon da, tu nichts.

Diese Prüfung bleibt dauerhaft in diesem Skill und wird nicht wieder entfernt. Sie fragt den Zustand ab und nicht die Versionsnummer, deshalb läuft sie pro System genau einmal, sie kann nichts doppelt eintragen, und sie greift auch dann, wenn ein System die 2.4 überspringt und von einer älteren Fassung direkt auf eine spätere geht. Sag dem Nutzer in einem Satz, dass du sie eingesetzt hast und warum.

**`stand:` im Frontmatter von `MEIN-SYSTEM.md` auf das heutige Datum setzen**, sobald du an der Datei etwas geändert hast. Ohne das meldet der Health-Check nach jedem Update eine Drift ("Datei wurde nach ihrem stand-Datum geändert"), und zwar bei jedem Nutzer, jedes Mal.

**Führt das Update auf 2.x und fehlt in `MEIN-SYSTEM.md`, Abschnitt 5 ein gesetzter Nutzungsmodus** (Platzhalter oder leer): Frag den Besitzer jetzt, erkläre den Unterschied in zwei, drei Sätzen (`mitbauen`: er löst Wartung selbst mit Trigger-Worten aus; `benutzen`: das System wartet sich selbst; neue Versionen des Kerns spielt es seit 5.3 in beiden Modi selbst ein), trag seine Antwort selbst dort ein und bestätige es in einem Satz. Du bist verantwortlich, dass der Eintrag sauber steht und der Besitzer weiss, was er entschieden hat (AGENTS.md, Abschnitt 1, seit 2.1). Mag er nicht entscheiden, setz `benutzen` und sag ihm, wie er es ändert.

Dann committen, mit einer Nachricht, die den Versionssprung nennt:

```powershell
$offen = @(git status --porcelain | ForEach-Object { ($_.Substring(3) -split ' -> ')[-1].Trim('"') })
git add -- $offen
git commit -m "Mechanik-Update auf Grundgeruest <Zielversion>"
```

Auch hier pfadweise statt `git add -A`, aus demselben Grund wie beim Checkpoint in Schritt 1: Die Sperre `guard-git.ps1` lässt die pauschale Form nicht durch, und alles Offene stammt in diesem Moment aus dem Update selbst.

Push nur, wenn ein `origin` existiert.

### 9. Bericht

Kurz und in dieser Reihenfolge:

1. **Die Release Note, zuoberst und in fester Form** (Vorgabe des Herausgebers, seit 3.9): je eingespielter Version, auch je übersprungener, ein Block mit genau drei Zeilen, aus der Versionszeile der `ANLEITUNG.md` verdichtet, nicht abgeschrieben: **Was sich ändert** (ein bis zwei Sätze, die Neuerung selbst, keine Dateiliste), **Was es dir bringt** (ein Satz aus der Sicht von `[NAME]`), **Was du tun musst** (der Satz aus der Versionszeile; steht dort "nichts", steht hier "nichts"). Bei mehr als drei Versionen in einem Sprung die drei jüngsten so, die älteren in je einer Zeile. Alltagssprache, keine Skript- oder Dateinamen ausser dort, wo `[NAME]` selbst eine Datei anfassen muss, **und in der Arbeitssprache aus `MEIN-SYSTEM.md`, Abschnitt 1** (seit 4.0): Die Versionszeilen der `ANLEITUNG.md` sind deutsch; ist die Arbeitssprache eine andere, wird die Release Note übersetzt, nicht die deutsche Zeile gezeigt. Der Grund: Wer ein Update bekommt und nicht erfährt, was es ändert, kann es weder nutzen noch beurteilen; eine Versionszeile in einer Datei, die niemand öffnet, ist keine Meldung.
2. Von welcher auf welche Version, und ob dabei Versionen übersprungen wurden.
3. Was der Konflikt-Check ergeben hat (Schritt 4b): jeder Fund, wie er aufgelöst wurde, und was noch offen bei `[NAME]` liegt. Kein Fund heisst eine Zeile, nicht Schweigen.
4. Was am Skill-Register geändert wurde (Schritt 5b): ergänzte Spalten, angeglichene Dateinamen, neu eingetragene Skills.
5. Welche Dateien ersetzt wurden. Beim Sprung über 7.0 dazu, wohin jeder eigene Satz aus der alten `AGENTS.md` gewandert ist, mit dem Ergebnis der Prüfung aus Schritt 5c.
6. Welche Dateien eingearbeitet wurden, weil lokale Anpassungen darin standen.
7. Was an eigenen Bauten geprüft wurde und was dabei aufgefallen ist.
8. Der Satz zu den lokalen `AGENTS.md` unterhalb der Wurzel (Schritt 4b).
9. Der Commit-Hash aus Schritt 1 als Rückweg.

## Definition of Done

- Kein Inhalt aus Kategorie C wurde verändert. In `MEIN-SYSTEM.md` wurden ausschliesslich Abschnitt 3, Abschnitt 4 und der Schutzhinweis darüber angefasst.
- Der Konflikt-Check aus Schritt 4b ist gelaufen, vor dem ersten Schreibvorgang, und sein Ergebnis steht im Bericht.
- Jede lokal angepasste Kern-Datei wurde eingearbeitet statt ersetzt, und jede davon steht im Bericht.
- Kein Kern-Skill liegt doppelt, unter zwei Präfixen, im Ordner `02_Skills`.
- Das Skill-Register trägt alle Kern-Skills unter ihrem lokalen Namen, mit allen Spalten der Zielversion, und das Index-Skript ist danach gelaufen (Schritt 5b und 7).
- `MEIN-SYSTEM.md` trägt ein aktuelles `stand:`-Datum, wenn daran etwas geändert wurde.
- Die eigenen Skills wurden gegen die neuen Konventionen geprüft.
- Beim Sprung über 7.0: Alle zehn Module liegen in `10_System\Regeln`, und `eigene-regeln-pruefen.ps1` meldet, dass kein eigener Satz fehlt (Schritt 5c).
- `MEIN-SYSTEM.md`, Abschnitt 4 trägt die neue Version, und über Abschnitt 3 und 4 steht der Schutzhinweis.
- Index-Skript und Health-Check sind gelaufen.
- `[NAME]` kennt den Commit, auf den er zurücksetzen kann.

## Sonderfall: erstes Update von einer Version vor 1.3

Erkennbar daran, dass `MEIN-SYSTEM.md` und `10_System\Kern-Dateien.md` lokal fehlen. Bis Version 1.2 gab es die Trennung von Mechanik und persönlicher Ebene nicht: Der Nutzer hat damals bei der Einrichtung den Platzhalter `[NAME]` überall in der `AGENTS.md` durch seinen Namen ersetzt, vielleicht auch das System umbenannt. Die neue `AGENTS.md` bringt `[NAME]` bewusst zurück. Ein blosses Ersetzen würde die Personalisierung also löschen.

Deshalb kommt vor Schritt 5 eine Migration. Reihenfolge:

1. **Werte aus der alten `AGENTS.md` auslesen**, bevor du sie anfasst: Wie heisst die Person (steht überall dort, wo im Original `[NAME]` stand)? Wie heisst das System (steht "Leo" oder etwas anderes)? Wo liegt das Repo? Welches Skill-Präfix tragen die Dateien in `02_Skills`?
2. **Eigene Regeln finden.** Vergleiche die lokale `AGENTS.md` mit `git show <Ausgangsversion>:AGENTS.md`. Alles, was über die Namensersetzung hinausgeht, hat der Nutzer selbst ergänzt. Das ist der wertvollste Teil und darf auf keinen Fall verloren gehen.
3. **`MEIN-SYSTEM.md` aus der Zielversion holen** (`git checkout <Zielversion> -- MEIN-SYSTEM.md`) und sofort füllen: Abschnitt 1 mit den Werten aus Punkt 1, Abschnitt 2 mit den eigenen Regeln aus Punkt 2, Abschnitt 3 mit allem, was der Nutzer sonst an Kern-Dateien geändert hat, Abschnitt 4 mit der Zielversion.
4. **Dem Nutzer zeigen, was du nach `MEIN-SYSTEM.md` übertragen hast, und bestätigen lassen.** Erst danach die neue `AGENTS.md` einspielen. Das ist die einzige Stelle in diesem Skill, an der eine Bestätigung zwingend ist, weil hier eine gewachsene Datei durch eine generische ersetzt wird.
5. Danach weiter mit Schritt 5 des normalen Ablaufs für alle übrigen Dateien.

Zwei Dinge, die dabei oft übersehen werden: Der Nutzer hat vielleicht die kursive Hinweiszeile am Anfang der alten `AGENTS.md` gelöscht, wie es die damalige Anleitung verlangte; das ist keine eigene Regel, sondern erwartetes Verhalten und braucht keine Rückfrage. Und heisst das System nicht "Leo", tragen die Skill-Dateien womöglich ein anderes Präfix; dann bleibt dieses Präfix, und nur der Inhalt der Kern-Skills wird aktualisiert, nicht ihr Dateiname.

## Wenn etwas schiefgeht

Der Zustand vor dem Update liegt im Commit aus Schritt 1. `git reset --hard <Hash>` stellt ihn vollständig wieder her, inklusive aller Dateien, die dieser Skill angefasst hat. Sag das dem Nutzer im Zweifel lieber einmal zu viel.
