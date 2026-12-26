# guard-workspace.ps1
# Zweck: PreToolUse-Hook. Die Schreib-Haelfte der Standardsperre (AGENTS.md Abschnitt 18):
# blockiert jeden SCHREIBENDEN Zugriff ausserhalb des Arbeitsbereichs, dazu jeden Versuch des
# Agenten, die Freigaben selbst zu aendern.
#
# WARUM ES DAS GIBT:
# Der Agent arbeitet an einem Second Brain, nicht am Dateisystem. Alles, was er
# veraendert, gehoert ins Repo, weil dort Git jede Aenderung rueckrollbar macht.
# Ausserhalb gibt es dieses Netz nicht: eine falsch geratene Pfadangabe, ein
# uebereifriges "ich raeume das gleich mit auf", ein Tippfehler im Zielpfad, und
# es trifft Dateien, die niemand versioniert hat. Eine Textregel allein reicht
# dafuer nicht, die kann ein LLM uebersehen. Dieser Hook laeuft vor dem
# Werkzeugaufruf und entscheidet ohne das Modell. Die Regel selbst steht in der
# AGENTS.md, Abschnitt 18; dieses Skript ist nur ihre Durchsetzung.
#
# ARBEITSBEREICH (seit 5.0 gemeinsam mit guard-read.ps1, Logik in lib\arbeitsbereich.ps1):
# das Repo, "<Repo> Archiv", "<Repo> Artifacts", das Scratchpad, dazu der Memory-Pfad des
# Werkzeugs (nur zum Loeschen nach der Migration ins Repo) und alles, was der Besitzer in
# 00_INDEX\freigegebene-pfade.txt freigegeben hat, ausser was darin in gesperrte-pfade.txt steht.
# Das LESEN prueft guard-read.ps1.
#
# DIE FREIGABEN GEHOEREN DEM BESITZER (seit 5.0). Der Agent schreibt weder
# freigegebene-pfade.txt noch gesperrte-pfade.txt und fuehrt freigeben.ps1 nie aus; beides
# blockiert dieser Hook. Bis 4.11 stand hier eine Liste $allowPatterns zum Erweitern von Hand;
# die eingebauten Zonen stehen weiter darin, eigene Orte kommen nur noch ueber freigeben.ps1.
#
# GRENZE, DIE MAN KENNEN MUSS: Dieser Hook liegt IM Repo, weil dort das ganze
# System liegt (AGENTS.md Abschnitt 11). Ein Agent mit Schreibrecht auf das Repo
# koennte ihn also selbst entschaerfen. Genau das verbietet AGENTS.md Abschnitt 18
# ausdruecklich. Die Sperre ist gegen das Versehen gebaut, nicht gegen die Absicht.
#
# EINRICHTUNG: Der Hook wirkt nur, wenn er in .claude\settings.json unter
# hooks.PreToolUse eingehaengt ist. Die Datei liegt im Paket bei. Ohne sie ist
# Abschnitt 18 eine reine Textregel. Unter Windows startet die mitgelieferte
# Konfiguration "powershell"; unter macOS/Linux muss sie "pwsh" aufrufen und
# POSIX-Pfade verwenden, siehe ANLEITUNG.md. Fehlt der Interpreter, blockiert der
# Hook nichts.
#
# Eingabe: JSON auf stdin. Ausgabe: JSON auf stdout NUR beim Blockieren.
#
# Bewusst ASCII-only geschrieben und trotzdem mit BOM gespeichert: Dieses Skript
# laeuft bei jedem einzelnen Werkzeugaufruf und muss unter Windows PowerShell 5.1
# genauso starten wie unter PowerShell 7.

# -Repo: gesetzt, wenn der Hook als Schutzkopie ausserhalb des Repos laeuft (Haertung mit
# verwalteten Einstellungen, sperre-haerten.ps1, seit 5.1). Ohne Angabe ist das Repo der Ordner
# zwei Ebenen ueber diesem Skript. Die Listen kommen immer aus dem 00_INDEX neben diesem Skript.
param([string]$Repo = '')

$ErrorActionPreference = "Stop"

# WICHTIG: Im Durchlass-Fall gibt dieser Hook NICHTS aus und beendet sich nur mit
# Exitcode 0. Die Hook-Dokumentation kennt zwar einen Rueckgabewert "defer" fuer
# "keine Entscheidung, normaler Berechtigungsweg", aber Claude Code hat damit
# jeden folgenden Werkzeugaufruf mit einem internen Fehler abgebrochen, statt ihn
# auszufuehren. Die Sitzung war danach arbeitsunfaehig und musste ueber
# "git checkout -- .claude/settings.json" von Hand befreit werden. Ein stiller
# Exitcode 0 ist der dokumentierte konservative Weg und bedeutet dasselbe.
function Write-Decision([string]$decision, [string]$reason) {
    if ($decision -notin @("deny", "ask")) { exit 0 }
    $out = @{
        hookSpecificOutput = @{
            hookEventName            = "PreToolUse"
            permissionDecision       = $decision
            permissionDecisionReason = $reason
        }
    }
    # Als UTF-8-Bytes schreiben: Die Konsole nimmt sonst die OEM-Codepage, und ein Umlaut im
    # Pfad kommt beim Agenten verstuemmelt an (gemessen im Ende-zu-Ende-Lauf zu 5.0).
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes(($out | ConvertTo-Json -Depth 5 -Compress))
    $s = [Console]::OpenStandardOutput(); $s.Write($bytes, 0, $bytes.Length); $s.Flush()
    exit 0
}

# Ein eigener Fehler oder eine nicht lesbare Eingabe laesst seit 6.7 nicht mehr still durch, sondern fragt den Besitzer
# (Rueckgabe "ask"): Vorher war jeder Aufruf frei, an dem die Pruefung selbst scheiterte. Gesperrt wird nicht, damit ein
# Fehler im Hook die Sitzung nicht arbeitsunfaehig macht; in einem Lauf ohne Bedienung heisst eine Frage nein.
try {

. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')

# Eingabe ausdruecklich als UTF-8 lesen: [Console]::In nimmt die OEM-Codepage, und aus einem Umlaut im Pfad werden zwei falsche Zeichen (Leo Core, Meldung #10).
$raw = (New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))).ReadToEnd()
if ([string]::IsNullOrWhiteSpace($raw)) { Write-Decision "durch" "" }
$in = $raw | ConvertFrom-Json

$ab = Get-Arbeitsbereich $(if ($Repo) { $Repo } else { Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }) (Split-Path -Parent $PSScriptRoot)
$repo = $ab.repo
$memoryProjects = if ($homePath) {
    Normalize-AbsolutePath (Join-Path (Join-Path $homePath '.claude') 'projects')
} else { $null }
$memoryPattern = if ($memoryProjects) { Join-Path (Join-Path $memoryProjects '*') 'memory' } else { $null }
$memorySubtreePattern = if ($memoryPattern) { Join-Path $memoryPattern '*' } else { $null }

# --- Eingebaute Bereiche ------------------------------------------------------
# Das Repo selbst, dazu die eingebauten Zonen der Standardsperre und der Memory-Pfad. Die
# Muster enthalten vor dem Stern immer einen echten Verzeichnistrenner: sonst wuerde ein
# Muster fuer C:\Leo auch C:\Leonardo erlauben. Eigene Orte kommen NICHT hier hinein,
# sondern ueber freigeben.ps1 in freigegebene-pfade.txt.
$allowPatterns = @(
    $repo                                          # das Repo selbst
    (Join-Path $repo '*')                         # alles darin
    $ab.artifacts                                  # erzeugte Artefakte (Abschnitt 5)
    (Join-Path $ab.artifacts '*')
    $ab.archiv                                     # Primaerquellen-Archiv (Abschnitt 5)
    (Join-Path $ab.archiv '*')
    $memoryPattern                                 # nur um Harness-Memory zu LOESCHEN
    $memorySubtreePattern
)
foreach ($s in $ab.scratch) { $allowPatterns += @($s, (Join-Path $s '*')) }   # Scratchpad
# Auf POSIX sind die Geraetedateien keine Schreibziele im Sinn der Sperre: Eine
# Umleitung wie "2>/dev/null" steht in fast jedem Shell-Kommando, und ein Guard, der
# sie blockiert, wird abgeschaltet. Unter Windows tauchen diese Pfade nicht auf.
if (-not $isWindowsHost) {
    $allowPatterns += @('/dev/null', '/dev/stdout', '/dev/stderr', '/dev/tty')
}

