# guard-pflichtlektuere.ps1
# Zweck: Haelt eine Handlung an, bis die Datei, die laut Regel vorher gelesen sein muss, in dieser Session GANZ gelesen
# wurde (seit 7.0): das Regelmodul aus 10_System\Regeln vor der Handlung, die es regelt, und die lokale AGENTS.md vor
# dem ersten Schreiben in ihren Ordner. Seit 7.0 traegt die Root-AGENTS.md nur noch, was in jeder Antwort wirkt; ohne
# diese Sperre hinge das Uebrige daran, dass das Modell von selbst nachliest.
# Regeln: pflichtlektuere.json neben diesem Skript. Laeuft ueber den Verteiler leo-hook.ps1, im Repo und aus der Kopie
# der Sperren (persoenliche oder verwaltete Einstellungen), und nur im Repo dieses Systems, nie in fremden Projekten.
#
# Das ist eine Sorgfaltspflicht, keine Sicherheitsgrenze: Im Zweifel laeuft die Arbeit weiter.
#   - Eigener Fehler: nur ein Mailversand bleibt gesperrt, alles andere laeuft weiter; der Fehler steht im Protokoll.
#   - Kein lesbarer Verlauf (Session ohne Transkript, anderes Werkzeug mit eigenem Format): keine Sperre.
#   - Notausgang: Hat dieselbe Regel in vier Zuegen gesperrt, ohne dass ein Lesen ankam, geht es im fuenften durch, und
#     "notausgang" steht im Protokoll; der Health-Check meldet das. Sonst koennte ein Lesen, das diese Sperre nicht
#     erkennt, die Arbeit ganz anhalten. Ein erkanntes Lesen setzt den Zaehler zurueck.
#   - Fehlt eine Pflichtdatei im Repo (Update nicht fertig, Datei umbenannt), gilt ihre Regel als nicht vorhanden.
#
# MODUS (pflichtlektuere.json): scharf = sperrt mit Grund und Weg im Sperrtext; test = protokolliert nur; aus = nichts.
#   Die Umgebungsvariable LEO_PFLICHT_MODUS=scharf hebt test auf scharf an (Testreihe); lockern kann sie nie.
# Ausgabe nur "deny" (am Ende einer Antwort "block") oder nichts, nie "allow".
#
# Was als gelesen zaehlt (Lesestatus voll, teilweise oder nein):
#   - Read-Aufruf: deckt Zeilen offset bis offset+limit-1 ab (ohne Angabe 1 bis 2000). Ein Aufruf ohne offset und limit
#     auf eine Datei ueber 100 KB zaehlt nicht (das Lesewerkzeug lehnt ihn ab). Voll erst, wenn alle Zeilen gelesen sind.
#     Kuerzt das Lesewerkzeug an seiner Token-Grenze (truncatedByTokenCap), zaehlen nur die gezeigten Zeilen, sobald das
#     Ergebnis im Verlauf steht (seit 7.1).
#   - Shell-Befehl: nur echte Lesebefehle. cat, type, Get-Content ohne Begrenzung und ohne Pipe dahinter = voll; head,
#     tail, sed -n, awk, less, more, Get-Content mit -TotalCount/-Head/-Tail oder ein Lesebefehl mit Pipe = teilweise;
#     alles andere (git, grep, wc, diff, sed -i, Zuweisung, Umleitung in eine Datei) = kein Lesen. Geben die Dateien
#     eines Befehls zusammen mehr aus, als das Werkzeug zeigt (rund 30000 Zeichen), zaehlt keine davon als ganz gelesen.
#   - Was CLAUDE.md mit @ importiert, steht in jeder Session im Kontext und gilt immer als gelesen.
#   - Nach einer Verdichtung des Verlaufs (compact_boundary) gilt neben dem Importierten nur weiter, was Claude Code im
#     Wortlaut behaelt: Die Nachricht mit dem Aufruf und die mit dem Ergebnis stehen beide in
#     compactMetadata.preservedMessages.uuids (seit 7.1). Fehlt die Liste oder ist sie nicht lesbar, gilt nichts davon.
#   - Lesungen in Subagenten zaehlen fuer die Hauptsession nicht. Handlungen eines Subagenten (Eingabe mit agent_id)
#     werden protokolliert, aber nicht gesperrt: Sein Gelesenes steht nicht im Haupttranskript.
#
# Regelarten in pflichtlektuere.json:
#   ordner     lokale AGENTS.md vor dem ersten Schreiben in ihren Ordner
#   ziele      Muster auf den geschriebenen Pfad (relativ zum Repo oder absolut), auf Wunsch nur neue Dateien
#   befehle    Muster auf den Shell-Befehl; mit abschnitt=true je Teilbefehl, damit Text in Anfuehrungszeichen nicht zaehlt
#   loeschen   eine Datei im Repo ueber die Shell loeschen (rm, Remove-Item, find -delete, auch in Bloecken und Schleifen)
#   werkzeuge  Muster auf den Werkzeugnamen und wahlweise auf den gelesenen Pfad (Read, Grep, Glob, mcp__)
#   antwort    Muster auf die Schlussantwort (Stop): haelt sie einmal an, wenn die Pflichtdatei fehlt
#   In jedem Muster stehen {REPO} fuer den Pfad des Repos und {REPONAME} fuer seinen Ordnernamen.
#
# Aufrufe:
#   als Sperre (PreToolUse und Stop, JSON auf stdin, ueber leo-hook.ps1)
#   ein Transkript nachspielen (Tests)            ... -Nachspielen <transkript.jsonl>
#   einen Shell-Befehl klassifizieren (Sollreihe) ... -Klassifiziere <befehl> [-Werkzeug Bash|PowerShell]
#   alle Transkripte der letzten Tage auswerten   ... -Auswertung [-Tage 28] [-Transkripte <ordner>]
#   Protokoll auswerten                           ... -Protokoll [-Tage 7]
# Zustand je Session und Protokoll: <Temp-Ordner>/leo-pflichtlektuere (Schalter -StandDir fuer Tests).
# PFLICHT nach jeder Aenderung: guard-pflichtlektuere-tests.ps1 unter pwsh und mit -Exe powershell.
# ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7 (Windows, macOS, Linux).
param(
    [string]$Nachspielen = '',
    [string]$Klassifiziere = '',
    [string]$Werkzeug = 'Bash',
    [switch]$Auswertung,
    [switch]$Protokoll,
    [int]$Tage = 0,
    [string]$Transkripte = '',
    [string]$Konfig = '',
    [string]$StandDir = '',
    [string]$Repo = ''
)

