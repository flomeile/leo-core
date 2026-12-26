# eigene-regeln-pruefen.ps1
# Zweck: Beweist nach einem Update, dass nichts verloren ging, was der Besitzer selbst in seine AGENTS.md geschrieben
# hat (seit 7.0, Skill leo-mechanik-update, Schritt 5c). Seit 7.0 ist die AGENTS.md in Kern und Regelmodule geteilt; ein
# Vergleich Datei gegen Datei sagt dort nichts mehr. Verglichen wird deshalb Satz fuer Satz:
#   eigener Satz    steht in der AGENTS.md vor dem Update, aber nicht in der Fassung des Grundgeruests von damals
#   geaendert       ein Satz des Grundgeruests fehlte beim Besitzer (geloescht oder umformuliert)
# Fuer jeden eigenen Satz nennt das Skript die Datei, in der er heute steht: AGENTS.md, MEIN-SYSTEM.md oder ein Modul.
# Nur lesend: eine Zeile Ausgabe je Satz, geschrieben wird nichts.
#
# AUFRUF im Repo, immer mit dem Commit von vor dem Update; die Version steht in dessen MEIN-SYSTEM.md:
#   powershell -NoProfile -ExecutionPolicy Bypass -File 00_INDEX\scripts\eigene-regeln-pruefen.ps1 -Stand <Commit aus Schritt 1>
#   ... -Von v6.7     wenn die Version dort nicht lesbar ist
# Ohne -Stand gilt HEAD. Traegt der Stand schon die Version der neuen AGENTS.md (nach dem Commit, oder ein Backup lief
# mitten im Update), gaebe es nichts zu vergleichen; dann endet das Skript mit 2 statt mit einem falschen "alles da".
# Der Abschnitt 3 der MEIN-SYSTEM.md zaehlt nicht als Fundort: Dort steht nur, WAS angepasst ist, es wirkt nicht als Regel.
# Exitcode: 0 nichts fehlt, 1 mindestens ein eigener Satz fehlt, 2 nicht pruefbar.
# PFLICHT nach jeder Aenderung: eigene-regeln-pruefen-tests.ps1 unter pwsh und mit -Exe powershell.
# ASCII-only: laeuft unter Windows PowerShell 5.1 und PowerShell 7 (Windows, macOS, Linux).
param([string]$Stand = 'HEAD', [string]$Von = '', [string]$Repo = '')

$utf8 = New-Object System.Text.UTF8Encoding($false)
try { [Console]::OutputEncoding = $utf8 } catch { }
if (-not $Repo) { $Repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }

# Git-Inhalt immer als UTF-8 lesen: Ueber die Pipeline verstuemmelt PowerShell 5.1 die Umlaute.
function Get-GitText([string]$rev, [string]$datei) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = '-C "' + $Repo + '" show "' + $rev + ':' + $datei + '"'
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.StandardOutputEncoding = $utf8
    $p = [System.Diagnostics.Process]::Start($psi)
    $fehlerText = $p.StandardError.ReadToEndAsync()
    $text = $p.StandardOutput.ReadToEnd(); $p.WaitForExit(); [void]$fehlerText.Result
    if ($p.ExitCode -ne 0) { return $null }
    return $text
}
function Get-Glatt([string]$t) { return (($t -replace '[\s\uFEFF]+', ' ').Trim()) }
# Automatisch erzeugte Bloecke und das Frontmatter gehoeren niemandem und zaehlen nicht.
function Get-Saetze([string]$t) {
    $t = $t.Replace("`r`n", "`n").TrimStart([char]0xFEFF)
    $t = [regex]::Replace($t, '\A---\n[\s\S]*?\n---\n', '')
    $t = [regex]::Replace($t, '<!--\s*AUTO:([A-Z_-]+):BEGIN\s*-->[\s\S]*?<!--\s*AUTO:\1:END\s*-->', '')
    foreach ($zeile in ($t -split "`n")) {
        $z = ($zeile -replace '^\s*(?:[-*+]|\d+\.|>|#+)\s+', '')
        foreach ($s in [regex]::Split($z, '(?<=[.!?:])\s+')) { $g = Get-Glatt $s; if ($g.Length -ge 4 -and $g -match '\w{2}') { $g } }
    }
}

