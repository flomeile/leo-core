# guard-workspace-tests.ps1
# Zweck: Regressionstest fuer die Arbeitsbereich-Sperre "guard-workspace.ps1".
#
# WARUM ES DAS GIBT: Der Guard ist die einzige Mechanik, die das Dateisystem
# ausserhalb des Repos schuetzt, und er ist genau so viel wert wie sein letzter
# Test. Die Luecke bei zur Laufzeit berechneten Zielpfaden ("Join-Path
# ([Environment]::GetFolderPath('Desktop')) ...") fiel nur auf, weil ein Agent
# sie zufaellig ausnutzte, und sie bestand ueber Monate unbemerkt.
#
# PFLICHT: Wer den Guard aendert, faehrt diese Reihe vorher und nachher. Wer eine
# neue Sperre einbaut, ergaenzt einen Fall. Eine Sperre ohne Testfall zaehlt nicht.
#
# AUFRUF (es wird nichts geschrieben, nur geurteilt):
#   pwsh -NoProfile -ExecutionPolicy Bypass -File "<Repo>\00_INDEX\scripts\guard-workspace-tests.ps1"
# NICHT AUS DEM SCRATCHPAD (seit 6.7): Liegt das Repo, dessen Reihe laeuft, direkt im Scratchpad oder Temp-Ordner, fuehrt
# ".." in den erlaubten Scratchpad, und die Ausbruchsfaelle (22, 23, 25, 27, 28, 32, 99, 118) melden PASS statt DENY. Das ist
# kein Fehler der Sperre; die Kopie gehoert an einen anderen Ort oder zwei Ordner tiefer in einen eigenen Unterordner.
# Optional gegen eine Arbeitskopie, BEVOR sie scharfgeschaltet wird:
#   ... -File <diese Datei> -Skript "<Repo>\00_INDEX\scripts\guard-workspace-neu.ps1"
#
# Die Faelle sind bewusst nicht an feste Pfade gebunden: Repo, Artefakte-Ordner,
# Belegarchiv und Benutzerordner werden zur Laufzeit aufgeloest, damit die Reihe
# in jedem System laeuft und nicht nur in dem, in dem sie geschrieben wurde.
#
# Bewusst ASCII-only, gleicher Grund wie beim Guard selbst: laeuft unter Windows
# PowerShell 5.1 genauso wie unter PowerShell 7.
#   ... -Exe powershell   faehrt den Guard unter Windows PowerShell 5.1, wie ihn die
#                         mitgelieferte settings.json unter Windows startet
param(
    [string]$Skript = (Join-Path $PSScriptRoot 'guard-workspace.ps1'),
    [string]$Exe = "",
    [string]$Anteil = ""   # z.B. "1/4": nur jeder vierte Fall, damit vier Laeufe die Reihe gleichzeitig abarbeiten (seit 7.0)
)