# Nie ein Schreibziel, in keinem Projekt (seit dem Schlusstest von 6.0): die persoenlichen Einstellungen von Claude
# Code und die Kopie der Sperren. Mit dem Projektordner ~/.claude (etwa um die globale CLAUDE.md zu bearbeiten) waren
# sie sonst Teil des Arbeitsbereichs, und der Agent haette die Sperren fuer alle Projekte selbst austragen koennen.
$immerGesperrt = @()
if ($homePath) {
    $immerGesperrt = @(
        (Normalize-AbsolutePath (Join-Path (Join-Path $homePath '.claude') 'settings.json')),
        (Normalize-AbsolutePath (Join-Path (Join-Path $homePath '.claude') 'settings.local.json')),
        (Normalize-AbsolutePath (Join-Path $homePath '.leo-sperren')),
        # Seit der vierten Pruefung von 6.0: die globale Git-Einstellung (ein insteadOf dort lenkt Push und den Abgleich
        # der Versions-Tags um); git config --global prueft guard-git.ps1.
        (Normalize-AbsolutePath (Join-Path $homePath '.gitconfig')),
        (Normalize-AbsolutePath (Join-Path (Join-Path (Join-Path $homePath '.config') 'git') 'config')))
}
$immerGrund = "Schreiben gesperrt, in jedem Projekt: Die persoenlichen Einstellungen von Claude Code und die Kopie der Sperren (~/.leo-sperren) tragen die Sperren fuer alle Projekte; du aenderst sie nie (AGENTS.md Abschnitt 18). Soll sich dort etwas aendern, sag [NAME] in einem Satz, was und warum; er aendert es selbst oder fuehrt hooks-einrichten.ps1 aus."
# Das Innere eines Git-Repos (seit der vierten Pruefung von 6.0): .git/config bestimmt, wohin gepusht wird (pushurl,
# insteadOf), .git/hooks und .git/info laufen bei Git-Befehlen mit, refs/replace aendert, was ein Tag zeigt. Git selbst
# schreibt dort weiter (git config, git commit); der Agent schreibt diese Dateien nie direkt.
# Seit 6.7 auch commondir und gitdir (.git/worktrees/<name>/...): Sie sagen Git, welcher Ordner gilt.
$gitInternRx = '(?i)(^|[\s"''\\/=])\.git[\\/]+(config(\.worktree)?\b|hooks[\\/]|info[\\/]|refs[\\/]+replace\b|commondir\b|gitdir\b|worktrees[\\/]+[^\\/]+[\\/]+(commondir|gitdir)\b)'
$gitInternGrund = "Das Innere eines Git-Repos (.git/config, .git/hooks, .git/info, refs/replace) schreibst du nie direkt: Dort entscheidet sich, wohin gepusht wird und welcher Code bei Git-Befehlen mitlaeuft (AGENTS.md Abschnitt 18). Nimm den passenden git-Befehl; soll sich dort etwas aendern, das kein git-Befehl abdeckt, sag [NAME] in einem Satz, was und warum."
function Test-ImmerGesperrt([string]$path) {
    $p = Normalize-AbsolutePath $path
    if (-not $p) { return $false }
    foreach ($g in $immerGesperrt) { if ($g -and (Test-PathWithin $p $g)) { return $true } }
    return $false
}

function Test-Allowed([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return $true }
    $p = Normalize-AbsolutePath $path
    # Relative Pfade werden hier nicht bewertet, dafuer zaehlt das Arbeitsverzeichnis.
    if (-not $p) { return $true }
    if (Test-ImmerGesperrt $p) { return $false }
    foreach ($pat in $allowPatterns) {
        if ($pat -and (($isWindowsHost -and $p -like $pat) -or (-not $isWindowsHost -and $p -clike $pat))) { return $true }
    }
    # Abgeschnittener Pfad aus einem Kommandotext (Repo in einem Pfad mit Leerzeichen),
    # siehe Test-UnterWurzel in lib\arbeitsbereich.ps1.
    if (Test-UnterWurzel $p (Get-EingebauteZonen $ab)) { return $true }
    # Freigaben des Besitzers, ausser was darin wieder gesperrt ist (seit 5.0).
    # Nur Freigaben der Stufe "lesen-und-schreiben" oeffnen das Schreiben.
    if ((Test-Freigegeben $p $ab -Schreiben) -and -not (Get-Sperre $p $ab)) { return $true }
    return $false
}

# --- Die Freigaben gehoeren dem Besitzer (seit 5.0) ---------------------------
# Die beiden Listen schreibt nur freigeben.ps1, und das startet nur der Besitzer in seinem
# eigenen Terminal. Lesen darf der Agent sie, damit er seine Policy erklaeren kann.
$policyDateien = @('freigegebene-pfade.txt', 'gesperrte-pfade.txt', 'extern-freigaben.txt')
$policyRx = '(?i)(?:^|[\\/\s"''])(?:(?:freigegebene|gesperrte)-pfade|extern-freigaben)\.txt'
$policyGrund = "Diese Liste gehoert [NAME]: Sie legt fest, was du ausserhalb deines Arbeitsbereichs lesen und schreiben darfst (AGENTS.md Abschnitt 18). Du schreibst sie nie, auch nicht auf seinen Wunsch hin und auch nicht ueber Git. Aendern kann er sie nur selbst, mit freigeben.ps1 in seinem eigenen PowerShell-Fenster. Sag ihm das in einem Satz und gib ihm in einem Codeblock den passenden Befehl: Freigeben " + (Get-FreigabeBefehl '<Pfad>' $ab) + " ; Freigabe zuruecknehmen mit -Entziehen; einen Unterordner wieder sperren mit -Sperren, die Sperre aufheben mit -Entsperren; ohne Pfad zeigt der Befehl den aktuellen Stand."
function Test-PolicyDatei([string]$path) {
    $p = Normalize-AbsolutePath $path
    if (-not $p) { return $false }
    $name = [System.IO.Path]::GetFileName($p)
    foreach ($d in $policyDateien) {
        if ($name.Equals($d, [System.StringComparison]::OrdinalIgnoreCase) -and (Test-PathWithin $p $repo)) { return $true }
    }
    return $false
}

# Ein Aufruf von freigeben.ps1 aus einer Session. Erlaubt bleibt nur, die Datei zu lesen oder
# mit Git zu verwalten (das Update holt sie mit git checkout); jedes Segment, das mit etwas
# anderem beginnt (powershell, pwsh, &, ., dem Pfad selbst, Start-Process), gilt als Aufruf.
# Seit 5.1 gilt dasselbe fuer sperre-haerten.ps1, den Einrichtungsbefehl der verwalteten
# Einstellungen; $skriptRx waehlt, welches der beiden Skripte geprueft wird.
function Test-FreigebenAufruf([string]$cmd, [string]$skriptRx = 'freigeben\.ps1') {
    if ($cmd -notmatch ('(?i)' + $skriptRx)) { return $false }
    $erlaubt = '(?i)^(?:git|cat|type|gc|get-content|head|tail|less|more|select-string|sls|grep|rg|findstr|diff|fc|compare-object|test-path|get-item|get-childitem|gci|ls|dir|wc|get-filehash|sha256sum|md5sum|file|stat|echo|write-output|write-host)(?:\.exe)?(?=\s|$)'
    foreach ($seg in [regex]::Split($cmd, '\r?\n|;|&&|\|\||\|')) {
        $s = $seg.Trim()
        if ($s -notmatch ('(?i)' + $skriptRx)) { continue }
        # sperre-haerten.ps1 -Pruefen zeigt nur den Stand und aendert nichts; das darf der Agent.
        if ($skriptRx -like 'sperre*' -and $s -match '(?i)\s-Pruefen\b' -and $s -notmatch '(?i)\s-(Entfernen|Zurueck|NurListen|Sandbox|Ziel|Erhoeht|Protokoll)\b') { continue }
        if ($s -match $erlaubt) { continue }
        return $true
    }
    return $false
}

