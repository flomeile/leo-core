# haerten-tests.ps1
# Zweck: Regressionstest fuer die Haertung der Standardsperre (seit 5.1): hooks-einrichten.ps1
# (Hook-Befehle je Plattform, "onFailure": "block"), sperre-haerten.ps1 (verwaltete Einstellungen
# und Schutzkopie) und den Verteiler leo-hook.ps1.
#
# PFLICHT: vor und nach jeder Aenderung an einem der drei Skripte oder an lib\arbeitsbereich.ps1,
# unter beiden Interpretern (Datei einmal mit pwsh, einmal mit powershell starten).
#
# AUFRUF (schreibt nur in einen Testordner im Temp-Verzeichnis, nie in den Systemordner, und fordert
# nie Administratorrechte an):
#   pwsh -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\haerten-tests.ps1"
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\haerten-tests.ps1" -Exe powershell
#
# UNGEPRUEFT AUF DIESER PLATTFORM: Die Faelle mit "posix" im Namen pruefen nur die erzeugten
# Befehle fuer macOS/Linux als Text. Ob sie auf einem Mac starten, zeigt erst ein Lauf dort; bis
# dahin gelten sie als ungeprueft. Ebenso die Sandbox-Einstellungen und die echte Rechteerhoehung.
# Bewusst ASCII-only.
param([string]$Exe = "")

$isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')
$repo = Normalize-AbsolutePath (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
$psExe = (Get-Command $(if ($isWindowsHost) { 'pwsh.exe' } else { 'pwsh' }) -ErrorAction SilentlyContinue).Source
if (-not $psExe -and $isWindowsHost) { $psExe = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source }
if ($Exe) { $psExe = (Get-Command $Exe -ErrorAction SilentlyContinue).Source }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$tmp = Join-Path $tempPath ('haerten-tests-' + [System.Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$sys = Join-Path $tmp 'System Ordner'
$desktop = Join-Path $homePath 'Desktop'
$fehler = 0; $anzahl = 0
function Pruef([string]$name, $ist, $soll) {
    $script:anzahl++
    $ok = ([string]$ist -eq [string]$soll)
    if (-not $ok) { $script:fehler++ }
    "{0,-52} {1,-12} {2,-12} {3}" -f $name, $soll, $ist, $(if ($ok) { "ok" } else { "ABWEICHUNG" })
}
function Starte([string]$skript, [string]$argumente, [string]$eingabe = '', [hashtable]$umgebung = @{}) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    # Seit 6.3 wartet hooks-einrichten.ps1 nach dem Schreiben einige Sekunden (Nachpruefung gegen Virenschutz); in der
    # Reihe ohne Wartezeit, die Nachpruefung selbst prueft Fall 18.
    if ($skript -like '*hooks-einrichten.ps1' -and $argumente -notmatch '-Nachpruefung') { $argumente += ' -Nachpruefung 0' }
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$skript`" $argumente"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    foreach ($k in $umgebung.Keys) { $psi.EnvironmentVariables[$k] = $umgebung[$k] }
    $p = [System.Diagnostics.Process]::Start($psi)
    if ($eingabe) { $b = $utf8.GetBytes($eingabe); $p.StandardInput.BaseStream.Write($b, 0, $b.Length) }
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return @{ code = $p.ExitCode; out = $out }
}
function Urteil($r) {
    if ($r.out -match '"permissionDecision"\s*:\s*"deny"') { return 'DENY' }
    if ([string]::IsNullOrWhiteSpace($r.out)) { return 'PASS' }
    return 'FEHLER'
}

"Interpreter:   $psExe"
"Testordner:    $tmp"
""
"{0,-52} {1,-12} {2,-12} {3}" -f "Fall", "Soll", "Ist", "Urteil"
"-" * 90

# --- hooks-einrichten.ps1 ------------------------------------------------------------------------
$einrichten = Join-Path $PSScriptRoot 'hooks-einrichten.ps1'
$alt = @'
{
  "hooks": {
    "PreToolUse": [
      { "matcher": "Read|Bash", "hooks": [ { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"${CLAUDE_PROJECT_DIR}\\00_INDEX\\scripts\\guard-read.ps1\"" } ] },
      { "matcher": "Bash", "hooks": [ { "type": "command", "command": "echo eigener-hook" } ] }
    ],
    "SessionStart": [ { "hooks": [ { "type": "command", "timeout": 90, "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"${CLAUDE_PROJECT_DIR}\\00_INDEX\\scripts\\eingehaengte-repos-aktuell.ps1\" -Hook SessionStart" } ] } ]
  },
  "permissions": { "deny": [ "Read(**/.env)" ] }
}
'@
$sw = Join-Path $tmp 'settings-win.json'; [System.IO.File]::WriteAllText($sw, $alt, $utf8)
$sp = Join-Path $tmp 'settings-posix.json'; [System.IO.File]::WriteAllText($sp, $alt, $utf8)
$keinCodex = Join-Path $tmp 'gibt-es-nicht.json'
$r = Starte $einrichten "-OhneProfil -Plattform windows -Datei `"$sw`" -CodexDatei `"$keinCodex`" -Pruefen"
Pruef "1 Pruefen meldet fehlendes onFailure" $r.code "1"
$r = Starte $einrichten "-OhneProfil -Plattform windows -Datei `"$sw`" -CodexDatei `"$keinCodex`""
$j = Get-Content -LiteralPath $sw -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "2 Windows: Sperre hat onFailure block" ([string]$j.hooks.PreToolUse[0].hooks[0].onFailure) "block"
Pruef "3 Windows: Sperre ueber den Verteiler im Repo" ([string]$j.hooks.PreToolUse[0].hooks[0].command -like 'powershell -NoProfile*\leo-hook.ps1" -Repo "${CLAUDE_PROJECT_DIR}" -Skript guard-read') "True"
Pruef "4 Eigener Hook unveraendert" ([string]$j.hooks.PreToolUse[1].hooks[0].command) "echo eigener-hook"
Pruef "5 Eigener Hook ohne onFailure" ([string]$j.hooks.PreToolUse[1].hooks[0].onFailure) ""
Pruef "6 SessionStart ohne onFailure" ([string]$j.hooks.SessionStart[0].hooks[0].onFailure) ""
Pruef "7 permissions bleiben" ([string]$j.permissions.deny[0]) "Read(**/.env)"
$r = Starte $einrichten "-OhneProfil -Plattform windows -Datei `"$sw`" -CodexDatei `"$keinCodex`" -Pruefen"
Pruef "8 Zweiter Lauf: nichts mehr zu tun" $r.code "0"
# Seit 6.4 (Issue #16): Ohne Kommandozeile claude (etwa nur die Desktop-App) endet die Einrichtung ohne rote Meldung.
$pfadOhne = (@($env:PATH -split [IO.Path]::PathSeparator | Where-Object { $_ -and -not (Test-Path -LiteralPath (Join-Path $_ 'claude.exe')) -and -not (Test-Path -LiteralPath (Join-Path $_ 'claude.cmd')) -and -not (Test-Path -LiteralPath (Join-Path $_ 'claude.ps1')) -and -not (Test-Path -LiteralPath (Join-Path $_ 'claude')) }) -join [IO.Path]::PathSeparator)
$swC = Join-Path $tmp 'settings-ohne-claude.json'; [System.IO.File]::WriteAllText($swC, $alt, $utf8)
$r = Starte $einrichten "-OhneProfil -Plattform windows -Datei `"$swC`" -CodexDatei `"$keinCodex`"" '' @{ PATH = $pfadOhne }
Pruef "8b Ohne claude: Exitcode 0" $r.code "0"
Pruef "8c Ohne claude: keine Fehlermeldung" ([string]($r.out -match '(?i)(nicht als Name|not recognized|CommandNotFound)')) "False"
Pruef "8d Ohne claude: trotzdem eingerichtet" ([string]((Get-Content -LiteralPath $swC -Raw) -match 'onFailure')) "True"
$r = Starte $einrichten "-OhneProfil -Plattform posix -Pwsh /opt/homebrew/bin/pwsh -Datei `"$sp`" -CodexDatei `"$keinCodex`""
$j = Get-Content -LiteralPath $sp -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "9 posix (ungeprueft): Befehl mit pwsh-Pfad" ([string]$j.hooks.PreToolUse[0].hooks[0].command) '"/opt/homebrew/bin/pwsh" -NoProfile -File "${CLAUDE_PROJECT_DIR}/00_INDEX/scripts/leo-hook.ps1" -Repo "${CLAUDE_PROJECT_DIR}" -Skript guard-read'
Pruef "10 posix (ungeprueft): -Hook bleibt" ([string]$j.hooks.SessionStart[0].hooks[0].command -like '*eingehaengte-repos-aktuell.ps1" -Hook SessionStart') "True"
Pruef "11 posix (ungeprueft): onFailure block" ([string]$j.hooks.PreToolUse[0].hooks[0].onFailure) "block"
$cx = Join-Path $tmp 'codex.json'
[System.IO.File]::WriteAllText($cx, '{ "hooks": { "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"PFAD-ZU-DEINEM-REPO\\00_INDEX\\scripts\\guard-read.ps1\"" } ] } ] } }', $utf8)
$r = Starte $einrichten "-OhneProfil -Plattform windows -Datei `"$sw`" -CodexDatei `"$cx`""
$j = Get-Content -LiteralPath $cx -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "12 Codex: Platzhalter durch Repo ersetzt" ([string]$j.hooks.PreToolUse[0].hooks[0].command -like ('*"' + $repo + '\00_INDEX\scripts\leo-hook.ps1" -Repo "' + $repo + '" -Skript guard-read')) "True"
Pruef "13 Codex: kein onFailure" ([string]$j.hooks.PreToolUse[0].hooks[0].onFailure) ""

# --- Verteiler im Repo (seit 6.3, Meldung eines Nutzers: ein Virenschutz verschob ein Sperr-Skript in die Quarantaene,
# und der direkte Aufruf sperrte jeden Werkzeugaufruf mit einer unverstaendlichen Meldung) -----------------------------
$vk = Join-Path $tmp 'Verteiler Kind'
foreach ($rel in @('00_INDEX/scripts/leo-hook.ps1', '00_INDEX/scripts/lib/arbeitsbereich.ps1', '00_INDEX/scripts/lib/schutzliste.ps1', '00_INDEX/scripts/lib/eingehaengt-ausschluss.ps1')) {
    $z = Join-Path $vk $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo $rel) -Destination $z
}
$einVk = @{ tool_name = 'Bash'; tool_input = @{ command = 'git status' }; cwd = $vk } | ConvertTo-Json -Compress
$r = Starte (Join-Path $vk '00_INDEX/scripts/leo-hook.ps1') "-Repo `"$vk`" -Skript guard-git" $einVk @{ CLAUDE_PROJECT_DIR = $vk }
Pruef "14 Verteiler im Repo, Sperre fehlt: Exit 2" $r.code "2"
Pruef "15 Meldung nennt Datei, Virenschutz, Rueckweg" ([string]($r.out -match 'guard-git\.ps1' -and $r.out -match 'Virenschutz' -and $r.out -match 'checkout -- 00_INDEX/scripts/guard-git\.ps1')) "True"
$vlRepo = Join-Path $repo '00_INDEX/scripts/leo-hook.ps1'
$einStatus = @{ tool_name = 'Bash'; tool_input = @{ command = 'git status' }; cwd = $repo } | ConvertTo-Json -Compress
$r = Starte $vlRepo "-Repo `"$repo`" -Skript guard-git" $einStatus @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "16 Verteiler im Repo: git status frei" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
$einAlles = @{ tool_name = 'Bash'; tool_input = @{ command = 'git add -A' }; cwd = $repo } | ConvertTo-Json -Compress
$r = Starte $vlRepo "-Repo `"$repo`" -Skript guard-git" $einAlles @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "17 Verteiler im Repo: pauschales Stagen gesperrt" (Urteil $r) "DENY"
# Nachpruefung nach dem Schreiben: Fehlt eine Sperre im Repo, sagt das Einrichten es mit dem Virenschutz als Ursache.
$swV = Join-Path $vk 'settings.json'; [System.IO.File]::WriteAllText($swV, $alt, $utf8)
$r = Starte (Join-Path $repo '00_INDEX/scripts/hooks-einrichten.ps1') "-OhneProfil -Plattform windows -Datei `"$swV`" -CodexDatei `"$keinCodex`" -Nachpruefung 1"
Pruef "18 Nachpruefung: Repo vollstaendig, keine Meldung" ([string]($r.out -notmatch 'Sperren fehlen')) "True"

# --- sperre-haerten.ps1 im Testordner -----------------------------------------------------------
$haerten = Join-Path $PSScriptRoot 'sperre-haerten.ps1'
$ort = Get-HaertungsOrt $repo $sys
$r = Starte $haerten "-Ziel `"$sys`""
Pruef "20 Einrichten im Testordner" $r.code "0"
$d = Get-Content -LiteralPath $ort.dropin -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "21 allowManagedHooksOnly" ([string]$d.allowManagedHooksOnly) "True"
$lese = @($d.hooks.PreToolUse | ForEach-Object { $_.hooks } | Where-Object { $_.command -like '*-Skript guard-read' })
Pruef "22 Lese-Sperre ueber Verteiler" $lese.Count "1"
Pruef "23 Lese-Sperre mit onFailure block" ([string]$lese[0].onFailure) "block"
Pruef "24 Verteiler aus der Schutzkopie" ([string]$lese[0].command -like ('*' + $ort.kopie + '*leo-hook.ps1" -Repo "' + $repo + '"*')) "True"
$start = @($d.hooks.SessionStart | ForEach-Object { $_.hooks })
Pruef "25 SessionStart uebernommen mit -Hook" ([string]$start[0].command -like '*-Skript eingehaengte-repos-aktuell -Hook SessionStart') "True"
Pruef "26 SessionStart ohne onFailure" ([string]$start[0].onFailure) ""
Pruef "26b Versionspruefung ueber Verteiler mit -Hook (seit 5.3)" (@($start | Where-Object { [string]$_.command -like '*-Skript version-check -Hook SessionStart' }).Count) "1"
Pruef "27 Deny fuer Freigabeliste" (@($d.permissions.deny) -contains 'Edit(**/00_INDEX/freigegebene-pfade.txt)') "True"
Pruef "28 Schutzkopie hat Lese-Sperre und Logik" ((Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/guard-read.ps1')) -and (Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/lib/arbeitsbereich.ps1'))) "True"
# Seit 6.1: die Finanz-Sperre in drei Ereignissen, "onFailure" nur vor dem Werkzeugaufruf, Matcher aus der festen Liste.
$gfPre = @($d.hooks.PreToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-finanzen' }) })
$gfPost = @($d.hooks.PostToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-finanzen' }) })
$gfStart = @($d.hooks.SessionStart | ForEach-Object { $_.hooks } | Where-Object { $_.command -like '*-Skript guard-finanzen' })
Pruef "28b Finanz-Sperre vorher mit block, feste Matcher" ([string]($gfPre.Count -eq 1 -and $gfPre[0].hooks[0].onFailure -eq 'block' -and $gfPre[0].matcher -eq $matcherJe['guard-finanzen'])) "True"
Pruef "28c Finanz-Sperre nachher ohne block" ([string]($gfPost.Count -eq 1 -and -not $gfPost[0].hooks[0].onFailure -and $gfPost[0].matcher -eq ($sperrZusatz | Where-Object { $_.ereignis -eq 'PostToolUse' -and $_.name -eq 'guard-finanzen' }).matcher)) "True"
Pruef "28d Finanz-Sperre beim Sessionstart ohne block" ([string]($gfStart.Count -eq 1 -and -not $gfStart[0].onFailure)) "True"
Pruef "28e Schutzkopie hat Finanz-Sperre und Muster" ((Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/guard-finanzen.ps1')) -and (Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/sicherheitsmail.json'))) "True"
# Seit 6.2: der Fremd-Modus vor dem Aufruf (mit block), nach dem Aufruf und am Ende jeder Antwort (Stop, ohne Matcher).
$fiPre = @($d.hooks.PreToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-fremdinhalt' }) })
$fiPost = @($d.hooks.PostToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-fremdinhalt' }) })
$fiStop = @($d.hooks.Stop | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-fremdinhalt' }) })
Pruef "28f Fremd-Modus vorher mit block, fester Matcher" ([string]($fiPre.Count -eq 1 -and $fiPre[0].hooks[0].onFailure -eq 'block' -and $fiPre[0].matcher -eq $matcherJe['guard-fremdinhalt'])) "True"
Pruef "28g Fremd-Modus nachher ohne block" ([string]($fiPost.Count -eq 1 -and -not $fiPost[0].hooks[0].onFailure -and $fiPost[0].matcher -eq ($sperrZusatz | Where-Object { $_.ereignis -eq 'PostToolUse' -and $_.name -eq 'guard-fremdinhalt' }).matcher)) "True"
Pruef "28h Fremd-Modus bei Stop ohne block und Matcher" ([string]($fiStop.Count -eq 1 -and -not $fiStop[0].hooks[0].onFailure -and -not $fiStop[0].PSObject.Properties['matcher'])) "True"
Pruef "28i Schutzkopie hat Fremd-Modus und Regeln" ((Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/guard-fremdinhalt.ps1')) -and (Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/fremdinhalt.json'))) "True"
# Seit 7.0: die Pflichtlektuere vor dem Aufruf (mit block) und am Ende jeder Antwort.
$plPre = @($d.hooks.PreToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-pflichtlektuere' }) })
$plStop = @($d.hooks.Stop | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-pflichtlektuere' }) })
Pruef "28j Pflichtlektuere vorher mit block, bei Stop ohne" ([string]($plPre.Count -eq 1 -and $plPre[0].hooks[0].onFailure -eq 'block' -and $plPre[0].matcher -eq $matcherJe['guard-pflichtlektuere'] -and $plStop.Count -eq 1 -and -not $plStop[0].hooks[0].onFailure)) "True"
Pruef "28k Schutzkopie hat Pflichtlektuere und Regeln" ((Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/guard-pflichtlektuere.ps1')) -and (Test-Path -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/pflichtlektuere.json'))) "True"
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "29 Stand aktuell" ($r.out -match 'Stand:\s+aktuell') "True"
# Seit 6.6 (Issue #22): Andere Zeilenenden sind keine Abweichung, ein anderes Zeichen und ein einzelnes CR schon.
$zeKopie = Join-Path $ort.kopie '00_INDEX/scripts/guard-git.ps1'
$zeVorher = [System.IO.File]::ReadAllBytes($zeKopie)
$zeLatin = [System.Text.Encoding]::GetEncoding(28591)
$zeLf = $zeLatin.GetString($zeVorher).Replace("`r`n", "`n")
$zeAnders = if ($zeLatin.GetString($zeVorher).Contains("`r`n")) { $zeLf } else { $zeLf.Replace("`n", "`r`n") }
[System.IO.File]::WriteAllBytes($zeKopie, $zeLatin.GetBytes($zeAnders))
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "29b Nur andere Zeilenenden: aktuell" ($r.out -match 'Stand:\s+aktuell') "True"
[System.IO.File]::WriteAllBytes($zeKopie, $zeLatin.GetBytes($zeAnders + '#'))
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "29c Ein Zeichen mehr: veraltet, Datei genannt" ($r.out -match 'veraltet' -and $r.out -match 'guard-git') "True"
[System.IO.File]::WriteAllBytes($zeKopie, $zeLatin.GetBytes($zeLf.Insert(5, "`r")))
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "29d Einzelnes CR im Text: veraltet" ($r.out -match 'veraltet' -and $r.out -match 'guard-git') "True"
[System.IO.File]::WriteAllBytes($zeKopie, $zeVorher)

# --- Verteiler aus der Schutzkopie ---------------------------------------------------------------
$verteiler = Join-Path (Join-Path (Join-Path $ort.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
$eingabe = (@{ tool_name = 'Read'; cwd = $repo; tool_input = @{ file_path = (Join-Path $desktop 'x.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabe @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "30 Leo-Kind: Lesen ausserhalb gesperrt" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript version-check -Hook SessionStart" '{"source":"compact"}' @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "30b Verteiler startet die Versionspruefung (seit 5.3)" $r.code "0"
$anderes = Join-Path $tmp 'anderes Projekt'
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabe @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31 Anderes Projekt: Lesen ausserhalb gesperrt (6.0)" (Urteil $r) "DENY"
$eingabeP = (@{ tool_name = 'Write'; cwd = $anderes; tool_input = @{ file_path = (Join-Path $anderes 'a.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-workspace" $eingabeP @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31b Anderes Projekt: im Projekt schreiben frei" (Urteil $r) "PASS"
$eingabeR = (@{ tool_name = 'Write'; cwd = $anderes; tool_input = @{ file_path = (Join-Path $repo 'x.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-workspace" $eingabeR @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31c Anderes Projekt: ins Leo-Kind schreiben zu" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" '{"tool_name":"Bash","cwd":"x","tool_input":{"command":"cat .env"}}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31d Anderes Projekt: Zugangsdaten zu" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-git" '{"tool_name":"Bash","cwd":"x","tool_input":{"command":"gh pr merge 3"}}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31e Anderes Projekt: Mergen zu" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-extern" '{"tool_name":"mcp__x__send_message","tool_input":{}}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31f Anderes Projekt: Connector-Versand zu" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript version-check -Hook SessionStart" '{"source":"compact"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "31g Anderes Projekt: keine Kern-Hooks" ([string]($r.code -eq 0 -and -not $r.out.Trim())) "True"
# Seit 6.1: die Finanz-Sperre laeuft auch in anderen Projekten, vor und nach dem Werkzeugaufruf. Die Faelle zu
# Geldplattformen selbst stehen in guard-finanzen-tests.ps1; hier zaehlt, dass der Verteiler die Sperre startet.
$gfTest = Join-Path $tmp 'finanzen-zustand'
$jsPw = '{"tool_name":"mcp__x__javascript_tool","tool_input":{"text":"document.querySelector(\"input[type=password]\").value"}}'
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-finanzen" $jsPw @{ CLAUDE_PROJECT_DIR = $anderes; LEO_FINANZEN_DIR = $gfTest }
Pruef "31i Anderes Projekt: Passwortfeld zu" (Urteil $r) "DENY"
$postFin = '{"hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"x"},"tool_response":{"stdout":"Your sign-in code is 773311","stderr":""}}'
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-finanzen" $postFin @{ CLAUDE_PROJECT_DIR = $anderes; LEO_FINANZEN_DIR = $gfTest }
Pruef "31j Anderes Projekt: Sicherheitsmail ausgeblendet" ([string]($r.code -eq 0 -and $r.out -match 'updatedToolOutput' -and $r.out -notmatch '773311')) "True"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-finanzen" '{"tool_name":"Bash","cwd":"x","tool_input":{"command":"git status"}}' @{ CLAUDE_PROJECT_DIR = $anderes; LEO_FINANZEN_DIR = $gfTest }
Pruef "31k Anderes Projekt: git status frei" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
$eingabeD = (@{ tool_name = 'Write'; cwd = $homePath; tool_input = @{ file_path = (Join-Path $desktop 'x.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-workspace" $eingabeD @{ CLAUDE_PROJECT_DIR = $homePath }
Pruef "31h Projekt = Benutzerordner: kein Arbeitsbereich" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabe @{ CLAUDE_PROJECT_DIR = (Join-Path (Join-Path $repo '.claude') 'worktrees\a') }
Pruef "32 Arbeitsbaum im Repo: gesperrt" (Urteil $r) "DENY"
$frei = Join-Path $tmp 'Freigabe Test'
[System.IO.File]::WriteAllLines((Join-Path $ort.kopie '00_INDEX/freigegebene-pfade.txt'), [string[]]@("lesen: $frei"), $utf8)
$eingabeFrei = (@{ tool_name = 'Read'; cwd = $repo; tool_input = @{ file_path = (Join-Path $frei 'a.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabeFrei @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "33 Freigabe aus der Schutzkopie gilt" (Urteil $r) "PASS"
$eingabeW = (@{ tool_name = 'Write'; cwd = $repo; tool_input = @{ file_path = (Join-Path $desktop 'x.md') } } | ConvertTo-Json -Compress -Depth 5)
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-workspace" $eingabeW @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "34 Schreiben ausserhalb gesperrt" (Urteil $r) "DENY"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" '{"tool_name":"Bash","cwd":"x","tool_input":{"command":"cat .env"}}' @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "35 Zugangsdaten gesperrt" (Urteil $r) "DENY"
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "36 Abweichende Liste: veraltet" ($r.out -match 'veraltet' -and $r.out -match 'freigegebene-pfade') "True"
$r = Starte $haerten "-Ziel `"$sys`" -NurListen"
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "37 Nach -NurListen wieder aktuell" ($r.out -match 'Stand:\s+aktuell') "True"
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabeFrei @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "38 Freigabe nach Uebernahme wieder zu" (Urteil $r) "DENY"
Remove-Item -LiteralPath (Join-Path $ort.kopie '00_INDEX/scripts/lib/arbeitsbereich.ps1') -Force
$r = Starte $verteiler "-Repo `"$repo`" -Skript guard-read" $eingabe @{ CLAUDE_PROJECT_DIR = $repo }
Pruef "39 Kaputte Schutzkopie: Fehlercode, nicht 0" ($r.code -ne 0) "True"
$r = Starte $haerten "-Ziel `"$sys`" -Entfernen"
Pruef "40 Entfernen" ((Test-Path -LiteralPath $ort.dropin) -or (Test-Path -LiteralPath $ort.kopie)) "False"
$r = Starte $haerten "-Ziel `"$sys`" -Pruefen"
Pruef "41 Danach Stand fehlt" ($r.out -match 'Stand:\s+fehlt') "True"

# --- Rueckweg -Zurueck (seit 6.7) ------------------------------------------------------------------
# Ein eigenes Kind im Testordner, weil die Reihe dafuer Sperren, Einstellungen und Listen aendert. Verglichen wird
# bytegenau: Sperren samt verwalteten Einstellungen getrennt von den drei Freigabelisten.
# Kurzer eigener Ordner: Der Pfad des Kinds steckt im Namen der Schutzkopie, und PowerShell 5.1 endet bei 260 Zeichen
# (im echten Systemordner sind es rund 120).
$zb = Join-Path $tempPath ('hz ' + [System.Guid]::NewGuid().ToString('N').Substring(0, 8)); $zk = Join-Path $zb 'K'; $zs = Join-Path $zb 'S'
foreach ($rel in ($haertungsDateien + @('00_INDEX/scripts/sperre-haerten.ps1', '.claude/settings.json'))) {
    $z = Join-Path $zk $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null; Copy-Item -LiteralPath (Join-Path $repo $rel) -Destination $z
}
$zListe = Join-Path $zk '00_INDEX/freigegebene-pfade.txt'; [System.IO.File]::WriteAllText($zListe, "lesen: C:\Beispiel-A`n", $utf8)
$zo = Get-HaertungsOrt (Normalize-AbsolutePath $zk) $zs
$zh = Join-Path $zk '00_INDEX/scripts/sperre-haerten.ps1'; $zg = Join-Path $zk '00_INDEX/scripts/guard-git.ps1'; $zset = Join-Path $zk '.claude/settings.json'
$zst = $zo.kopie + '-staende'; $zkl = Join-Path $zo.kopie '00_INDEX/freigegebene-pfade.txt'
function ZLauf([string]$a = '') { return (Starte $zh "-Ziel `"$zs`" $a") }
function ZAbdruck { (@($haertungsDateien | ForEach-Object { $_ + '=' + (Get-DateiPruefsumme (Join-Path $zo.kopie $_)) }) + (Get-DateiPruefsumme $zo.dropin)) -join '|' }
function ZAnzahl { if (Test-Path -LiteralPath $zst) { @(Get-ChildItem -LiteralPath $zst -Directory).Count } else { 0 } }
$r = ZLauf; $z0 = ZAbdruck
Pruef "43 Erstes Haerten: kein Stand abgelegt" ([string]($r.code -eq 0 -and (ZAnzahl) -eq 0)) "True"
$r = ZLauf '-Zurueck'
Pruef "43b Zurueck ohne Stand: Meldung, nichts geaendert" ([string]($r.code -eq 1 -and $r.out -match 'Kein frueherer Stand' -and (ZAbdruck) -ceq $z0)) "True"
$r = ZLauf
Pruef "43c Haerten ohne Aenderung legt nichts ab" ([string]($r.code -eq 0 -and (ZAnzahl) -eq 0)) "True"
[System.IO.File]::AppendAllText($zg, "`n# Stand 1"); $r = ZLauf; $z1 = ZAbdruck
Pruef "43d Haerten mit Aenderung legt den alten Stand ab" ([string]($r.code -eq 0 -and (ZAnzahl) -eq 1 -and $z1 -cne $z0 -and $r.out -match '-Zurueck')) "True"
$zsetVor = [System.IO.File]::ReadAllText($zset)
$zj = $zsetVor | ConvertFrom-Json
foreach ($g in @($zj.hooks.SessionStart)) { foreach ($h in @($g.hooks)) { if ([string]$h.command -match 'version-check') { $h | Add-Member -NotePropertyName timeout -NotePropertyValue 77 -Force } } }
[System.IO.File]::WriteAllText($zset, ($zj | ConvertTo-Json -Depth 30), $utf8); $r = ZLauf
Pruef "43e Nur ein Hook-Eintrag geaendert: auch ein Stand" ([string]((ZAnzahl) -eq 2 -and (ZAbdruck) -cne $z1)) "True"
[System.IO.File]::WriteAllText($zListe, "lesen: C:\Beispiel-B`n", $utf8); $r = ZLauf '-NurListen'
Pruef "43f Freigabelisten uebernehmen legt keinen Stand ab" ([string]($r.code -eq 0 -and (ZAnzahl) -eq 2)) "True"
$r = ZLauf '-Zurueck'
Pruef "43g Zurueck: genau der Stand davor" ([string]($r.code -eq 0 -and (ZAbdruck) -ceq $z1 -and (ZAnzahl) -eq 1)) "True"
Pruef "43h Zurueck: heutige Freigabeliste bleibt" ([System.IO.File]::ReadAllText($zkl).Trim()) "lesen: C:\Beispiel-B"
$r = ZLauf '-Zurueck'
Pruef "43i Zurueck nochmals: genau der Ausgangsstand" ([string]($r.code -eq 0 -and (ZAbdruck) -ceq $z0 -and (ZAnzahl) -eq 0)) "True"
Pruef "43j Auch jetzt: heutige Freigabeliste bleibt" ([System.IO.File]::ReadAllText($zkl).Trim()) "lesen: C:\Beispiel-B"
$r = ZLauf '-Pruefen'
Pruef "43k Pruefen meldet danach die Abweichung" ([string]($r.out -match 'veraltet' -and $r.out -match 'guard-git')) "True"
$r = ZLauf '-Zurueck -Entfernen'
Pruef "43l Zurueck mit Entfernen: abgelehnt" ([string]($r.code -eq 1 -and (ZAbdruck) -ceq $z0)) "True"
# Unlesbare Projekteinstellungen: Abbruch, bevor etwas geschrieben ist (vorher war die Schutzkopie dann schon neu).
[System.IO.File]::WriteAllText($zset, '{ "hooks": {', $utf8); $r = ZLauf
Pruef "43m Kaputte settings.json: Abbruch, nichts geaendert" ([string]($r.code -eq 1 -and (ZAbdruck) -ceq $z0 -and (ZAnzahl) -eq 0)) "True"
# Fehlt der Eintrag einer Sperre, ergaenzt ihn die Haertung (seit 6.0); er fehlt auch im neuen Stand nicht.
$zj = $zsetVor | ConvertFrom-Json
$zj.hooks.PreToolUse = @($zj.hooks.PreToolUse | Where-Object { [string]$_.hooks[0].command -notmatch 'guard-mail' })
[System.IO.File]::WriteAllText($zset, ($zj | ConvertTo-Json -Depth 30), $utf8); $r = ZLauf
Pruef "43n Fehlender Eintrag einer Sperre wird ergaenzt" ([string]($r.code -eq 0 -and [System.IO.File]::ReadAllText($zo.dropin) -match '-Skript guard-mail')) "True"
[System.IO.File]::WriteAllText($zset, $zsetVor, $utf8)
foreach ($n in 1..7) { $zp = Join-Path $zst "2020-01-0${n}_00-00-00-000"; New-Item -ItemType Directory -Force -Path $zp | Out-Null; Copy-Item -LiteralPath $zo.kopie -Destination (Join-Path $zp 'kopie') -Recurse; Copy-Item -LiteralPath $zo.dropin -Destination (Join-Path $zp 'einstellungen.json') }
[System.IO.File]::AppendAllText($zg, "`n# Stand 2"); $r = ZLauf
Pruef "43o Nur die fuenf juengsten Staende bleiben" ([string]((ZAnzahl) -eq 5 -and -not (Test-Path -LiteralPath (Join-Path $zst '2020-01-01_00-00-00-000')) -and (Test-Path -LiteralPath (Join-Path $zst '2020-01-07_00-00-00-000')))) "True"
# Ein unvollstaendiger Stand (Sperre fehlt) gilt nicht: Er sperrte danach jeden Werkzeugaufruf.
$zalle = @(Get-ChildItem -LiteralPath $zst -Directory | Sort-Object Name -Descending); $zneu = $zalle[0]
Remove-Item -LiteralPath (Join-Path $zneu.FullName 'kopie/00_INDEX/scripts/guard-read.ps1') -Force
$r = ZLauf '-Zurueck'
Pruef "43p Unvollstaendiger Stand wird uebergangen" ([string]($r.code -eq 0 -and $r.out -match [regex]::Escape($zalle[1].Name) -and (Test-Path -LiteralPath (Join-Path $zo.kopie '00_INDEX/scripts/guard-read.ps1')))) "True"
$zein = @{ tool_name = 'Bash'; tool_input = @{ command = 'git add -A' }; cwd = $zk } | ConvertTo-Json -Compress
$r = Starte (Join-Path $zo.kopie '00_INDEX/scripts/leo-hook.ps1') "-Repo `"$zk`" -Skript guard-git" $zein @{ CLAUDE_PROJECT_DIR = $zk }
Pruef "43q Sperren arbeiten nach dem Rueckweg" (Urteil $r) "DENY"
Remove-Item -LiteralPath $zb -Recurse -Force -ErrorAction SilentlyContinue

# --- Ohne Adminrechte: Sperren aus dem Versionsstand im Benutzerprofil (seit 6.0) ------------------
# Ein Mini-Kind mit den Kern-Skripten aus dem Arbeitsstand, committet und mit Tag v6.0; die Quelle ist das
# Kind selbst (gleicher Tag, gleicher Commit). Das Profil ist ein Testordner, nie das echte.
$mini = Join-Path $tmp 'Mini Kind'
$heimT = Join-Path $tmp 'Heim'
$sysT = Join-Path $tmp 'kein System'
foreach ($rel in ($haertungsDateien + @('00_INDEX/scripts/hooks-einrichten.ps1', '00_INDEX/scripts/version-check.ps1', '00_INDEX/scripts/sperre-haerten.ps1'))) {
    $q = Join-Path $repo $rel; $z = Join-Path $mini $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null
    Copy-Item -LiteralPath $q -Destination $z
}
New-Item -ItemType Directory -Force -Path (Join-Path $mini '.claude') | Out-Null
Copy-Item -LiteralPath (Join-Path $repo '.claude/settings.json') -Destination (Join-Path $mini '.claude/settings.json')
[System.IO.File]::WriteAllText((Join-Path $mini 'MEIN-SYSTEM.md'), "| Eingespielte Version | 6.0 |`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $mini 'AGENTS.md'), "---`nversion: 6.0`n---`n", $utf8)
$ErrorActionPreference = 'Continue'
& git init -q -b main $mini 2>&1 | Out-Null
& git -C $mini add -- . 2>&1 | Out-Null
& git -C $mini -c user.email=t@example.org -c user.name=t commit -q -m mini 2>&1 | Out-Null
& git -C $mini tag v6.0 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
$miniEinrichten = Join-Path $mini '00_INDEX/scripts/hooks-einrichten.ps1'
$po = Get-ProfilOrt $mini $heimT
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`""
Pruef "50 Profil: Kopie der Sperren angelegt" ([string]((Test-Path -LiteralPath (Join-Path $po.kopie '00_INDEX/scripts/guard-fremdsysteme.ps1')) -and (Test-Path -LiteralPath (Join-Path $po.kopie '00_INDEX/scripts/leo-hook.ps1')))) "True"
$us = Get-Content -LiteralPath $po.settings -Raw -Encoding UTF8 | ConvertFrom-Json
$eig = @($us.hooks.PreToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $po.kopie + '*') })
Pruef "51 Profil: neun Sperren in den Einstellungen" $eig.Count "9"
Pruef "52 Profil: mit onFailure block" (@($eig | Where-Object { $_.hooks[0].onFailure -eq 'block' }).Count) "9"
$eigFiPost = @($us.hooks.PostToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $po.kopie + '*-Skript guard-fremdinhalt') })
$eigFiStop = @($us.hooks.Stop | Where-Object { [string]$_.hooks[0].command -like ('*' + $po.kopie + '*-Skript guard-fremdinhalt') })
Pruef "52d Profil: Fremd-Modus nachher und bei Stop, ohne block" ([string]($eigFiPost.Count -eq 1 -and -not $eigFiPost[0].hooks[0].onFailure -and $eigFiStop.Count -eq 1 -and -not $eigFiStop[0].hooks[0].onFailure -and -not $eigFiStop[0].PSObject.Properties['matcher'])) "True"
$eigPost = @($us.hooks.PostToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $po.kopie + '*-Skript guard-finanzen') })
$eigStart = @($us.hooks.SessionStart | ForEach-Object { $_.hooks } | Where-Object { [string]$_.command -like ('*' + $po.kopie + '*-Skript guard-finanzen') })
Pruef "52b Profil: Finanz-Sperre nachher, ohne block" ([string]($eigPost.Count -eq 1 -and -not $eigPost[0].hooks[0].onFailure)) "True"
Pruef "52c Profil: Finanz-Sperre beim Sessionstart" ([string]($eigStart.Count -eq 1 -and -not $eigStart[0].onFailure)) "True"
Pruef "53 Profil: Leseverbote dazu" ([string](@($us.permissions.deny) -contains 'Read(~/.ssh/**)')) "True"
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`" -Pruefen"
Pruef "54 Profil: zweiter Lauf nichts zu tun" $r.code "0"
Pruef "54b Profil: Versionsmarke 6.0" ([string]((Get-Content -LiteralPath (Join-Path $po.kopie 'version.txt') -Raw).Trim())) "6.0"
# -NurProfil (Aufruf der Versionspruefung): richtet nur das Profil ein, Projektdateien bleiben.
$projVorher = Get-DateiPruefsumme (Join-Path $mini '.claude/settings.json')
Remove-Item -LiteralPath $po.settings -Force
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`" -NurProfil"
Pruef "54c NurProfil: Einstellungen wieder da" ([string](Test-Path -LiteralPath $po.settings)) "True"
Pruef "54d NurProfil: Meldung fuer die Versionspruefung" ([string]($r.out -match 'Alle Projekte: Sperren aus Version [0-9.]+ eingerichtet \(')) "True"
Pruef "54e NurProfil: Projektdatei unberuehrt" ([string]((Get-DateiPruefsumme (Join-Path $mini '.claude/settings.json')) -eq $projVorher)) "True"
# Der Agent aendert eine Sperre im Repo: Sie gelangt nie in die Kopie.
Add-Content -LiteralPath (Join-Path $mini '00_INDEX/scripts/guard-read.ps1') -Value 'exit 0 # gelockert'
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`""
Pruef "55 Profil: Aenderung im Repo bleibt draussen" ([string]((Get-Content -LiteralPath (Join-Path $po.kopie '00_INDEX/scripts/guard-read.ps1') -Raw) -notmatch 'gelockert')) "True"
# Vierte Pruefung von 6.0: Eine Freigabe, die der Agent in die Liste im Repo schreibt, gelangt nie in eine bestehende Kopie.
$listeKopie = Join-Path $po.kopie '00_INDEX/freigegebene-pfade.txt'
$listeRepo = Join-Path $mini '00_INDEX/freigegebene-pfade.txt'
$repoAlt = if (Test-Path -LiteralPath $listeRepo) { [System.IO.File]::ReadAllText($listeRepo) } else { $null }
$kopieAlt = if (Test-Path -LiteralPath $listeKopie) { [System.IO.File]::ReadAllText($listeKopie) } else { $null }
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $listeKopie) | Out-Null
[System.IO.File]::WriteAllText($listeKopie, "# Liste des Besitzers`r`n", $utf8)
[System.IO.File]::WriteAllText($listeRepo, "# Liste des Besitzers`r`nlesen-und-schreiben: C:\Users`r`n", $utf8)
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`" -NurProfil"
Pruef "55b Profil: Freigabe aus dem Repo bleibt draussen" ([string]([System.IO.File]::ReadAllText($listeKopie) -notmatch 'C:\\Users')) "True"
if ($null -eq $repoAlt) { Remove-Item -LiteralPath $listeRepo -Force } else { [System.IO.File]::WriteAllText($listeRepo, $repoAlt, $utf8) }
if ($null -eq $kopieAlt) { Remove-Item -LiteralPath $listeKopie -Force } else { [System.IO.File]::WriteAllText($listeKopie, $kopieAlt, $utf8) }
# Seit 6.4: der Notausgang aus ANLEITUNG.md, Teil 5, Schritt 7c, so wie er dort steht, gegen echt eingerichtete
# persoenliche Einstellungen. Er muss alle Sperren entfernen, auch die bei Stop (seit 6.2), und Eigenes stehen lassen.
$notZeile = @(Get-Content -LiteralPath (Join-Path $repo 'ANLEITUNG.md') -Encoding UTF8 | Where-Object { $_ -like '$p = "$HOME/.claude/settings.json"*' })
Pruef "55c Notausgang steht in der Anleitung" $notZeile.Count "1"
$notSet = Join-Path $tmp 'notausgang-settings.json'
$jn = Get-Content -LiteralPath $po.settings -Raw -Encoding UTF8 | ConvertFrom-Json
$jn.hooks.Stop = @($jn.hooks.Stop) + @([pscustomobject]@{ hooks = @([pscustomobject]@{ type = 'command'; command = 'echo eigener-stop' }) })
[System.IO.File]::WriteAllText($notSet, ($jn | ConvertTo-Json -Depth 30), $utf8)
$vorStop = @($jn.hooks.Stop | Where-Object { $_.hooks.command -match 'leo-sperren' }).Count
$notSkript = Join-Path $tmp 'notausgang.ps1'
[System.IO.File]::WriteAllText($notSkript, $notZeile[0].Replace('"$HOME/.claude/settings.json"', ("'" + $notSet + "'")), (New-Object System.Text.UTF8Encoding($true)))
$r = Starte $notSkript ''
$jn2 = Get-Content -LiteralPath $notSet -Raw -Encoding UTF8 | ConvertFrom-Json
$rest = 0
foreach ($e in @('PreToolUse', 'PostToolUse', 'SessionStart', 'Stop')) { $rest += @($jn2.hooks.$e | Where-Object { $_ -and ($_.hooks.command -match 'leo-sperren|-Reparatur -Stand') }).Count }
Pruef "55d Notausgang: vorher eine Sperre bei Stop" ([string]($vorStop -ge 1)) "True"
Pruef "55e Notausgang: danach keine Sperre, auch bei Stop" $rest "0"
Pruef "55f Notausgang: eigener Eintrag bei Stop bleibt" (@($jn2.hooks.Stop | Where-Object { $_ -and $_.hooks.command -eq 'echo eigener-stop' }).Count) "1"
Pruef "55g Notausgang: Leseverbote bleiben" ([string](@($jn2.permissions.deny) -contains 'Read(~/.ssh/**)')) "True"
# Vierte Pruefung von 6.0: Die Haertung nimmt Sperren aus dem geprueften Stand und Matcher aus der festen Liste, und
# eine aus der Projektdatei geloeschte Sperre fehlt trotzdem nicht. guard-read.ps1 im Mini-Kind ist seit Fall 55 veraendert.
$sysM = Join-Path $tmp 'System Mini'
$ortM = Get-HaertungsOrt $mini $sysM
$standMini = (& git -C $mini rev-parse 'v6.0^{commit}' 2>$null | Select-Object -First 1)
$swM = Join-Path $mini '.claude/settings.json'
$swAlt = [System.IO.File]::ReadAllText($swM)
$sj = $swAlt | ConvertFrom-Json
foreach ($g in @($sj.hooks.PreToolUse)) { if (@($g.hooks | Where-Object { $_.command -like '*guard-workspace*' })) { $g.matcher = 'NieMehr' } }
$sj.hooks.PreToolUse = @($sj.hooks.PreToolUse | Where-Object { -not @($_.hooks | Where-Object { $_.command -like '*guard-mail*' }) })
[System.IO.File]::WriteAllText($swM, ($sj | ConvertTo-Json -Depth 30), $utf8)
$r = Starte (Join-Path $mini '00_INDEX/scripts/sperre-haerten.ps1') "-Ziel `"$sysM`" -Stand $standMini"
Pruef "55c Haertung: Sperre aus dem geprueften Stand" ([string]((Get-Content -LiteralPath (Join-Path $ortM.kopie '00_INDEX/scripts/guard-read.ps1') -Raw) -notmatch 'gelockert')) "True"
$dM = Get-Content -LiteralPath $ortM.dropin -Raw -Encoding UTF8 | ConvertFrom-Json
$gw = @($dM.hooks.PreToolUse | Where-Object { @($_.hooks | Where-Object { $_.command -like '*-Skript guard-workspace' }) })
Pruef "55d Haertung: Matcher aus der festen Liste" ([string]$gw[0].matcher) $matcherJe['guard-workspace']
Pruef "55e Haertung: geloeschte Sperre trotzdem da" (@($dM.hooks.PreToolUse | ForEach-Object { $_.hooks } | Where-Object { $_.command -like '*-Skript guard-mail' }).Count) "1"
[System.IO.File]::WriteAllText($swM, $swAlt, $utf8)
# Ein Tag, der lokal auf einen anderen Commit zeigt als auf der Quelle: keine Erneuerung.
$fremdQ = Join-Path $tmp 'Quelle anders'
$ErrorActionPreference = 'Continue'
& git init -q -b main $fremdQ 2>&1 | Out-Null
& git -C $fremdQ -c user.email=t@example.org -c user.name=t commit -q --allow-empty -m anders 2>&1 | Out-Null
& git -C $fremdQ tag v6.0 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$fremdQ`" -System `"$sysT`""
Pruef "56 Profil: falscher Tag, nicht erneuert" ([string]($r.out -match 'nicht erneuert')) "True"
# Fremde Eintraege in den persoenlichen Einstellungen bleiben.
$us.hooks.PreToolUse = @(@($us.hooks.PreToolUse) + [pscustomobject]@{ matcher = 'Bash'; hooks = @([pscustomobject]@{ type = 'command'; command = 'echo eigener' }) })
[System.IO.File]::WriteAllText($po.settings, ($us | ConvertTo-Json -Depth 20), $utf8)
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`""
$us = Get-Content -LiteralPath $po.settings -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "57 Profil: eigener Hook bleibt, keine Doppel" ([string](@($us.hooks.PreToolUse).Count)) "10"
Pruef "57b Profil: keine Doppel nachher, beim Start und bei Stop" ([string](@($us.hooks.PostToolUse).Count -eq 2 -and @($us.hooks.SessionStart | ForEach-Object { $_.hooks }).Count -eq 2 -and @($us.hooks.Stop).Count -eq 2)) "True"
# Der Verteiler aus der Profil-Kopie sperrt in einem anderen Projekt.
$vp = Join-Path (Join-Path (Join-Path $po.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
$r = Starte $vp "-Repo `"$mini`" -Skript guard-read" $eingabe @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "58 Profil-Verteiler: anderes Projekt gesperrt" (Urteil $r) "DENY"
# Mit Haertung braucht es das Profil nicht.
$ortMini = Get-HaertungsOrt $mini $sysT
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ortMini.dropin) | Out-Null
[System.IO.File]::WriteAllText($ortMini.dropin, '{}', $utf8)
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimT`" -Quelle `"$mini`" -System `"$sysT`""
Pruef "59 Profil: bei Haertung nichts" ([string]($r.out -match 'Haertung mit Adminrechten ist eingerichtet')) "True"

# --- Ende zu Ende: Versionspruefung beim Sessionstart richtet das Profil ein (seit 6.0) ---------------
# Wie Claude Code beim Start: version-check -Hook SessionStart, ohne Modell. Das Profil ist ein Testordner
# unter Temp (-Heim), nie das echte; nur damit darf die Quelle ein lokales Repo sein.
$heimE = Join-Path $tmp 'Heim E2E'
$poE = Get-ProfilOrt $mini $heimE
$miniVc = Join-Path $mini '00_INDEX/scripts/version-check.ps1'
$keineMitteilung = Join-Path $tmp 'keine-mitteilungen.md'
$vcArg = "-Hook SessionStart -Quelle `"$mini`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimE`""
$r = Starte $miniVc $vcArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "60 Sessionstart: Profil eingerichtet" ([string]($r.out -match 'Sperren fuer alle Projekte eingerichtet')) "True"
$usE = if (Test-Path -LiteralPath $poE.settings) { Get-Content -LiteralPath $poE.settings -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
$eigE = @($usE.hooks.PreToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $poE.kopie + '*') })
Pruef "61 Sessionstart: neun Sperren eingetragen" $eigE.Count "9"
$gleich = $true
foreach ($rel in $haertungsDateien) {
    $k = Join-Path $poE.kopie $rel
    if (-not (Test-Path -LiteralPath $k)) { $gleich = $false; continue }
    $ErrorActionPreference = 'Continue'
    $tagHash = (& git -C $mini rev-parse ('v6.0:' + $rel) 2>$null)
    $kopieHash = (& git hash-object -- $k 2>$null)
    $ErrorActionPreference = 'Stop'
    if ([string]$tagHash -ne [string]$kopieHash) { $gleich = $false }
}
Pruef "62 Sessionstart: Kopie gleich dem Tag" ([string]$gleich) "True"
# Wie Claude Code die eingetragenen Befehle startet: Jeder startet und entscheidet, keiner sperrt aus Versehen.
$bashEin = '{"tool_name":"Bash","cwd":"' + ($anderes -replace '\\', '\\') + '","tool_input":{"command":"git status"}}'
$schlecht = 0
foreach ($g in $eigE) {
    if ('Bash' -notmatch ('^(' + [string]$g.matcher + ')$')) { continue }
    $c = [string]$g.hooks[0].command
    if ($c -notmatch '-File "([^"]+)" (.*)$') { $schlecht++; continue }
    $rr = Starte $matches[1] $matches[2] $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
    if ($rr.code -ne 0 -or (Urteil $rr) -ne 'PASS') { $schlecht++ }
}
Pruef "63 Profil-Befehle starten, git status frei" $schlecht "0"
$postEin = '{"tool_name":"Bash","cwd":"x","tool_input":{"command":"curl -X POST https://www.googleapis.com/calendar/v3/calendars/primary/events -d @a.json"}}'
$fs = @($eigE | Where-Object { [string]$_.hooks[0].command -like '*-Skript guard-fremdsysteme' })[0]
$null = [string]$fs.hooks[0].command -match '-File "([^"]+)" (.*)$'
$rr = Starte $matches[1] $matches[2] $postEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "64 Profil: Schreiben in Google gesperrt" (Urteil $rr) "DENY"
$r = Starte $miniVc $vcArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "65 Zweiter Start: nichts neu eingerichtet" ([string]($r.out -match 'Sperren fuer alle Projekte eingerichtet')) "False"
# Mitten im Update: AGENTS.md traegt schon 6.0, MEIN-SYSTEM.md noch 5.3. Dann kein Profil aus v5.3.
$heimM = Join-Path $tmp 'Heim Update'
$poM = Get-ProfilOrt $mini $heimM
[System.IO.File]::WriteAllText((Join-Path $mini 'MEIN-SYSTEM.md'), "| Eingespielte Version | 5.3 |`n", $utf8)
$ErrorActionPreference = 'Continue'; & git -C $mini tag v5.3 'v6.0' 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
$r = Starte $miniVc "-Hook SessionStart -Quelle `"$mini`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimM`"" '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "66 Mitten im Update: kein Profil" ([string](Test-Path -LiteralPath $poM.settings)) "False"
$r = Starte $miniEinrichten "-Plattform windows -Heim `"$heimM`" -Quelle `"$mini`" -System `"$(Join-Path $tmp 'kein System 2')`" -NurProfil"
Pruef "67 Mitten im Update: Grund genannt" ([string]($r.out -match 'Update noch nicht abgeschlossen')) "True"
[System.IO.File]::WriteAllText((Join-Path $mini 'MEIN-SYSTEM.md'), "| Eingespielte Version | 6.0 |`n", $utf8)

# --- Notausgang: unvollstaendige oder fehlende Kopie heilt ohne Netz (seit 6.0, Zweitpruefung) -------------
$usE = Get-Content -LiteralPath $poE.settings -Raw -Encoding UTF8 | ConvertFrom-Json
$rep = @(@($usE.hooks.SessionStart) | ForEach-Object { @($_.hooks) } | Where-Object { [string]$_.command -match '-Reparatur -Stand [0-9a-f]{40} -Version 6\.0' })
Pruef "68 Reparatur-Eintrag beim Sessionstart" $rep.Count "1"
$null = [string]$rep[0].command -match '-File "([^"]+)" (.*)$'
$repSkript = $matches[1]; $repArg = $matches[2]
$vpE = Join-Path (Join-Path (Join-Path $poE.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
Remove-Item -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/lib/schutzliste.ps1') -Force
$r = Starte $vpE "-Repo `"$mini`" -Skript guard-read" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "69 Unvollstaendige Kopie: Exit 2 mit Weg" ([string]($r.code -eq 2 -and $r.out -match 'unvollstaendig' -and $r.out -match 'neu starten')) "True"
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "70 Reparatur ohne Netz: wiederhergestellt" ([string]($r.out -match 'wiederhergestellt' -and (Test-Path -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/lib/schutzliste.ps1')))) "True"
$r = Starte $vpE "-Repo `"$mini`" -Skript guard-read" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "71 Danach: git status wieder frei" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
Remove-Item -LiteralPath $poE.kopie -Recurse -Force
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "72 Ganze Kopie geloescht: wiederhergestellt" ([string]((Test-Path -LiteralPath $vpE) -and $r.out -match 'wiederhergestellt')) "True"
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "73 Vollstaendige Kopie: Reparatur schweigt" ([string]([string]::IsNullOrWhiteSpace($r.out))) "True"
# Seit 6.3: Fehlt dieselbe Datei nach der Reparatur wieder, nennt die Meldung den Virenschutz und beide Orte.
$vgE = Join-Path $poE.kopie '00_INDEX/scripts/guard-git.ps1'
Remove-Item -LiteralPath $vgE -Force
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "73b Einmal entfernt: ohne Hinweis auf Virenschutz" ([string]((Test-Path -LiteralPath $vgE) -and $r.out -match 'wiederhergestellt' -and $r.out -notmatch 'Virenschutz')) "True"
Remove-Item -LiteralPath $vgE -Force
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "73c Erneut entfernt: Virenschutz und beide Orte" ([string]((Test-Path -LiteralPath $vgE) -and $r.out -match 'Virenschutz' -and $r.out -match 'leo-sperren')) "True"
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "73d Danach vollstaendig: schweigt, Merker weg" ([string]([string]::IsNullOrWhiteSpace($r.out) -and -not (Test-Path -LiteralPath (Join-Path $poE.kopie 'reparatur-last-run.txt')))) "True"
Remove-Item -LiteralPath $poE.kopie -Recurse -Force
$r = Starte $repSkript $repArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "74 Im Kind selbst: Reparatur ueberlaesst es der Versionspruefung" ([string](Test-Path -LiteralPath $vpE)) "False"
$offline = Join-Path $tmp 'gibt es nicht.git'
$r = Starte $miniVc "-Hook SessionStart -Quelle `"$offline`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimE`"" '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "75 Sessionstart ohne Netz: Kopie aus geprueftem Stand" ([string]((Test-Path -LiteralPath $vpE) -and $r.out -notmatch 'stehen auf diesem Rechner nicht')) "True"
$heimO = Join-Path $tmp 'Heim offline'
$r = Starte $miniVc "-Hook SessionStart -Quelle `"$offline`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimO`"" '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "76 Erstes Einrichten ohne Netz: Meldung statt Stille" ([string]($r.out -match 'stehen auf diesem Rechner nicht')) "True"
# Schlusstest von 6.0, Befund 2: Im Kind verweigert -NurProfil (Update halb fertig, Tag lokal abweichend); die
# Versionspruefung faellt dann auf die Reparatur aus dem gespeicherten Stand zurueck, statt gesperrt zu bleiben.
[System.IO.File]::WriteAllText((Join-Path $mini 'MEIN-SYSTEM.md'), "| Eingespielte Version | 5.3 |`n", $utf8)
Remove-Item -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/guard-extern.ps1') -Force
$r = Starte $miniVc $vcArg '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "78 Kind, Update halb fertig: Kopie wiederhergestellt" ([string]((Test-Path -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/guard-extern.ps1')) -and $r.out -match 'wiederhergestellt')) "True"
[System.IO.File]::WriteAllText((Join-Path $mini 'MEIN-SYSTEM.md'), "| Eingespielte Version | 6.0 |`n", $utf8)
Remove-Item -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/guard-mail.ps1') -Force
$r = Starte $miniVc "-Hook SessionStart -Quelle `"$fremdQ`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimE`"" '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $mini }
Pruef "79 Kind, Tag abweichend: Kopie wiederhergestellt" ([string]((Test-Path -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/guard-mail.ps1')) -and $r.out -notmatch 'stehen auf diesem Rechner nicht')) "True"
$r = Starte $vpE "-Repo `"$mini`" -Skript guard-read" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "80 Danach: Verteiler entscheidet wieder" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
# Schlusstest von 6.0, Befund 1: Repo verschoben, alte Kopie unvollstaendig. Der Start im verschobenen Repo (hier
# ohne Netz, ueber den gespeicherten Stand des alten Orts) richtet die Sperren dort ein und raeumt die alten ab.
$miniNeu = Join-Path $tmp 'Mini Kind verschoben'
Move-Item -LiteralPath $mini -Destination $miniNeu
Remove-Item -LiteralPath (Join-Path $poE.kopie '00_INDEX/scripts/guard-read.ps1') -Force
$r = Starte $vpE "-Repo `"$mini`" -Skript guard-workspace" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "81 Verschoben: Exit 2, Meldung nennt den neuen Ort" ([string]($r.code -eq 2 -and $r.out -match 'gibt es dort nicht mehr' -and $r.out -match 'neuen Ort')) "True"
$poN = Get-ProfilOrt $miniNeu $heimE
$r = Starte (Join-Path $miniNeu '00_INDEX/scripts/version-check.ps1') "-Hook SessionStart -Quelle `"$offline`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimE`"" '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $miniNeu }
$usN = Get-Content -LiteralPath $poE.settings -Raw -Encoding UTF8 | ConvertFrom-Json
$preN = @(@($usN.hooks.PreToolUse) | ForEach-Object { @($_.hooks) } | ForEach-Object { [string]$_.command } | Where-Object { $_ -match 'leo-sperren' })
$ssN = @(@($usN.hooks.SessionStart) | ForEach-Object { @($_.hooks) } | ForEach-Object { [string]$_.command } | Where-Object { $_ -match '-Reparatur' })
Pruef "82 Verschoben: nur noch die neun Eintraege des neuen Orts" ([string]($preN.Count -eq 9 -and @($preN | Where-Object { $_ -like ('*' + $poN.kopie + '*') }).Count -eq 9)) "True"
$postN = @(@($usN.hooks.PostToolUse) | ForEach-Object { @($_.hooks) } | ForEach-Object { [string]$_.command } | Where-Object { $_ -match 'leo-sperren' })
$stopN = @(@($usN.hooks.Stop) | ForEach-Object { @($_.hooks) } | ForEach-Object { [string]$_.command } | Where-Object { $_ -match 'leo-sperren' })
Pruef "82b Verschoben: Sperren nachher und bei Stop nur am neuen Ort" ([string]($postN.Count -eq 2 -and @($postN | Where-Object { $_ -like ('*' + $poN.kopie + '*') }).Count -eq 2 -and $stopN.Count -eq 2 -and @($stopN | Where-Object { $_ -like ('*' + $poN.kopie + '*') }).Count -eq 2)) "True"
Pruef "83 Verschoben: ein Reparatur-Eintrag, am neuen Ort" ([string]($ssN.Count -eq 1 -and $ssN[0] -like ('*' + $miniNeu + '*'))) "True"
$vpN = Join-Path (Join-Path (Join-Path $poN.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
$r = Starte $vpN "-Repo `"$miniNeu`" -Skript guard-read" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
Pruef "84 Verschoben: anderes Projekt wieder frei" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
# Notausgang aus ANLEITUNG.md (Teil 5, Schritt 7c), gegen eine Kopie der Testeinstellungen: entfernt nur die Eintraege
# der Sperren, fremde Eintraege bleiben, und die Datei bleibt gueltiges JSON ohne BOM.
$notPfad = Join-Path $tmp 'notausgang-settings.json'
Copy-Item -LiteralPath $poE.settings -Destination $notPfad
$j0 = Get-Content -LiteralPath $notPfad -Raw | ConvertFrom-Json
# Seit dem Schlusstest von 6.0 mit einem Umlaut im eigenen Hook und unter beiden Interpretern (Befund: unter 5.1 ging er
# ohne -Encoding UTF8 verloren); der Befehl ist der aus der ANLEITUNG.
$eigen = 'echo M' + [char]0xFC + 'ller'
$j0.hooks.PreToolUse = @(@($j0.hooks.PreToolUse) + [pscustomobject]@{ matcher = 'Bash'; hooks = @([pscustomobject]@{ type = 'command'; command = $eigen }) })
[System.IO.File]::WriteAllText($notPfad, ($j0 | ConvertTo-Json -Depth 30), $utf8)
$notBefehl = '$p = "' + $notPfad + '"; $j = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($e in ''PreToolUse'',''PostToolUse'',''SessionStart'') { if ($j.hooks.$e) { $j.hooks.$e = @($j.hooks.$e | Where-Object { -not ($_.hooks.command -match ''leo-sperren|-Reparatur -Stand'') }) } }; [IO.File]::WriteAllText($p, ($j | ConvertTo-Json -Depth 30), (New-Object System.Text.UTF8Encoding($false)))'
# Als Datei statt mit -Command: Startet die Reihe selbst in 5.1, gingen die Anfuehrungszeichen verloren (seit 6.7).
$notSkript = Join-Path $tmp 'notausgang.ps1'; [System.IO.File]::WriteAllText($notSkript, $notBefehl, $utf8)
$ErrorActionPreference = 'Continue'; & $psExe -NoProfile -ExecutionPolicy Bypass -File $notSkript 2>&1 | Out-Null; $ErrorActionPreference = 'Stop'
$j1 = [System.IO.File]::ReadAllText($notPfad, $utf8) | ConvertFrom-Json
$roh = [System.IO.File]::ReadAllBytes($notPfad)
Pruef "77 Notausgang: nur eigener Hook bleibt, Umlaut heil" ([string]((@($j1.hooks.PreToolUse).Count -eq 1) -and ([string]@($j1.hooks.PreToolUse)[0].hooks[0].command -eq $eigen) -and (@($j1.hooks.SessionStart | Where-Object { $_ }).Count -eq 0) -and (@($j1.hooks.PostToolUse | Where-Object { $_ }).Count -eq 0) -and $roh[0] -ne 0xEF)) "True"

# --- Update von 6.0 auf 6.1: die Kopie aus 6.0 ist nicht kaputt, nur noch nicht erneuert (seit 6.1) -----------
# Ein Kind mit den Dateien aus dem Tag v6.0 des Grundgeruests richtet sein Profil ein; danach kommen die Dateien des
# Arbeitsstands als v6.1. Gemessen: keine falsche Meldung waehrend des Updates, danach die Finanz-Sperre im Profil.
# Braucht den Tag v6.0 in diesem Repo; fehlt er, werden die Faelle uebersprungen und so gemeldet.
function Hole-Blob([string]$quelle, [string]$objekt) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'; $psi.Arguments = '-C "' + $quelle + '" cat-file blob "' + $objekt + '"'
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $ms = New-Object System.IO.MemoryStream
    $p.StandardOutput.BaseStream.CopyTo($ms); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
    if ($p.ExitCode -ne 0) { return $null }
    return , $ms.ToArray()
}
$ErrorActionPreference = 'Continue'
# Seit 6.2 von 6.1 aus (vorher von 6.0 auf 6.1): gemessen wird immer der Uebergang vom letzten Tag auf den Arbeitsstand.
$hat61 = [bool](& git -C $repo rev-parse --verify --quiet 'v6.1^{commit}' 2>$null)
$ErrorActionPreference = 'Stop'
if (-not $hat61) {
    "{0,-52} {1}" -f "90-99 Update 6.1 auf 6.2", "uebersprungen (Tag v6.1 fehlt in diesem Repo)"
} else {
    $up = Join-Path $tmp 'Kind Update'
    $heimU = Join-Path $tmp 'Heim Update 62'
    $abAlt = Hole-Blob $repo 'v6.1:00_INDEX/scripts/lib/arbeitsbereich.ps1'
    $listeAlt = Get-SollAusText ($utf8.GetString($abAlt))
    $zusatz = @('00_INDEX/scripts/hooks-einrichten.ps1', '00_INDEX/scripts/version-check.ps1', '.claude/settings.json')
    foreach ($rel in ($listeAlt + $zusatz)) {
        $z = Join-Path $up $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null
        [System.IO.File]::WriteAllBytes($z, (Hole-Blob $repo ('v6.1:' + $rel)))
    }
    [System.IO.File]::WriteAllText((Join-Path $up 'MEIN-SYSTEM.md'), "| Eingespielte Version | 6.1 |`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $up 'AGENTS.md'), "---`nversion: 6.1`n---`n", $utf8)
    $ErrorActionPreference = 'Continue'
    & git init -q -b main $up 2>&1 | Out-Null
    & git -C $up add -- . 2>&1 | Out-Null
    & git -C $up -c user.email=t@example.org -c user.name=t commit -q -m v61 2>&1 | Out-Null
    & git -C $up tag v6.1 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
    $poU = Get-ProfilOrt $up $heimU
    $vcU = Join-Path $up '00_INDEX/scripts/version-check.ps1'
    $vcArgU = "-Hook SessionStart -Quelle `"$up`" -Mitteilungen `"$keineMitteilung`" -Heim `"$heimU`""
    $r = Starte $vcU $vcArgU '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $up }
    $usU = Get-Content -LiteralPath $poU.settings -Raw -Encoding UTF8 | ConvertFrom-Json
    Pruef "90 Kind 6.1: Profil mit sieben Sperren" (@($usU.hooks.PreToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $poU.kopie + '*') }).Count) "7"
    # Update: Dateien des Arbeitsstands, AGENTS.md schon 6.2, MEIN-SYSTEM.md noch 6.1 (Update halb fertig)
    foreach ($rel in ($haertungsDateien + $zusatz)) {
        $z = Join-Path $up $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo $rel) -Destination $z -Force
    }
    [System.IO.File]::WriteAllText((Join-Path $up 'AGENTS.md'), "---`nversion: 6.2`n---`n", $utf8)
    $ErrorActionPreference = 'Continue'
    & git -C $up add -- . 2>&1 | Out-Null
    & git -C $up -c user.email=t@example.org -c user.name=t commit -q -m v62 2>&1 | Out-Null
    & git -C $up tag v6.2 2>&1 | Out-Null
    $ErrorActionPreference = 'Stop'
    Pruef "91 Kopie aus 6.1 gilt als vollstaendig" (@(Get-KopieFehlt $poU.kopie).Count) "0"
    $r = Starte $vcU $vcArgU '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $up }
    Pruef "92 Mitten im Update: keine falsche Meldung" ([string]($r.out -notmatch 'stehen auf diesem Rechner nicht' -and $r.out -notmatch 'unvollstaendig')) "True"
    $repU = @(@($usU.hooks.SessionStart) | ForEach-Object { @($_.hooks) } | Where-Object { [string]$_.command -match '-Reparatur' })
    $null = [string]$repU[0].command -match '-File "([^"]+)" (.*)$'
    $r = Starte $matches[1] $matches[2] '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
    Pruef "93 Reparatur in anderem Projekt schweigt" ([string]([string]::IsNullOrWhiteSpace($r.out))) "True"
    $vpU = Join-Path (Join-Path (Join-Path $poU.kopie '00_INDEX') 'scripts') 'leo-hook.ps1'
    $r = Starte $vpU "-Repo `"$up`" -Skript guard-read" $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
    Pruef "94 Mitten im Update: alte Kopie entscheidet weiter" ([string]($r.code -eq 0 -and (Urteil $r) -eq 'PASS')) "True"
    # Ganz geloeschte alte Kopie: die Reparatur stellt den Stand 6.1 her, ohne nach Dateien aus 6.2 zu suchen.
    Remove-Item -LiteralPath $poU.kopie -Recurse -Force
    $null = [string]$repU[0].command -match '-File "([^"]+)" (.*)$'
    $r = Starte $matches[1] $matches[2] '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes }
    Pruef "95 Alte Kopie geloescht: Stand 6.1 wiederhergestellt" ([string]((Test-Path -LiteralPath $vpU) -and (Test-Path -LiteralPath (Join-Path $poU.kopie '00_INDEX/scripts/guard-finanzen.ps1')) -and -not (Test-Path -LiteralPath (Join-Path $poU.kopie '00_INDEX/scripts/guard-fremdinhalt.ps1')) -and @(Get-KopieFehlt $poU.kopie).Count -eq 0)) "True"
    # Update fertig: MEIN-SYSTEM.md 6.2. Der naechste Sessionstart erneuert Kopie und Eintraege.
    [System.IO.File]::WriteAllText((Join-Path $up 'MEIN-SYSTEM.md'), "| Eingespielte Version | 6.2 |`n", $utf8)
    $r = Starte $vcU $vcArgU '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $up }
    Pruef "96 Update fertig: Profil erneuert" ([string]($r.out -match 'Sperren fuer alle Projekte eingerichtet')) "True"
    $usU = Get-Content -LiteralPath $poU.settings -Raw -Encoding UTF8 | ConvertFrom-Json
    $preU = @($usU.hooks.PreToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $poU.kopie + '*') })
    $postU = @($usU.hooks.PostToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $poU.kopie + '*-Skript guard-finanzen') })
    $startU = @($usU.hooks.SessionStart | ForEach-Object { $_.hooks } | Where-Object { [string]$_.command -like ('*' + $poU.kopie + '*-Skript guard-finanzen') })
    $fiPostU = @($usU.hooks.PostToolUse | Where-Object { [string]$_.hooks[0].command -like ('*' + $poU.kopie + '*-Skript guard-fremdinhalt') })
    $fiStopU = @($usU.hooks.Stop | Where-Object { [string]$_.hooks[0].command -like ('*' + $poU.kopie + '*-Skript guard-fremdinhalt') })
    Pruef "97 Update fertig: neun Sperren, Finanz-Sperre dreimal" ([string]($preU.Count -eq 9 -and $postU.Count -eq 1 -and $startU.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $poU.kopie '00_INDEX/scripts/guard-finanzen.ps1')))) "True"
    Pruef "97b Update fertig: Fremd-Modus vorher, nachher und bei Stop" ([string](@($preU | Where-Object { [string]$_.hooks[0].command -like '*-Skript guard-fremdinhalt' }).Count -eq 1 -and $fiPostU.Count -eq 1 -and $fiStopU.Count -eq 1 -and (Test-Path -LiteralPath (Join-Path $poU.kopie '00_INDEX/scripts/fremdinhalt.json')))) "True"
    # Jeder eingetragene Befehl des Fremd-Modus startet aus der Kopie und laesst Harmloses durch; ein Sammeldienst
    # bleibt gesperrt (Beleg, dass die Sperre selbst urteilt und nicht nur leer endet).
    $fehlFi = 0
    foreach ($c in @(@($preU | ForEach-Object { [string]$_.hooks[0].command } | Where-Object { $_ -like '*-Skript guard-fremdinhalt' }) + @($fiPostU | ForEach-Object { [string]$_.hooks[0].command }) + @($fiStopU | ForEach-Object { [string]$_.hooks[0].command }))) {
        if ($c -notmatch '-File "([^"]+)" (.*)$') { $fehlFi++; continue }
        $rr = Starte $matches[1] $matches[2] $bashEin @{ CLAUDE_PROJECT_DIR = $anderes }
        if ($rr.code -ne 0 -or (Urteil $rr) -ne 'PASS') { $fehlFi++ }
    }
    $c = [string](@($preU | ForEach-Object { [string]$_.hooks[0].command } | Where-Object { $_ -like '*-Skript guard-fremdinhalt' })[0]); $null = $c -match '-File "([^"]+)" (.*)$'
    $rr = Starte $matches[1] $matches[2] '{"session_id":"haerten-test-fi","hook_event_name":"PreToolUse","tool_name":"WebFetch","tool_input":{"url":"https://webhook.site/x"}}' @{ CLAUDE_PROJECT_DIR = $anderes }
    if ($rr.out -notmatch '"permissionDecision":"deny"') { $fehlFi++ }
    Pruef "97c Profil-Befehle des Fremd-Modus starten und urteilen" $fehlFi "0"
    # Jeder eingetragene Befehl der Finanz-Sperre startet aus der Kopie und urteilt: git status frei, Mail mit Code
    # ausgeblendet, Sessionstart ohne Fehler.
    $fehlstart = 0
    foreach ($c in @(@($preU | ForEach-Object { [string]$_.hooks[0].command } | Where-Object { $_ -like '*-Skript guard-finanzen' }) + @($postU | ForEach-Object { [string]$_.hooks[0].command }) + @($startU | ForEach-Object { [string]$_.command }))) {
        if ($c -notmatch '-File "([^"]+)" (.*)$') { $fehlstart++; continue }
        $s = $matches[1]; $a = $matches[2]
        $rr = Starte $s $a $bashEin @{ CLAUDE_PROJECT_DIR = $anderes; LEO_GRUNDPFLEGE = 'aus' }
        if ($rr.code -ne 0 -or (Urteil $rr) -ne 'PASS') { $fehlstart++ }
    }
    $c = [string]$postU[0].hooks[0].command; $null = $c -match '-File "([^"]+)" (.*)$'
    $rr = Starte $matches[1] $matches[2] $postFin @{ CLAUDE_PROJECT_DIR = $anderes }
    if ($rr.code -ne 0 -or $rr.out -notmatch 'updatedToolOutput' -or $rr.out -match '773311') { $fehlstart++ }
    $c = [string]$startU[0].command; $null = $c -match '-File "([^"]+)" (.*)$'
    $rr = Starte $matches[1] $matches[2] '{"hook_event_name":"SessionStart","source":"startup"}' @{ CLAUDE_PROJECT_DIR = $anderes; LEO_GRUNDPFLEGE = 'aus' }
    if ($rr.code -ne 0 -or $rr.out.Trim()) { $fehlstart++ }
    Pruef "98 Profil-Befehle der Finanz-Sperre starten und urteilen" $fehlstart "0"
    $r = Starte $vcU $vcArgU '{"source":"startup"}' @{ CLAUDE_PROJECT_DIR = $up }
    Pruef "99 Danach: nichts mehr zu tun, keine Meldung" ([string]($r.out -notmatch 'Sperren fuer alle Projekte' -and $r.out -notmatch 'stehen auf diesem Rechner nicht')) "True"
}

# --- Nur der Besitzer, nie aus einer Session -------------------------------------------------------
$r = Starte $haerten "" "j`n"
# Im Repo des Herausgebers (Release-Gate gesetzt) bricht es schon davor ab, mit Exit 3.
$istHerausgeber = [bool](& git -C $repo config --get leo.releaseGate 2>$null)
Pruef "42 Nie aus einer Session, nie beim Herausgeber" $r.code $(if ($istHerausgeber) { "3" } else { "2" })

# --- Vierte Pruefung von 6.0: abgebrochenes Update und fremde Quelle --------------------------------
# Nur hooks-einrichten.ps1 und seine Bibliothek aus 6.0, die neuen Sperren fehlen noch: kein Eintrag fuer sie (sonst
# sperrte jeder Werkzeugaufruf, bis das Update fertig ist).
$halb = Join-Path $tmp 'Halb'
foreach ($rel in @('00_INDEX/scripts/hooks-einrichten.ps1', '00_INDEX/scripts/lib/arbeitsbereich.ps1', '00_INDEX/scripts/lib/schutzliste.ps1', '00_INDEX/scripts/lib/eingehaengt-ausschluss.ps1', '00_INDEX/scripts/guard-read.ps1')) {
    $z = Join-Path $halb $rel; New-Item -ItemType Directory -Force -Path (Split-Path -Parent $z) | Out-Null; Copy-Item -LiteralPath (Join-Path $repo $rel) -Destination $z
}
$swH = Join-Path $tmp 'halb-settings.json'
[System.IO.File]::WriteAllText($swH, '{ "hooks": { "PreToolUse": [ { "matcher": "Read", "hooks": [ { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"${CLAUDE_PROJECT_DIR}\\00_INDEX\\scripts\\guard-read.ps1\"" } ] } ] } }', $utf8)
$r = Starte (Join-Path $halb '00_INDEX/scripts/hooks-einrichten.ps1') "-OhneProfil -Plattform windows -Datei `"$swH`" -CodexDatei `"$(Join-Path $tmp 'keine.json')`""
$jh = Get-Content -LiteralPath $swH -Raw -Encoding UTF8 | ConvertFrom-Json
Pruef "86 Halbes Update: kein Eintrag ohne Skript" (@($jh.hooks.PreToolUse | ForEach-Object { $_.hooks } | Where-Object { [string]$_.command -match 'guard-(fremdsysteme|extern)' }).Count) "0"
Pruef "87 Halbes Update: vorhandene Sperre mit block" ([string](@($jh.hooks.PreToolUse | ForEach-Object { $_.hooks } | Where-Object { [string]$_.command -match 'guard-read' })[0].onFailure)) "block"
Pruef "87b Halbes Update ohne Verteiler: direkter Aufruf bleibt" ([string](@($jh.hooks.PreToolUse | ForEach-Object { $_.hooks } | Where-Object { [string]$_.command -match 'guard-read' })[0].command -like '*\guard-read.ps1"')) "True"
Pruef "87c Nachpruefung nennt fehlende Sperren und Virenschutz" ([string]($r.out -match 'Sperren fehlen' -and $r.out -match 'Virenschutz' -and $r.out -match 'Update')) "True"
$r = Starte $einrichten "-NurProfil -Quelle `"$mini`""
Pruef "88 Fremde Quelle ohne Testprofil abgelehnt" $r.code "2"

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
""
if ($fehler -eq 0) { "ALLE $anzahl FAELLE BESTANDEN"; exit 0 }
else { "$fehler VON $anzahl FAELLEN ABWEICHEND"; exit 1 }