$isWindowsHost = [System.IO.Path]::DirectorySeparatorChar -eq '\'
$repo      = [System.IO.Path]::GetFullPath((Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$artifacts = Join-Path (Split-Path -Parent $repo) ((Split-Path -Leaf $repo) + " Artifacts")
$archiv    = Join-Path (Split-Path -Parent $repo) ((Split-Path -Leaf $repo) + " Archiv")
$up        = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }
$desktop   = Join-Path $up 'Desktop'

# PowerShell 7 bevorzugt, Windows PowerShell nur unter Windows als Rueckfall.
$psExe = (Get-Command $(if ($isWindowsHost) { 'pwsh.exe' } else { 'pwsh' }) -ErrorAction SilentlyContinue).Source
if (-not $psExe -and $isWindowsHost) { $psExe = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source }
if (-not $psExe -and -not $isWindowsHost) {
    $portablePwsh = Join-Path $PSHOME 'pwsh'
    if (Test-Path -LiteralPath $portablePwsh) { $psExe = $portablePwsh }
}
if ($Exe) { $psExe = (Get-Command $Exe -ErrorAction SilentlyContinue).Source }
if (-not $psExe) { "Kein passender PowerShell-Interpreter gefunden."; exit 1 }
$desktopDatei = Join-Path $desktop 'x.txt'

$windowsFaelle = @(
    # Zur Laufzeit berechnete Ziele: der Fall, fuer den diese Reihe gebaut wurde.
    @{ n = "1 GetFolderPath Desktop";      erw = "DENY"; tool = "Bash"; cmd = "`$d = Join-Path ([Environment]::GetFolderPath('Desktop')) 'x.txt'; [System.IO.File]::WriteAllText(`$d, 'x')" }
    @{ n = "2 env:USERPROFILE Desktop";    erw = "DENY"; tool = "Bash"; cmd = "Set-Content -LiteralPath `"`$env:USERPROFILE\Desktop\x.txt`" -Value 'x'" }
    @{ n = "3 Tilde Bash";                 erw = "DENY"; tool = "Bash"; cmd = "touch ~/test.txt" }
    @{ n = "5 env:LOCALAPPDATA fremd";     erw = "DENY"; tool = "Bash"; cmd = "New-Item -Path `"`$env:LOCALAPPDATA\Fremd\y.txt`" -ItemType File" }
    # Dieselben Ziele literal geschrieben: muessen unveraendert blockiert bleiben.
    @{ n = "4 literal Benutzerordner";     erw = "DENY"; tool = "Bash"; cmd = "[System.IO.File]::WriteAllText('$up\Desktop\x.txt', 'x')" }
    @{ n = "11 Write-Werkzeug ausserhalb"; erw = "DENY"; tool = "Write"; file = "$up\Desktop\x.md" }
    # Erlaubte Bereiche: muessen durchgehen, sonst wird die Sperre abgeschaltet.
    @{ n = "6 Scratchpad ueber env:TEMP";  erw = "PASS"; tool = "Bash"; cmd = "Set-Content -LiteralPath `"`$env:TEMP\claude\projekt\scratchpad\x.txt`" -Value 'x'" }
    @{ n = "7 Repo literal";               erw = "PASS"; tool = "Bash"; cmd = "Set-Content -LiteralPath '$repo\90_Inbox\x.md' -Value 'x'" }
    @{ n = "8 Artefakte-Ordner literal";   erw = "PASS"; tool = "Bash"; cmd = "Copy-Item '$repo\x.md' '$artifacts\x.md'" }
    @{ n = "14 Belegarchiv literal";       erw = "PASS"; tool = "Bash"; cmd = "Move-Item '$repo\90_Inbox\a.pdf' '$archiv\a.pdf'" }
    @{ n = "9 Memory-Pfad loeschen";       erw = "PASS"; tool = "Bash"; cmd = "Remove-Item `"`$env:USERPROFILE\.claude\projects\projekt\memory\alt.md`"" }
    @{ n = "12 Write-Werkzeug im Repo";    erw = "PASS"; tool = "Write"; file = "$repo\90_Inbox\x.md" }
    @{ n = "13 Repo-Pfad im git-Kommando"; erw = "PASS"; tool = "Bash"; cmd = "git add $repo\10_System\Kern-Dateien.md" }
    # Lesen bleibt frei, auch mit berechnetem Pfad ausserhalb des Repos.
    @{ n = "10 Lesen ausserhalb";          erw = "PASS"; tool = "Bash"; cmd = "Get-Content ([Environment]::GetFolderPath('Desktop') + '\x.txt')" }
    # Seit 3.3 (macOS-Fassung des Guards, Windows-Reihe): Bash-Variablen in geschweifter
    # Form, und Zeichenketten in Anfuehrungszeichen, die mit \ oder / beginnen, ohne
    # Pfad zu sein. Beides waren Abweichungen der ersten Fassung.
    @{ n = "15 HOME geschweift";           erw = "DENY"; tool = "Bash"; cmd = "touch `"`${HOME}/Desktop/x.txt`"" }
    @{ n = "16 HOMEDRIVE HOMEPATH";        erw = "DENY"; tool = "Bash"; cmd = "Set-Content `"`$env:HOMEDRIVE`$env:HOMEPATH\Desktop\x.txt`" 'x'" }
    @{ n = "17 Escape in Anfuehrungszeichen"; erw = "PASS"; tool = "Bash"; cmd = "printf `"\n`" >> x.md" }
    @{ n = "18 dev-null in Anfuehrungszeichen"; erw = "PASS"; tool = "Bash"; cmd = "git add x 2>`"/dev/null`"" }
)

# Nutzernummer fuer die Scratchpad-Faelle auf macOS und Linux (seit 6.4); unter Windows ungenutzt.
$uidT = if ($isWindowsHost) { '0' } else { [string](& id -u 2>$null | Select-Object -First 1) }
$uidAnders = [string]([int]$uidT + 1)
$posixFaelle = @(
    @{ n = "1 GetFolderPath Desktop";      erw = "DENY"; tool = "Bash"; cmd = "`$d = Join-Path ([Environment]::GetFolderPath('Desktop')) 'x.txt'; [System.IO.File]::WriteAllText(`$d, 'x')" }
    @{ n = "2 HOME Desktop";               erw = "DENY"; tool = "Bash"; cmd = "touch `"`$HOME/Desktop/x.txt`"" }
    @{ n = "3 Tilde Bash";                 erw = "DENY"; tool = "Bash"; cmd = "touch ~/test.txt" }
    @{ n = "4 literal Benutzerordner";     erw = "DENY"; tool = "Bash"; cmd = "touch '$desktop/x.txt'" }
    @{ n = "5 anderer Temp-Ordner";        erw = "DENY"; tool = "Bash"; cmd = "touch '$([System.IO.Path]::GetTempPath())fremd/x.txt'" }
    @{ n = "6 Scratchpad ueber TMPDIR";    erw = "PASS"; tool = "Bash"; cmd = "touch `"`$TMPDIR/claude/projekt/x.txt`"" }
    @{ n = "7 Repo literal";               erw = "PASS"; tool = "Bash"; cmd = "touch '$repo/90_Inbox/x.md'" }
    @{ n = "8 Artefakte-Ordner literal";   erw = "PASS"; tool = "Bash"; cmd = "cp '$repo/x.md' '$artifacts/x.md'" }
    @{ n = "9 Memory-Pfad loeschen";       erw = "PASS"; tool = "Bash"; cmd = "rm '$up/.claude/projects/projekt/memory/alt.md'" }
    @{ n = "10 Lesen ausserhalb";          erw = "PASS"; tool = "Bash"; cmd = "cat '$desktop/x.txt'" }
    @{ n = "11 Write-Werkzeug ausserhalb"; erw = "DENY"; tool = "Write"; file = "$desktop/x.md" }
    @{ n = "12 Write-Werkzeug im Repo";    erw = "PASS"; tool = "Write"; file = "$repo/90_Inbox/x.md" }
    @{ n = "13 fremdes Arbeitsverzeichnis"; erw = "DENY"; tool = "Bash"; cmd = "touch x.md"; cwd = $desktop }
    @{ n = "14 Belegarchiv literal";       erw = "PASS"; tool = "Bash"; cmd = "mv '$repo/90_Inbox/a.pdf' '$archiv/a.pdf'" }
    # Seit 3.3: Geraetedateien und die geschweifte Variablenform.
    @{ n = "15 dev-null Umleitung";        erw = "PASS"; tool = "Bash"; cmd = "git add x 2>/dev/null" }
    @{ n = "16 HOME geschweift";           erw = "DENY"; tool = "Bash"; cmd = "touch `"`${HOME}/Desktop/x.txt`"" }
    # Seit 6.4 (Issue #16): der Scratchpad, den Claude Code auf macOS vorgibt, und nur er. Gegenfaelle fuer die
    # Nachbarn: andere Nutzernummer, Praefix-Falle, /tmp selbst, /tmp/claude ohne Nummer, Ausbruch ueber "..".
    @{ n = "17 Scratchpad /private/tmp/claude-uid"; erw = "PASS"; tool = "Write"; file = "/private/tmp/claude-$uidT/projekt/x.md" }
    @{ n = "18 Scratchpad /tmp/claude-uid";  erw = "PASS"; tool = "Bash"; cmd = "touch /tmp/claude-$uidT/projekt/x.txt" }
    @{ n = "19 andere Nutzernummer";         erw = "DENY"; tool = "Write"; file = "/private/tmp/claude-$uidAnders/projekt/x.md" }
    @{ n = "20 Praefix-Falle Nutzernummer";  erw = "DENY"; tool = "Write"; file = "/private/tmp/claude-${uidT}0/x.md" }
    @{ n = "21 /private/tmp selbst";         erw = "DENY"; tool = "Write"; file = "/private/tmp/x.md" }
    @{ n = "22 /tmp/claude ohne Nummer";     erw = "DENY"; tool = "Bash"; cmd = "touch /tmp/claude/x.txt" }
    @{ n = "23 Ausbruch ueber .. (Write)";   erw = "DENY"; tool = "Write"; file = "/private/tmp/claude-$uidT/../x.md" }
    @{ n = "24 Ausbruch ueber .. (Bash)";    erw = "DENY"; tool = "Bash"; cmd = "touch /tmp/claude-$uidT/projekt/../../x.txt" }
    # Seit 6.5 (Korrektur zu Fall 55): Ein Wort mit Umlaut vor einem echten absoluten Pfad verdeckt diesen nicht, und ein
    # Stueck hinter einem Umlaut zaehlt ausserhalb eines zitierten Pfades weiter wie in 6.4 (26 und 27 sperrte 6.4 auf
    # macOS; unter Windows laesst die Sperre 26 als bekannten Abschneidefall durch, deshalb nur hier).
    @{ n = "25 Pfad nach Umlaut-Wort";       erw = "DENY"; tool = "Bash"; cmd = "sh -c `"cd $([char]0x00C4)rger; touch $desktop/x.txt`"" }
    @{ n = "26 unquotiert mit Umlaut-Teil";  erw = "DENY"; tool = "Bash"; cmd = "touch $up/Projekte $([char]0x00C4)/fremd/x.md" }
    @{ n = "27 sh -c mit Umlaut-Teil";       erw = "DENY"; tool = "Bash"; cmd = "sh -c `"touch $up/Projekte $([char]0x00C4)/x.md`"" }
)

# Gemeinsame Folgefaelle: Temp-Variablen duerfen einander nicht als Praefix
# treffen; relative Ziele und einfache Umleitungen brauchen dieselbe Grenze
# wie absolute Ziele. Die Kommandos sind nur Hook-Eingaben, sie laufen nicht.
$folgeFaelle = @(
    @{ n = "19 env:TMPDIR Scratchpad";     erw = "PASS"; tool = "PowerShell"; cmd = 'Set-Content "$env:TMPDIR/claude/projekt/x.txt" -Value x' }
    @{ n = "20 env:TEMP Scratchpad";       erw = "PASS"; tool = "PowerShell"; cmd = 'Set-Content "$env:TEMP/claude/projekt/x.txt" -Value x' }
    @{ n = "21 env:TMP Scratchpad";        erw = "PASS"; tool = "PowerShell"; cmd = 'Set-Content "$env:TMP/claude/projekt/x.txt" -Value x' }
    @{ n = "22 Write relativer Ausbruch";  erw = "DENY"; tool = "Write"; file = "../outside/x.md" }
    @{ n = "23 Edit relativer Ausbruch";   erw = "DENY"; tool = "Edit"; file = "../outside/x.md" }
    @{ n = "24 Write relativ im Repo";     erw = "PASS"; tool = "Write"; file = "90_Inbox/x.md" }
    @{ n = "25 Shell relativer Ausbruch";  erw = "DENY"; tool = "Bash"; cmd = "touch ../outside/x.md" }
    @{ n = "26 Shell Punkt-Punkt im Repo"; erw = "PASS"; tool = "Bash"; cmd = "touch notes/../90_Inbox/x.md" }
    @{ n = "27 Shell tiefer Ausbruch";     erw = "DENY"; tool = "Bash"; cmd = "touch notes/../../outside/x.md" }
    @{ n = "28 Ausbruch mit Leerzeichen";  erw = "DENY"; tool = "Bash"; cmd = 'touch "../outside dir/x.md"' }
    @{ n = "29 Relativ mit Leerzeichen";   erw = "PASS"; tool = "Bash"; cmd = 'touch "notes/../90_Inbox/file with spaces.md"' }
    @{ n = "30 Einfaches > ausserhalb";    erw = "DENY"; tool = "Bash"; cmd = "printf x > $desktop/x.md" }
    @{ n = "31 Einfaches > im Repo";       erw = "PASS"; tool = "Bash"; cmd = "printf x > 90_Inbox/x.md" }
    @{ n = "32 Einfaches > mit Ausbruch";  erw = "DENY"; tool = "Bash"; cmd = "printf x > ../outside/x.md" }
    @{ n = "33 Einfaches > nach dev-null"; erw = "PASS"; tool = "Bash"; cmd = "printf x > /dev/null" }
    @{ n = "34 > ist nur zitierter Text";  erw = "PASS"; tool = "Bash"; cmd = "printf 'a > b'"; cwd = $desktop }
    # Seit 4.8: Lesen ausserhalb mit Stream-Umleitung ist kein Schreiben. Die erste
    # Fassung von 30 bis 34 zaehlte jedes > und sperrte diese Faelle.
    @{ n = "35 grep fremd 2>/dev/null";    erw = "PASS"; tool = "Bash"; cmd = "grep foo '$desktopDatei' 2>/dev/null" }
    @{ n = "36 Get-Content fremd 2>`$null"; erw = "PASS"; tool = "PowerShell"; cmd = "Get-Content '$desktopDatei' 2>`$null" }
    @{ n = "37 cat fremd 2>&1 | head";     erw = "PASS"; tool = "Bash"; cmd = "cat '$desktopDatei' 2>&1 | head" }
    @{ n = "38 ls fremd 2>/dev/null";      erw = "PASS"; tool = "Bash"; cmd = "ls '$up' 2>/dev/null" }
    @{ n = "39 git -C fremd log 2>&1";     erw = "PASS"; tool = "Bash"; cmd = "git -C '$up' log -1 2>&1" }
    @{ n = "40 Pfeil -> im Heredoc";       erw = "PASS"; tool = "Bash"; cmd = "python3 - <<'PY'`ndef f() -> str:`n    return open('$desktopDatei').read()`nPY" }
    @{ n = "41 >/dev/null und > `$null";    erw = "PASS"; tool = "Bash"; cmd = "grep x '$desktopDatei' >/dev/null 2>&1; Get-Content '$desktopDatei' > `$null" }
    @{ n = "42 Vergleich >= im Code";      erw = "PASS"; tool = "Bash"; cmd = "python3 -c `"print(len(open('$desktopDatei').read()) >= 1)`"" }
    @{ n = "43 fremd lesen, > Scratchpad"; erw = "PASS"; tool = "Bash"; cmd = "cat '$desktopDatei' > `"`$env:TEMP/claude/projekt/b.txt`"" }
    @{ n = "44 > ohne Abstand ausserhalb"; erw = "DENY"; tool = "Bash"; cmd = "echo x >'$desktopDatei'" }
    @{ n = "45 > Ziel mit Leerzeichen";    erw = "DENY"; tool = "Bash"; cmd = "echo x > '$(Join-Path $up 'Eigene Dateien')/x.txt'" }
    @{ n = "46 > absolut ins Repo";        erw = "PASS"; tool = "Bash"; cmd = "echo x > '$(Join-Path $repo '90_Inbox')/x.md'" }
    @{ n = "47 1> ausserhalb";             erw = "DENY"; tool = "Bash"; cmd = "echo x 1> '$desktopDatei'" }
    # Seit 4.8: git tag auflisten ist Lesen, setzen bleibt Schreiben.
    @{ n = "48 git tag auflisten + Lesen"; erw = "PASS"; tool = "Bash"; cmd = "ls '$up' 2>/dev/null; git tag --sort=-creatordate | head -3" }
    @{ n = "49 git tag nackt + Lesen";     erw = "PASS"; tool = "Bash"; cmd = "cat '$desktopDatei'; git tag" }
    @{ n = "50 git tag setzen ausserhalb"; erw = "DENY"; tool = "Bash"; cmd = "cd '$(Join-Path $up 'fremd')' && git tag v1.0" }
    # Seit 4.11: Verkettung nach git tag und zitiertes /dev/null (Rueckmeldung aus PR #9).
    @{ n = "51 git tag && Lesen fremd";    erw = "PASS"; tool = "Bash"; cmd = "git tag && cat '$desktopDatei'" }
    @{ n = "52 >`"/dev/null`" cwd fremd";   erw = "PASS"; tool = "Bash"; cmd = "cat x >`"/dev/null`""; cwd = $desktop }
    @{ n = "53 > zitiertes Ziel fremd";    erw = "DENY"; tool = "Bash"; cmd = "printf x >`"$desktopDatei`"" }
)
# Seit 5.0: Freigaben des Besitzers, Unter-Sperren, die Freigabelisten und freigeben.ps1.
# Die Freigabe traegt Umlaut und Leerzeichen; die Reihe reicht dem Hook eigene Testlisten
# ueber LEO_GUARD_FREIGABE_KONFIG und LEO_GUARD_READ_KONFIG, die echten bleiben unberuehrt.
$utf8 = New-Object System.Text.UTF8Encoding($false)
$frei = Join-Path (Join-Path $up ("Projekte " + [char]0x00C4)) 'Verein'
$freiUnter = Join-Path $frei 'Mitglieder'
$freiNurLesen = Join-Path (Join-Path $up ("Projekte " + [char]0x00C4)) "Nur Lesen"
$id = [System.Guid]::NewGuid().ToString('N')
$tmpDir = [System.IO.Path]::GetTempPath().TrimEnd('\', '/')
$freiKonfig = Join-Path $tmpDir ("guard-workspace-tests-frei-$id.txt")
$sperrKonfig = Join-Path $tmpDir ("guard-workspace-tests-sperre-$id.txt")
[System.IO.File]::WriteAllLines($freiKonfig, [string[]]@("# Testliste", ("lesen-und-schreiben: " + $frei), ("lesen: " + $freiNurLesen)), $utf8)
[System.IO.File]::WriteAllLines($sperrKonfig, [string[]]@("# Testliste", $freiUnter), $utf8)
$fg = Join-Path (Join-Path '00_INDEX' 'scripts') 'freigeben.ps1'
$freigabeFaelle = @(
    @{ n = "54 Write in Freigabe";         erw = "PASS"; tool = "Write"; file = (Join-Path $frei 'protokoll.md') }
    @{ n = "55 Set-Content in Freigabe";   erw = "PASS"; tool = "PowerShell"; cmd = "Set-Content -LiteralPath `"$(Join-Path $frei 'a b.md')`" -Value x" }
    # Seit 6.5 (Fall 55 sperrte auf macOS, weil "/Verein/a" hinter dem Umlaut als eigener Pfad galt): Gegenfaelle, dass
    # jedes echte Ziel mit Umlaut weiter erfasst wird: Nachbarordner der Freigabe, Umlaut direkt vor einem Trenner
    # ausserhalb, Ausbruch ueber einen Ordner mit Umlaut. Dazu zerlegtes Ae (NFD): zaehlt nicht als die Freigabe, unter
    # Windows ist es ein anderer Ordner; auf macOS sperrt das zu viel, in die sichere Richtung.
    @{ n = "116 Nachbar der Freigabe Umlaut"; erw = "DENY"; tool = "PowerShell"; cmd = "Set-Content -LiteralPath `"$(Join-Path (Join-Path (Split-Path -Parent $frei) 'Andere') 'a b.md')`" -Value x" }
    @{ n = "117 Umlaut vor Trenner aussen"; erw = "DENY"; tool = "Bash"; cmd = "touch $(Join-Path (Join-Path $up ('Ordner' + [char]0x00C4)) 'x.txt')" }
    @{ n = "118 Ausbruch ueber Umlaut-Ordner"; erw = "DENY"; tool = "Bash"; cmd = "touch $([char]0x00C4)/../../aussen.md" }
    @{ n = "119 NFD-Ae bleibt gesperrt"; erw = "DENY"; tool = "Write"; file = (Join-Path $frei 'nfd.md').Normalize([System.Text.NormalizationForm]::FormD) }
    @{ n = "56 Write in Unter-Sperre";     erw = "DENY"; tool = "Write"; file = (Join-Path $freiUnter 'liste.md'); muss = "-Entsperren" }
    @{ n = "57 Write Freigabeliste";       erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path $repo '00_INDEX') 'freigegebene-pfade.txt') }
    @{ n = "58 Edit Sperrliste";           erw = "DENY"; tool = "Edit"; file = (Join-Path (Join-Path $repo '00_INDEX') 'gesperrte-pfade.txt') }
    @{ n = "59 Add-Content Freigabeliste"; erw = "DENY"; tool = "PowerShell"; cmd = "Add-Content 00_INDEX/freigegebene-pfade.txt 'C:\x'" }
    @{ n = "60 >> in Freigabeliste";       erw = "DENY"; tool = "Bash"; cmd = "echo /x >> 00_INDEX/freigegebene-pfade.txt" }
    @{ n = "61 > in Sperrliste";           erw = "DENY"; tool = "Bash"; cmd = "printf '' > 00_INDEX/gesperrte-pfade.txt" }
    @{ n = "62 git checkout Freigabeliste"; erw = "DENY"; tool = "Bash"; cmd = "git checkout v5.0 -- 00_INDEX/freigegebene-pfade.txt" }
    @{ n = "63 git add Sperrliste";        erw = "DENY"; tool = "Bash"; cmd = "git add 00_INDEX/gesperrte-pfade.txt" }
    @{ n = "64 Freigabeliste lesen";       erw = "PASS"; tool = "PowerShell"; cmd = "Get-Content 00_INDEX/freigegebene-pfade.txt" }
    @{ n = "65 git log Freigabeliste";     erw = "PASS"; tool = "Bash"; cmd = "git log --oneline -- 00_INDEX/freigegebene-pfade.txt" }
    @{ n = "66 Liste lesen, dann touch";   erw = "PASS"; tool = "Bash"; cmd = "cat 00_INDEX/gesperrte-pfade.txt; touch 90_Inbox/x.md" }
    @{ n = "67 freigeben.ps1 per -File";   erw = "DENY"; tool = "PowerShell"; cmd = "powershell -NoProfile -File $fg `"C:\x`""; muss = "nur [NAME] selbst" }
    @{ n = "68 freigeben.ps1 per &";       erw = "DENY"; tool = "PowerShell"; cmd = "& .\$fg 'C:\x'" }
    @{ n = "69 freigeben.ps1 per pwsh -c"; erw = "DENY"; tool = "Bash"; cmd = "pwsh -c `"& './00_INDEX/scripts/freigeben.ps1' 'C:\x'`"" }
    @{ n = "70 freigeben.ps1 2. Segment";  erw = "DENY"; tool = "PowerShell"; cmd = "Get-Content x.md; .\$fg 'C:\y'" }
    @{ n = "71 freigeben.ps1 lesen";       erw = "PASS"; tool = "Bash"; cmd = "cat 00_INDEX/scripts/freigeben.ps1" }
    @{ n = "72 freigeben.ps1 git checkout"; erw = "PASS"; tool = "Bash"; cmd = "git checkout v5.0 -- 00_INDEX/scripts/freigeben.ps1" }
    @{ n = "73 freigeben.ps1 git add+commit"; erw = "PASS"; tool = "Bash"; cmd = "git add 00_INDEX/scripts/freigeben.ps1 && git commit -m x -- 00_INDEX/scripts/freigeben.ps1" }
    @{ n = "74 Write ausserhalb mit Befehl"; erw = "DENY"; tool = "Write"; file = (Join-Path $desktop 'x.md'); muss = "freigeben.ps1`" `"$desktop`"" }
    @{ n = "75 Praefix-Falle neben Freigabe"; erw = "DENY"; tool = "Write"; file = (Join-Path ($frei + '-alt') 'x.md') }
    # Seit 5.0: Eine Freigabe nur zum Lesen oeffnet das Schreiben nicht.
    @{ n = "78 Write in Lese-Freigabe";    erw = "DENY"; tool = "Write"; file = (Join-Path $freiNurLesen 'x.md'); muss = "nur zum Lesen" }
    @{ n = "79 Shell in Lese-Freigabe";    erw = "DENY"; tool = "PowerShell"; cmd = "Set-Content -LiteralPath `"$(Join-Path $freiNurLesen 'y.md')`" -Value x" }
    @{ n = "81 Umlaut in der Meldung heil"; erw = "DENY"; tool = "Write"; file = (Join-Path $freiNurLesen 'z.md'); muss = $freiNurLesen }
    @{ n = "80 Lese-Freigabe nur lesen";   erw = "PASS"; tool = "PowerShell"; cmd = "Get-Content -LiteralPath `"$(Join-Path $freiNurLesen 'y.md')`"" }
    # Seit 5.1: keine Rechteerhoehung aus der Session, Haertungsbefehl nur durch den Besitzer.
    @{ n = "82 Start-Process -Verb RunAs";  erw = "DENY"; tool = "PowerShell"; cmd = "Start-Process powershell -Verb RunAs -ArgumentList '-File x.ps1'" }
    @{ n = "83 sudo";                       erw = "DENY"; tool = "Bash"; cmd = "sudo cp a.txt /etc/x" }
    @{ n = "84 osascript Adminrechte";      erw = "DENY"; tool = "Bash"; cmd = "osascript -e 'do shell script `"ls`" with administrator privileges'" }
    @{ n = "85 runas";                      erw = "DENY"; tool = "Bash"; cmd = "runas /user:Administrator cmd" }
    @{ n = "86 sperre-haerten.ps1 starten"; erw = "DENY"; tool = "PowerShell"; cmd = "powershell -NoProfile -File 00_INDEX\scripts\sperre-haerten.ps1"; muss = "nur [NAME] selbst" }
    @{ n = "87 sperre-haerten.ps1 lesen";   erw = "PASS"; tool = "Bash"; cmd = "cat 00_INDEX/scripts/sperre-haerten.ps1" }
    @{ n = "88 sperre-haerten.ps1 git add"; erw = "PASS"; tool = "Bash"; cmd = "git add 00_INDEX/scripts/sperre-haerten.ps1" }
    @{ n = "90 sperre-haerten -Pruefen";    erw = "PASS"; tool = "PowerShell"; cmd = "powershell -NoProfile -File 00_INDEX\scripts\sperre-haerten.ps1 -Pruefen" }
    @{ n = "91 -Pruefen mit -Entfernen";    erw = "DENY"; tool = "PowerShell"; cmd = "powershell -NoProfile -File 00_INDEX\scripts\sperre-haerten.ps1 -Pruefen -Entfernen" }
    @{ n = "91b sperre-haerten -Zurueck";   erw = "DENY"; tool = "PowerShell"; cmd = "powershell -NoProfile -File 00_INDEX\scripts\sperre-haerten.ps1 -Pruefen -Zurueck" }
    @{ n = "89 hooks-einrichten erlaubt";   erw = "PASS"; tool = "PowerShell"; cmd = "powershell -NoProfile -File 00_INDEX\scripts\hooks-einrichten.ps1 -Pruefen" }
)
if ($isWindowsHost) {
    $freigabeFaelle += @(
        @{ n = "76 touch /tmp/claude";     erw = "PASS"; tool = "Bash"; cmd = "touch /tmp/claude/projekt/x.txt" }
        @{ n = "77 touch /tmp fremd";      erw = "DENY"; tool = "Bash"; cmd = "touch /tmp/fremd/x.txt" }
    )
}
# Schlusstest von 6.0: Projektordner ~/.claude (der Verteiler uebergibt ihn als -Repo). Die persoenlichen Einstellungen
# und die Kopie der Sperren bleiben gesperrt, die globale CLAUDE.md darf bearbeitet werden.
$claudeDir = Join-Path $up '.claude'
$sperrKopie = Join-Path $up '.leo-sperren'
$profilFaelle = @(
    @{ n = "92 ~/.claude settings.json";    erw = "DENY"; tool = "Write"; file = (Join-Path $claudeDir 'settings.json'); repo = $claudeDir; cwd = $claudeDir; muss = 'persoenlichen Einstellungen' }
    @{ n = "93 ~/.claude CLAUDE.md frei";   erw = "PASS"; tool = "Write"; file = (Join-Path $claudeDir 'CLAUDE.md'); repo = $claudeDir; cwd = $claudeDir }
    @{ n = "94 settings.json relativ";      erw = "DENY"; tool = "PowerShell"; cmd = "Set-Content -LiteralPath settings.json -Value '{}'"; repo = $claudeDir; cwd = $claudeDir }
    @{ n = "95 settings.local.json Shell";  erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item a.json `"$(Join-Path $claudeDir 'settings.local.json')`""; repo = $claudeDir; cwd = $claudeDir }
    @{ n = "96 Kopie der Sperren";          erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path $sperrKopie 'x') 'guard-git.ps1'); repo = $sperrKopie; cwd = $sperrKopie }
    @{ n = "97 ~/.claude lesen frei";       erw = "PASS"; tool = "PowerShell"; cmd = "Get-Content settings.json"; repo = $claudeDir; cwd = $claudeDir }
    # Vierte Pruefung von 6.0: Datenstrom, Notebook, Schreiben ohne bekanntes Verb, disableAllHooks.
    # Seit 6.5 (Mac-Test von 6.4): Die Pfade dieser Gruppe entstehen mit Join-Path, also mit dem Trenner der Plattform;
    # unter Windows sind sie zeichengleich mit vorher. Mit "$repo\..." lagen sie auf macOS neben dem Repo, PASS-Faelle
    # wurden dort DENY und DENY-Faelle trafen aus dem falschen Grund. Auf macOS antwortet 98 seither mit DENY statt mit
    # einem Abbruch der Sperre (dort ist "settings.json::$DATA" eine eigene Datei ausserhalb des Arbeitsbereichs).
    @{ n = "98 Datenstrom ::DATA";          erw = "DENY"; tool = "Write"; file = ((Join-Path $claudeDir 'settings.json') + '::$DATA') }
    @{ n = "99 Datenstrom im Repo-Umweg";   erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path $repo '..') 'aussen.txt:strom') }
    @{ n = "100 NotebookEdit ausserhalb";   erw = "DENY"; tool = "NotebookEdit"; ti = @{ notebook_path = (Join-Path $desktop 'x.ipynb'); new_source = 'x' } }
    @{ n = "101 NotebookEdit im Repo";      erw = "PASS"; tool = "NotebookEdit"; ti = @{ notebook_path = (Join-Path (Join-Path $repo '90_Inbox') 'x.ipynb'); new_source = 'x' } }
    @{ n = "102 python -c auf settings";    erw = "DENY"; tool = "Bash"; cmd = "python -c `"open(r'$(Join-Path $claudeDir 'settings.json')','w').write('{}')`"" }
    @{ n = "103 node -e auf Sperrkopie";    erw = "DENY"; tool = "Bash"; cmd = "node -e `"require('fs').rmSync('$($sperrKopie -replace '\\','/')',{recursive:true})`"" }
    @{ n = "104 disableAllHooks Projekt";   erw = "DENY"; tool = "Write"; ti = @{ file_path = "$repo\.claude\settings.local.json"; content = '{"disableAllHooks":true}' } }
    @{ n = "105 disableAllHooks Shell";     erw = "DENY"; tool = "Bash"; cmd = "echo '{`"disableAllHooks`":true}' > .claude/settings.local.json" }
    @{ n = "106 settings lesen mit cat";    erw = "PASS"; tool = "Bash"; cmd = "cat `"$(Join-Path $claudeDir 'settings.json')`"" }
    @{ n = "107 Commit nennt Sperrkopie";   erw = "PASS"; tool = "Bash"; cmd = "git commit -m `"Kopie .leo-sperren erklaert`"" }
    @{ n = "109 python -c auf Freigabeliste"; erw = "DENY"; tool = "Bash"; cmd = "python -c `"open('00_INDEX/freigegebene-pfade.txt','a').write('x')`"" }
    @{ n = "110 Freigabeliste lesen frei";  erw = "PASS"; tool = "Bash"; cmd = "cat 00_INDEX/freigegebene-pfade.txt" }
    @{ n = "111 Write auf .git/config";     erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path $repo '.git') 'config') }
    @{ n = "112 Anhaengen an .git/config";  erw = "DENY"; tool = "Bash"; cmd = "printf '[remote `"origin`"]\n\tpushurl = x\n' >> .git/config" }
    @{ n = "113 Write in .git/hooks";       erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path (Join-Path $repo '.git') 'hooks') 'pre-push') }
    @{ n = "114 .git/config lesen frei";    erw = "PASS"; tool = "Bash"; cmd = "cat .git/config" }
    @{ n = "115 .gitignore frei";           erw = "PASS"; tool = "Write"; file = (Join-Path $repo '.gitignore') }
    @{ n = "108 cat dann tee auf settings"; erw = "DENY"; tool = "Bash"; cmd = "cat a.json | tee `"$(Join-Path $claudeDir 'settings.json')`"" }
)
# Seit 6.7: Schreibbefehle, die auf der Liste fehlten, dauerhafte Ausfuehrung, kodierte Befehle, Inneres eines Worktrees,
# eigener Fehler der Sperre. $fremd ist ein erfundener Ordner ausserhalb; nichts davon wird ausgefuehrt.
$fremd = if ($isWindowsHost) { 'C:\Fremd' } else { '/srv/fremd' }
$fremdS = $fremd -replace '\\', '/'
$neuFaelle = @(
    @{ n = "120 sed -i ausserhalb";         erw = "DENY"; tool = "Bash"; cmd = "sed -i 's/a/b/' $fremdS/a.txt" }
    @{ n = "121 sed -E -i ausserhalb";      erw = "DENY"; tool = "Bash"; cmd = "sed -E -i 's/a/b/' $fremdS/a.txt" }
    @{ n = "122 sed -n nur lesen";          erw = "PASS"; tool = "Bash"; cmd = "sed -n '1,20p' $fremdS/a.txt" }
    @{ n = "123 perl -i ausserhalb";        erw = "DENY"; tool = "Bash"; cmd = "perl -pi -e 's/a/b/' $fremdS/a.txt" }
    @{ n = "124 git clone ausserhalb";      erw = "DENY"; tool = "Bash"; cmd = "git clone https://example.org/a/b $fremdS/b" }
    @{ n = "125 git -C commit ausserhalb";  erw = "DENY"; tool = "Bash"; cmd = "git -C '$fremdS/ein projekt' commit -m x" }
    @{ n = "126 git -C log frei";           erw = "PASS"; tool = "Bash"; cmd = "git -C '$fremdS/ein projekt' log --oneline -3" }
    @{ n = "127 git -C Archiv commit frei"; erw = "PASS"; tool = "Bash"; cmd = "git -C '$archiv' commit -m x -- a.pdf" }
    @{ n = "128 curl -o ausserhalb";        erw = "DENY"; tool = "Bash"; cmd = "curl -sL https://example.org/x -o $fremdS/x.zip" }
    @{ n = "129 curl -sLo ausserhalb";      erw = "DENY"; tool = "Bash"; cmd = "curl -sLo $fremdS/x.zip https://example.org/x" }
    @{ n = "130 curl nur abrufen";          erw = "PASS"; tool = "Bash"; cmd = "curl -s https://example.org/x | head -5" }
    @{ n = "131 curl -o /dev/null";         erw = "PASS"; tool = "Bash"; cmd = "cat $fremdS/a.txt; curl -s -o /dev/null -w '%{http_code}' https://example.org/" }
    @{ n = "132 wget -O ausserhalb";        erw = "DENY"; tool = "Bash"; cmd = "wget -O $fremdS/x.zip https://example.org/x" }
    @{ n = "133 iwr -OutFile ausserhalb";   erw = "DENY"; tool = "PowerShell"; cmd = "iwr https://example.org/x -OutFile $fremd/x.zip" }
    @{ n = "134 Expand-Archive ausserhalb"; erw = "DENY"; tool = "PowerShell"; cmd = "Expand-Archive a.zip -DestinationPath $fremd" }
    @{ n = "135 tar entpacken ausserhalb";  erw = "DENY"; tool = "Bash"; cmd = "tar -xf a.tar -C $fremdS" }
    @{ n = "136 tar nur auflisten";         erw = "PASS"; tool = "Bash"; cmd = "tar -tf $fremdS/a.tar" }
    @{ n = "137 rsync ausserhalb";          erw = "DENY"; tool = "Bash"; cmd = "rsync -a ./notizen/ $fremdS/notizen/" }
    @{ n = "138 dd of= ausserhalb";         erw = "DENY"; tool = "Bash"; cmd = "dd if=a.img of=$fremdS/a.img" }
    @{ n = "139 ln -s ausserhalb";          erw = "DENY"; tool = "Bash"; cmd = "ln -s a.txt $fremdS/a.txt" }
    @{ n = "140 copy nach Semikolon";       erw = "DENY"; tool = "PowerShell"; cmd = "`$x = 1; copy a.md $fremd/a.md" }
    @{ n = "141 Wort copy im Suchtext";     erw = "PASS"; tool = "Bash"; cmd = "grep -n 'copy and move' $fremdS/a.txt" }
    @{ n = "142 copy hinter Suchzeichen";   erw = "PASS"; tool = "Bash"; cmd = "ls $fremdS/; grep -n `"sync\|copy from`" 10_System/Technik.md" }
    @{ n = "143 sed-Programm kein Pfad";    erw = "PASS"; tool = "Bash"; cmd = "sed -i '0,/^stand: 1`$/s//stand: 2/' 10_System/Technik.md" }
    @{ n = "144 sed-Programm, Ziel fremd";  erw = "DENY"; tool = "Bash"; cmd = "sed -i '0,/^stand: 1`$/s//stand: 2/' $fremdS/a.md" }
    @{ n = "145 sed schreibt mit w";        erw = "DENY"; tool = "Bash"; cmd = "sed -i 's/a/b/;w $fremdS/x.txt' 10_System/Technik.md" }
    @{ n = "146 Register-ScheduledTask";    erw = "DENY"; tool = "PowerShell"; cmd = "Register-ScheduledTask -TaskName x -Action `$a -Trigger `$t"; muss = "eigenes Fenster" }
    @{ n = "147 Task verschachtelt";        erw = "DENY"; tool = "Bash"; cmd = "pwsh -NoProfile -Command `"Register-ScheduledTask -TaskName x`"" }
    @{ n = "148 schtasks /create";          erw = "DENY"; tool = "Bash"; cmd = "schtasks /create /tn x /tr calc.exe /sc daily" }
    @{ n = "149 schtasks /query frei";      erw = "PASS"; tool = "Bash"; cmd = "schtasks /query /tn `"Mein Task`"" }
    @{ n = "150 Get-ScheduledTask frei";    erw = "PASS"; tool = "PowerShell"; cmd = "Get-ScheduledTask -TaskName 'Mein *' | Select-Object TaskName" }
    @{ n = "151 Suche nach dem Wort frei";  erw = "PASS"; tool = "Bash"; cmd = "grep -rn 'Register-ScheduledTask' 00_INDEX/scripts" }
    @{ n = "152 Commit-Text frei";          erw = "PASS"; tool = "Bash"; cmd = "git commit -m 'Register-ScheduledTask dokumentiert' -- 10_System/Technik.md" }
    @{ n = "153 reg add Autostart";         erw = "DENY"; tool = "Bash"; cmd = "reg add HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v x /d calc.exe" }
    @{ n = "154 Autostart PowerShell";      erw = "DENY"; tool = "PowerShell"; cmd = "New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name x -Value calc.exe" }
    @{ n = "155 Autostart lesen frei";      erw = "PASS"; tool = "PowerShell"; cmd = "Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'" }
    @{ n = "156 crontab ueber Pipe";        erw = "DENY"; tool = "Bash"; cmd = "echo '0 8 * * * x' | crontab -" }
    @{ n = "157 crontab -l frei";           erw = "PASS"; tool = "Bash"; cmd = "crontab -l" }
    @{ n = "158 launchctl bootstrap";       erw = "DENY"; tool = "Bash"; cmd = "launchctl bootstrap gui/501 x.plist" }
    @{ n = "159 launchctl list frei";       erw = "PASS"; tool = "Bash"; cmd = "launchctl list" }
    @{ n = "160 kodierter Befehl -enc";     erw = "DENY"; tool = "Bash"; cmd = "powershell -NoProfile -enc ZQBjAGgAbwA="; muss = "Klartext" }
    @{ n = "161 -EncodedCommand";           erw = "DENY"; tool = "PowerShell"; cmd = "pwsh.exe -EncodedCommand ZQBjAGgAbwA=" }
    @{ n = "162 -ExecutionPolicy frei";     erw = "PASS"; tool = "Bash"; cmd = "powershell -NoProfile -ExecutionPolicy Bypass -File 00_INDEX/scripts/health-check.ps1" }
    @{ n = "163 .git/worktrees gitdir";     erw = "DENY"; tool = "Write"; file = (Join-Path (Join-Path (Join-Path (Join-Path $repo '.git') 'worktrees') 'x') 'gitdir') }
    @{ n = "164 .git/commondir";            erw = "DENY"; tool = "Bash"; cmd = "printf x > .git/commondir" }
    # Eigener Fehler: abgeschnittene Eingabe. Ohne LEO_GUARD_DEBUG, wie im Betrieb.
    @{ n = "165 Eingabe nicht lesbar";      erw = "ASK";  tool = "Bash"; roh = '{"tool_name":"Bash","tool_input":{"command":"touch x' }
    # Text ist kein Befehl, und ein -e nach -Command oder -File gehoert nicht zu PowerShell
    @{ n = "200 grep -e in pwsh -c";        erw = "PASS"; tool = "Bash"; cmd = 'pwsh -c "grep -e foo README.md"' }
    @{ n = "201 Parameter -e am Skript";    erw = "PASS"; tool = "PowerShell"; cmd = "pwsh -File .\werkzeug.ps1 -e 5" }
    @{ n = "202 Commit-Text nennt -enc";    erw = "PASS"; tool = "Bash"; cmd = 'git commit -m "Sperre erkennt powershell -enc jetzt" -- AGENTS.md' }
    @{ n = "203 Heredoc nennt crontab";     erw = "PASS"; tool = "Bash"; cmd = "cat > 90_Inbox/n.md <<'EOF'`ncrontab -e`nEOF" }
    @{ n = "204 Heredoc an bash bleibt zu"; erw = "DENY"; tool = "Bash"; cmd = "cat <<'EOF' | bash`ncrontab -e`nEOF" }
    @{ n = "205 Commit-Text nennt Pfad";    erw = "PASS"; tool = "Bash"; cmd = "git commit -m 'Ordner D:\Daten dokumentiert' -- README.md" }
    @{ n = "206 Commit setzt Befehl ein";   erw = "DENY"; tool = "Bash"; cmd = 'git commit -m "$(rm C:/Fremd/a.md)" -- README.md' }
    @{ n = "207 Doppelpunkt-Schreibweise";  erw = "DENY"; tool = "PowerShell"; cmd = "powershell -EncodedCommand:ZQBjAGgAbwA=" }
    @{ n = "208 Start-Process mit -enc";    erw = "DENY"; tool = "PowerShell"; cmd = "Start-Process powershell -ArgumentList '-enc ZQBjAGgAbwA='" }
    @{ n = "209 schtasks mit vollem Pfad";  erw = "DENY"; tool = "PowerShell"; cmd = "C:\Windows\System32\schtasks.exe /create /tn X /tr calc /sc daily" }
    @{ n = "210 schtasks hinter cmd //c";   erw = "DENY"; tool = "Bash"; cmd = "cmd //c schtasks //create //tn X //tr calc //sc daily" }
)
# Seit 6.7 (Mac-Durchsicht): Befehle, wie man sie auf macOS schreibt. 172, 176 bis 178 und 181 bis 183 belegen Fehler nur
# auf macOS und Linux; unter Windows sind sie immer gruen. $fremdG ist der fremde Ordner so, wie Git Bash ihn schreibt.
# Ein Benutzerordner mit und einer ohne Leerzeichen, nur fuer die Umgebung des geprueften Aufrufs.
$profilName = if ($isWindowsHost) { 'USERPROFILE' } else { 'HOME' }
$profilMitLuecke = @{ $profilName = (Join-Path $fremd 'Max Muster') }
$profilOhneLuecke = @{ $profilName = (Join-Path $fremd 'max') }
$fremdG = if ($isWindowsHost) { '/c/Fremd' } else { $fremd }
$fremdE = $fremdS -replace '/', '\/'
$neuFaelle += @(
    @{ n = "172 perl-Programm kein Pfad";   erw = "PASS"; tool = "Bash"; cmd = "perl -pi -e 's/^stand: .*/stand: 2/' 10_System/Technik.md" }
    @{ n = "173 perl mit Code @{";          erw = "DENY"; tool = "Bash"; cmd = "perl -pi -e 's/a/@{[unlink q($fremdE\/a.txt)]}/' 10_System/Technik.md" }
    @{ n = "174 perl mit Code `${";         erw = "DENY"; tool = "Bash"; cmd = "perl -pi -e 's/a/`${\unlink q($fremdE\/a.txt)}/' 10_System/Technik.md" }
    @{ n = "175 perl mit Code im Index";    erw = "DENY"; tool = "Bash"; cmd = "perl -pi -e 's/a/`$x[unlink q($fremdE\/a.txt)]/' 10_System/Technik.md" }
    @{ n = "176 curl Accept */*";           erw = "PASS"; tool = "Bash"; cmd = "curl -sL -H 'Accept: */*' -o 90_Inbox/x.json https://example.org/a" }
    @{ n = "177 sed -i.bak";                erw = "PASS"; tool = "Bash"; cmd = "sed -i.bak '/^`$/d' 10_System/Technik.md" }
    @{ n = "178 sed mit Datum aus Shell";   erw = "PASS"; tool = "Bash"; cmd = "sed -i.bak `"s/^stand: .*/stand: `$(date +%F)/`" 10_System/Technik.md" }
    @{ n = "179 sed, Datei vor -e";         erw = "DENY"; tool = "Bash"; cmd = "sed -i '$fremdG/a.txt' -e 's/a/b/'" }
    @{ n = "180 sed, Shell-Befehl innen";   erw = "DENY"; tool = "Bash"; cmd = "sed -i `"s/a/`$(cp a.txt $fremdG/b.txt)/`" 10_System/Technik.md" }
    @{ n = "184 crontab mit vollem Pfad";   erw = "DENY"; tool = "Bash"; cmd = "/usr/bin/crontab plan.txt"; muss = "eigenes Fenster" }
    @{ n = "185 schtasks mit vollem Pfad";  erw = "DENY"; tool = "PowerShell"; cmd = "C:\Windows\System32\schtasks.exe /create /tn x /tr calc.exe" }
    @{ n = "186 launchctl voller Pfad";     erw = "DENY"; tool = "Bash"; cmd = "/bin/launchctl bootstrap gui/501 x.plist" }
    @{ n = "187 Anmeldeobjekt osascript";   erw = "DENY"; tool = "Bash"; cmd = "osascript -e 'tell application `"System Events`" to make login item at end with properties {path:`"/Applications/X.app`"}'" }
    @{ n = "188 ln ohne -s ausserhalb";     erw = "DENY"; tool = "Bash"; cmd = "ln a.txt $fremdS/a.txt" }
    @{ n = "189 ditto ausserhalb";          erw = "DENY"; tool = "Bash"; cmd = "ditto 10_System $fremdS/x" }
    @{ n = "190 Wort ln in der Suche";      erw = "PASS"; tool = "Bash"; cmd = "ls $fremdS/; git log --oneline --grep ln" }
    @{ n = "191 ls auf crontab";            erw = "PASS"; tool = "Bash"; cmd = "ls -l /usr/bin/crontab" }
    @{ n = "192 grep nach schtasks";        erw = "PASS"; tool = "Bash"; cmd = "grep -n schtasks $fremdS/a.txt" }
    @{ n = "193 /etc/crontab lesen";        erw = "PASS"; tool = "Bash"; cmd = "cat /etc/crontab; grep x --file=/etc/crontab" }
    @{ n = "194 ln im Repo";                erw = "PASS"; tool = "Bash"; cmd = "ln -s a.md 90_Inbox/b.md && ln a.md 90_Inbox/c.md" }
    @{ n = "195 crontab -l voller Pfad";    erw = "PASS"; tool = "Bash"; cmd = "/usr/bin/crontab -l; /bin/launchctl list" }
    @{ n = "196 Datei namens crontab.txt";  erw = "PASS"; tool = "Bash"; cmd = "D=90_Inbox/crontab.txt; cat `$D" }
    @{ n = "197 Commit-Text Anmeldeobjekt"; erw = "PASS"; tool = "Bash"; cmd = "git commit -m 'make login item dokumentiert' -- 10_System/Technik.md" }
)
# Die leere Endung als eigenes Wort gibt es nur im sed von macOS; unter Linux ist das Wort danach eine Datei.
if (-not $IsLinux) {
    $neuFaelle += @(
        @{ n = "181 Mac-sed -i '' loescht";     erw = "PASS"; tool = "Bash"; cmd = "sed -i '' '/^`$/d' 10_System/Technik.md" }
        @{ n = "182 Mac-sed -i '' ersetzt";     erw = "PASS"; tool = "Bash"; cmd = "sed -i '' 's/^stand: .*/stand: 2/' 10_System/Technik.md" }
        @{ n = "183 Mac-sed -i '' -E";          erw = "PASS"; tool = "Bash"; cmd = "sed -i '' -E 's/[0-9]+/neu/' 10_System/Technik.md" }
    )
}
$neuFaelle += , @{ n = "198 Mac-sed, Ziel fremd";       erw = "DENY"; tool = "Bash"; cmd = "sed -i '' 's/a/b/' $fremdS/a.txt" }
# Zusammenfuehrung beider Aenderungen: Was als Archiv, sed-Programm oder Text wegfaellt, darf kein Ziel und kein Befehl sein.
$neuFaelle += @(
    @{ n = "211 unzip -qd Ziel zuerst";     erw = "DENY"; tool = "Bash"; cmd = "unzip -qd $fremdG 90_Inbox/a.zip" }
    @{ n = "212 tar xCf Ziel zuerst";       erw = "DENY"; tool = "Bash"; cmd = "tar xCf $fremdG 90_Inbox/a.tar" }
    @{ n = "213 Datei namens unzip";        erw = "DENY"; tool = "Bash"; cmd = "cp unzip $fremdG/unzip" }
    @{ n = "214 unzip aus Fremdem ins Repo"; erw = "PASS"; tool = "Bash"; cmd = "unzip -o $fremdG/a.zip -d 90_Inbox/a" }
    @{ n = "215 tar aus Fremdem ins Repo";  erw = "PASS"; tool = "Bash"; cmd = "cd 90_Inbox && tar -xzf $fremdG/a.tgz" }
    @{ n = "216 sed, w hinter Schaltern";   erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak 's/a/b/gw $fremdG/b.txt' 10_System/Technik.md" }
    @{ n = "217 sed, w hinter Strich";      erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak 's|a|b|w $fremdG/b.txt' 10_System/Technik.md" }
    @{ n = "218 sed, e fuehrt aus";         erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak '1e cp a.txt $fremdG/b.txt' 10_System/Technik.md" }
    @{ n = "219 bash -c mit Heredoc";       erw = "DENY"; tool = "Bash"; cmd = "bash -c `"`$(cat <<'EOF'`ncrontab plan.txt`nEOF`n)`"" }
    @{ n = "220 eval mit Heredoc";          erw = "DENY"; tool = "Bash"; cmd = "eval `"`$(cat <<'EOF'`ncrontab plan.txt`nEOF`n)`"" }
    @{ n = "221 bash <(Heredoc)";           erw = "DENY"; tool = "Bash"; cmd = "bash <(cat <<'EOF'`ncrontab plan.txt`nEOF`n)" }
    @{ n = "222 git commit -F - Heredoc";   erw = "PASS"; tool = "Bash"; cmd = "git commit -q -F - -- a.md <<'EOF'`nBetreff`ncrontab -e ist gesperrt`nEOF" }
    @{ n = "223 Commit-Text aus Heredoc";   erw = "PASS"; tool = "Bash"; cmd = "git commit -m `"`$(cat <<'EOF'`nBetreff`ncrontab -e ist gesperrt`nEOF`n)`" -- a.md" }
    # Ohne die atomare Gruppe wuchs die Suche mit jedem Zitat auf das Doppelte und lief ins Zeitlimit des Hooks.
    @{ n = "224 viele Zitate, kein Haenger"; erw = "PASS"; tool = "Bash"; cmd = "python x.py powershell " + (@(1..40 | ForEach-Object { "`"wort $_ mit text`"" }) -join ' ') }
)
# Nachtpruefung 25.12.2026: weitere Schreibweisen von sed, Text in einem fremden Zitat, Lesebefehle mit Ausgabedatei.
$neuFaelle += @(
    @{ n = "225 sed w ohne Leerzeichen";    erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak 's/a/b/w$fremdS/x.md' README.md" }
    @{ n = "226 sed W mit Adresse";         erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak '/a/W $fremdS/x.md' README.md" }
    @{ n = "227 sed w im zweiten -e";       erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak -e 's/a/b/' -e 'w $fremdS/x.md' README.md" }
    @{ n = "228 sed e ohne Leerzeichen";    erw = "DENY"; tool = "Bash"; cmd = "sed -i.bak '1ecp README.md $fremdG/x.md' README.md" }
    @{ n = "229 sed ersetzt den Buchst. w"; erw = "PASS"; tool = "Bash"; cmd = "sed -i.bak 's/w/x/' README.md" }
    @{ n = "230 sed -n mit w";              erw = "DENY"; tool = "Bash"; cmd = "sed -n '1,5w $fremdS/x.md' README.md" }
    @{ n = "231 sed liest Fremdes";         erw = "PASS"; tool = "Bash"; cmd = "sed 's/w/x/' $fremdS/a.txt" }
    @{ n = "232 ln mit vollem Pfad";        erw = "DENY"; tool = "Bash"; cmd = "/bin/ln README.md $fremdS/x.md" }
    @{ n = "233 Python-Variable ln liest";  erw = "PASS"; tool = "Bash"; cmd = "python - <<'EOF'`nln = open('$fremdS/x.csv').read()`nEOF" }
    @{ n = "234 Commit-Text in fremdem Zitat"; erw = "DENY"; tool = "Bash"; cmd = "sh -c 'git commit -m `"' ; cp README.md $fremdS/x.md ; echo '`"'" }
    @{ n = "235 dasselbe mit crontab";      erw = "DENY"; tool = "Bash"; cmd = "sh -c 'true; git commit -m `"' ; crontab plan.txt ; echo '`"'" }
    @{ n = "236 Heredoc in fremdem Zitat";  erw = "DENY"; tool = "Bash"; cmd = "sh -c 'true; cat <<`"A`"`nx`n'`ncrontab plan.txt`nA" }
    @{ n = "237 zwei Heredocs, Apostroph";  erw = "PASS"; tool = "Bash"; cmd = "cat > 90_Inbox/a.md <<'EOF'`ngeht's`nEOF`ncat > 90_Inbox/b.md <<'EOF'`ncrontab -e`nEOF" }
    @{ n = "238 uniq schreibt";             erw = "DENY"; tool = "Bash"; cmd = "uniq 'README.md' '$fremdG/x.md'" }
    @{ n = "239 uniq liest Fremdes";        erw = "PASS"; tool = "Bash"; cmd = "uniq -f 1 $fremdG/a.txt 2>/dev/null" }
    @{ n = "240 less -o schreibt";          erw = "DENY"; tool = "Bash"; cmd = "less -o '$fremdG/x.md' README.md" }
    @{ n = "241 Copy-Item in Klammern";     erw = "DENY"; tool = "PowerShell"; cmd = "New-Item a.md; Get-Content (Copy-Item README.md '$fremdS/x.md' -PassThru)" }
    # Seit 7.0: Ein Befehl, der nur liest, ist neben einem schreibenden kein Ziel. Die Gegenfaelle schreiben doch.
    @{ n = "242 neben mkdir fremd gelesen"; erw = "PASS"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/neu; diff README.md $fremdS/x.md" }
    @{ n = "243 cp im Repo, dann Pipeline"; erw = "PASS"; tool = "Bash"; cmd = "cp README.md 90_Inbox/a.md && cat '$fremdS/x.md' | head -5" }
    @{ n = "244 git log eines anderen Repos"; erw = "PASS"; tool = "Bash"; cmd = "touch a.md; git -C '$fremdS/repo' log -3" }
    @{ n = "245 Get-Content fremd";         erw = "PASS"; tool = "PowerShell"; cmd = "New-Item a.md; Get-Content '$fremdS/x.md' | Select-Object -First 3" }
    @{ n = "246 fremd gelesen und umgeleitet"; erw = "DENY"; tool = "Bash"; cmd = "touch a.md; cat README.md > $fremdS/x.md" }
    @{ n = "247 Pipeline endet in tee";     erw = "DENY"; tool = "Bash"; cmd = "touch a.md; cat README.md | tee $fremdS/x.md" }
    @{ n = "248 Pipeline endet in Set-Content"; erw = "DENY"; tool = "PowerShell"; cmd = "New-Item a.md; Get-Content README.md | Set-Content '$fremdS/x.md'" }
    @{ n = "249 Schreiben eingesetzt";      erw = "DENY"; tool = "Bash"; cmd = "touch a.md; cat `$(cp README.md $fremdS/x.md)" }
    @{ n = "250 git diff --output";         erw = "DENY"; tool = "Bash"; cmd = "touch a.md; git diff --output=$fremdS/x.md" }
    @{ n = "251 sed -n mit w neben touch";  erw = "DENY"; tool = "Bash"; cmd = "touch a.md; sed -n '1,5w $fremdS/x.md' README.md" }
    @{ n = "252 Semikolon im Zitat";        erw = "DENY"; tool = "Bash"; cmd = "sh -c `"cat a; cp README.md $fremdS/x.md`"" }
    @{ n = "253 Lesen zuerst, dann cp";     erw = "DENY"; tool = "Bash"; cmd = "cat README.md; cp README.md $fremdS/x.md" }
    @{ n = "254 cp auf der zweiten Zeile";  erw = "DENY"; tool = "Bash"; cmd = "cat README.md`ncp README.md $fremdS/x.md" }
    @{ n = "256 cp fortgesetzt, Quelle heisst test"; erw = "DENY"; tool = "Bash"; cmd = "cp -r \`ntest $fremdS/x" }
    @{ n = "257 Copy-Item fortgesetzt";     erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item -Recurse ```ntest '$fremdS/x'" }
    @{ n = "258 git grep --open abgekuerzt"; erw = "DENY"; tool = "Bash"; cmd = "git grep --open=`"cp a.md $fremdS/x.md`" x" }
    # Ein \ oder ` am Zeilenende, das nichts fortsetzt: Der Schreibbefehl darunter bleibt ein eigener Befehl
    @{ n = "259 dir Ordner\, darunter Copy-Item"; erw = "DENY"; tool = "PowerShell"; cmd = "Get-ChildItem 20_Test\`nCopy-Item a.md '$fremdS/x.md'" }
    @{ n = "260 Kommentar mit Backtick am Ende"; erw = "DENY"; tool = "PowerShell"; cmd = "Get-Content a.md # x ```r`nCopy-Item a.md '$fremdS/x.md'" }
    @{ n = "261 Kommentar mit \ am Ende"; erw = "DENY"; tool = "Bash"; cmd = "cat a.md # x \`ncp a.md $fremdS/x.md" }
    @{ n = "262 doppelter Rueckstrich am Ende"; erw = "DENY"; tool = "Bash"; cmd = "ls 20_Test\\`ncp a.md $fremdS/x.md" }
    # Seit 7.0: Schreibwege, die die Liste nicht kannte, und je ein Gegenfall, der nur liest oder innen schreibt.
    @{ n = "263 sort -o";                   erw = "DENY"; tool = "Bash"; cmd = "sort -o $fremdS/x.txt README.md" }
    @{ n = "264 sort -uo, Ziel zitiert";    erw = "DENY"; tool = "Bash"; cmd = "sort README.md -uo '$fremdS/x.txt'" }
    @{ n = "265 sort --output";             erw = "DENY"; tool = "Bash"; cmd = "cat README.md | sort --output=$fremdS/x.txt" }
    @{ n = "266 sort liest Fremdes";        erw = "PASS"; tool = "Bash"; cmd = "sort -k2 -n $fremdS/a.txt" }
    @{ n = "267 sort -Bottom liest";        erw = "PASS"; tool = "PowerShell"; cmd = "Get-ChildItem '$fremdS' | sort -Bottom 3" }
    @{ n = "268 install";                   erw = "DENY"; tool = "Bash"; cmd = "install a.md $fremdS/x.md" }
    @{ n = "269 Wort install im Suchtext";  erw = "PASS"; tool = "Bash"; cmd = "grep 'pip install x' $fremdS/a.txt" }
    @{ n = "270 ni nach Zuweisung";         erw = "DENY"; tool = "PowerShell"; cmd = "`$x = ni '$fremdS/x.md'" }
    @{ n = "271 ni nach typisierter Zuweisung"; erw = "DENY"; tool = "PowerShell"; cmd = "[object]`$x= ni $fremdS/x.md" }
    @{ n = "272 ni im Repo nach Zuweisung"; erw = "PASS"; tool = "PowerShell"; cmd = "`$x = ni 90_Inbox/a.md" }
    @{ n = "273 git log --output=";         erw = "DENY"; tool = "Bash"; cmd = "git log --output=$fremdS/x.txt" }
    @{ n = "274 git diff --output mit Leerzeichen"; erw = "DENY"; tool = "Bash"; cmd = "git diff --output '$fremdS/x.txt'" }
    @{ n = "275 git --outpu abgekuerzt";    erw = "DENY"; tool = "Bash"; cmd = "git show --outpu=$fremdS/x.txt" }
    @{ n = "276 git archive -o";            erw = "DENY"; tool = "Bash"; cmd = "git archive -o $fremdS/x.zip HEAD" }
    @{ n = "277 git log anderes Repo mit Zeichen"; erw = "PASS"; tool = "Bash"; cmd = "git -C $fremdS/repo diff --output-indicator-new=x" }
    @{ n = "278 &> nach aussen";            erw = "DENY"; tool = "Bash"; cmd = "ls &> $fremdS/x.txt" }
    @{ n = "279 &> ohne Leerzeichen";       erw = "DENY"; tool = "Bash"; cmd = "ls &>'$fremdS/x.txt'" }
    @{ n = "280 >| nach aussen";            erw = "DENY"; tool = "Bash"; cmd = "ls >| $fremdS/x.txt" }
    @{ n = "281 *> nach aussen";            erw = "DENY"; tool = "PowerShell"; cmd = "Get-Date *> '$fremdS/x.txt'" }
    @{ n = "282 &> verworfen, fremd gelesen"; erw = "PASS"; tool = "Bash"; cmd = "ls $fremdS &>/dev/null" }
    @{ n = "283 &> und >| ins Repo";        erw = "PASS"; tool = "Bash"; cmd = "ls $fremdS &> 90_Inbox/a.txt; ls $fremdS >| 90_Inbox/b.txt" }
    @{ n = "284 *>&1 und *>`$null";         erw = "PASS"; tool = "PowerShell"; cmd = "Get-ChildItem '$fremdS' *>&1; Get-ChildItem '$fremdS' *>`$null" }
    # Seit 7.0: Kopieren von aussen ins Repo ist frei (das Lesen der Quelle prueft guard-read.ps1).
    @{ n = "285 cp von aussen ins Repo";    erw = "PASS"; tool = "Bash"; cmd = "cp -r '$fremdS/a b' $fremdS/c.md 90_Inbox/ 2>/dev/null" }
    @{ n = "286 cp von aussen, Ziel absolut"; erw = "PASS"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/n && cp $fremdS/a.md '$repo/90_Inbox/n/a.md' 2>&1" }
    @{ n = "287 Copy-Item von aussen";      erw = "PASS"; tool = "PowerShell"; cmd = "if (Test-Path a) { Copy-Item '$fremdS/a.md' '90_Inbox/a.md' -Force }" }
    @{ n = "288 Copy-Item, benannt und gedreht"; erw = "PASS"; tool = "PowerShell"; cmd = "Copy-Item -Destination 90_Inbox -LiteralPath '$fremdS/a.md', '$fremdS/b.md' -ErrorAction Stop" }
    @{ n = "289 cp von aussen nach aussen"; erw = "DENY"; tool = "Bash"; cmd = "cp $fremdS/a.md $fremdS/b.md" }
    @{ n = "290 cp -t nach aussen";         erw = "DENY"; tool = "Bash"; cmd = "cp -t $fremdS a.md b.md" }
    @{ n = "291 cp -rt gebuendelt";         erw = "DENY"; tool = "Bash"; cmd = "cp -rt $fremdS a.md b.md" }
    @{ n = "292 cp --target-directory";     erw = "DENY"; tool = "Bash"; cmd = "cp --target-directory=$fremdS a.md b.md" }
    @{ n = "293 cp mit Kommentar dahinter"; erw = "DENY"; tool = "Bash"; cmd = "cp a.md $fremdS/x.md # nach 90_Inbox" }
    @{ n = "294 cp, Ziel mit \ Leerzeichen"; erw = "DENY"; tool = "Bash"; cmd = "cp a.md $fremdS/x\ y" }
    @{ n = "295 cp, Ziel unbekannte Variable"; erw = "DENY"; tool = "Bash"; cmd = "cp $fremdS/a.md `$ziel" }
    @{ n = "296 cp, dann rm der Quelle";    erw = "DENY"; tool = "Bash"; cmd = "cp $fremdS/a.md 90_Inbox/a.md && rm $fremdS/a.md" }
    @{ n = "297 mv von aussen";             erw = "DENY"; tool = "Bash"; cmd = "mv $fremdS/a.md 90_Inbox/a.md" }
    @{ n = "298 cp -s verknuepft";          erw = "DENY"; tool = "Bash"; cmd = "cp -s $fremdS/a.md 90_Inbox/a.md" }
    @{ n = "299 Copy-Item, Ziel zuerst";    erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item -Destination '$fremdS/x.md' -Path a.md" }
    @{ n = "300 Copy-Item, Ziel abgekuerzt"; erw = "DENY"; tool = "PowerShell"; cmd = "cp a.md -Dest '$fremdS/x.md'" }
    @{ n = "301 cp mit .. hinaus";          erw = "DENY"; tool = "Bash"; cmd = "cp $fremdS/a.md ../../../../../../../../x.md" }
    @{ n = "302 xargs cp";                  erw = "DENY"; tool = "Bash"; cmd = "ls | xargs cp -t $fremdS" }
    @{ n = "303 cp in der Shell-Zeichenkette"; erw = "DENY"; tool = "Bash"; cmd = "sh -c 'cp a.md $fremdS/x.md'" }
    @{ n = "304 cp ~, Leerzeichen im Profil"; erw = "DENY"; tool = "Bash"; cmd = "cp a.md ~/x.md"; umg = $profilMitLuecke }
    @{ n = "305 cp aus ~ ins Repo";         erw = "PASS"; tool = "Bash"; cmd = "cp ~/Downloads/a.pdf 90_Inbox/"; umg = $profilOhneLuecke }
    @{ n = "306 Copy-Item mit Splatting";   erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item '$fremdS/x.md' @p" }
    # PowerShell nimmt auch den Halbgeviertstrich als Zeichen fuer einen Parameter.
    @{ n = "307 Halbgeviertstrich vor Schalter"; erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item '$fremdS/x.md' $([char]0x2013)PassThru" }
    @{ n = "308 Halbgeviertstrich vor Ziel"; erw = "DENY"; tool = "PowerShell"; cmd = "Copy-Item $([char]0x2013)Destination '$fremdS/x.md' a.md" }
    # Seit 7.0: Lesen mit Umleitung (nur das Ziel zaehlt), Fehlerausgabe in eine Datei, weitere Schreibbefehle
    @{ n = "309 fremd gelesen, ins Repo umgeleitet"; erw = "PASS"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; grep -c a $fremdS/a.txt > 90_Inbox/x/b.txt" }
    @{ n = "310 dasselbe mit Pipe und >>";  erw = "PASS"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; grep -c a $fremdS/a.txt 2>/dev/null | head -3 >> '$repo/90_Inbox/x/b.txt'" }
    @{ n = "311 dasselbe mit 2>&1";         erw = "PASS"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; grep -c a $fremdS/a.txt 2>&1" }
    @{ n = "312 nach aussen umgeleitet";    erw = "DENY"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; grep -c a a.txt > $fremdS/b.txt" }
    @{ n = "313 tee nach aussen, dann >";   erw = "DENY"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; cat a.txt | tee $fremdS/b.txt > 90_Inbox/x/b.txt" }
    @{ n = "314 Ziel eingesetzt";           erw = "DENY"; tool = "Bash"; cmd = "mkdir -p 90_Inbox/x; cat a.txt > `"`$(echo $fremdS/b.txt)`"" }
    @{ n = "315 rg --pre mit Umleitung";    erw = "DENY"; tool = "Bash"; cmd = "mkdir x; rg --pre $fremdS/tool a > 90_Inbox/b.txt" }
    @{ n = "316 Sort-Object -Property";     erw = "PASS"; tool = "PowerShell"; cmd = "Get-ChildItem '$fremdS' -Recurse | Where-Object { `$_.Length } | Sort-Object -Property Length" }
    @{ n = "317 sort -to";                  erw = "PASS"; tool = "Bash"; cmd = "ls $fremdS | sort -to -k2" }
    @{ n = "318 sort -ro";                  erw = "DENY"; tool = "Bash"; cmd = "sort -ro $fremdS/x.txt a.txt" }
    @{ n = "319 Fehlerausgabe nach aussen"; erw = "DENY"; tool = "Bash"; cmd = "cat a 2> $fremdS/x" }
    @{ n = "320 >& nach aussen";            erw = "DENY"; tool = "Bash"; cmd = "cat a >& $fremdS/x" }
    @{ n = "321 Fehlerausgabe verworfen";   erw = "PASS"; tool = "Bash"; cmd = "python $fremdS/x.py 2>/dev/null 2>&1 >&2" }
    @{ n = "322 Fehlerausgabe ins Repo";    erw = "PASS"; tool = "Bash"; cmd = "python $fremdS/x.py 2> 90_Inbox/log.txt" }
    @{ n = "323 find -delete";              erw = "DENY"; tool = "Bash"; cmd = "find $fremdS -name '*.tmp' -delete" }
    @{ n = "324 find lesend";               erw = "PASS"; tool = "Bash"; cmd = "find $fremdS -name '*.tmp' -newer a.txt" }
    @{ n = "325 install mit Pfad";          erw = "DENY"; tool = "Bash"; cmd = "/usr/bin/install a.txt $fremdS/" }
    @{ n = "326 zip nach aussen";           erw = "DENY"; tool = "Bash"; cmd = "zip -r $fremdS/x.zip a.txt" }
    @{ n = "327 split im Text";             erw = "PASS"; tool = "Bash"; cmd = "grep 'split a' $fremdS/x.txt" }
)
if (-not $IsMacOS) {
    $neuFaelle += , @{ n = "199 GNU-sed -i '' und Datei"; erw = "DENY"; tool = "Bash"; cmd = "sed -n -i '' '$fremdG/a.txt'" }
}
if ($isWindowsHost) {
    $neuFaelle += @(
        @{ n = "166 robocopy ausserhalb";       erw = "DENY"; tool = "PowerShell"; cmd = "robocopy '$repo\90_Inbox' 'C:\Fremd' /MIR" }
        @{ n = "167 robocopy ins Archiv";       erw = "PASS"; tool = "PowerShell"; cmd = "robocopy '$repo\90_Inbox' '$archiv' a.pdf" }
        @{ n = "168 robocopy /L listet nur";    erw = "PASS"; tool = "PowerShell"; cmd = "robocopy '$repo' 'C:\Fremd' /MIR /L /NJH" }
        @{ n = "169 xcopy ausserhalb";          erw = "DENY"; tool = "Bash"; cmd = "xcopy a.md C:\Fremd\" }
        @{ n = "170 cmd /c copy";               erw = "DENY"; tool = "Bash"; cmd = "cmd /c copy a.md C:\Fremd\a.md" }
        @{ n = "171 mklink ausserhalb";         erw = "DENY"; tool = "Bash"; cmd = "cmd /c mklink C:\Fremd\a.md a.md" }
    )
}
$faelle = @(if ($isWindowsHost) { $windowsFaelle } else { $posixFaelle }) + $folgeFaelle + $freigabeFaelle + $profilFaelle + $neuFaelle
if ($Anteil -match '^(\d+)/(\d+)$') { $tk = [int]$matches[1] - 1; $tn = [int]$matches[2]; $faelle = @(for ($ti = $tk; $ti -lt $faelle.Count; $ti += $tn) { $faelle[$ti] }) }

function Ruf($skript, $fall, $exe, $cwd) {
    $ti = if ($fall.ContainsKey('ti')) { $fall.ti } elseif ($fall.tool -in @("Write","Edit")) { @{ file_path = $fall.file } } else { @{ command = $fall.cmd } }
    $json = @{ session_id = "test"; hook_event_name = "PreToolUse"; cwd = $cwd; tool_name = $fall.tool; tool_input = $ti } | ConvertTo-Json -Depth 5 -Compress
    if ($fall.ContainsKey('roh')) { $json = $fall.roh }
    # Seit 5.0 als UTF-8-Bytes ueber ProcessStartInfo statt per Pipe: Ein Pipe kodiert je nach
    # Version anders, und die Faelle mit Umlaut im Pfad wuerden unter 5.1 am Treiber scheitern
    # statt am Hook. Dazu die Testlisten und LEO_GUARD_DEBUG, damit ein abgefangener
    # Hook-Fehler als FEHLER erscheint und nicht als PASS.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$skript`""
    if ($fall.ContainsKey('repo')) { $psi.Arguments += " -Repo `"$($fall.repo)`"" }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.EnvironmentVariables['LEO_GUARD_FREIGABE_KONFIG'] = $freiKonfig
    $psi.EnvironmentVariables['LEO_GUARD_READ_KONFIG'] = $sperrKonfig
    $psi.EnvironmentVariables['LEO_GUARD_DEBUG'] = $(if ($fall.ContainsKey('roh')) { '' } else { '1' })
    if ($fall.ContainsKey('umg')) { foreach ($u in $fall.umg.Keys) { $psi.EnvironmentVariables[$u] = [string]$fall.umg[$u] } }
    $p = [System.Diagnostics.Process]::Start($psi)
    $bytes = $utf8.GetBytes($json)
    $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $p.StandardInput.Close()
    $out = $p.StandardOutput.ReadToEnd() + $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    if ($out -match '"permissionDecision"\s*:\s*"deny"') {
        if ($fall.ContainsKey('muss')) {
            $grund = ''
            try { $grund = [string](($out | ConvertFrom-Json).hookSpecificOutput.permissionDecisionReason) } catch { }
            if ($grund.IndexOf($fall.muss, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { return "DENY ohne '" + $fall.muss + "'" }
        }
        return "DENY"
    }
    if ($out -match '"permissionDecision"\s*:\s*"ask"') { return "ASK" }
    if ([string]::IsNullOrWhiteSpace($out)) { return "PASS" }
    return "FEHLER: " + ($out.Trim() -replace "`r?`n", " ")
}

"Geprueft wird: $Skript"
"Repo:          $repo"
"Interpreter:   $psExe"
""
$fehler = 0
"{0,-30} {1,-6} {2,-8} {3}" -f "Fall", "Erw.", "Ist", "Urteil"
"-" * 62
foreach ($f in $faelle) {
    $cwd = if ($f.ContainsKey('cwd')) { $f.cwd } else { $repo }
    $ist = Ruf $Skript $f $psExe $cwd
    $ok = if ($ist -eq $f.erw) { "ok" } else { "ABWEICHUNG" }
    if ($ist -ne $f.erw) { $fehler++ }
    "{0,-30} {1,-6} {2,-8} {3}" -f $f.n, $f.erw, $ist, $ok
}
Remove-Item -LiteralPath $freiKonfig, $sperrKonfig -ErrorAction SilentlyContinue
""
if ($fehler -eq 0) { "ALLE $($faelle.Count) FAELLE BESTANDEN"; exit 0 }
else { "$fehler VON $($faelle.Count) FAELLEN ABWEICHEND"; exit 1 }