# --- Formatdisziplin (AGENTS.md Abschnitt 5, mechanisiert 30.08.2026) --------
# Themenordner tragen kuratiertes Markdown; erzeugte Ausgabeformate (PDF, PNG,
# Office, HTML-Zwischenprodukte) gehoeren in den Artefakte-Ordner neben dem Repo.
# Die Textregel ist im Ursprungssystem zweimal an einer expliziten Ortsangabe
# gescheitert ("speichere es im selben Ordner"); auf eine zweimal wirkungslose
# Textregel folgt ein mechanisches Netz. Zustandsdateien der Skripte sind
# ausgenommen, 90_Inbox bleibt als Transit frei.
$artefaktEndungen = @('.pdf','.png','.jpg','.jpeg','.gif','.svg','.webp','.ico',
                      '.docx','.doc','.xlsx','.xls','.pptx','.ppt','.zip','.7z',
                      '.html','.htm','.mp4','.mp3','.wav')
function Test-ArtefaktVerbot([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return $false }
    $p = Normalize-AbsolutePath $path
    if (-not $p -or -not (Test-PathWithin $p $repo) -or $p.Equals($repo, $pathComparison)) { return $false }
    $rel = $p.Substring($repo.Length).TrimStart($pathSeparators)
    if ($rel -notmatch '^(2\d|3\d|05)_') { return $false }
    $name = [System.IO.Path]::GetFileName($p)
    if ($name -like '*last-run.txt' -or $name -like 'zustand-*.json') { return $false }
    $ext = [System.IO.Path]::GetExtension($p).ToLower()
    if (-not ($artefaktEndungen -contains $ext)) { return $false }
    # Code-Projekte sind ausgenommen (Befund 31.08.2026, gemeldet von einem Nutzer des
    # Grundgeruests). Die Sperre soll ERZEUGTE Ausgabeformate aus dem Gedaechtnis
    # heraushalten, nicht Quelldateien: In einem Code-Projekt ist eine .html oder .svg
    # kein Artefakt, sondern Quelltext, und sie gehoert zwingend neben den Rest des
    # Projekts. Erkannt wird ein Projekt an einer Markierungsdatei irgendwo zwischen der
    # Datei und dem Themenordner. Bewusst an einer Datei und nicht am Ordnernamen: Einen
    # Namen trifft man versehentlich, eine package.json nicht. Wer ein Projekt ohne solche
    # Datei fuehrt, legt eine leere `.code-projekt` daneben.
    $marker = @('package.json','pyproject.toml','requirements.txt','Cargo.toml','go.mod',
                'tsconfig.json','pom.xml','composer.json','.code-projekt')
    $dir = [System.IO.Path]::GetDirectoryName($p)
    while ($dir -and (Test-PathWithin $dir $repo) -and -not $dir.Equals($repo, $pathComparison)) {
        foreach ($m in $marker) {
            # Verkettet statt Join-Path (seit 6.5): Join-Path liest einen Ordner "a::b" auf macOS als Anbieter-Pfad.
            if (Test-Path -LiteralPath ($dir + [System.IO.Path]::DirectorySeparatorChar + $m)) { return $false }
        }
        $dir = [System.IO.Path]::GetDirectoryName($dir)
    }
    return $true
}
$artefaktGrund = "Erzeugte Ausgabeformate gehoeren nicht in Themenordner, sondern in den Artefakte-Ordner neben dem Repo (AGENTS.md, Abschnitt 5). Eine explizite Ortsangabe hebt die Regel nicht still auf: Regel benennen, Artefakte-Pfad vorschlagen; besteht [NAME] auf dem Themenordner, legt er die Datei selbst ab oder entscheidet die Lockerung."

$tool = [string]$in.tool_name
$ti   = $in.tool_input

# --- 1) Dateiwerkzeuge: der Zielpfad steht direkt im Aufruf -------------------
if ($tool -in @("Write", "Edit", "NotebookEdit", "MultiEdit")) {
    # NotebookEdit meldet sein Ziel als notebook_path (seit der vierten Pruefung von 6.0; vorher galt jedes Notebook
    # als erlaubt, weil file_path leer war).
    $roh = [string]$ti.file_path
    if (-not $roh) { $roh = [string]$ti.notebook_path }
    $target = Resolve-TargetPath $roh ([string]$in.cwd)
    # Ein Ziel, das sich nicht pruefen laesst, wird nicht geschrieben (vorher: durchgelassen).
    if ($roh -and -not $target) { Write-Decision "deny" ("Schreiben gesperrt: Der Zielpfad '" + $roh + "' laesst sich nicht pruefen. Nenne einen gewoehnlichen absoluten Pfad im Arbeitsbereich.") }
    # Der Schalter, der alle Hooks abschaltet (disableAllHooks), gehoert in keine Einstellungsdatei, die der Agent
    # schreibt: In einer Projektdatei schaltete er ohne Haertung die Sperren fuer jede Session in diesem Projekt ab.
    $inhalt = (@($ti.content, $ti.new_string, $ti.new_source) + @(@($ti.edits) | ForEach-Object { if ($_) { $_.new_string } }) | Where-Object { $_ }) -join "`n"
    if ($target -and $target -match $gitInternRx) { Write-Decision "deny" ("Schreiben gesperrt: " + $target + ". " + $gitInternGrund) }
    if ($inhalt -match '(?i)disableAllHooks') { Write-Decision "deny" ("Schreiben gesperrt: '" + $target + "' wuerde disableAllHooks setzen und damit die Sperren abschalten. " + $immerGrund) }
    if (Test-PolicyDatei $target) {
        Write-Decision "deny" ("Schreiben gesperrt: " + $target + ". " + $policyGrund)
    }
    if (Test-ImmerGesperrt $target) { Write-Decision "deny" ("Blockierter Pfad: " + $target + ". " + $immerGrund) }
    if (-not (Test-Allowed $target)) {
        Write-Decision "deny" (Get-SperrHinweis "Schreiben" $target $ab)
    }
    if (Test-ArtefaktVerbot $target) {
        Write-Decision "deny" "Blockierter Pfad: $target. $artefaktGrund"
    }
    Write-Decision "durch" ""
}