$ErrorActionPreference = 'Stop'
if (-not $Repo) { $Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$Repo = [IO.Path]::GetFullPath($Repo).TrimEnd('\', '/')
if (-not $Konfig) { $Konfig = Join-Path $PSScriptRoot 'pflichtlektuere.json' }
if (-not $StandDir) { $StandDir = Join-Path ([IO.Path]::GetTempPath()) 'leo-pflichtlektuere' }
$maxNeu = 64MB      # mehr neue Transkriptzeilen liest die Sperre nicht; Session gilt dann als unvollstaendig
$maxGanz = 100KB    # Read ohne offset und limit auf groessere Dateien lehnt das Lesewerkzeug ab
$volleVerben = @('cat', 'type', 'get-content', 'gc')
$teilVerben = @('head', 'tail', 'sed', 'awk', 'less', 'more')
$maxAusgabe = 29000 # laengere Ausgaben eines Shell-Befehls zeigt Claude Code nur als kurze Vorschau
$maxSperren = 4     # in so vielen Zuegen sperrt dieselbe Regel ohne erkanntes Lesen, danach greift der Notausgang
$maxJeZug = 12      # gleichzeitige Aufrufe eines Zugs zaehlen als eine Sperre, hoechstens so viele
$maxOffen = 200     # so viele Lesungen merkt sich der Zustand einzeln; aeltere gelten nach einer Verdichtung nicht weiter
$istWindows = [IO.Path]::DirectorySeparatorChar -eq [char]92
$heim = [Environment]::GetFolderPath('UserProfile')
$rxAbs = '^(?:[a-z]:)?/'

# PowerShell 7 macht aus einem ISO-Zeitstempel in JSON ein DateTime, 5.1 laesst ihn als Text; beides als UTC
function Get-Zeit($z) {
    if ($z -is [datetime]) { return $z.ToUniversalTime() }
    return ([datetime]::Parse([string]$z, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime()
}

function Get-Wert($a, $b) { if ($null -ne $a -and [string]$a -ne '') { return $a } return $b }

# Platzhalter in den Mustern: Pfad und Ordnername des Repos, klein geschrieben; ein Leerzeichen darf maskiert sein
function Expand-Muster($m) {
    if (-not $m) { return $m }
    $voll = $Repo.Replace('\', '/').ToLowerInvariant()
    $pfadRx = [regex]::Escape($voll).Replace('\ ', '(?:\\)? ')
    $nameRx = [regex]::Escape(($voll -split '/')[-1]).Replace('\ ', '(?:\\)? ')
    return ([string]$m).Replace('{REPONAME}', $nameRx).Replace('{REPO}', $pfadRx)
}

# Was CLAUDE.md mit @ importiert (Leerzeichen dort mit Backslash maskiert), relativ und klein geschrieben
function Get-Importe {
    $d = Join-Path $Repo 'CLAUDE.md'
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    return @([IO.File]::ReadAllLines($d) | Where-Object { $_ -match '^@\S' } | ForEach-Object { $_.Substring(1).Trim().Replace('\ ', ' ').Replace('\', '/').ToLowerInvariant() })
}

function Get-Konfig {
    $c = Get-Content -LiteralPath $Konfig -Raw -Encoding UTF8 | ConvertFrom-Json
    $pflicht = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($b in @(@($c.befehle) + @($c.loeschen) + @($c.ziele) + @($c.werkzeuge) + @($c.antwort) | Where-Object { $_ })) {
        foreach ($p in @(@($b.pflicht) + @($b.statt) | Where-Object { $_ })) { [void]$pflicht.Add(($p -replace '\\', '/').ToLowerInvariant()) }
        foreach ($f in @('muster', 'ausser', 'pfad')) { if ($b.PSObject.Properties[$f]) { $b.$f = Expand-Muster $b.$f } }
    }
    return @{ cfg = $c; pflicht = $pflicht; importe = @(Get-Importe); praefix = ($Repo.Replace('\', '/').ToLowerInvariant() + '/') }
}

# Pfad auf der Platte zu einem klein geschriebenen Repo-Pfad, $null, wenn es ihn nicht gibt. Auf einem Dateisystem, das
# Gross- und Kleinschreibung unterscheidet (Linux), wird Ebene fuer Ebene gesucht.
function Get-Echt([string]$rel) {
    $d = Join-Path $Repo $rel
    if (Test-Path -LiteralPath $d) { return $d }
    if ($istWindows) { return $null }
    $echt = $Repo
    foreach ($s in ($rel -split '/')) {
        $e = @(Get-ChildItem -LiteralPath $echt -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $s } | Select-Object -First 1)
        if (-not $e.Count) { return $null }
        $echt = $e[0].FullName
    }
    return $echt
}

# Absoluter Pfad oder $null. Versteht C:\.., C:/.., unter Windows auch /c/.., sonst /pfad, dazu ~/.. und relative Pfade zu $basis.
function Resolve-Pfad([string]$pfad, [string]$basis) {
    if (-not $pfad) { return $null }
    $p = $pfad.Trim().Trim('"', "'").Replace('\', '/')
    if (-not $p -or $p.StartsWith('-') -or $p.StartsWith('$') -or $p -match '[*?<>|]') { return $null }
    if ($p -match '^(?:env|hk[a-z]{2}|function|variable|alias|cert|wsman|registry:):') { return $null }   # PowerShell-Laufwerk, keine Datei
    if ($p -match '^~(?:/(.*))?$') { $p = $heim.Replace('\', '/').TrimEnd('/') + '/' + $Matches[1] }
    if ($istWindows) {
        if ($p -match '^/([A-Za-z])/(.*)$') { $p = $Matches[1] + ':/' + $Matches[2] }
        elseif ($p -match '^/([A-Za-z])$') { $p = $Matches[1] + ':/' }
    }
    try {
        if ($p -match '^[A-Za-z]:/') { return [IO.Path]::GetFullPath($p) }
        if ($p.StartsWith('/')) { if ($istWindows) { return $null }; return [IO.Path]::GetFullPath($p) }
        if ($p.StartsWith('~')) { return $null }
        if (-not $basis) { return $null }
        return [IO.Path]::GetFullPath((Join-Path $basis $p))
    } catch { return $null }
}

# Relativer Repo-Pfad, klein geschrieben, oder $null ausserhalb
function Get-Rel([string]$pfad, $k, [string]$basis = $Repo) {
    $n = Get-Norm $pfad $k $basis
    if ($n -and $n -notmatch $rxAbs) { return $n }
    return $null
}

# Wie Get-Rel, aber ausserhalb des Repos der absolute Pfad. Ein Arbeitsbaum unter .claude/worktrees gilt als das Repo.
function Get-Norm([string]$pfad, $k, [string]$basis = $Repo) {
    $voll = Resolve-Pfad $pfad $basis
    if (-not $voll) { return $null }
    $p = $voll.Replace('\', '/').ToLowerInvariant()
    if ($p -eq $k.praefix) { return $p.TrimEnd('/') }   # Repo-Wurzel mit Schraegstrich am Ende
    if ($p.StartsWith($k.praefix)) { return ($p.Substring($k.praefix.Length) -replace '^\.claude/worktrees/[^/]+/', '') }
    return $p
}

function Test-Relevant([string]$rel, $k) { return ($rel -and ($rel.EndsWith('/agents.md') -or $k.pflicht.Contains($rel))) }

# Zerlegt einen Shell-Befehl in Abschnitte an && || ; | und Zeilenumbruch, ausserhalb von Anfuehrungszeichen.
function Split-Abschnitte([string]$cmd) {
    $teile = New-Object System.Collections.Generic.List[object]
    $sb = New-Object System.Text.StringBuilder
    $q = [char]0
    for ($i = 0; $i -lt $cmd.Length; $i++) {
        $ch = $cmd[$i]
        if ($q -ne [char]0) { [void]$sb.Append($ch); if ($ch -eq $q) { $q = [char]0 }; continue }
        if ($ch -eq '"' -or $ch -eq "'") { $q = $ch; [void]$sb.Append($ch); continue }
        $zwei = if ($i + 1 -lt $cmd.Length) { $cmd.Substring($i, 2) } else { '' }
        $sep = $null
        if ($zwei -eq '&&' -or $zwei -eq '||') { $sep = $zwei; $i++ }
        elseif ($ch -eq ';' -or $ch -eq "`n") { $sep = [string]$ch }
        elseif ($ch -eq '|') { $sep = '|' }
        if ($sep) { $teile.Add(@{ text = $sb.ToString(); nach = $sep }); [void]$sb.Clear(); continue }
        [void]$sb.Append($ch)
    }
    $teile.Add(@{ text = $sb.ToString(); nach = '' })
    return , $teile
}

function Get-Token([string]$text) {
    $erg = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($text, '"([^"]*)"|''([^'']*)''|(\S+)')) {
        if ($m.Groups[1].Success) { $erg.Add($m.Groups[1].Value) }
        elseif ($m.Groups[2].Success) { $erg.Add($m.Groups[2].Value) }
        else { $erg.Add($m.Groups[3].Value) }
    }
    return , $erg
}

# Klassifiziert einen Shell-Befehl: Liste von @{ rel; art = 'voll' | 'teilweise' } fuer relevante Dateien.
# Abschnitte ohne eines dieser Woerter werden uebersprungen: Bei 100 KB Text braucht das Zerlegen sonst 25 Sekunden.
$rxLeseWort = [regex]('(?i)(?<![\w-])(?:cd|set-location|pushd|sl|' + ((@($volleVerben) + @($teilVerben)) -join '|') + ')(?![\w-])')
function Get-ShellLesungen([string]$cmd, [string]$werkzeug, $k) {
    $erg = New-Object System.Collections.Generic.List[object]
    $platz = [string][char]0x1F
    if ($werkzeug -eq 'Bash') { $cmd = $cmd.Replace('\ ', $platz) }
    $cwd = $Repo
    foreach ($a in (Split-Abschnitte $cmd)) {
        if (-not $rxLeseWort.IsMatch($a.text)) { continue }
        $tok = @(foreach ($t in (Get-Token $a.text)) { $t.Replace($platz, ' ') })
        $s = 0
        while ($s -lt $tok.Count -and ($tok[$s] -match '^[A-Za-z_][A-Za-z0-9_]*=' -or $tok[$s] -in @('(', '{', 'then', 'do', 'else'))) { $s++ }
        if ($s -ge $tok.Count) { continue }
        $tok = @($tok[$s..($tok.Count - 1)])
        # Zuweisung an eine Variable ($x = Get-Content ...): Inhalt erscheint nicht in der Ausgabe
        if ($tok[0].StartsWith('$') -and $tok.Count -gt 1 -and $tok[1] -eq '=') { continue }
        $verb = $tok[0].ToLowerInvariant()
        # immer als Liste: ein einzelnes Element wuerde ein if-Ausdruck sonst zu einem Text aufloesen
        [string[]]$rest = @($tok | Select-Object -Skip 1)
        if ($verb -in @('cd', 'set-location', 'pushd', 'sl')) {
            $ziel = @($rest | Where-Object { -not $_.StartsWith('-') })
            if ($ziel.Count -gt 0) { $cwd = [string](Resolve-Pfad $ziel[0] $cwd) }   # unbekannt (Variable): relative Pfade danach zaehlen nicht
            continue
        }
        $voll = $verb -in $volleVerben
        $teil = $verb -in $teilVerben
        if (-not ($voll -or $teil)) { continue }
        # Umleitung der Ausgabe in eine Datei oder Heredoc: Schreiben, kein Lesen (2> ist nur Fehlerausgabe)
        if (@($rest | Where-Object { $_ -match '^(1?>>?|<<)' }).Count -gt 0) { continue }
        if ($verb -eq 'sed' -and @($rest | Where-Object { $_ -match '^-[a-zA-Z]*i' -or $_ -eq '--in-place' }).Count -gt 0) { continue }
        if ($verb -in @('get-content', 'gc') -and @($rest | Where-Object { $_ -match '^-(totalcount|head|tail|first|last)$' }).Count -gt 0) { $voll = $false; $teil = $true }
        if ($voll -and $a.nach -eq '|') { $voll = $false; $teil = $true }
        foreach ($t in $rest) {
            if ($t.StartsWith('-')) { continue }
            $rel = Get-Rel $t $k $cwd
            if (Test-Relevant $rel $k) { $erg.Add(@{ rel = $rel; art = $(if ($voll) { 'voll' } else { 'teilweise' }) }) }
        }
    }
    return , $erg
}

# Ziele, die ein Shell-Befehl schreibt, kopiert, verschiebt oder loescht (relative Repo-Pfade). Deckt die
# gaengigen Formen ab: Umleitung > und >>, Set-Content, Add-Content, Out-File, New-Item, Remove-Item, tee,
# touch, rm, cp, mv, Copy-Item, Move-Item, sed -i. Nicht erkannt: Schreiben aus Python oder anderen Skripten.
$schreibVerben = @('set-content', 'sc', 'add-content', 'ac', 'out-file', 'new-item', 'ni', 'remove-item', 'ri', 'rm', 'del', 'erase', 'rmdir', 'rd', 'unlink', 'tee', 'tee-object', 'touch')
$loeschVerben = @('rm', 'del', 'erase', 'remove-item', 'ri', 'rmdir', 'rd', 'unlink')
$zielVerben = @('cp', 'copy', 'copy-item', 'cpi', 'mv', 'move', 'move-item', 'mi')
$rxSchreibWort = [regex]('(?i)>|::Delete|(?<![\w-])(?:cd|set-location|pushd|sl|sed|find|' + ((@($schreibVerben) + @($zielVerben)) -join '|') + ')(?![\w-])')
$pfadSchalter = @('-path', '-literalpath', '-filepath', '-destination')
$ohneWert = @('-force', '-raw', '-nonewline', '-append', '-recurse', '-whatif', '-confirm', '-passthru', '-r', '-f', '-rf', '-fr', '-a', '-n', '-v', '-p')
# Text in einem Heredoc ist kein Befehl: "cat > x.py <<'EOF'" mit einem Skriptnamen im Text waere sonst gesperrt, und
# "print(x > 1)" laese sich als Schreiben in eine Datei. Ausgeblendet wird der Koerper nur, wenn ihn cat, tee oder Python ohne
# Programmstart bekommt, nichts darin eingesetzt wird und kein weiterer Befehl eine Shell oder ein Skript startet.
# Nur im Bash-Werkzeug, und nur wenn << weder im Kommentar noch in Anfuehrungszeichen steht.
$pyStart = '(?i)subprocess|\bos\s*\.\s*\w*(?:system|popen|exec|spawn|startfile)|popen|check_output|runpy|import_module|__import__|\bexec\s*\(|\beval\s*\(|ctypes|\bsystem\s*\(|["'']system["'']|spawn|\bpty\b|import\s+os\s+as|from\s+os\s+import|multiprocessing|\bpwsh\b|\bpowershell\b'
# Zeile fuer Zeile statt mit einem Muster ueber den ganzen Text: Das braucht bei 50 KB "cout << wert" fast eine Minute.
# Kommt der Name der geschriebenen Datei im Befehl nochmals vor, bleibt der Text stehen: Die Datei wird dann wohl gestartet.
function Get-OffenesZitat([string]$t, [string]$q) {
    $i = 0
    while ($i -lt $t.Length) {
        if ($q -eq "'") { $i = $t.IndexOf("'", $i); if ($i -lt 0) { return $q }; $q = ''; $i++; continue }
        $i = if ($q) { $t.IndexOfAny([char[]]'"\', $i) } else { $t.IndexOfAny([char[]]'"''\#', $i) }
        if ($i -lt 0) { return $q }
        # Kommentar: Ein Apostroph darin oeffnet nichts
        if ($t[$i] -eq [char]35) { if ($i -eq 0 -or [char]::IsWhiteSpace($t[$i - 1])) { return '' }; $i++; continue }
        if ($t[$i] -eq [char]92) { $i += 2; continue }
        $q = if ($q) { '' } else { [string]$t[$i] }
        $i++
    }
    return $q
}
# Ein Befehl, der eine Datei nur zeigt, ohne Pipe und ohne Umleitung in eine andere Datei; und python <datei>
$rxAnsehen = [regex]'(?im)(?<=^|[;\n]|&&)[ \t]*(?:ls|wc|cat|head|tail|git[ \t]+add)[ \t](?:[^;&|<>()`$\n]|\$\w|\$\{\w+\}|2>[ \t]*/dev/null)*(?=$|[;\n\r]|&&)'
$rxPyDatei = [regex]'(?im)(?<=^|[;\n]|&&)[ \t]*(?:[A-Za-z_]\w*=\S*[ \t]+)*(?:\S*[\\/])?(?:python[\d.]*|py)(?:\.exe)?(?:[ \t]+-(?:[uBIEsS]+|X[ \t]*\S+))*[ \t]+(?<d>"[^"\n]*"|''[^''\n]*''|[^\s;&|<>]+)'
function Test-HeredocText($h, [string]$cmd, [bool]$startet, [bool]$python) {
    $vor = ($h.vor -split '[;&|]')[-1]
    if (-not $h.zitiert -and $h.text -match '\$\(|`') { return $false }
    if ($h.nach.Contains('|')) { return $false }
    if ($vor -match '^\s*(?:[A-Za-z_]\w*=\S*\s+)*(?:\S*[\\/])?(?:python[\d.]*|py)(?:\.exe)?\s') { return ($h.text -notmatch $pyStart) }
    if ($vor -notmatch '^\s*(?:cat|tee)\b') { return $false }
    if ($startet -or ($python -and $h.text -match $pyStart)) { return $false }
    $ziele = @([regex]::Matches(($vor + ' ' + $h.nach), '>{1,2}\|?\s*("[^"]*"|''[^'']*''|[^\s;&|<>]+)') | ForEach-Object { $_.Groups[1].Value })
    if ($vor -match '^\s*tee\b(.*)$') { $ziele += @((Get-Token $Matches[1]) | Where-Object { $_ -and -not $_.StartsWith('-') -and $_ -notmatch '[<>]' }) }
    $namen = @($ziele | ForEach-Object { ($_.Trim('"', "'") -split '[\\/]')[-1] })
    $ohne = $null
    foreach ($n in $namen) {
        if ($n -in @('null', 'nul', '$null')) { continue }
        if (-not $n -or $n -match '[$*?`]') { return $false }
        # Kommt der Name ausserhalb des eigenen Textes und der eigenen Zeile nochmals vor? Reines Ansehen, git add und ein Start mit
        # Python ohne Programmstart im Text zaehlen nicht.
        if ($null -eq $ohne) { $p = if ($h.text) { $cmd.IndexOf($h.text, [StringComparison]::Ordinal) } else { -1 }; $ohne = if ($p -ge 0) { $cmd.Remove($p, $h.text.Length) } else { $cmd } }
        $rx = [regex]('(?i)(?<![\w.-])' + [regex]::Escape($n) + '(?![\w-]|\.\w)')
        $uebrig = $rx.Matches($ohne).Count - $rx.Matches($vor + ' ' + ($h.nach -split '[;&|]')[0]).Count
        if ($uebrig -le 0) { continue }
        foreach ($m in $rxAnsehen.Matches($ohne)) { $uebrig -= $rx.Matches($m.Value).Count }
        if ($uebrig -gt 0 -and $h.text -notmatch $pyStart) {
            foreach ($m in $rxPyDatei.Matches($ohne)) { if ($rx.IsMatch($m.Groups['d'].Value)) { $uebrig-- } }
        }
        if ($uebrig -gt 0) { return $false }
    }
    return $true
}
function Hide-Heredoc([string]$cmd, [string]$werkzeug) {
    if ($werkzeug -ne 'Bash' -or $cmd.IndexOf('<<') -lt 0) { return $cmd }
    $zeilen = $cmd.Split([char]10)
    $enden = New-Object 'System.Collections.Generic.Dictionary[string,object]'
    for ($i = 0; $i -lt $zeilen.Count; $i++) {
        $z = $zeilen[$i].Trim()
        if ($z -notmatch '^[A-Za-z_]\w*$') { continue }
        if (-not $enden.ContainsKey($z)) { $enden[$z] = New-Object 'System.Collections.Generic.List[int]' }
        $enden[$z].Add($i)
    }
    if (-not $enden.Count) { return $cmd }
    $rx = [regex]'(?<!<)<<-?[ \t]*(?<q>["'']?)(?<tag>[A-Za-z_]\w*)\k<q>(?=[\s;&|)<>]|$)'
    $teile = New-Object System.Collections.Generic.List[object]; $sb = New-Object System.Text.StringBuilder; $q = ''
    for ($i = 0; $i -lt $zeilen.Count; $i++) {
        $z = $zeilen[$i]; $h = $null
        if ($z.IndexOf('<<') -ge 0) {
            foreach ($m in $rx.Matches($z)) {
                $vor = $z.Substring(0, $m.Index)
                if (Get-OffenesZitat $vor $q) { continue }
                $tag = $m.Groups['tag'].Value
                if ($vor -match '(?:^|\s)#|\(\(' -or -not $enden.ContainsKey($tag)) { break }
                $p = $enden[$tag].BinarySearch($i + 1); if ($p -lt 0) { $p = -bnot $p }
                if ($p -ge $enden[$tag].Count) { break }
                $ende = $enden[$tag][$p]
                $text = if ($ende -gt $i + 1) { [string]::Join("`n", $zeilen, $i + 1, $ende - $i - 1) } else { '' }
                $h = @{ vor = $vor; nach = $z.Substring($m.Index + $m.Length).TrimEnd("`r"); tag = $tag; zitiert = [bool]$m.Groups['q'].Value; text = $text; von = $i; ende = $ende }
                break
            }
        }
        if ($h) { $teile.Add($h); $z = $h.vor + ' ' + $h.nach; $i = $h.ende } else { $teile.Add($z) }
        [void]$sb.Append($z).Append("`n")
        $q = Get-OffenesZitat $z $q
    }
    $rest = $sb.ToString()
    $startet = $rest -match '(?im)(?:^|[;&|(])[ \t]*(?:bash|sh|zsh|pwsh|powershell|cmd|source|eval|exec|xargs|chmod|timeout|env|nohup|start|time|command|node|perl|ruby|npm|npx|make|\.\s|\.?/)'
    $python = $rest -match '(?im)(?:^|[;&|(])[ \t]*(?:[A-Za-z_]\w*=\S*\s+)*(?:\S*[\\/])?(?:python[\d.]*|py)(?:\.exe)?\s'
    $aus = foreach ($t in $teile) {
        if ($t -is [string]) { $t }
        elseif (Test-HeredocText $t $cmd $startet $python) { $t.vor + '<<' + $t.tag + $t.nach + "`n" + $t.tag }
        else { [string]::Join("`n", $zeilen, $t.von, $t.ende - $t.von + 1) }
    }
    return ($aus -join "`n")
}

# Ordner vor dem ersten Platzhalter: a/b/*.md -> a/b/, *.md -> '.'. Ohne Platzhalter oder mit einer Variable davor: $null.
# Mit IndexOf statt mit einem Muster: Das braucht bei 25 KB in einer Zeile eine halbe Minute.
function Get-OrdnerVorMuster([string]$p) {
    $i = $p.IndexOfAny([char[]]'*?$')
    if ($i -lt 0 -or $p[$i] -eq [char]36) { return $null }
    $j = if ($i) { $p.LastIndexOfAny([char[]]'\/', $i) } else { -1 }
    if ($j -ge 0) { return $p.Substring(0, $j + 1) }
    return '.'
}

$script:loeschziele = @()
function Get-ShellSchreibziele([string]$cmd, [string]$werkzeug, $k) {
    $script:loeschziele = @()
    $vorigesNach = ''; $vorigesZiel = $null; $wurzel = $k.praefix.TrimEnd('/')
    $erg = New-Object System.Collections.Generic.List[string]
    $platz = [string][char]0x1F
    if ($werkzeug -eq 'Bash') { $cmd = $cmd.Replace('\ ', $platz) }
    $cwd = $Repo
    foreach ($a in (Split-Abschnitte $cmd)) {
        if ($a.nach -ne '|' -and -not $rxSchreibWort.IsMatch($a.text)) { $vorigesNach = $a.nach; continue }
        $tok = @(foreach ($t in (Get-Token $a.text)) { $t.Replace($platz, ' ') })
        $s = 0
        while ($s -lt $tok.Count -and ($tok[$s] -match '^[A-Za-z_][A-Za-z0-9_]*=' -or $tok[$s] -in @('(', '{', 'then', 'do', 'else'))) { $s++ }
        if ($s -ge $tok.Count) { continue }
        $tok = @($tok[$s..($tok.Count - 1)])
        if ($tok[0].StartsWith('$') -and $tok.Count -gt 2 -and $tok[1] -eq '=') { $tok = @($tok[2..($tok.Count - 1)]) }
        $verb = $tok[0].ToLowerInvariant()
        [string[]]$rest = @($tok | Select-Object -Skip 1)
        if ($verb -in @('cd', 'set-location', 'pushd', 'sl')) {
            $z = @($rest | Where-Object { -not $_.StartsWith('-') })
            if ($z.Count -gt 0) { $cwd = [string](Resolve-Pfad $z[0] $cwd) }   # unbekannt (Variable): relative Ziele danach zaehlen nicht
            continue
        }
        $ziele = New-Object System.Collections.Generic.List[string]
        $loesch = New-Object System.Collections.Generic.List[string]
        # Umleitungen in eine Datei: > ziel, >> ziel, >ziel, 1>ziel, &>ziel (nicht 2>)
        for ($i = 0; $i -lt $tok.Count; $i++) {
            if ($tok[$i] -match '^(?:1|&)?>>?$' -and $i + 1 -lt $tok.Count) { $ziele.Add($tok[$i + 1]) }
            elseif ($tok[$i] -match '^(?:1|&)?>>?(.+)$') { $ziele.Add($Matches[1]) }
        }
        $pos = New-Object System.Collections.Generic.List[string]
        $benannt = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $rest.Count; $i++) {
            $t = $rest[$i]
            if ($t -match '^(?:1|&)?>') { $i++; continue }
            if ($t.StartsWith('-')) {
                $tl = $t.ToLowerInvariant()
                if ($tl -in $pfadSchalter -and $i + 1 -lt $rest.Count) { $benannt.Add($rest[$i + 1]); $i++ }
                elseif (-not ($tl -in $ohneWert) -and $verb -notin @('rm', 'cp', 'mv', 'touch', 'tee', 'sed') -and $i + 1 -lt $rest.Count -and -not $rest[$i + 1].StartsWith('-')) { $i++ }
                continue
            }
            $pos.Add($t)
        }
        if ($verb -in $schreibVerben) {
            if ($benannt.Count) { foreach ($b in $benannt) { $ziele.Add($b) } }
            elseif ($verb -in $loeschVerben -or $verb -in @('tee', 'tee-object', 'touch')) { foreach ($p in $pos) { $ziele.Add($p) } }
            elseif ($pos.Count) { $ziele.Add($pos[0]) }
        } elseif ($verb -in $zielVerben) {
            if ($benannt.Count) { $ziele.Add($benannt[$benannt.Count - 1]) }
            elseif ($pos.Count -ge 2) { $ziele.Add($pos[$pos.Count - 1]) }
        } elseif ($verb -eq 'sed' -and @($rest | Where-Object { $_ -match '^-[a-zA-Z]*i' -or $_ -eq '--in-place' }).Count -gt 0) {
            for ($i = 1; $i -lt $pos.Count; $i++) { $ziele.Add($pos[$i]) }
        }
        foreach ($z in $ziele) {
            $rel = Get-Norm $z $k $cwd
            if ($rel -and -not $erg.Contains($rel)) { $erg.Add($rel) }
            if ($verb -notin $loeschVerben) { continue }
            # rm ordner/*.md: massgeblich ist der Ordner vor dem ersten Platzhalter
            if (-not $rel) { $o = Get-OrdnerVorMuster $z; if ($o) { $rel = Get-Norm $o $k $cwd } }
            if ($rel) { $loesch.Add($rel) }
        }
        # Get-ChildItem x | Remove-Item und find x -delete: Ziel ist der erste Pfad des Befehls davor
        if ($verb -in $loeschVerben -and $ziele.Count -eq 0 -and $vorigesNach -eq '|' -and $vorigesZiel) { $loesch.Add($vorigesZiel) }
        $ersterPfad = @(@($benannt) + @($pos) | Where-Object { $_ }) | Select-Object -First 1
        $o = if ($ersterPfad) { Get-OrdnerVorMuster $ersterPfad } else { '.' }
        $norm = Get-Norm $(if ($o) { $o } else { [string]$ersterPfad }) $k $cwd
        if ($verb -eq 'find' -and @($rest | Where-Object { $_ -eq '-delete' -or $_ -match '^(?:rm|unlink)$' }).Count -and $norm) { $loesch.Add($norm) }
        if ($vorigesNach -ne '|') { $vorigesZiel = $norm }
        $vorigesNach = $a.nach
        foreach ($m in [regex]::Matches($a.text, '(?i)::Delete\(\s*["'']([^"''$]+)["'']')) { $n = Get-Norm $m.Groups[1].Value $k $cwd; if ($n) { $loesch.Add($n) } }
        # Nur Dateien im Repo: Scratchpad und Artefakte sind frei
        foreach ($l in $loesch) { if ($l -notmatch $rxAbs -or $l -eq $wurzel) { $script:loeschziele += $l } }
    }
    if (-not $script:loeschziele.Count) { $script:loeschziele = @(Get-VerschachtelteLoeschziele $cmd $k $wurzel) }
    return , $erg
}

# Loeschen in Bloecken, Schleifen und hinter Vorsaetzen: if (...) { Remove-Item x }, for f in x/*; do rm "$f"; done,
# ... | xargs rm, sudo rm, /bin/rm, cmd /c "del x". Liefert Ziele im Repo.
$rxLoesch = [regex]('(?i)^\s*(?:(?:then|do|else|sudo|command|builtin|exec|time|env|&|[A-Za-z_]\w*=\S*)\s+)*(?<x>xargs\s+(?:-\S+\s+(?:\d+\s+|\{\}\s+)?)*)?(?:\S*[\\/])?(?:' + ($loeschVerben -join '|') + ')(?:\.exe)?(?:\s+(?<rest>.*))?$')
$rxLoeschWort = [regex]('(?i)(?<![\w-])(?:' + ($loeschVerben -join '|') + ')(?![\w-])')
$mitWert = @('-erroraction', '-ea', '-warningaction', '-wa', '-informationaction', '-errorvariable', '-ev', '-outvariable', '-ov', '-filter', '-include', '-exclude', '-stream', '-credential', '-depth')
# Pfade in den Argumenten eines Befehls: ohne Schalter, ohne den Wert eines Schalters und ohne das Ziel einer Umleitung
function Get-Pfadworte([string]$text) {
    $w = Get-Token $text
    for ($i = 0; $i -lt $w.Count; $i++) {
        if (-not $w[$i]) { continue }
        if ($w[$i] -match '^(?:\d|&|\*)?>{1,2}(.*)$') { if (-not $Matches[1]) { $i++ }; continue }
        if ($w[$i].StartsWith('-')) { if ($w[$i].ToLowerInvariant() -in $mitWert) { $i++ }; continue }
        if ($w[$i] -match '^(?:/[a-z]|\(|get-childitem|gci|dir|ls)$') { continue }
        $w[$i]
    }
}
function Get-VerschachtelteLoeschziele([string]$cmd, $k, [string]$wurzel) {
    if (-not $rxLoeschWort.IsMatch($cmd)) { return }
    $teile = Get-Teilbefehle $cmd
    # Relative Ziele zaehlen nur, wenn kein cd aus dem Repo hinausfuehrt
    $relativ = $true
    foreach ($t in $teile) {
        if ($t -notmatch '^\s*(?:cd|pushd|set-location|sl)\s+(.+)$') { continue }
        $z = @((Get-Token $Matches[1]) | Where-Object { -not $_.StartsWith('-') })
        if ($z.Count) { $n = Get-Norm $z[0] $k $Repo; if (-not $n -or ($n -match $rxAbs -and $n -ne $wurzel)) { $relativ = $false } }
    }
    # Woher kommen $f, $_ und die Eingabe von xargs: je Schleifenvariable ihre Liste; fuer $_, xargs, "while read f" und ein nacktes
    # Remove-Item die Auflistungen, nach denen eine Pipe steht und in deren Teil geloescht wird. Jede andere Variable bleibt offen.
    $quellen = @{}; $rohr = @()
    foreach ($m in [regex]::Matches($cmd, '(?im)\bfor[ \t]+(\w+)[ \t]+in[ \t]+([^;\n]*)|\bforeach\s*\(\s*\$(\w+)\s+in\s+([^;|\n)]*)')) {
        $name = $m.Groups[1].Value + $m.Groups[3].Value
        $quellen[$name] = @($quellen[$name]) + @(Get-Pfadworte ($m.Groups[2].Value + $m.Groups[4].Value))
    }
    $listen = [regex]::Matches($cmd, '(?im)(?:^|[;|({=]|&&)[ \t]*(?:get-childitem|gci|dir|ls|find)\b([^;|\n)]*)(?:\)[^;|\n]*)?')
    for ($i = 0; $i -lt $listen.Count; $i++) {
        $ab = $listen[$i].Index + $listen[$i].Length
        if ($ab -ge $cmd.Length -or $cmd[$ab] -ne [char]124 -or ($ab + 1 -lt $cmd.Length -and $cmd[$ab + 1] -eq [char]124)) { continue }
        $bis = if ($i + 1 -lt $listen.Count) { $listen[$i + 1].Index } else { $cmd.Length }
        if ($bis -le $ab -or $cmd.Substring($ab, $bis - $ab) -notmatch $rxLoeschWort) { continue }
        $w = @(Get-Pfadworte $listen[$i].Groups[1].Value)
        $rohr += $(if ($w.Count) { $w[0] } else { '.' })
    }
    foreach ($m in [regex]::Matches($cmd, '(?i)\bread[ \t]+(?:-\w+[ \t]+)*(\w+)')) { $quellen[$m.Groups[1].Value] = @($quellen[$m.Groups[1].Value]) + $rohr }
    foreach ($t in $teile) {
        $m = $rxLoesch.Match($t)
        if (-not $m.Success) { continue }
        $z = @(Get-Pfadworte $m.Groups['rest'].Value)
        if ($m.Groups['x'].Success -or -not $z.Count) { $z = $rohr }
        foreach ($p in @(foreach ($p in $z) {
                    if ($p -notmatch '^\$\{?(\w+)') { $p }
                    elseif ($Matches[1] -in @('_', 'PSItem')) { $rohr }
                    elseif ($quellen.ContainsKey($Matches[1])) { $quellen[$Matches[1]] }
                })) {
            if (-not $p -or (-not $relativ -and $p -notmatch '^(?:[A-Za-z]:)?[\\/]')) { continue }
            $o = Get-OrdnerVorMuster $p
            $n = Get-Norm $(if ($o) { $o } else { $p }) $k $Repo
            if ($n -and ($n -notmatch $rxAbs -or $n -eq $wurzel)) { $n }
        }
    }
}

# Zustand: lesungen je Pfad mit voll, teil und Bereichen als Text "von-bis" (robust in 5.1 und 7)
function New-Stand { return @{ offset = [long]0; lesungen = @{}; geprueft = @(); unvollstaendig = $false; kompaktiert = 0; sperren = @{}; verlauf = $false; offen = @(); zug = ''; sperrZug = @{} } }

function Get-Eintrag($stand, [string]$rel) {
    if (-not $stand.lesungen.ContainsKey($rel)) { $stand.lesungen[$rel] = @{ voll = $false; teil = $false; bereiche = @() } }
    return $stand.lesungen[$rel]
}

# Traegt eine gemerkte Lesung ein: einen Zeilenbereich (Read) oder voll/teil (Shell)
function Set-Lesung($stand, $o) {
    $e = Get-Eintrag $stand ([string]$o.rel)
    if ($o.bereich) { $e.bereiche = @($e.bereiche) + @([string]$o.bereich) } elseif ($o.art -eq 'voll') { $e.voll = $true } else { $e.teil = $true }
}

# Traegt eine Lesung ein und merkt sich dazu die Kennung des Aufrufs (id), seiner Nachricht (uuid), spaeter der Nachricht mit dem
# Ergebnis (erg; leer = noch keines da, '-' = traegt nichts ueber eine Verdichtung) und den Zustand davor (voll, teil), damit ein
# Fehlschlag sie zuruecknimmt. Der Aufruf selbst steht schon im Verlauf, wenn sein eigener Hook laeuft; sein Ergebnis kommt erst danach.
function Add-Offen($stand, $c, [string]$rel, [string]$bereich, [string]$art) {
    $e = Get-Eintrag $stand $rel
    $o = @{ id = [string]$c.id; uuid = [string]$c.uuid; erg = ''; rel = $rel; bereich = $bereich; art = $art; voll = [bool]$e.voll; teil = [bool]$e.teil }
    Set-Lesung $stand $o
    if ($o.id) { $stand.offen = @(@($stand.offen) + @($o) | Select-Object -Last $maxOffen) }
}

# Ein gescheiterter Aufruf hat nichts gelesen: Read immer; ein Shell-Aufruf, wenn er abgelehnt wurde oder die Datei nicht fand.
# Ein blosser Exitcode zaehlt nicht als Fehlschlag, "cat x; grep y" endet oft mit 1. Gibt zurueck, ob die Lesung gilt.
function Undo-Lesung($o, [string]$text, $stand) {
    if (-not $stand.lesungen.ContainsKey([string]$o.rel)) { return $false }
    $e = $stand.lesungen[[string]$o.rel]
    if ($o.bereich) { Remove-Bereich $e $o.bereich; return $false }
    $lief = $text -match '^\s*(?:<[^>]+>\s*)?Exit code \d+'
    if (-not $lief -or ($text -match '(?i)no such file|cannot find path|does not exist|permission denied' -and $text.ToLowerInvariant().Contains(([string]$o.rel).Split('/')[-1]))) {
        $e.voll = [bool]$o.voll; $e.teil = [bool]$o.teil
        return $false
    }
    return $true
}

function Remove-Bereich($e, [string]$bereich) {
    $weg = $false
    $e.bereiche = @(foreach ($b in @($e.bereiche)) { if (-not $weg -and $b -eq $bereich) { $weg = $true } else { $b } })
}

# Vom Lesewerkzeug gekuerzt: Statt des verlangten Bereichs gelten nur die gezeigten Zeilen. Ein Urteil, das vor dem Ergebnis
# bestanden wurde, wird neu gefaellt.
function Limit-Lesung($o, [int]$zeilen, $stand) {
    Remove-Bereich (Get-Eintrag $stand ([string]$o.rel)) $o.bereich
    $von = [int]([string]$o.bereich).Split('-')[0]
    $o.bereich = '{0}-{1}' -f $von, ($von + $zeilen - 1)
    Set-Lesung $stand $o
    $stand.geprueft = @($stand.geprueft | Where-Object { -not ([string]$_).StartsWith('regel:') -and ($_ + '/agents.md') -ne $o.rel })
}

# Eine Ergebniszeile. Zerlegt wird nur eine, in der die Kennung einer Lesung ohne Ergebnis steht.
function Add-Ergebnis([string]$zeile, $stand) {
    $j = $null
    foreach ($o in @($stand.offen)) {
        if ($o.erg -or $zeile.IndexOf($o.id, [StringComparison]::Ordinal) -lt 0) { continue }
        if (-not $j) { try { $j = $zeile | ConvertFrom-Json } catch { return } }
        foreach ($c in @($j.message.content)) {
            if (-not $c -or $c.type -ne 'tool_result' -or [string]$c.tool_use_id -ne $o.id) { continue }
            if ($c.is_error) {
                $t = if ($c.content -is [string]) { $c.content } else { (@($c.content) | ForEach-Object { [string]$_.text }) -join "`n" }
                $gilt = Undo-Lesung $o ([string]$t) $stand
            } else {
                $gilt = $j.toolUseResult.type -ne 'file_unchanged'   # "unveraendert" zeigt den Inhalt nicht noch einmal
                if ($o.bereich -and $j.toolUseResult.file.truncatedByTokenCap) { Limit-Lesung $o ([int]$j.toolUseResult.file.numLines) $stand }
            }
            $o.erg = if ($gilt -and $j.uuid) { [string]$j.uuid } else { '-' }
        }
    }
}

function Add-Lesung($c, $stand, $k) {
    $name = $c.name; $eingabe = $c.input
    if ($name -eq 'Read' -or $name -eq 'NotebookRead') {
        $rel = Get-Rel ([string](Get-Wert $eingabe.file_path $eingabe.notebook_path)) $k
        if (-not (Test-Relevant $rel $k)) { return }
        $hatOffset = $null -ne $eingabe.offset; $hatLimit = $null -ne $eingabe.limit
        if (-not $hatOffset -and -not $hatLimit) {
            $datei = Get-Echt $rel
            if ($datei -and (Get-Item -LiteralPath $datei).Length -gt $maxGanz) { return }
        }
        $von = if ($hatOffset) { [math]::Max(1, [int]$eingabe.offset) } else { 1 }
        $anz = if ($hatLimit) { [math]::Max(1, [int]$eingabe.limit) } else { 2000 }
        Add-Offen $stand $c $rel ('{0}-{1}' -f $von, ($von + $anz - 1)) ''
    } elseif ($name -eq 'Bash' -or $name -eq 'PowerShell') {
        $les = Get-ShellLesungen ([string]$eingabe.command) $name $k   # ohne @( ): Die Funktion gibt schon eine Liste zurueck
        $summe = 0
        foreach ($l in $les) { $datei = Get-Echt $l.rel; if ($datei) { $summe += (Get-Item -LiteralPath $datei).Length } }
        foreach ($l in $les) { Add-Offen $stand $c $l.rel '' $(if ($l.art -eq 'voll' -and $summe -le $maxAusgabe) { 'voll' } else { 'teil' }) }
    }
}

function Get-Zeilenzahl([string]$rel) {
    $datei = Get-Echt $rel
    if (-not $datei) { return 0 }
    return [math]::Max(1, @([IO.File]::ReadAllLines($datei)).Count)
}

# Liefert @{ status = voll|teilweise|nein; bis = hoechste lueckenlos gelesene Zeile }
function Get-Lesestatus([string]$rel, $stand, $k) {
    if ($k.importe -contains $rel) { return @{ status = 'voll'; bis = 0 } }
    if (-not $stand.lesungen.ContainsKey($rel)) { return @{ status = 'nein'; bis = 0 } }
    $e = $stand.lesungen[$rel]
    if ($e.voll) { return @{ status = 'voll'; bis = 0 } }
    $b = @($e.bereiche)
    if ($b.Count -gt 0) {
        $paare = @(foreach ($r in $b) { $t = ([string]$r).Split('-'); New-Object psobject -Property @{ von = [int]$t[0]; bis = [int]$t[1] } })
        $bis = 0
        foreach ($r in @($paare | Sort-Object von)) {
            if ($r.von -gt $bis + 1) { break }
            $bis = [math]::Max($bis, $r.bis)
        }
        $zeilen = Get-Zeilenzahl $rel
        if ($zeilen -gt 0 -and $bis -ge $zeilen) { return @{ status = 'voll'; bis = $bis } }
        return @{ status = 'teilweise'; bis = $bis }
    }
    if ($e.teil) { return @{ status = 'teilweise'; bis = 0 } }
    return @{ status = 'nein'; bis = 0 }
}

function Get-KB([string]$rel) {
    $d = Get-Echt $rel
    if ($d) { return [math]::Round((Get-Item -LiteralPath $d).Length / 1KB, 1) }
    return 0
}

# Pfad in der echten Schreibweise fuer den Sperrtext
function Get-Anzeige([string]$rel) {
    $echt = $Repo
    # Schreibweise wie auf der Platte: Get-Item gibt unter Windows nur die uebergebene (kleine) zurueck
    foreach ($s in ($rel -split '[\\/]')) {
        $e = @(Get-ChildItem -LiteralPath $echt -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $s } | Select-Object -First 1)
        $echt = if ($e.Count) { $e[0].FullName } else { Join-Path $echt $s }
    }
    return $echt.Substring($Repo.Length).TrimStart('\', '/')
}

# Liegt das Ziel in einem eingehaengten Repo (eigener .git-Eintrag unterhalb der Wurzel)? Dort gelten dessen Regeln.
function Test-Fremdrepo([string]$rel) {
    $s = @($rel -split '/')
    for ($i = $s.Count - 1; $i -ge 1; $i--) { if (Get-Echt (($s[0..($i - 1)] -join '/') + '/.git')) { return $true } }
    return $false
}

# Urteile fuer einen Werkzeugaufruf. $merkeAlle: im Testmodus und beim Nachspielen wird jeder Ordner nur
# einmal geurteilt; im scharfen Modus nur ein bestandener, damit ein gesperrter Versuch erneut geprueft wird.
function Get-OrdnerUrteil([string]$rel, $stand, $k, [bool]$merkeAlle) {
    $cfg = $k.cfg
    if (-not $rel -or $rel -match $rxAbs -or -not $cfg.ordner.aktiv) { return $null }
    $datei = ($rel -split '/')[-1]
    foreach ($a in @($cfg.ordner.ausnahmen_dateiname)) { if ($datei -ieq $a) { return $null } }
    $teile = @($rel -split '/')
    $ordner = $null
    for ($i = $teile.Count - 1; $i -ge 1; $i--) {
        $kandidat = ($teile[0..($i - 1)] -join '/')
        if (Get-Echt ($kandidat + '/agents.md')) { $ordner = $kandidat; break }
    }
    if (-not $ordner) { return $null }
    if ($stand.geprueft -contains $ordner) { return $null }
    $pflicht = $ordner + '/agents.md'
    $ls = if ($rel -eq $pflicht) { @{ status = 'voll'; bis = 0 } } else { Get-Lesestatus $pflicht $stand $k }
    if ($merkeAlle -or $ls.status -eq 'voll') { $stand.geprueft += $ordner }
    return @{ regel = 'ordner'; ziel = $rel; pflicht = $pflicht; lesestatus = $ls.status; bis = $ls.bis; gelesen = ($ls.status -eq 'voll'); pflicht_kb = (Get-KB $pflicht)
              grund = 'AGENTS.md, Abschnitt 2: vor dem Aendern von Dateien die lokale AGENTS.md des tiefsten betroffenen Ordners lesen' }
}

# Teilbefehle fuer Regeln mit abschnitt=true. Bleibt ein Anfuehrungszeichen offen (Apostroph in einem Kommentar),
# wird zusaetzlich ohne Ruecksicht auf Anfuehrungszeichen geteilt, damit kein Befehl verschluckt wird.
function Get-Teilbefehle([string]$cmd) {
    $t = @(foreach ($a in (Split-Abschnitte $cmd)) { $a.text })
    $letzter = [string]$t[$t.Count - 1]
    foreach ($z in @('"', "'")) {
        if ((($letzter.Length - $letzter.Replace($z, '').Length) % 2) -eq 1) { $t += @($cmd -split '&&|\|\||[;|\n]'); break }
    }
    # Bloecke und Klammern: foreach (...) { git ... }, $(git ...), ( cd x && git ... ). Ein Text in Anfuehrungszeichen, der selbst
    # ein Trennzeichen enthaelt, zaehlt nicht; ein Pfad in Anfuehrungszeichen bleibt stehen, sonst faellt der Start durch.
    $ohne = [regex]::Replace($cmd, '"[^"]*"|''[^'']*''', { param($m) if ($m.Value -match '[;|&\n{}()]') { '"Q"' } else { $m.Value } })
    $t += @($ohne -split '&&|\|\||[;|\n{}()]')
    # Befehlsersetzung in Anfuehrungszeichen: echo "$(git push)"
    $st = @($cmd -split '\$\(')
    if ($st.Count -gt 1) { foreach ($x in $st[1..($st.Count - 1)]) { $t += @(($x -split '\)')[0] -split '&&|\|\||[;|\n]') } }
    # Eine Shell in der Shell: bash -c "...", pwsh -Command "...", cmd /c "..."
    if ($cmd -match '(?i)(?:^|[\s;&|/\\])(?:bash|sh|pwsh|powershell|cmd)(?:\.exe)?["'']?\s[^|;]*?(?:-l?c|-command|/c)\s') {
        foreach ($m in [regex]::Matches($cmd, '"([^"]*)"|''([^'']*)''')) { $t += @(($m.Groups[1].Value + $m.Groups[2].Value) -split '&&|\|\||[;|\n{}()]') }
    }
    return , $t
}

# Urteile zu einer Regel mit Namen; leer, wenn sie in dieser Session schon bestanden ist
function Get-RegelUrteil($regel, [string]$ziel, $stand, $k, [bool]$merkeAlle) {
    $schl = 'regel:' + [string]$regel.name
    if ($stand.geprueft -contains $schl) { return @() }
    $urt = @()
    foreach ($p in @($regel.pflicht)) {
        $pr = ($p -replace '\\', '/').ToLowerInvariant()
        # Fehlt die Pflichtdatei (Update nicht fertig, vom Besitzer umbenannt), gibt es nichts zu lesen
        if (-not (Get-Echt $pr)) { continue }
        $ls = Get-Lesestatus $pr $stand $k
        $urt += @{ regel = [string]$regel.name; ziel = $ziel; pflicht = $pr; lesestatus = $ls.status; bis = $ls.bis; gelesen = ($ls.status -eq 'voll'); pflicht_kb = (Get-KB $pr); grund = [string]$regel.grund }
    }
    if ($urt.Count -and ($merkeAlle -or -not @($urt | Where-Object { -not $_.gelesen }))) { $stand.geprueft += $schl }
    return $urt
}

function Get-ZielUrteile([string]$norm, $stand, $k, [bool]$merkeAlle) {
    $erg = @()
    if (-not $norm) { return $erg }
    foreach ($z in @($k.cfg.ziele | Where-Object { $_ })) {
        if ($norm -notmatch $z.muster) { continue }
        if ($z.ausser -and $norm -match $z.ausser) { continue }
        if ($z.nur_neu) {
            $da = if ($norm -match $rxAbs) { Test-Path -LiteralPath $norm } else { [bool](Get-Echt $norm) }
            if ($da) { continue }
        }
        if ($norm -notmatch $rxAbs -and (Test-Fremdrepo $norm)) { continue }
        $erg += @(Get-RegelUrteil $z $norm $stand $k $merkeAlle)
    }
    return $erg
}

function Test-Werkzeugregel($w, [string]$name, $eingabe, $k) {
    if ($name -notmatch $w.werkzeug) { return $false }
    if (-not $w.pfad) { return $true }
    $n = Get-Norm ([string](Get-Wert $eingabe.file_path (Get-Wert $eingabe.path $eingabe.notebook_path))) $k
    return ($n -and $n -match $w.pfad)
}

function Get-Urteile($name, $eingabe, $stand, $k, [bool]$merkeAlle = $true) {
    $erg = @()
    $cfg = $k.cfg
    if ($name -in @('Write', 'Edit', 'MultiEdit', 'NotebookEdit')) {
        $norm = Get-Norm ([string](Get-Wert $eingabe.file_path $eingabe.notebook_path)) $k
        $u = Get-OrdnerUrteil $norm $stand $k $merkeAlle
        if ($u) { $erg += $u }
        $erg += @(Get-ZielUrteile $norm $stand $k $merkeAlle)
    } elseif ($name -eq 'Bash' -or $name -eq 'PowerShell') {
        $cmd = Hide-Heredoc ([string]$eingabe.command) $name
        foreach ($rel in (Get-ShellSchreibziele $cmd $name $k)) {
            $u = Get-OrdnerUrteil $rel $stand $k $merkeAlle
            if ($u) { $u.werkzeugweg = 'shell'; $erg += $u }
            $erg += @(Get-ZielUrteile $rel $stand $k $merkeAlle)
        }
        if ($cfg.loeschen -and $script:loeschziele.Count) { $erg += @(Get-RegelUrteil $cfg.loeschen ([string]$script:loeschziele[0]) $stand $k $merkeAlle) }
        $teile = $null
        foreach ($b in @($cfg.befehle)) {
            if ($b.abschnitt) {
                if ($null -eq $teile) { $teile = Get-Teilbefehle $cmd }
                $trifft = @($teile | Where-Object { $_ -match $b.muster -and -not ($b.ausser -and $_ -match $b.ausser) }).Count -gt 0
            } else { $trifft = ($cmd -match $b.muster) -and -not ($b.ausser -and $cmd -match $b.ausser) }
            if ($trifft) { $erg += @(Get-RegelUrteil $b ([string]$b.name) $stand $k $merkeAlle) }
        }
    }
    foreach ($w in @($cfg.werkzeuge | Where-Object { $_ })) {
        if (Test-Werkzeugregel $w $name $eingabe $k) { $erg += @(Get-RegelUrteil $w $name $stand $k $merkeAlle) }
    }
    return $erg
}

# Nachrichten, die eine Verdichtung im Wortlaut behaelt; leer, wenn die Liste fehlt oder nicht lesbar ist
function Get-Behalten([string]$zeile) {
    $b = New-Object 'System.Collections.Generic.HashSet[string]'
    try { foreach ($u in @(($zeile | ConvertFrom-Json).compactMetadata.preservedMessages.uuids)) { if ($u -is [string]) { [void]$b.Add($u) } } } catch { $b.Clear() }
    return , $b
}

# Ereignisse des Hauptverlaufs in Reihenfolge: tool_use-Bloecke, Ergebniszeilen und Kompaktierungsgrenzen.
function Get-Ereignisse($zeilen) {
    $script:verlaufErkannt = $false
    $script:letzterZug = ''
    $liste = New-Object System.Collections.Generic.List[object]
    foreach ($zeile in $zeilen) {
        if (-not $zeile) { continue }
        if (-not $script:verlaufErkannt -and $zeile -match '"type":"(?:user|assistant|system)"') { $script:verlaufErkannt = $true }
        if ($zeile.IndexOf('"compact_boundary"') -ge 0 -and $zeile.IndexOf('"type":"system"') -ge 0) { $liste.Add(@{ kompakt = $true; behalten = (Get-Behalten $zeile) }); continue }
        if ($zeile.IndexOf('"tool_result"', [StringComparison]::Ordinal) -ge 0 -and $zeile.IndexOf('"type":"user"', [StringComparison]::Ordinal) -ge 0) { $liste.Add(@{ ergebnis = $zeile }); continue }
        # Ein Zug des Modells ist eine Nachricht; ihre Kennung steht in jeder ihrer Zeilen
        if ($zeile.IndexOf('"type":"assistant"') -ge 0 -and $zeile.IndexOf('"isSidechain":true') -lt 0 -and $zeile -match '"id":"(msg_[^"\\]{1,80})"') { $script:letzterZug = $Matches[1] }
        if ($zeile.IndexOf('"tool_use"') -lt 0 -or $zeile.IndexOf('"type":"assistant"') -lt 0) { continue }
        if ($zeile.IndexOf('"isSidechain":true') -ge 0) { continue }
        try { $o = $zeile | ConvertFrom-Json } catch { continue }
        foreach ($c in @($o.message.content)) {
            if ($c -and $c.type -eq 'tool_use') { $liste.Add(@{ name = $c.name; input = $c.input; id = $c.id; uuid = $o.uuid }) }
        }
    }
    return , $liste
}

function Reset-Kompakt($stand, $behalten) {
    $stand.lesungen = @{}; $stand.geprueft = @(); $stand.kompaktiert = [int]$stand.kompaktiert + 1
    $stand.offen = @($stand.offen | Where-Object { $_ -and $behalten.Contains([string]$_.uuid) -and $behalten.Contains([string]$_.erg) })
    foreach ($o in $stand.offen) { Set-Lesung $stand $o }
}

function Invoke-Nachspielen([string]$pfad, $k) {
    $stand = New-Stand
    $urteile = New-Object System.Collections.Generic.List[object]
    foreach ($c in (Get-Ereignisse ([IO.File]::ReadLines($pfad, [Text.Encoding]::UTF8)))) {
        if ($c.kompakt) { Reset-Kompakt $stand $c.behalten; continue }
        if ($c.ergebnis) { Add-Ergebnis $c.ergebnis $stand; continue }
        foreach ($u in (Get-Urteile $c.name $c.input $stand $k $true)) { $urteile.Add($u) }
        Add-Lesung $c $stand $k
    }
    return , $urteile
}

function Save-Stand($stand, [string]$pfad) {
    $les = @(foreach ($key in $stand.lesungen.Keys) { $e = $stand.lesungen[$key]; [ordered]@{ rel = $key; voll = [bool]$e.voll; teil = [bool]$e.teil; bereiche = @($e.bereiche) } })
    $o = [ordered]@{ offset = $stand.offset; lesungen = $les; geprueft = @($stand.geprueft); unvollstaendig = [bool]$stand.unvollstaendig; kompaktiert = [int]$stand.kompaktiert
                    sperren = @(foreach ($key in $stand.sperren.Keys) { $gz = $stand.sperrZug[$key]; [ordered]@{ regel = $key; anzahl = [int]$stand.sperren[$key]; zug = $(if ($gz) { [string]$gz.zug } else { '' }); n = $(if ($gz) { [int]$gz.n } else { 0 }) } }); verlauf = [bool]$stand.verlauf; zug = [string]$stand.zug
                    offen = @(foreach ($x in @($stand.offen)) { if ($x) { [ordered]@{ id = [string]$x.id; uuid = [string]$x.uuid; erg = [string]$x.erg; rel = [string]$x.rel; bereich = [string]$x.bereich; art = [string]$x.art; voll = [bool]$x.voll; teil = [bool]$x.teil } } }) }
    # Erst daneben schreiben, dann ersetzen: Parallele Aufrufe derselben Session laesen sonst eine halbe Datei
    $neu = $pfad + '.' + $PID + '.neu'
    [IO.File]::WriteAllText($neu, ($o | ConvertTo-Json -Compress -Depth 6), (New-Object Text.UTF8Encoding($false)))
    try { if (Test-Path -LiteralPath $pfad) { [IO.File]::Replace($neu, $pfad, [NullString]::Value) } else { [IO.File]::Move($neu, $pfad) } }
    catch { Remove-Item -LiteralPath $neu -Force -ErrorAction SilentlyContinue }
}

function Read-Stand([string]$pfad) {
    $stand = New-Stand
    if (-not (Test-Path -LiteralPath $pfad)) { return $stand }
    # Eine unlesbare Standdatei (paralleler Aufruf) kostet nur ein neues Lesen des Verlaufs
    try { $alt = Get-Content -LiteralPath $pfad -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $stand }
    if (-not $alt) { return $stand }
    $stand.offset = [long]$alt.offset
    foreach ($e in @($alt.lesungen)) { if ($e -and $e.rel) { $stand.lesungen[[string]$e.rel] = @{ voll = [bool]$e.voll; teil = [bool]$e.teil; bereiche = @($e.bereiche | Where-Object { $_ }) } } }
    $stand.geprueft = @($alt.geprueft | Where-Object { $_ })
    $stand.unvollstaendig = [bool]$alt.unvollstaendig
    $stand.kompaktiert = [int]$alt.kompaktiert
    foreach ($e in @($alt.sperren)) { if ($e -and $e.regel) { $stand.sperren[[string]$e.regel] = [int]$e.anzahl; if ($e.zug) { $stand.sperrZug[[string]$e.regel] = @{ zug = [string]$e.zug; n = [int]$e.n } } } }
    $stand.zug = [string]$alt.zug
    $stand.verlauf = [bool]$alt.verlauf
    # Eintraege aus 7.0 haben weder uuid noch erg: Sie gelten bis zur naechsten Verdichtung
    $stand.offen = @(foreach ($x in @($alt.offen)) { if ($x -and $x.id) { @{ id = [string]$x.id; uuid = [string]$x.uuid; erg = [string]$x.erg; rel = [string]$x.rel; bereich = [string]$x.bereich; art = [string]$x.art; voll = [bool]$x.voll; teil = [bool]$x.teil } } })
    return $stand
}

function Write-Protokoll([string[]]$zeilen) {
    if (-not (Test-Path -LiteralPath $StandDir)) { New-Item -ItemType Directory -Path $StandDir | Out-Null }
    $log = Join-Path $StandDir 'protokoll.jsonl'
    if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -gt 5MB) { try { Move-Item -LiteralPath $log -Destination ($log + '.alt') -Force } catch { } }
    # Mehrere Hooks schreiben gleichzeitig: ein paar kurze Wiederholungen statt einer verlorenen Zeile
    $daten = (New-Object Text.UTF8Encoding($false)).GetBytes((($zeilen -join "`n") + "`n"))
    for ($i = 0; $i -lt 40; $i++) {
        try {
            $f = [IO.File]::Open($log, 'Append', 'Write', 'Read')
            try { $f.Write($daten, 0, $daten.Length) } finally { $f.Dispose() }
            return
        } catch [IO.IOException] { Start-Sleep -Milliseconds 25 }
    }
}

function Write-Deny([string]$reason) {
    @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } } | ConvertTo-Json -Depth 5 -Compress
}

# Weitere fehlende Pflichtdateien im selben Sperrtext, damit sie in einem Zug gelesen werden
function Get-Weitere($sperre) {
    $rest = @($sperre | Select-Object -Skip 1 | Where-Object { $_.pflicht -ne $sperre[0].pflicht } | ForEach-Object { "'" + (Get-Anzeige $_.pflicht) + "'" } | Select-Object -Unique)
    if (-not $rest.Count) { return '' }
    return ' Dazu fehlen fuer denselben Aufruf, bitte im selben Zug mitlesen: ' + ($rest -join ', ') + '.'
}

function Get-Sperrtext($u) {
    $anz = Get-Anzeige $u.pflicht
    $zeilen = Get-Zeilenzahl $u.pflicht
    $gross = $u.pflicht_kb -gt 100 -or $zeilen -gt 2000
    $weg = " Die Datei hat $zeilen Zeilen ($($u.pflicht_kb) KB): " + $(
        if ($u.lesestatus -eq 'teilweise' -and $u.bis -gt 0) { "ab Zeile $($u.bis + 1) mit offset$(if ($gross) { ' und limit' }) weiterlesen, bis alle Zeilen abgedeckt sind." }
        elseif ($gross) { 'in Teilen mit offset und limit lesen, bis alle Zeilen abgedeckt sind.' }
        else { 'einmal ganz lesen. Zeigt das Lesewerkzeug nur einen Teil, den Rest mit offset nachlesen.' })
    $stand = switch ($u.lesestatus) { 'teilweise' { if ($u.bis -gt 0) { " Bisher lueckenlos gelesen bis Zeile $($u.bis)." } else { ' Bisher nur ein Ausschnitt gelesen (head, tail, sed -n oder Pipe).' } } default { '' } }
    $was = if ($u.regel -eq 'ordner') { "Vor dem ersten Schreiben in diesen Ordner ($($u.ziel)) zuerst '$anz' ganz lesen." } else { "Vor dem ersten Gebrauch ($($u.regel)) in dieser Session zuerst '$anz' ganz lesen." }
    return "Pflichtlektuere fehlt: $was$stand$weg Danach denselben Aufruf wiederholen. Grund: $($u.grund). Nach einer Kompaktierung des Verlaufs gilt frueher Gelesenes nur noch, wenn es im Wortlaut behalten wurde. Durchgesetzt von guard-pflichtlektuere.ps1; kein Umweg, nur lesen."
}

$hookBetrieb = -not ($Nachspielen -or $Klassifiziere -or $Auswertung -or $Protokoll)
$roh = ''
$modus = 'test'
try {
    $k = Get-Konfig

    if ($Klassifiziere) { foreach ($l in (Get-ShellLesungen $Klassifiziere $Werkzeug $k)) { $l | ConvertTo-Json -Compress }; exit 0 }
    if ($Nachspielen) { foreach ($u in (Invoke-Nachspielen $Nachspielen $k)) { $u | ConvertTo-Json -Compress }; exit 0 }

    if ($Auswertung) {
        if (-not $Transkripte) { $Transkripte = Join-Path (Join-Path (Join-Path $heim '.claude') 'projects') ($Repo -replace '[^A-Za-z0-9]', '-') }
        if ($Tage -le 0) { $Tage = 28 }
        $grenze = (Get-Date).AddDays(-$Tage)
        $dateien = @(Get-ChildItem -LiteralPath $Transkripte -Filter '*.jsonl' -File | Where-Object { $_.LastWriteTime -gt $grenze })
        $je = @{}; $kbNein = 0.0; $kbTeil = 0.0; $fehler = 0
        foreach ($d in $dateien) {
            try { $us = Invoke-Nachspielen $d.FullName $k } catch { $fehler++; continue }
            foreach ($u in $us) {
                $schluessel = if ($u.regel -eq 'ordner') { 'ordner: ' + $u.pflicht.Substring(0, $u.pflicht.Length - 10) } else { $u.regel }
                if (-not $je.ContainsKey($schluessel)) { $je[$schluessel] = @(0, 0, 0) }
                $je[$schluessel][0]++
                if ($u.lesestatus -eq 'voll') { $je[$schluessel][1]++ }
                elseif ($u.lesestatus -eq 'teilweise') { $je[$schluessel][2]++; $kbTeil += $u.pflicht_kb }
                else { $kbNein += $u.pflicht_kb }
            }
        }
        "Transkripte: $($dateien.Count) (letzte $Tage Tage, $Transkripte), nicht lesbar: $fehler"
        $o = @($je.Keys | Where-Object { $_ -like 'ordner: *' })
        $oa = ($o | ForEach-Object { $je[$_][0] } | Measure-Object -Sum).Sum
        $ob = ($o | ForEach-Object { $je[$_][1] } | Measure-Object -Sum).Sum
        $ot = ($o | ForEach-Object { $je[$_][2] } | Measure-Object -Sum).Sum
        if ($oa) { "Ordner: lokale AGENTS.md vor dem ersten Schreiben voll gelesen: $ob von $oa ({0:P0}), teilweise: $ot" -f ($ob / $oa) }
        foreach ($s in ($o | Sort-Object { - $je[$_][0] })) { "  {0}: voll {1}, teilweise {2}, von {3}" -f $s.Substring(8), $je[$s][1], $je[$s][2], $je[$s][0] }
        foreach ($s in ($je.Keys | Where-Object { $_ -notlike 'ordner: *' } | Sort-Object)) { "{0}: Pflichtlektuere vorher voll gelesen: {1} von {2}, teilweise: {3}" -f $s, $je[$s][1], $je[$s][0], $je[$s][2] }
        "Erzwungenes Nachlesen haette gekostet (M5 netto): {0:0} KB bei nicht gelesenen, {1:0} KB bei teilweise gelesenen Pflichtdateien" -f $kbNein, $kbTeil
        exit 0
    }

    if ($Protokoll) {
        if ($Tage -le 0) { $Tage = 7 }
        $log = Join-Path $StandDir 'protokoll.jsonl'
        if (-not (Test-Path -LiteralPath $log)) { "Kein Protokoll unter $log."; exit 0 }
        $grenze = (Get-Date).ToUniversalTime().AddDays(-$Tage)
        $zeilen = @(Get-Content -LiteralPath $log -Encoding UTF8 | ForEach-Object { try { $_ | ConvertFrom-Json } catch { } } |
            Where-Object { $_ -and (Get-Zeit $_.zeit) -ge $grenze -and (-not $_.repo -or [string]$_.repo -eq $Repo) })
        $fehlerZ = @($zeilen | Where-Object { $_.fehler })
        $zeilen = @($zeilen | Where-Object { -not $_.fehler })
        $alle = $zeilen.Count
        $zeilen = @($zeilen | Where-Object { -not $_.unvollstaendig })
        "Protokoll $log ($Repo), letzte $Tage Tage: $($zeilen.Count) Urteile, $(@($zeilen | ForEach-Object { $_.session } | Select-Object -Unique).Count) Sessions; nicht gewertet (Session unvollstaendig gelesen): $($alle - $zeilen.Count); eigene Fehler der Sperre: $($fehlerZ.Count)"
        foreach ($kopf in @($false, $true)) {
            $teilmenge = @($zeilen | Where-Object { [bool]$_.kopflos -eq $kopf })
            if (-not $teilmenge.Count) { continue }
            "  {0}:" -f $(if ($kopf) { 'Kopflose Routinen' } else { 'Sessions' })
            foreach ($g in ($teilmenge | Group-Object regel)) {
                $ok = @($g.Group | Where-Object { $_.gelesen }).Count
                $teil = @($g.Group | Where-Object { $_.lesestatus -eq 'teilweise' }).Count
                $gesperrt = @($g.Group | Where-Object { $_.gesperrt }).Count
                "    {0}: voll gelesen {1} von {2}, teilweise {3}, nicht gelesen {4}, davon gesperrt {5}" -f $g.Name, $ok, $g.Count, $teil, ($g.Count - $ok), $gesperrt
            }
        }
        $not = @($zeilen | Where-Object { $_.notausgang }).Count
        if ($not) { "  Notausgang: $not Handlung(en) nach $maxSperren Sperren durchgelassen; die Sperre hat das Lesen nicht erkannt." }
        $dauer = @($zeilen | ForEach-Object { [double]$_.dauer_ms } | Sort-Object)
        if ($dauer.Count) { "  Laufzeit je Aufruf: Median {0:0} ms, Maximum {1:0} ms" -f $dauer[[int][math]::Floor($dauer.Count / 2)], $dauer[-1] }
        exit 0
    }

    # Sperr-Betrieb
    $uhr = [Diagnostics.Stopwatch]::StartNew()
    $modus = [string]$k.cfg.modus
    if ($modus -eq 'test' -and $env:LEO_PFLICHT_MODUS -eq 'scharf') { $modus = 'scharf' }
    if ($modus -ne 'test' -and $modus -ne 'scharf') { exit 0 }
    $roh = (New-Object System.IO.StreamReader([Console]::OpenStandardInput(), (New-Object System.Text.UTF8Encoding($false)))).ReadToEnd()
    $ein = $roh | ConvertFrom-Json
    $tp = [string]$ein.transcript_path
    $sid = [string]$ein.session_id
    if (-not $sid) { exit 0 }
    $name = [string]$ein.tool_name
    $istStop = ([string]$ein.hook_event_name -eq 'Stop')
    $text = ''
    if ($istStop) {
        # Nur eine Schlussantwort, auf die eine Antwortregel passt, und nie ein zweites Mal hintereinander
        if ([bool]$ein.stop_hook_active) { exit 0 }
        $text = [string]$ein.last_assistant_message
        $antwortRegeln = @($k.cfg.antwort | Where-Object { $_ -and $text -and -not @($_.alle | Where-Object { $text -notmatch $_ }).Count })
        if (-not $antwortRegeln.Count) { exit 0 }
        $name = 'Stop'
    } elseif ($name -notin @('Write', 'Edit', 'MultiEdit', 'NotebookEdit', 'Bash', 'PowerShell')) {
        # Read, Grep, Glob, mcp__: ohne passende Regel sofort weiter, das Transkript bleibt ungelesen
        if (-not @($k.cfg.werkzeuge | Where-Object { $_ -and (Test-Werkzeugregel $_ $name $ein.tool_input $k) }).Count) { exit 0 }
    }
    $subagent = [bool]($ein.agent_id)

    [void][IO.Directory]::CreateDirectory($StandDir)
    # Eigener Stand je Kopie der Sperre: Im Repo laufen der Eintrag des Projekts und der des Profils nebeneinander
    $sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($PSScriptRoot + '|' + $Repo))
    $standPfad = Join-Path $StandDir (($sid -replace '[^A-Za-z0-9-]', '') + '-' + [BitConverter]::ToString($sha, 0, 4).Replace('-', '').ToLowerInvariant() + '.json')
    if (-not (Test-Path -LiteralPath $standPfad)) {
        $grenze = (Get-Date).AddDays(-14)
        Get-ChildItem -LiteralPath $StandDir -Filter '*.json' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $grenze } | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    # Gleichzeitige Aufrufe einer Session teilen sich die Zustandsdatei; ein Mutex reiht sie, sonst geht ein Stand verloren
    $reihe = New-Object System.Threading.Mutex($false, ('Local\leo-pflicht-' + [IO.Path]::GetFileNameWithoutExtension($standPfad)))
    try { if (-not $reihe.WaitOne(8000)) { throw 'Zustand der Session ist seit acht Sekunden belegt' } } catch [System.Threading.AbandonedMutexException] { }
    $stand = Read-Stand $standPfad

    # Neue Transkriptzeilen seit dem letzten Lesestand, nur bis zum letzten vollstaendigen Zeilenende
    if ($tp -and (Test-Path -LiteralPath $tp)) {
        $fs = [IO.File]::Open($tp, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt $stand.offset) { $stand = New-Stand }
            if (($fs.Length - $stand.offset) -gt $maxNeu) { $stand.unvollstaendig = $true; $stand.offset = $fs.Length }
            $laenge = [int]($fs.Length - $stand.offset)
            $puffer = New-Object byte[] $laenge
            [void]$fs.Seek($stand.offset, 'Begin')
            $gel = 0
            while ($gel -lt $laenge) { $n = $fs.Read($puffer, $gel, $laenge - $gel); if ($n -le 0) { break }; $gel += $n }
        } finally { $fs.Dispose() }
        $ende = [Array]::LastIndexOf($puffer, [byte]10)
        if ($ende -ge 0) {
            $text = [Text.Encoding]::UTF8.GetString($puffer, 0, $ende + 1)
            $stand.offset = $stand.offset + $ende + 1
            $ereignisse = Get-Ereignisse ($text -split "`n")
            if ($script:verlaufErkannt) { $stand.verlauf = $true }
            if ($script:letzterZug) { $stand.zug = $script:letzterZug }
            foreach ($c in $ereignisse) {
                if ($c.kompakt) { Reset-Kompakt $stand $c.behalten; continue }
                if ($c.ergebnis) { Add-Ergebnis $c.ergebnis $stand; continue }
                Add-Lesung $c $stand $k
            }
        }
    }

    # Ohne lesbaren Verlauf kann das Modell nicht belegen, dass es gelesen hat: dann nur protokollieren
    $scharf = ($modus -eq 'scharf') -and -not $subagent -and -not $stand.unvollstaendig -and $stand.verlauf
    $urteile = if ($istStop) { @(foreach ($r in $antwortRegeln) { if (-not @($r.statt | Where-Object { $_ -and (Get-Lesestatus $_.ToLowerInvariant() $stand $k).status -eq 'voll' }).Count) { Get-RegelUrteil $r 'antwort' $stand $k (-not $scharf) } }) } else { @(Get-Urteile $name $ein.tool_input $stand $k (-not $scharf)) }
    $urteile = @($urteile | Where-Object { $_ })
    $sperre = @($urteile | Where-Object { -not $_.gelesen })
    foreach ($u in @($urteile | Where-Object { $_.gelesen })) { $schl = $u.regel + '|' + $u.pflicht; $stand.sperren.Remove($schl); $stand.sperrZug.Remove($schl) }
    if ($scharf -and $sperre.Count) {
        foreach ($u in $sperre) {
            $schl = $u.regel + '|' + $u.pflicht
            $gz = $stand.sperrZug[$schl]
            if ($stand.zug -and $gz -and $gz.zug -eq $stand.zug -and [int]$gz.n -lt $maxJeZug) { $gz.n = [int]$gz.n + 1; continue }
            if ([int]$stand.sperren[$schl] -ge $maxSperren) { $u.notausgang = $true } else { $stand.sperren[$schl] = [int]$stand.sperren[$schl] + 1; $stand.sperrZug[$schl] = @{ zug = [string]$stand.zug; n = 1 } }
        }
        $sperre = @($sperre | Where-Object { -not $_.notausgang })
    }
    Save-Stand $stand $standPfad
    $reihe.ReleaseMutex()

    if ($urteile.Count -gt 0) {
        $kopflos = ($env:LEO_KOPFLOS -eq '1')
        $zeit = (Get-Date).ToUniversalTime().ToString('o')
        $ms = [math]::Round($uhr.Elapsed.TotalMilliseconds)
        $zeilen = @(foreach ($u in $urteile) {
            ([ordered]@{ zeit = $zeit; repo = $Repo; session = $sid; modus = $modus; subagent = $subagent; kopflos = $kopflos; werkzeug = $name
                         regel = $u.regel; ziel = $u.ziel; pflicht = $u.pflicht; lesestatus = $u.lesestatus; gelesen = [bool]$u.gelesen
                         gesperrt = ($scharf -and -not $u.gelesen -and -not $u.notausgang); notausgang = [bool]$u.notausgang; pflicht_kb = $u.pflicht_kb; unvollstaendig = [bool]$stand.unvollstaendig
                         kompaktiert = [int]$stand.kompaktiert; dauer_ms = $ms }) | ConvertTo-Json -Compress })
        Write-Protokoll $zeilen
    }
    if ($scharf -and $sperre.Count -gt 0) {
        $grundText = (Get-Sperrtext $sperre[0]) + (Get-Weitere $sperre)
        if ($istStop) {
            $grundText = $grundText.Replace('Danach denselben Aufruf wiederholen.', 'Danach die ganze Antwort nach dieser Datei ueberarbeitet neu schreiben, vollstaendig, ohne die Sperre zu erwaehnen.')
            @{ decision = 'block'; reason = $grundText } | ConvertTo-Json -Depth 5 -Compress
        } else { Write-Deny $grundText }
    }
    exit 0
} catch {
    $fehler = $_
    if ($env:LEO_HOOK_DEBUG) { [Console]::Error.WriteLine("FEHLER Zeile $($fehler.InvocationInfo.ScriptLineNumber): $($fehler.Exception.Message)") }
    if ($hookBetrieb) {
        try { Write-Protokoll @(([ordered]@{ zeit = (Get-Date).ToUniversalTime().ToString('o'); repo = $Repo; fehler = [string]$fehler.Exception.Message; zeile = $fehler.InvocationInfo.ScriptLineNumber }) | ConvertTo-Json -Compress) } catch { }
        # im scharfen Modus sperrt ein eigener Fehler den Mailversand, alles andere laeuft weiter
        if ($modus -eq 'scharf' -and $roh -match 'gmail-senden') { Write-Deny 'Pflichtlektuere-Sperre konnte nicht pruefen (eigener Fehler, protokolliert); der Mailversand bleibt deshalb gesperrt. Der Person melden; Fehlersuche mit LEO_HOOK_DEBUG=1.' }
    }
    exit 0
}
