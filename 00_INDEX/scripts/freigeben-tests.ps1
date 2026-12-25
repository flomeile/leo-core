# freigeben-tests.ps1
# Zweck: Regressionstest fuer den Freigabebefehl freigeben.ps1 und die Listenlogik in
# lib\arbeitsbereich.ps1 (Standardsperre, seit 5.0).
#
# PFLICHT: Wer freigeben.ps1 oder die Listenlogik aendert, faehrt diese Reihe vorher und nachher,
# unter beiden Interpretern (die Datei selbst einmal mit pwsh, einmal mit powershell starten).
#
# AUFRUF (schreibt nur Testlisten im Temp-Ordner, nie die echten Listen in 00_INDEX):
#   pwsh -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\freigeben-tests.ps1"
#   powershell -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\freigeben-tests.ps1" -Exe powershell
#
# Was NICHT geprueft werden kann: der Ja-Weg von freigeben.ps1, weil er eine echte Tastatur
# verlangt. Geprueft wird stattdessen, dass der Befehl aus einer umgeleiteten Eingabe (so laufen
# die Shell-Werkzeuge eines Agenten) nichts aendert, und die Listenlogik, die er danach aufruft.
# Bewusst ASCII-only: Umlaute kommen aus [char]-Codes.
param([string]$Exe = "")

$isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
. (Join-Path (Join-Path $PSScriptRoot 'lib') 'arbeitsbereich.ps1')
$repo = [System.IO.Path]::GetFullPath((Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$psExe = (Get-Command $(if ($isWindowsHost) { 'pwsh.exe' } else { 'pwsh' }) -ErrorAction SilentlyContinue).Source
if (-not $psExe -and $isWindowsHost) { $psExe = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source }
if ($Exe) { $psExe = (Get-Command $Exe -ErrorAction SilentlyContinue).Source }
if (-not $psExe) { "Kein passender PowerShell-Interpreter gefunden."; exit 1 }

$utf8 = New-Object System.Text.UTF8Encoding($false)
$id = [System.Guid]::NewGuid().ToString('N')
$liste = Join-Path $tempPath ("freigeben-tests-$id.txt")
$sperre = Join-Path $tempPath ("freigeben-tests-sperre-$id.txt")
$frei = Join-Path (Join-Path $homePath ("Projekte " + [char]0x00C4)) 'Verein Neu'
$fehler = 0
$anzahl = 0
function Pruef([string]$name, $ist, $soll) {
    $script:anzahl++
    $ok = ([string]$ist -eq [string]$soll)
    if (-not $ok) { $script:fehler++ }
    "{0,-48} {1,-16} {2,-16} {3}" -f $name, $soll, $ist, $(if ($ok) { "ok" } else { "ABWEICHUNG" })
}

function Ruf-Hook([string]$skript, $eingabe) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$skript`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.EnvironmentVariables['LEO_GUARD_FREIGABE_KONFIG'] = $liste
    $psi.EnvironmentVariables['LEO_GUARD_READ_KONFIG'] = $sperre
    $psi.EnvironmentVariables['LEO_GUARD_DEBUG'] = '1'
    $p = [System.Diagnostics.Process]::Start($psi)
    $bytes = $utf8.GetBytes(($eingabe | ConvertTo-Json -Depth 5 -Compress))
    $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    if ($out -match '"permissionDecision"\s*:\s*"deny"') { return "DENY" }
    if ([string]::IsNullOrWhiteSpace($out)) { return "PASS" }
    return "FEHLER: " + ($out.Trim() -replace "`r?`n", " ")
}
$leseHook = Join-Path $PSScriptRoot 'guard-read.ps1'
$leseEingabe = @{ tool_name = 'Read'; cwd = $repo; tool_input = @{ file_path = (Join-Path $frei 'a.md') } }

"Interpreter:   $psExe"
"Testliste:     $liste"
""
"{0,-48} {1,-16} {2,-16} {3}" -f "Fall", "Soll", "Ist", "Urteil"
"-" * 90

# Listenlogik
Pruef "1 Hook vor der Freigabe"                (Ruf-Hook $leseHook $leseEingabe) "DENY"
Pruef "2 Eintragen legt Datei mit Kopf an"     (Set-PfadInListe $liste $frei -kopf @('# Kopf') -stufe 'lesen') "hinzugefuegt"
Pruef "3 Kopfzeile steht in der Datei"         (@(Get-Content -LiteralPath $liste -Encoding UTF8)[0]) "# Kopf"
Pruef "4 Umlaut und Leerzeichen zurueckgelesen" (@(Read-PfadListe $liste)[0]) (Normalize-AbsolutePath $frei)
Pruef "4a Zeile traegt die Stufe"              (@(Get-Content -LiteralPath $liste -Encoding UTF8)[-1]) ("lesen: " + (Normalize-AbsolutePath $frei))
Pruef "4b Lesen oeffnet das Schreiben nicht"   (@(Read-PfadListe $liste -NurSchreiben).Count) "0"
Pruef "5 Hook nach der Freigabe"               (Ruf-Hook $leseHook $leseEingabe) "PASS"
Pruef "6 Doppelt eintragen"                    (Set-PfadInListe $liste $frei -stufe 'lesen') "schon-da"
$tildeForm = '~' + [System.IO.Path]::DirectorySeparatorChar + $frei.Substring($homePath.Length).TrimStart('\', '/')
Pruef "7 Tilde-Form gilt als derselbe Pfad"    (Set-PfadInListe $liste $tildeForm -stufe 'lesen') "schon-da"
Pruef "7a Stufe wechseln"                      (Set-PfadInListe $liste $frei -stufe 'lesen-und-schreiben') "geaendert"
Pruef "7b Danach genau eine Zeile dafuer"      (@(Read-PfadListe $liste).Count) "1"
Pruef "7c Jetzt auch Schreiben offen"          (@(Read-PfadListe $liste -NurSchreiben).Count) "1"
Pruef "7d Zeile ohne Stufe gilt als lesen"     ((Split-ListenZeile $frei).stufe) "lesen"
Pruef "8 Entfernen"                            (Set-PfadInListe $liste $frei -Entfernen) "entfernt"
Pruef "9 Entfernen, nicht vorhanden"           (Set-PfadInListe $liste $frei -Entfernen) "nicht-gefunden"
Pruef "10 Hook nach dem Entziehen"             (Ruf-Hook $leseHook $leseEingabe) "DENY"
Pruef "11 Kopf bleibt nach dem Entfernen"      (@(Get-Content -LiteralPath $liste -Encoding UTF8)[0]) "# Kopf"
$fehlerText = ''
try { Set-PfadInListe $liste 'relativer\pfad' | Out-Null } catch { $fehlerText = 'abgelehnt' }
Pruef "12 Relativer Pfad wird abgelehnt"       $fehlerText "abgelehnt"

# Breite Freigaben
$wurzel = if ($isWindowsHost) { 'C:\' } else { '/' }
Pruef "13 Laufwerkswurzel ist zu weit"         (Test-ZuWeit $wurzel) "True"
Pruef "14 Benutzerordner ist zu weit"          (Test-ZuWeit $homePath) "True"
Pruef "15 Ordner aller Benutzer ist zu weit"   (Test-ZuWeit (Split-Path -Parent $homePath)) "True"
Pruef "16 Projektordner ist nicht zu weit"     (Test-ZuWeit $frei) "False"
Pruef "17 Vorschlag fuer Datei ist ihr Ordner" (Get-FreigabeZiel (Join-Path $frei 'x.pdf')) (Normalize-AbsolutePath $frei)
Pruef "18 Vorschlag nie der Benutzerordner"    (Get-FreigabeZiel (Join-Path $homePath 'x.pdf')) (Normalize-AbsolutePath (Join-Path $homePath 'x.pdf'))

# freigeben.ps1 aus einer umgeleiteten Eingabe (der Weg eines Agenten): aendert nichts.
$vorher = [System.IO.File]::ReadAllText($liste)
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $psExe
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'freigeben.ps1')`" `"$frei`""
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.StandardOutputEncoding = $utf8
$psi.EnvironmentVariables['LEO_GUARD_FREIGABE_KONFIG'] = $liste
$psi.EnvironmentVariables['LEO_GUARD_READ_KONFIG'] = $sperre
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.WriteLine('j')
$p.StandardInput.Close()
$ausgabe = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
$p.WaitForExit()
Pruef "19 freigeben.ps1 mit Eingabe 'j' umgeleitet" $p.ExitCode "2"
Pruef "20 Liste dabei unveraendert"            ([System.IO.File]::ReadAllText($liste) -eq $vorher) "True"
Pruef "21 Meldung nennt das eigene Fenster"    ($ausgabe -match 'eigenen PowerShell-Fenster') "True"

# Ohne Pfad zeigt der Befehl nur den Stand und aendert nichts.
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'freigeben.ps1')`""
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.Close()
$ausgabe = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
$p.WaitForExit()
Pruef "22 Uebersicht ohne Pfad"                $p.ExitCode "0"
Pruef "23 Uebersicht nennt die Standardsperre" ($ausgabe -match 'Standardsperre') "True"
# Seit 6.5 (Mac-Test von 6.4): Die Befehlshilfe zeigt den Beispielpfad dieser Plattform.
Pruef "57 Uebersicht mit Beispiel der Plattform" ($ausgabe.Contains((Get-BeispielPfad))) "True"
Pruef "58 Beispiel Windows"                     (Get-BeispielPfad $true) 'C:\Pfad\zum\Ordner'
Pruef "59 Beispiel macOS und Linux"             (Get-BeispielPfad $false) '~/Pfad/zum/Ordner'

# Seit 6.4 (Issue #16): Eintraege eines Rechners mit anderem Betriebssystem. Ursache des Befunds: Ein solcher Pfad
# galt als relativ (Normalize-AbsolutePath gibt nichts) und wurde an den aktuellen Ordner gehaengt.
$fremdWin = if ($isWindowsHost) { '/Users/anna/Verein' } else { 'C:\Verein' }
Pruef "24 Fremder Pfad ist hier nicht absolut"   ([string](Normalize-AbsolutePath $fremdWin)) ""
Pruef "25 Mac-Pfad unter Windows ist fremd"      (Test-FremdePlattform '/Users/anna/Verein' $true) "True"
Pruef "26 Git-Bash /c/... ist nicht fremd"       (Test-FremdePlattform '/c/Projekte' $true) "False"
Pruef "27 Git-Bash /tmp ist nicht fremd"         (Test-FremdePlattform '/tmp/x' $true) "False"
Pruef "28 //server/share ist nicht fremd"        (Test-FremdePlattform '//server/share' $true) "False"
Pruef "29 C:\ unter Windows ist nicht fremd"     (Test-FremdePlattform 'C:\Verein' $true) "False"
Pruef "30 C:\ auf dem Mac ist fremd"             (Test-FremdePlattform 'C:\Verein' $false) "True"
Pruef "31 S:/ mit Schraegstrich auf dem Mac"     (Test-FremdePlattform 'S:/Ordner/Unter' $false) "True"
Pruef "32 UNC auf dem Mac ist fremd"             (Test-FremdePlattform '\\server\share' $false) "True"
Pruef "33 /Users auf dem Mac ist nicht fremd"    (Test-FremdePlattform '/Users/anna/Verein' $false) "False"
$liste2 = Join-Path $tempPath ("freigeben-tests-fremd-$id.txt")
[System.IO.File]::WriteAllLines($liste2, [string[]]@('# Kopf', ('lesen: ' + $fremdWin), ('lesen-und-schreiben: ' + (Normalize-AbsolutePath $frei))), $utf8)
Pruef "34 Fremder Eintrag wird gefunden"         (@(Get-FremdeEintraege $liste2) -join '|') $fremdWin
Pruef "35 Eigene Liste liest nur den eigenen"    (@(Read-PfadListe $liste2) -join '|') (Normalize-AbsolutePath $frei)
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'freigeben.ps1')`""
$psi.EnvironmentVariables['LEO_GUARD_FREIGABE_KONFIG'] = $liste2
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.Close()
$ausgabe = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
$p.WaitForExit()
Pruef "36 Uebersicht zeigt den fremden Eintrag"  ($ausgabe.Contains($fremdWin) -and $ausgabe -match 'anderem Betriebssystem') "True"
$vorher2 = [System.IO.File]::ReadAllText($liste2)
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'freigeben.ps1')`" `"$fremdWin`" -Entziehen"
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.WriteLine('j')
$p.StandardInput.Close()
$null = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
$p.WaitForExit()
Pruef "37 -Entziehen fremd, umgeleitet, sperrt"  $p.ExitCode "2"
Pruef "38 Liste dabei unveraendert"              ([System.IO.File]::ReadAllText($liste2) -eq $vorher2) "True"
Pruef "39 Woertlich entfernt, mit / am Ende"     (Remove-FremderEintrag $liste2 ($fremdWin + '/')) "1"
Pruef "40 Eigener Eintrag bleibt"                (@(Read-PfadListe $liste2) -join '|') (Normalize-AbsolutePath $frei)
Pruef "41 Kopf bleibt"                           (@(Get-Content -LiteralPath $liste2 -Encoding UTF8)[0]) "# Kopf"
[System.IO.File]::WriteAllLines($liste2, [string[]]@('lesen: C:\Ordner', 'lesen-und-schreiben: S:\Ordner\Unter', 'lesen: /Users/anna/x'), $utf8)
Pruef "42 Mac-Sicht: c:/ordner trifft C:\Ordner" (Remove-FremderEintrag $liste2 'c:/ordner' $false) "1"
Pruef "43 Mac-Sicht: Rest bleibt"                (@(Get-Content -LiteralPath $liste2 -Encoding UTF8) -join '|') 'lesen-und-schreiben: S:\Ordner\Unter|lesen: /Users/anna/x'
Pruef "44 Mac-Sicht: Unterordner trifft nicht"   (Remove-FremderEintrag $liste2 'S:\Ordner' $false) "0"
Pruef "45 Windows-Sicht: POSIX gross/klein"      (Remove-FremderEintrag $liste2 '/users/anna/x' $true) "0"
$psi.EnvironmentVariables['LEO_GUARD_FREIGABE_KONFIG'] = $liste
Remove-Item -LiteralPath $liste2 -ErrorAction SilentlyContinue

# Scratchpad je Plattform (seit 6.4, Issue #16): Claude Code gibt ihn auf macOS als /private/tmp/claude-<uid> vor.
Pruef "46 Scratchpad macOS mit uid"              ((Get-ScratchRoh $false '/var/folders/ab/T/' '' '501') -join '|') '/var/folders/ab/T/claude|/tmp/claude-501|/private/tmp/claude-501'
Pruef "47 Scratchpad POSIX ohne uid"             ((Get-ScratchRoh $false '/tmp' '' '') -join '|') '/tmp/claude'
Pruef "48 Scratchpad POSIX, uid keine Zahl"      ((Get-ScratchRoh $false '/tmp' '' 'x;rm') -join '|') '/tmp/claude'
Pruef "49 Scratchpad Windows"                    ((Get-ScratchRoh $true 'C:\Users\anna\AppData\Local\Temp' 'C:\Users\anna\AppData\Local' '') -join '|') 'C:\Users\anna\AppData\Local\Temp\claude|C:\Users\anna\AppData\Local\Temp\claude'
# Enge der Zone, mit derselben Pruefung wie die Sperren (Test-PathWithin): nur der Ordner selbst, kein Nachbar mit
# gleichem Anfang, kein Ausbruch ueber "..". Auf macOS laufen dieselben Faelle mit echten Pfaden in guard-workspace-tests.
$zz = if ($isWindowsHost) { 'C:\tmp\claude-501' } else { '/private/tmp/claude-501' }
$tr = [string][IO.Path]::DirectorySeparatorChar
Pruef "52 Zone: Datei darin"                     (Test-PathWithin ($zz + $tr + 'projekt' + $tr + 'x.md') $zz) "True"
Pruef "53 Zone: Praefix-Falle claude-5010"       (Test-PathWithin ($zz + '0' + $tr + 'x.md') $zz) "False"
Pruef "54 Zone: andere Nummer claude-502"        (Test-PathWithin ($zz.Substring(0, $zz.Length - 1) + '2' + $tr + 'x.md') $zz) "False"
Pruef "55 Zone: Ausbruch ueber .."               (Test-PathWithin ($zz + $tr + '..' + $tr + 'x.md') $zz) "False"
Pruef "56 Zone: Elternordner selbst"             (Test-PathWithin (Split-Path -Parent $zz) $zz) "False"
if ($isWindowsHost) {
    $altScratch =@(Normalize-AbsolutePath (Join-Path $tempPath 'claude'))
    if ($env:LOCALAPPDATA) { $altScratch += Normalize-AbsolutePath (Join-Path (Join-Path $env:LOCALAPPDATA 'Temp') 'claude') }
    Pruef "50 Windows: Zonen wie vor 6.4"        ((Get-Arbeitsbereich $repo).scratch -join '|') ($altScratch -join '|')
    Pruef "51 Windows: keine uid"                (Get-EigeneUid) ""
}

# Seit 6.5 (Mac-Test von 6.4): Nach Eintragen und Zuruecknehmen eines nie committeten Eintrags steht die Liste wie im
# letzten Commit; freigeben.ps1 meldete dann einen Git-Fehler. Geprueft an einem Wegwerf-Repo im Temp-Ordner.
$cr = Join-Path $tempPath ("freigeben-tests-git-$id")
New-Item -ItemType Directory -Path $cr | Out-Null
$altEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& git -C $cr init -q 2>&1 | Out-Null
& git -C $cr config user.email test@example.org 2>&1 | Out-Null
& git -C $cr config user.name Test 2>&1 | Out-Null
& git -C $cr config commit.gpgsign false 2>&1 | Out-Null
[System.IO.File]::WriteAllText((Join-Path $cr 'liste.txt'), "a`n", $utf8)
& git -C $cr add liste.txt 2>&1 | Out-Null
& git -C $cr commit -q -m start 2>&1 | Out-Null
$ErrorActionPreference = $altEap
[System.IO.File]::WriteAllText((Join-Path $cr 'liste.txt'), "a`nb`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $cr 'liste.txt'), "a`n", $utf8)
Pruef "60 Commit: Liste wie im letzten Commit"   (Invoke-ListenCommit $cr 'liste.txt') 'unveraendert'
[System.IO.File]::WriteAllText((Join-Path $cr 'liste.txt'), "a`nb`n", $utf8)
Pruef "61 Commit: geaenderte Liste"              (Invoke-ListenCommit $cr 'liste.txt') 'committet'
Pruef "62 Commit: danach nichts offen"           ([string](& git -C $cr status --porcelain 2>$null)) ''
Pruef "63 Commit: kein Repo meldet Fehler"       (Invoke-ListenCommit (Join-Path $cr 'kein-repo') 'x.txt') 'fehler'
Remove-Item -LiteralPath $cr -Recurse -Force -ErrorAction SilentlyContinue

# Seit 6.7: Das eigene GitHub-Konto (-GitHubKonto) traegt nur der Besitzer ein. Aus einer umgeleiteten Eingabe geht es nicht.
$liste3 = Join-Path $tempPath ("freigeben-tests-extern-$id.txt")
[System.IO.File]::WriteAllText($liste3, "# Kopf`r`n", $utf8)
$psi.EnvironmentVariables['LEO_GUARD_EXTERN_KONFIG'] = $liste3
$psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'freigeben.ps1')`" -GitHubKonto anna-kocht"
$p = [System.Diagnostics.Process]::Start($psi)
$p.StandardInput.WriteLine('j')
$p.StandardInput.Close()
$ausgabe = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
$p.WaitForExit()
Pruef "64 -GitHubKonto umgeleitet"               $p.ExitCode "2"
Pruef "65 Liste dabei unveraendert"              ([System.IO.File]::ReadAllText($liste3) -eq "# Kopf`r`n") "True"
Pruef "66 Meldung nennt das eigene Fenster"      ($ausgabe -match 'eigenen PowerShell-Fenster') "True"
Remove-Item -LiteralPath $liste3 -ErrorAction SilentlyContinue

Remove-Item -LiteralPath $liste, $sperre -ErrorAction SilentlyContinue
""
if ($fehler -eq 0) { "ALLE $anzahl FAELLE BESTANDEN"; exit 0 }
else { "$fehler VON $anzahl FAELLEN ABWEICHEND"; exit 1 }