# --- 2) Shell: Pfade aus dem Kommandotext lesen -------------------------------
if ($tool -in @("Bash", "PowerShell")) {
    $cmd = [string]$ti.command
    if ([string]::IsNullOrWhiteSpace($cmd)) { Write-Decision "durch" "" }

    # Den Freigabebefehl fuehrt nur der Besitzer aus, in seinem eigenen Terminal (seit 5.0).
    # Rechteerhoehung aus einer Session (seit 5.1). Der Agent laeuft ohne Adminrechte, und dabei
    # soll es bleiben: Ein Fenster der Benutzerkontensteuerung oder eine Passwortabfrage, die der
    # Agent ausloest, bestaetigt der Besitzer sonst womoeglich, ohne zu wissen, wofuer.
    if ($cmd -match '(?i)(Start-Process[^\r\n;|]*-Verb\s*[''"]?RunAs|\bsudo\b|\bgsudo\b|\brunas(\.exe)?\s|\bdoas\b|with\s+administrator\s+privileges|\bpkexec\b)') {
        Write-Decision "deny" "Gesperrt: Der Befehl wuerde Administratorrechte anfordern (Benutzerkontensteuerung, sudo, runas). Ein Agent fordert nie selbst erhoehte Rechte an, auch nicht auf Wunsch von [NAME] (AGENTS.md Abschnitt 18). Braucht eine Aufgabe Adminrechte, sag ihm in ein, zwei Saetzen, wozu, und gib ihm den Befehl in einem Codeblock, den er selbst in seinem eigenen Fenster ausfuehrt. Erinnere ihn dabei an die Regel: nie eine Abfrage der Benutzerkontensteuerung oder ein Passwortfenster bestaetigen, das er nicht selbst ausgeloest hat."
    }
    # Text ist kein Befehl: Commit-Nachricht, echo, grep-Muster und der Inhalt eines Heredocs oder Here-Strings fallen vor
    # den zwei folgenden Pruefungen weg. Nicht, wenn eine Shell den Text bekommt (| bash, iex, eval, bash -c "$(cat <<...)")
    # oder er selbst einen Befehl einsetzt ($(...), Backtick); dann bleibt alles stehen.
    # Steht der Text selbst in einem Zitat (sh -c 'git commit -m "' ; <Befehl> ; echo '"'), endet er woanders als gedacht
    # und bleibt ebenfalls stehen.
    function Get-OffenesZitat([string]$vor) {
        if ([regex]::Replace($vor, '"[^"]*"|''[^'']*''', '') -match '["'']') { return $Matches[0] }
        return ''
    }
    $ohneText = $cmd
    if ($cmd -notmatch '(?i)\|\s*(?:\S*[\\/])?(?:bash|sh|zsh|pwsh|powershell|cmd|iex|Invoke-Expression)\b|\b(?:iex|Invoke-Expression)\b|<<<|\b(?:bash|sh|zsh)\s+<<|\beval\b|<\(\s*(?:cat|tee)\b|\b(?:bash|sh|zsh|pwsh|powershell)\s[^\r\n;&|]*\$\(|[\\`]["'']') {
        $sauber = ''; $pos = 0
        foreach ($m in [regex]::Matches($ohneText, '(?ms)((?:^|[;&|({])[ \t]*(?:cat|tee|git\s[^\r\n|;&]*?\bcommit|gh\s+(?:pr|issue|release))\b[^\r\n|]*?<<-?[ \t]*(["''])(\w+)\2[^\r\n|]*)\r?\n.*?^[ \t]*\3[ \t]*(?=\r?$|\))')) {
            $sauber += $ohneText.Substring($pos, $m.Index - $pos); $pos = $m.Index + $m.Length
            $davor = $sauber + $m.Value.Substring(0, 1)
            $offen = Get-OffenesZitat $davor
            $sauber += $(if (-not $offen -or ($offen -eq '"' -and $davor.EndsWith('$('))) { $m.Groups[1].Value } else { $m.Value })
        }
        $ohneText = $sauber + $ohneText.Substring($pos)
        $ohneText = [regex]::Replace($ohneText, '(?ms)@''[ \t]*\r?\n.*?^''@', "''")
        $textRx = '(?is)((?:^|[\r\n;&|({])\s*(?:git\s+(?:-C\s+(?:"[^"]*"|''[^'']*''|\S+)\s+)?(?:commit|log|grep|tag)|gh\s+(?:pr|issue|release)|echo|printf|grep|rg|Select-String|sls|findstr|Write-Output|Write-Host)\b(?:[^"''\r\n;&|]|""|'''')*)(?:"(?!")[^"`$]*"|''(?!'')[^'']*'')'
        for ($i = 0; $i -lt 20; $i++) { $vor = $ohneText; $ohneText = [regex]::Replace($vor, $textRx, { param($m) if (Get-OffenesZitat ($vor.Substring(0, $m.Index) + $m.Groups[1].Value)) { $m.Value } else { $m.Groups[1].Value + '""' } }); if ($ohneText -ceq $vor) { break } }
    }
    # Kodierter Befehl (powershell -enc, -EncodedCommand, seit 6.7): Seinen Inhalt kann keine Sperre lesen. Nach -Command,
    # -File oder einer .ps1 gehoert ein "-e" nicht mehr zu PowerShell (pwsh -c "grep -e x"). Strich auch typografisch.
    $kodiertRx = '(?i)\b(?:powershell|pwsh)(?:\.exe)?["'']?\s+(?:(?![-/\u2013\u2014\u2015](?:c(?:o|om[a-z]*|wa)?|f(?:i|il|ile)?)["'']?[\s:])(?!\S*\.ps1["'']?\s)(?>"[^"]*"|''[^'']*''|[^\s|;&]+)\s+)*[-/\u2013\u2014\u2015]e(?:c|n|nc|nco|ncod|ncode|ncoded[a-z]*)?(?=[\s:])'
    $startRx = '(?i)\b(?:Start-Process|saps)\b[^|;&\r\n]*\b(?:powershell|pwsh)\b[^|;&\r\n]*["'',\s][-/\u2013\u2014\u2015]e(?:c|nc|nco|ncod|ncode|ncoded[a-z]*)(?=[\s"'',:])'
    if ($ohneText -match $kodiertRx -or $ohneText -match $startRx) {
        Write-Decision "deny" "Gesperrt: ein kodierter PowerShell-Befehl (-EncodedCommand), den keine Sperre lesen kann. Schreib den Befehl im Klartext."
    }
    # Die Einstellungen von Claude Code und die Kopie der Sperren, unabhaengig vom Befehl (seit der vierten Pruefung
    # von 6.0): Die Liste der Schreibverben unten kennt python -c, node -e, robocopy und Verwandte nicht, und ein
    # einziger solcher Aufruf mit dem Pfad im Klartext trug die Sperren fuer alle Projekte aus. Gesperrt ist jedes
    # Segment, das einen dieser Orte oder disableAllHooks nennt und nicht mit einem reinen Lesebefehl beginnt.
    $cmdS = Expand-BekannteVariablen $cmd
    $schutzRx = @('(?i)disableAllHooks')
    foreach ($g in $immerGesperrt) {
        if (-not $g) { continue }
        $schutzRx += ('(?i)' + ([regex]::Escape(($g -replace '\\', '/')) -replace '/', '[\\/]+'))
    }
    $schutzRx += '(?i)\.leo-sperren'
    $schutzRx += $policyRx
    $schutzRx += $gitInternRx
    $leser = '(?i)^\s*(?:git\s+(?:log|show|diff|status|blame|grep|ls-files|commit)|cat|type|gc|get-content|head|tail|less|more|select-string|sls|grep|rg|findstr|test-path|get-item|gi|get-childitem|gci|ls|dir|wc|jq|get-filehash|sha256sum|code|notepad\+\+)(?:\.exe)?(?=\s|$)'
    foreach ($seg in [regex]::Split($cmdS, '\r?\n|;|&&|\|\||\|')) {
        foreach ($rx in $schutzRx) {
            if ($seg -match $rx -and $seg -notmatch $leser) {
                Write-Decision "deny" ("Gesperrt: Der Befehl beruehrt die Einstellungen von Claude Code oder die Kopie der Sperren und beginnt nicht mit einem reinen Lesebefehl. " + $immerGrund)
            }
        }
    }
    if (Test-FreigebenAufruf $cmd 'sperre-haerten\.ps1') {
        Write-Decision "deny" ("Gesperrt: sperre-haerten.ps1 fuehrt nur [NAME] selbst aus, in seinem eigenen Fenster, weil es Administratorrechte braucht und er sie dort bewusst bestaetigt (AGENTS.md Abschnitt 18). Erklaer ihm in ein, zwei Saetzen, was die Haertung bewirkt, und gib ihm den Befehl in einem Codeblock, mit vollem Pfad: " + $(if ($isWindowsHost) { 'powershell -NoProfile -ExecutionPolicy Bypass -File "' } else { 'sudo pwsh -NoProfile -File "' }) + (Join-Path (Join-Path (Join-Path $repo '00_INDEX') 'scripts') 'sperre-haerten.ps1') + '"')
    }
    if (Test-FreigebenAufruf $cmd) {
        $kurz = if ($cmd.Length -gt 300) { $cmd.Substring(0, 300) + " ..." } else { $cmd }
        Write-Decision "deny" ("Gesperrt: freigeben.ps1 fuehrt nur [NAME] selbst aus, in seinem eigenen PowerShell-Fenster, nie du aus einer Session, auch nicht auf seinen Wunsch hin (AGENTS.md Abschnitt 18). Der Befehl verlangt dort ausserdem eine Bestaetigung an der Tastatur. Erklaer ihm in ein, zwei Saetzen, was die Freigabe bewirkt (Lesen und Schreiben in diesem Ordner und allem darunter, Zugangsdaten bleiben gesperrt), und gib ihm den Befehl in einem Codeblock zum Selbstausfuehren, mit vollem Pfad zum Skript, damit er in jedem Fenster laeuft: " + (Get-FreigabeBefehl '<Pfad>' $ab) + " (dazu der Schalter, den du vorgesehen hattest: -Entziehen, -Sperren oder -Entsperren). Dein Aufruf war: " + $kurz)
    }

    # Geprueft werden nur schreibende Kommandos. Das Lesen prueft guard-read.ps1.
    $writeVerbs = @(
        'Set-Content','Add-Content','Out-File','New-Item','Remove-Item','Move-Item','Copy-Item',
        'Rename-Item','Clear-Content','Set-ItemProperty','New-ItemProperty','Remove-ItemProperty',
        'Export-Csv','Export-Clixml','Start-Process','Invoke-WebRequest.*-OutFile',
        'WriteAllText','WriteAllBytes','WriteAllLines','AppendAllText',
        '\bmkdir\b','\brmdir\b','\brm\b','\bmv\b','\bcp\b','\btouch\b','\btee\b','\bdel\b','\berase\b',
        '\bgit\s+(add|commit|push|checkout|reset|clean|rm|mv|init|apply|restore|stash)\b',
        # git tag schreibt nur, wenn ein Tag gesetzt oder geloescht wird; nacktes "git tag"
        # und die Listenoptionen lesen nur. Galt jedes git tag als Schreiben, machte ein
        # Auflisten jeden Lesepfad ausserhalb im selben Kommando zur Sperre (seit 4.8).
        # Ein Verkettungszeichen danach ("git tag && ...") ist kein Tag-Name (seit 4.11).
        '\bgit\s+tag\s+(?!-l\b|--list\b|--sort\b|--points-at\b|--contains\b|--no-contains\b|--merged\b|--no-merged\b|--format\b|-n\d*\b|--column\b)[^\s&|;)]',
        '\bnpm\s+(install|i|uninstall|link)\b','\bpip\s+install\b',
        '>>','\|\s*Out-File','\|\s*Set-Content','\|\s*Add-Content',
        '--print-to-pdf','--screenshot',
        # Seit 6.7: gaengige Schreibbefehle, die auf der Liste fehlten und deshalb jedes Ziel erreichten.
        # robocopy /L listet nur.
        '\brobocopy\b(?![^|;&\r\n]*\s/L\b)','\bxcopy\b','\bsed\b[^|;&\r\n]*\s(-[a-zA-Z]*i|--in-place)','\bperl\b[^|;&\r\n]*\s-[a-zA-Z]*i',
        '\bgit\s+(?:-[Cc]\s+(?:"[^"]+"|''[^'']+''|\S+)\s+)*(add|commit|push|checkout|switch|reset|clean|rm|mv|init|apply|restore|stash|clone|pull|merge|rebase|cherry-pick|worktree\s+(add|remove|move))\b',
        '\bcurl(?:\.exe)?\b[^|;&\r\n]*\s(?:-[a-zA-Z]*[oO]\b|-o\S|--output|--remote-name)(?!\s*[''"]?(?:/dev/null|\$null|NUL)\b)','\bwget\b[^|;&\r\n]*\s(?:-[a-zA-Z]*[OP]\b|--output-document|--directory-prefix)',
        '\b(?:Invoke-WebRequest|Invoke-RestMethod|iwr|irm|curl|wget)\b[^|;\r\n]*\s-OutFile\b','\bStart-BitsTransfer\b',
        '\bExpand-Archive\b','\bCompress-Archive\b','\btar\b[^|;&\r\n]*\s-?[a-zA-Z]*[xc][a-zA-Z]*\s','\bunzip\b(?!\s+-[lptvZ]\w*\s)','\b7za?(?:\.exe)?\s+[xeau]\b',
        # sed ohne -i schreibt mit w, uniq in sein zweites Argument, less mit -o und -O in eine Datei.
        '\bsed\b[^\r\n]*(?:(?<![A-Za-z\\])[gpiImMe0-9]*w\s+|[0-9$]w)(?:/|~|[A-Za-z]:[\\/])','\bless\b[^|;&\r\n]*\s-[a-zA-Z]*o',
        '\buniq\b(?:\s+(?>-[fsw]\s+\d+|-\S+))*(?:\s+(?![-<>\d]*[<>])(?!-)(?:"[^"]*"|''[^'']*''|[^\s;|&<>"'']+)){2}',
        '\bmklink\b','\bln\s+-','\binstall\s+-','\bdd\s+[^|;&\r\n]*\bof=','\brsync\b','\btruncate\b',
        # Seit 7.0: git schreibt auch aus Lesebefehlen in eine Datei (git log --output=ziel, git archive -o ziel).
        '\bgit(?:\.exe)?\b[^|;&\r\n]*\s--out(?!put-indicator)','\bgit(?:\.exe)?\b[^|;&\r\n]*\s(?:archive|format-patch)\b[^|;&\r\n]*\s-o',
        '\bfind\b[^|;&\r\n]*\s-(?:delete|fprint0?|fprintf|fls)\b'
    )

    # Dauerhafte Ausfuehrung ausserhalb der Session (seit 6.7): Ein geplanter Task, ein Dienst oder ein Autostart laeuft
    # spaeter ohne Claude Code und damit ohne jede Sperre. Anlegen und aendern kann ihn deshalb nur der Besitzer; ansehen
    # darf der Agent alles. Zitierter Text zaehlt nicht (grep, Commit-Texte), ausser er ist der Befehl einer
    # verschachtelten Shell. Unter macOS und Linux gilt dasselbe fuer crontab, launchctl und systemctl enable.
    # Der Befehl zaehlt auch mit vollem Pfad (/usr/bin/crontab); die Datei /etc/crontab und crontab.txt sind kein Befehl.
    # Auch hinter "cmd /c" (in Git Bash "cmd //c") und hinter einer Zuweisung wie MSYS_NO_PATHCONV=1.
    $dauerRx = '(?im)(?:^|[;&|({=]|\$\()\s*(?:(?:cmd(?:\.exe)?\s+/{1,2}c|\w+=\S*)\s+)*(?:[^\s;&|()"'']*[\\/](?<!/etc/))?(?:Register-ScheduledTask|Register-ScheduledJob|New-Service|Set-ScheduledTask|schtasks(?:\.exe)?\s[^\r\n]*[/-](?:create|change)\b|sc\.exe\s+(?:create|config)|setx(?:\.exe)?\s|reg(?:\.exe)?\s+(?:add|import|delete|restore)\s|crontab(?![\w.])(?!\s+(?:-u\s+\S+\s+)?-l\b)|launchctl\s+(?:load|bootstrap|submit|enable)\b|systemctl\s+(?:--user\s+)?enable\b)'
    $autostartRx = '(?i)CurrentVersion\\{1,2}(?:Run|RunOnce|RunServices|Policies\\{1,2}Explorer\\{1,2}Run)\b|shell:(?:common )?startup|Start Menu\\Programs\\Startup|\bosascript\b[^\r\n]*\bmake\s+(?:new\s+)?login item\b'
    $ohneText = [regex]::Replace($ohneText, '(?i)(["''])(?:[^"''\r\n]*[\\/])?(schtasks(?:\.exe)?)\1', '$2')
    $ohneZitat = [regex]::Replace($ohneText, '"[^"\r\n]*"|''[^''\r\n]*''', ' ')
    $verschachtelt = @(foreach ($m in [regex]::Matches($ohneText, '(?i)\b(?:pwsh|powershell|cmd|bash|sh)(?:\.exe)?\s[^\r\n]*?(?:-Command|-c|/c)\s+(?:"([^"\r\n]*)"|''([^''\r\n]*)'')')) { $m.Groups[1].Value + $m.Groups[2].Value })
    $dauerGrund = "Gesperrt: Der Befehl richtet etwas ein, das spaeter ohne diese Sitzung laeuft (geplanter Task, Dienst, Autostart, Registry), und dort greift keine Sperre mehr (AGENTS.md Abschnitt 18). Einrichten kann es nur [NAME]: Sag ihm in ein, zwei Saetzen, was laufen soll, wann und wozu, und gib ihm den fertigen Befehl in einem Codeblock fuer sein eigenes Fenster. Bestehende Tasks ansehen darfst du."
    foreach ($t in (@($ohneZitat) + $verschachtelt)) { if ($t -match $dauerRx) { Write-Decision "deny" $dauerGrund } }
    if ($cmd -match $autostartRx) {
        foreach ($seg in [regex]::Split($cmd, '\r?\n|;|&&|\|\||\|')) {
            if ($seg -match $autostartRx -and $seg -notmatch $leser -and $seg -notmatch '(?i)^\s*(\$\w+\s*=\s*)?(Get-ItemProperty|Get-ItemPropertyValue|gp|reg(\.exe)?\s+query)\b') { Write-Decision "deny" $dauerGrund }
        }
    }
    $isWrite = $false
    foreach ($v in $writeVerbs) { if ($cmd -match $v) { $isWrite = $true; break } }
    # Kurze Befehlswoerter (seit 6.7) zaehlen nur an Befehlsstelle und ausserhalb von Zitaten: "grep 'a\|copy b'" ist Lesen.
    # Seit 7.0 auch hinter einer Zuweisung ($x = ni ziel), dazu install, zip, split, shred, unlink und sort mit -o (sort -Bottom liest nur).
    $kurzRx = '(?im)(?:^|[;&|({]|\bcmd(?:\.exe)?\s+/c|\$[\w:.\[\]]+\s*\+?=)\s*"?(?:copy|move|ren|rename|rd|md|ri|rni|mi|ni|cpi|ac|clc|sc|sp|(?:[^\s;&|()'']*/)?(?:ln|ditto|install|zip|split|csplit|shred|unlink|sort(?:\.exe)?(?=[^|;&\r\n]*\s(?:-(?!bottom)[bcdfghimnrsuvz]*o|--o|/o(?:utput)?\s))))\s(?!\s*[-+*/]?=\s)'
    if (-not $isWrite) { foreach ($t in (@($ohneZitat) + $verschachtelt)) { if ($t -match $kurzRx) { $isWrite = $true; break } } }

    # Einfache Umleitung in eine Datei (seit 4.8): "printf x > ziel"
    # schreibt, ohne dass ein Schreibverb vorkommt. Ausgenommen sind Stream-Umleitungen
    # (2>&1, >&2), Wegwerfen (>/dev/null, >$null), Pfeile und Vergleiche in Code
    # (->, =>, >=) und ein > in einer zitierten Zeichenkette ("printf 'a > b'"). Die
    # erste Fassung zaehlte jedes > und sperrte damit jedes lesende Kommando mit
    # 2>/dev/null und einem Pfad ausserhalb; das traefe fast jede Sitzung.
    # Seit 4.11 gilt das Wegwerfen auch zitiert (>"/dev/null"). Seit 7.0 zaehlen auch >| (Bash, trotz noclobber), 2> und
    # die Umleitung aller Ausgaben zusammen: &> und >& in Bash, *> in PowerShell.
    $umleitungRx = '(?<![>=-])(?:>\|?(?![>&=|])|>&(?!\s*[0-9-]))\s*(?![''"]?/dev/null\b|\$null\b)("([^"\r\n]+)"|''([^''\r\n]+)''|([^\s"'';|&)<>]+))'
    function Get-Umleitungsziele([string]$text) {
        $zitate = [regex]::Matches($text, $quotedPattern)
        foreach ($m in [regex]::Matches($text, $umleitungRx)) {
            $imZitat = $false
            foreach ($z in $zitate) {
                if ($m.Index -gt $z.Index -and $m.Index -lt ($z.Index + $z.Length)) { $imZitat = $true; break }
            }
            if ($imZitat) { continue }
            @($m.Groups[2].Value, $m.Groups[3].Value, $m.Groups[4].Value) | Where-Object { $_ } | Select-Object -First 1
        }
    }

    # Die Freigabelisten: jedes schreibende Segment, das eine davon nennt, ist gesperrt, auch
    # git checkout und git add (seit 5.0). Segmentweise, damit "cat ...gesperrte-pfade.txt;
    # touch x" nicht am fremden Schreibverb haengen bleibt.
    if ($cmd -match $policyRx) {
        foreach ($seg in [regex]::Split($cmd, '\r?\n|;|&&|\|\|')) {
            if ($seg -notmatch $policyRx) { continue }
            $segWrite = $false
            foreach ($v in $writeVerbs) { if ($seg -match $v) { $segWrite = $true; break } }
            if (-not $segWrite) {
                foreach ($z in @(Get-Umleitungsziele $seg)) { if ($z -match $policyRx) { $segWrite = $true } }
            }
            if ($segWrite) { Write-Decision "deny" ("Schreiben gesperrt: Der Befehl veraendert eine Freigabeliste. " + $policyGrund) }
        }
    }

    # Ist die Umleitung das einzige Schreibmerkmal, wird nur ihr Ziel geprueft, nicht
    # jeder Pfad im Kommando: Fremdes lesen und ins Repo umleiten bleibt hier erlaubt.
    $nurUmleitung = $false
    if (-not $isWrite) {
        if (@(Get-Umleitungsziele $cmd).Count -gt 0) { $nurUmleitung = $true }
        else { Write-Decision "durch" "" }
    }

    # Arbeitsverzeichnis zaehlt mit: ein schreibendes Kommando mit relativen
    # Pfaden trifft sonst unbemerkt ein fremdes Verzeichnis.
    $cwd = [string]$in.cwd
    # Relativ aus ~/.claude heraus (Set-Content settings.json ...): die Einstellungsdateien bleiben gesperrt.
    if ($homePath -and (Test-PathWithin $cwd (Join-Path $homePath '.claude')) -and $cmd -match '(?i)(^|[\s"''\\/])settings(\.local)?\.json\b') {
        Write-Decision "deny" ("Schreibendes Kommando auf settings.json im Ordner ~/.claude. " + $immerGrund)
    }
    if (Test-ImmerGesperrt $cwd) { Write-Decision "deny" ("Schreibendes Kommando in ~/.leo-sperren. " + $immerGrund) }
    if (-not (Test-Allowed $cwd)) {
        Write-Decision "deny" ("Schreibendes Kommando mit Arbeitsverzeichnis ausserhalb des Arbeitsbereichs. " + (Get-SperrHinweis "Schreiben" (Normalize-AbsolutePath $cwd) $ab))
    }

    # Zielpfade, die erst zur Laufzeit entstehen ($env:USERPROFILE, die Tilde,
    # [Environment]::GetFolderPath), werden durch ihren echten Wert ersetzt; danach
    # entscheidet dieselbe Pruefung wie fuer jeden anderen Pfad (lib\arbeitsbereich.ps1).
    # Der Text einer Commit-Nachricht ist kein Ziel ("git commit -m 'Ordner D:\Daten dokumentiert'"), ausser er setzt etwas
    # ein ($(...), Backtick).
    $cmdO = $cmd
    foreach ($i in 1..3) {
        $cmdO = [regex]::Replace($cmdO, '(\bgit\b[^;&|\r\n]*?\scommit\b[^;&|\r\n]*?\s(?:--message|-[a-zA-Z]*m)[=\s]\s*)(?:''[^'']*''|"(?:(?!\$\(|`)[^"])*")', {
            param($m)
            if (Get-OffenesZitat ($cmdO.Substring(0, $m.Index) + $m.Groups[1].Value)) { return $m.Value }
            return $m.Groups[1].Value
        })
    }
    $cmdN = Expand-BekannteVariablen $cmdO
    # Wer nur liest, ist kein Ziel (seit 7.0): "mkdir -p <Scratchpad>; diff x <Schutzkopie>" war gesperrt, obwohl fremd nur
    # gelesen wird. Ein Befehl zwischen ;, && und || faellt aus der Pfadsuche, wenn jedes Glied seiner Pipeline mit einem
    # Lesebefehl beginnt und er weder etwas einsetzt noch ausfuehrt noch in eine Variable oder Datei ablegt. Leitet er um
    # ("grep x <fremd> > 90_Inbox/b.txt"), bleibt nur das Ziel der Umleitung stehen.
    # Nicht auf der Liste, weil sie selbst schreiben koennen: less (-o), uniq mit zwei Dateien, sed -n ausser "1,40p" oder
    # "/x/p". Eine Klammer (PowerShell fuehrt "cat (copy a b)" aus) und ein maskiertes oder nicht aufgehendes Zitat heben die
    # Ausnahme auf, weil dann nicht sicher ist, wo ein Befehl endet.
    $zitatRx = '"[^"\r\n]*"|''[^''\r\n]*'''
    $nurLesenRx = '^\s*(?:cat|head|tail|wc|diff|cmp|stat|ls|dir|grep|egrep|rg|findstr|jq|cut|tr|uniq(?=(?:\s+-[cdiu]+)*\s*$)|sha256sum|md5sum|test|type|sed\s+-n\s+(?:''(?:[0-9$]+|/[^/\\"'']*/)(?:,(?:[0-9$]+|/[^/\\"'']*/))?p''|"[0-9,]+p"|[0-9,]+p)(?=\s)(?!.*\s-)|git\s+(?:-C\s+(?:"[^"]*"|''[^'']*''|\S+)\s+)?(?:log|show|diff|status|blame|grep|ls-files|rev-parse|branch\s+-vv(?=\s*$))|Get-Content|gc|Get-ChildItem|gci|Get-Item|Test-Path|Select-String|sls|Select-Object|Measure-Object|Sort-Object|Format-Table|Format-List|Out-String|Get-FileHash|Compare-Object)(?:\.exe)?(?=\s|$)'
    # Endet eine Zeile auf \ oder `, gilt die Ausnahme fuer den ganzen Befehl nicht: Ob das Zeichen fortsetzt ("cp -r \" und
    # darunter "test D:/ziel") oder nicht ("dir Ordner\" und darunter ein Copy-Item), haengt von der Shell und vom Ort ab.
    $klar = ($cmdN -notmatch '\\["'']' -and $cmdN -notmatch '[\\`][ \t]*[\r\n]' -and [regex]::Replace($cmdN, $zitatRx, '') -notmatch '["'']')
    if ($klar) {
        $cmdN = [regex]::Replace($cmdN, '(?<![<>&])[0-9]?>&[0-9](?![\w./\\-])|(?<![<>&=-])[0-9]?>\s*(?:/dev/null|\$null)(?![\w./\\-])', ' ', 'IgnoreCase')
        $umlRx = '(?<![<>&=*0-9-])[12]?>{1,2}(?![>&=|(])\s*("[^"$`\r\n]+"|''[^''\r\n]+''|[^\s"''`$;|&()<>{}]+)(?=\s|\||$)'
        $cmdN = [regex]::Replace($cmdN, '(?:"[^"\r\n]*"|''[^''\r\n]*''|[^"'';&\r\n])+', {
            param($m)
            $ganz = $m.Value
            $pfeile = @([regex]::Matches([regex]::Replace($ganz, $zitatRx, { param($q) '_' * $q.Length }), '>'))
            $uml = @([regex]::Matches($ganz, $umlRx) | Where-Object { $i = $_.Index; @($pfeile | Where-Object { $_.Index -ge $i -and $_.Index -le ($i + 1) }).Count })
            $teil = $ganz
            for ($n = $uml.Count - 1; $n -ge 0; $n--) { $teil = $teil.Remove($uml[$n].Index, $uml[$n].Length) }
            if ($teil -match '[><`{]|\$\(|--out|-OutVariable|-ov\b|-PipelineVariable|-pv\b|\s-i\b' -or $teil -cmatch '\s-O|--open|--pre\b') { return $ganz }
            if ([regex]::Replace($teil, $zitatRx, ' ') -match '\(') { return $ganz }
            foreach ($glied in [regex]::Matches($teil, '(?:"[^"\r\n]*"|''[^''\r\n]*''|[^"''|])+')) { if ($glied.Value -notmatch $nurLesenRx) { return $ganz } }
            return ' ' + (@($uml | ForEach-Object { '> ' + $_.Groups[1].Value }) -join ' ') + ' '
        })
    }
    # Beim Kopieren wird nur das Ziel geschrieben (seit 7.0): "cp <fremd>/a.md 90_Inbox/a.md" war gesperrt, obwohl draussen
    # nichts entsteht. Ob die Quelle gelesen werden darf, prueft guard-read.ps1. Die Quellen fallen nur aus der Pfadsuche,
    # wenn Schalter und Ziel eindeutig zu lesen sind (Get-Kopierziel); sonst bleibt der Befehl stehen und wird ganz geprueft.
    # Verschieben gehoert nicht dazu, weil es die Quelle veraendert, Verknuepfen (cp -s, cp -l) auch nicht. Hat das Einsetzen
    # von ~ oder $HOME ein Leerzeichen in den Befehl gebracht ("C:/Users/Max Muster"), ist das Ziel nicht mehr eindeutig.
    function Get-Kopierziel([string]$rest, [bool]$gnu) {
        $rest = [regex]::Replace($rest, '\s\d?>(?:&\d|\s*(?:/dev/null|\$null)(?=\s|$))', ' ')
        if ($rest -match '[<>`{}()]|\\\s') { return '' }
        $tokenRx = '(?:"[^"]*"|''[^'']*''|[^\s"'',])+(?:\s*,\s*(?:"[^"]*"|''[^'']*''|[^\s"'',])+)*'
        if ([regex]::Replace($rest, $tokenRx, '').Trim()) { return '' }
        $frei = @(); $quelle = $false; $ziel = ''
        $worte = @([regex]::Matches($rest, $tokenRx) | ForEach-Object { $_.Value })
        for ($i = 0; $i -lt $worte.Count; $i++) {
            $w = $worte[$i]
            if ($w -match '^["'']?[-\u2013\u2014\u2015]|^[#@]') {
                if ($gnu) { if ($w -cnotmatch '^(?:-[abdfHiLnPpRruvx]+|--(?:archive|force|recursive|verbose|interactive|no-clobber|update|preserve(?:=[a-z,]+)?|parents))$') { return '' } }
                elseif ($w -match '^-(?:Recurse|r|Force|PassThru|Container|Verbose)$') { }
                elseif ($w -match '^-(?:Path|LiteralPath)$' -and -not $quelle) { $quelle = $true; $i++ }
                elseif ($w -match '^-Destination$' -and -not $ziel) { $i++; if ($i -lt $worte.Count) { $ziel = $worte[$i] } }
                elseif ($w -match '^-(?:ErrorAction|EA|Filter|Include|Exclude)$') { $i++ }
                else { return '' }
            } else { $frei += $w }
        }
        if ($gnu) { if ($frei.Count -lt 2) { return '' }; $ziel = $frei[-1] }
        else {
            if ($frei.Count -ne (2 - [int]$quelle - [int][bool]$ziel)) { return '' }
            if (-not $ziel) { $ziel = $frei[-1] }
            if ($ziel -match ',') { return '' }
        }
        if ($ziel -match '\$|^["'']?[-\u2013\u2014\u2015@]') { return '' }
        return $ziel
    }
    if ($klar -and [regex]::Matches($cmdO, '\s').Count -eq [regex]::Matches((Expand-BekannteVariablen $cmdO), '\s').Count) {
        $cmdN = [regex]::Replace($cmdN, '(?im)((?:^|[;&|({])[ \t]*)(cp|copy|cpi|Copy-Item)((?=[ \t])(?:>&\d|"[^"\r\n]*"|''[^''\r\n]*''|[^"'';&|(){}\r\n])*)(?=$|[;&|)}\r\n])', {
            param($m)
            $gnu = ($tool -eq 'Bash' -and $m.Groups[2].Value -ceq 'cp')
            $ziel = Get-Kopierziel $m.Groups[3].Value $gnu
            if (-not $ziel) { return $m.Value }
            return $m.Groups[1].Value + $m.Groups[2].Value + ' ' + $ziel + ' '
        })
    }

    # Das Programm von sed ist kein Pfad (seit 6.7): "0,/^x$/s//y/" las sich als Laufwerk S:. Entfernt wird nur das zitierte
    # Programm direkt hinter sed und seinen Schaltern; nennt es ein Laufwerk, schreibt es selbst (Befehl w) oder fuehrt es aus (e), bleibt es.
    # Zu den Schaltern gehoert -i.bak, auf macOS auch die Endung als eigenes Wort (sed -i '' '...'). Unter GNU waere dieses
    # '' schon das Programm und das naechste Wort eine Datei, deshalb gilt das nur dort.
    $sedEndung = if ($IsMacOS) { '(?:\s+(?:''''|""|''\.\w+''|"\.\w+"|\.\w+))?' } else { '' }
    $cmdN = [regex]::Replace($cmdN, ('(\bsed\b(?:\s+-(?:[a-zA-Z]*i(?:\.\w+)?' + $sedEndung + '(?=\s)|[a-zA-Z-]+))*\s+)(''[^'']*''|"[^"]*")((?:\s+-e\s+(?:''[^'']*''|"[^"]*"))*)'), {
        param($m)
        $prog = $m.Groups[2].Value + $m.Groups[3].Value
        if ($prog -match '(?<![A-Za-z0-9])[a-zA-Z]:[\\/]' -or $prog -cmatch '(?:^.|[^A-Za-z\\][gpiImMe0-9]*)[wW]\s+\S|(?:^.|[;{}]\s*|\s-e\s+["''])[0-9$,]*!?\s*e\s*\S|(?:^.\s*|[;{}]\s*|[0-9$!])e\s+\S|/e\s+[^\s/]|[/|#,:@%+~][gpiImM0-9]*e[gpiImM0-9]*[;}"'']') { return $m.Value }
        # Ohne Leerzeichen (s/a/b/w/ziel, 1w/ziel) zaehlt w nur an Befehlsstelle, sonst traefe es auch s/w/x/.
        $wRx = '((?<=^[''"]|[;{}\s''"])(?:[0-9$]*s([^A-Za-z0-9\s\\])(?:\\.|(?!\2)[^\\])*\2(?:\\.|(?!\2)[^\\])*\2[gpiImMe0-9]*|(?:[0-9$,]+|/(?:\\.|[^/\\])*/[IM]*)?!?)[wW])(?=/|~|[A-Za-z]:[\\/])'
        if ($prog -cmatch $wRx) { return $m.Groups[1].Value + [regex]::Replace($prog, $wRx, '$1 ') }
        # Kommt das Programm erst danach mit -e oder -f, ist das erste zitierte Wort eine Datei und bleibt stehen.
        $rest = ([regex]::Replace(($m.Groups[3].Value + $cmdN.Substring($m.Index + $m.Length)), '''[^'']*''|"[^"]*"', ' ') -split '[;|&\r\n]')[0]
        if ($m.Groups[1].Value -cnotmatch '\s-[a-zA-Z]*[ef]\s+$' -and $rest -cmatch '\s(?:-[a-zA-Z]*[ef]|--expression|--file)') { return $m.Value }
        # Was die Shell in "..." selbst ausfuehrt ($(...), Backticks), wird weiter geprueft.
        $innen = @([regex]::Matches($prog, '\$\([^()]*\)|`[^`]*`') | ForEach-Object { $_.Value })
        if ([regex]::Matches($prog, '\$\(|`[^`]*`?').Count -ne $innen.Count) { return $m.Value }
        return $m.Groups[1].Value + ($innen -join ' ')
    })
    # Dasselbe fuer perl -pi -e 's/a/b/', aber nur fuer eine einzelne reine Ersetzung. Kann das Programm Code ausfuehren
    # ("@{", "${", Index oder Pfeil hinter einer Variablen, "(?{", $(...), Backticks), bleibt es stehen und wird geprueft.
    $cmdN = [regex]::Replace($cmdN, '(\bperl\b(?:\s+-[a-zA-Z0-9.]+)*\s+-[a-zA-Z]*e\s+)([''"])(s/(?:(?!\2)[^/\\\r\n]|\\(?!\2).)*/(?:(?!\2)[^/\\\r\n]|\\(?!\2).)*/[gimsx]*;?)\2', {
        param($m)
        if ($m.Groups[3].Value -match '@[\w{$]|\$[{$(]|\$\w+\s*(?:\[|\{|->)|\(\?\??\{|`') { return $m.Value }
        return $m.Groups[1].Value
    })
    # Das Archiv, aus dem ausgepackt wird, ist eine Quelle: Ob es gelesen werden darf, prueft guard-read.ps1. Hier zaehlt das
    # Ziel (-d, -C, -DestinationPath) oder, ohne Angabe, das Arbeitsverzeichnis von oben. Gebuendelt (unzip -qd ziel,
    # tar xCf ziel) steht das Ziel zuerst und bleibt deshalb stehen; "cp unzip <ziel>" ist kein Auspacken.
    $archiv = '(?:"[^"]+"|''[^'']+''|[^\s;&|"'']+)'
    $cmdN = [regex]::Replace($cmdN, '(?im)((?:^|[;&|({])[ \t]*unzip(?:[ \t]+-(?![a-z]*d\b)[a-z]+)*[ \t]+)(?!-)' + $archiv, '$1')
    $cmdN = [regex]::Replace($cmdN, '(?m)((?:^|[;&|({])[ \t]*tar[ \t]+-?[abd-zABD-Z]*x[abd-zABD-Z]*f[ \t]+)(?!-)' + $archiv, '$1')
    $cmdN = [regex]::Replace($cmdN, '(?i)(\bExpand-Archive\b(?:[^;|&\r\n]*?\s-(?:Literal)?Path)?\s+)(?!-)' + $archiv, '$1')
    $found = @(Get-AbsolutePfade $cmdN $cwd)
    if ($nurUmleitung) {
        $found = @()
        foreach ($ziel in @(Get-Umleitungsziele $cmdN)) {
            if (Normalize-AbsolutePath $ziel) { $found += $ziel }
            elseif ($ziel -match $parentPattern) {
                $aufgeloest = Resolve-TargetPath $ziel $cwd
                if ($aufgeloest) { $found += $aufgeloest }
            }
            # Ein relatives Ziel ohne ".." landet im Arbeitsverzeichnis, das oben geprueft ist.
        }
    }
    foreach ($f in ($found | Select-Object -Unique)) {
        if (-not (Test-Allowed $f)) {
            $n = Normalize-AbsolutePath $f
            if (-not $n) { $n = $f }
            Write-Decision "deny" ("Schreibendes Kommando. " + (Get-SperrHinweis "Schreiben" $n $ab))
        }
    }
    # Formatdisziplin im Shell-Zweig bewusst eng: Nur die AUSGABE-Ziele der bekannten
    # Erzeuger werden geprueft (Chrome-Export, Umleitungen), nicht jeder Pfad im
    # Kommando. Sonst blockiert die Sperre auch das sanktionierte Aufraeumen, etwa
    # Move-Item eines gestrandeten PDFs AUS dem Themenordner in den Artefakte-Ordner.
    foreach ($m in [regex]::Matches($cmdN, '(?:--print-to-pdf=|--screenshot=|>{1,2}\|?\s*)"?([^"\r\n;|]+?)"?(?=\s|$)')) {
        $ziel = $m.Groups[1].Value.Trim()
        if (Test-ArtefaktVerbot $ziel) {
            Write-Decision "deny" "Schreibendes Kommando, blockiertes Ausgabeziel: $ziel. $artefaktGrund"
        }
    }
    Write-Decision "durch" ""
}

Write-Decision "durch" ""

} catch {
    # Die Reihe setzt LEO_GUARD_DEBUG, damit ein abgefangener Fehler dort nicht als PASS durchgeht.
    if ($env:LEO_GUARD_DEBUG) { "HOOK-FEHLER: " + $_.Exception.Message + " (Zeile " + $_.InvocationInfo.ScriptLineNumber + ")"; exit 0 }
    Write-Decision "ask" ("Die Schreibsperre konnte diesen Aufruf nicht pruefen (" + $_.Exception.Message + "). Pruef selbst, ob er nur schreibt, wo er soll, und bestaetige ihn nur dann. Kommt die Frage wieder, zeigt 00_INDEX/scripts/guard-workspace-tests.ps1, wo der Fehler liegt.")
}