$rxVersion = '(?m)^\|\s*Eingespielte Version\s*\|\s*v?(\d+\.\d+)\s*\|'
if (-not $Von) {
    $ms = Get-GitText $Stand 'MEIN-SYSTEM.md'
    if ($ms -and $ms -match $rxVersion) { $Von = 'v' + $Matches[1] }
    else { "Nicht pruefbar: In MEIN-SYSTEM.md (Stand $Stand) steht keine lesbare Version. Mit -Von vX.Y erneut ausfuehren."; exit 2 }
}
$damals = Get-GitText $Von 'AGENTS.md'
$vorher = Get-GitText $Stand 'AGENTS.md'
if ($null -eq $damals) { "Nicht pruefbar: Die AGENTS.md der Version $Von ist nicht erreichbar (git fetch upstream --tags)."; exit 2 }
if ($null -eq $vorher) { "Nicht pruefbar: Im Stand $Stand liegt keine AGENTS.md."; exit 2 }
# Verglichen wird die Zeile version: im Kopf der AGENTS.md; jede Fassung des Grundgeruests traegt ihre eigene.
$rxKopf = '(?m)^version:[ \t]*(\S+)'
$agHeute = Join-Path $Repo 'AGENTS.md'
$vHeute = if (Test-Path -LiteralPath $agHeute) { [regex]::Match([System.IO.File]::ReadAllText($agHeute, $utf8), $rxKopf).Groups[1].Value } else { '' }
$vStand = [regex]::Match($vorher, $rxKopf).Groups[1].Value
if (-not $vStand -or -not $vHeute) { "Nicht pruefbar: Im Kopf der AGENTS.md (heute oder im Stand $Stand) fehlt die Zeile version:. Trag sie ein und fuehre das Skript erneut aus."; exit 2 }
if ($vStand -eq $vHeute) { "Nicht pruefbar: Die AGENTS.md traegt heute dieselbe Version $vHeute wie im Stand $Stand. Ist das Update schon eingespielt, mit -Stand <Commit von vor dem Update> erneut ausfuehren."; exit 2 }

$orte = @('AGENTS.md', 'MEIN-SYSTEM.md')
$modulOrdner = Join-Path (Join-Path $Repo '10_System') 'Regeln'
$orte += @(Get-ChildItem -LiteralPath $modulOrdner -Filter '*.md' -File -ErrorAction SilentlyContinue | ForEach-Object { '10_System/Regeln/' + $_.Name })
$orte += @(Get-ChildItem -LiteralPath $Repo -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + '/AGENTS.md' })   # Themenordner
$heute = [ordered]@{}
foreach ($o in $orte) {
    $p = Join-Path $Repo $o; if (-not (Test-Path -LiteralPath $p)) { continue }
    $t = [System.IO.File]::ReadAllText($p, $utf8)
    if ($o -eq 'MEIN-SYSTEM.md') { $t = [regex]::Replace($t, '(?ms)^## 3\..*?(?=^## |\z)', '') }
    $heute[$o] = Get-Glatt $t
}
# Stand der Satz schon vor dem Update auch in einer lokalen AGENTS.md, belegt sie nicht, dass er im Kern noch da ist.
$lokalVorher = @{}
foreach ($o in @($heute.Keys | Where-Object { $_ -like '*/AGENTS.md' })) { $lokalVorher[$o] = Get-Glatt ([string](Get-GitText $Stand $o)) }
$kurzBis = 20   # ein so kurzer Eintrag kann zufaellig anderswo stehen

$damalsGlatt = Get-Glatt $damals; $vorherGlatt = Get-Glatt $vorher
$eigene = @(Get-Saetze $vorher | Where-Object { -not $damalsGlatt.Contains($_) } | Select-Object -Unique)
$weg = @(Get-Saetze $damals | Where-Object { -not $vorherGlatt.Contains($_) } | Select-Object -Unique)

$fehlt = 0; $kurz = 0; $wieder = 0
if (-not $eigene.Count) { "Keine eigenen Saetze in der AGENTS.md vor dem Update (Stand $Stand, verglichen mit $Von)." }
foreach ($s in $eigene) {
    $in = @($heute.Keys | Where-Object { $heute[$_].Contains($s) -and -not ($lokalVorher.ContainsKey($_) -and $lokalVorher[$_].Contains($s)) })
    if (-not $in.Count) { $fehlt++; "FEHLT: $s" }
    elseif ($s.Length -lt $kurzBis) { $kurz++; "KURZ, sieh selbst nach, ob es dieser Eintrag ist ($($in -join ', ')): $s" }
    else { "steht in $($in -join ', '): $s" }
}
foreach ($s in $weg) {
    $in = @($heute.Keys | Where-Object { $heute[$_].Contains($s) })
    if ($in.Count) { $wieder++; "vom Besitzer geloescht oder umformuliert, steht wieder in $($in -join ', '): $s" }
}
""
if ($wieder) { "$wieder Saetze, die der Besitzer geloescht oder umformuliert hatte, stehen wieder da (oben): am neuen Ort nachziehen." }
if ($kurz) { "$kurz kurze Eintraege selbst nachsehen (oben)." }
if ($fehlt) { "$fehlt von $($eigene.Count) eigenen Saetzen FEHLEN."; exit 1 }
"Alle $($eigene.Count) eigenen Saetze sind noch da."
exit 0
